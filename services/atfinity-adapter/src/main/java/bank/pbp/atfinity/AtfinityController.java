package bank.pbp.atfinity;

import bank.pbp.atfinity.gateway.AtfinityGateway;
import bank.pbp.common.error.PbpException;
import bank.pbp.common.events.EventEnvelope;
import bank.pbp.common.events.EventPublisher;
import bank.pbp.common.events.Topics;
import bank.pbp.common.webhook.WebhookSignature;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import java.util.LinkedHashMap;
import java.util.Map;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

/**
 * Atfinity adapter (LLD section 6): opens cases and turns signed outcome webhooks into kyc-events.
 * Outcome mapping: approved → kyc.approved; referred → kyc.referred; rejected → kyc.rejected;
 * ongoing screening hit → kyc.rescreen.hit.
 */
@RestController
public class AtfinityController {

    private static final Logger log = LoggerFactory.getLogger(AtfinityController.class);

    private final AtfinityGateway atfinity;
    private final EventPublisher events;
    private final ObjectMapper mapper;
    private final String secret;
    private final long windowSeconds;
    private final bank.pbp.common.crypto.FieldEncryption fieldEncryption;

    public AtfinityController(AtfinityGateway atfinity, EventPublisher events, ObjectMapper mapper,
                              @Value("${webhook.secret}") String secret,
                              @Value("${webhook.replay-window-seconds}") long windowSeconds,
                              bank.pbp.common.crypto.FieldEncryption fieldEncryption) {
        this.fieldEncryption = fieldEncryption;
        this.atfinity = atfinity;
        this.events = events;
        this.mapper = mapper;
        this.secret = secret;
        this.windowSeconds = windowSeconds;
    }

    @PostMapping("/v1/kyc/cases")
    @ResponseStatus(HttpStatus.CREATED)
    public AtfinityGateway.KycCase openCase(@Valid @RequestBody OpenCase req) {
        // Identity arrives encrypted (the BFF encrypts it at sign-up); it is decrypted here, just before Atfinity, and
        // nowhere else. Values in clear are refused, so a missed encryption step cannot slip through unnoticed.
        java.util.Map<String, String> identity = null;
        if (req.identity() != null && !req.identity().isEmpty()) {
            bank.pbp.common.crypto.FieldCipher cipher = fieldEncryption.cipher().orElseThrow(() -> {
                bank.pbp.common.crypto.FieldEncryption.failure("key_missing");
                return new bank.pbp.common.error.PbpException("GEN-UNAVAIL-001", 503, "Service unavailable",
                        "Identity fields need field encryption keys (PBP_FIELD_ENCRYPTION_KEYS)");
            });
            try {
                identity = cipher.decryptValues(req.identity());
            } catch (IllegalArgumentException e) {
                bank.pbp.common.crypto.FieldEncryption.failure("decrypt_failed");
                throw new bank.pbp.common.error.PbpException("GEN-VALID-001", 400, "Request is not valid",
                        "identity." + e.getMessage());
            }
        }
        return atfinity.openCase(req.customerId(), req.subjectName(), req.workflowCode(), identity);
    }

    @PostMapping("/hooks/atfinity")
    public Map<String, String> webhook(@RequestBody String body,
                                       @RequestHeader(value = WebhookSignature.TIMESTAMP_HEADER, required = false) String ts,
                                       @RequestHeader(value = WebhookSignature.SIGNATURE_HEADER, required = false) String sig) {
        if (!WebhookSignature.verify(secret, ts, body, sig, windowSeconds)) {
            throw new PbpException("GEN-AUTH-001", 401, "Webhook signature invalid",
                    "Signature or timestamp check failed");
        }
        JsonNode n;
        try {
            n = mapper.readTree(body);
        } catch (JsonProcessingException e) {
            throw new PbpException("GEN-VALID-001", 400, "Request is not valid", "Webhook body is not JSON");
        }
        String type = switch (n.path("type").asText() + ":" + n.path("outcome").asText()) {
            case "case.outcome:approved" -> "kyc.approved";
            case "case.outcome:referred" -> "kyc.referred";
            case "case.outcome:rejected" -> "kyc.rejected";
            case "case.rescreen_hit:hit" -> "kyc.rescreen.hit";
            default -> null;
        };
        if (type == null) {
            log.info("webhook.ignored vendor=atfinity body={}", body);
            return Map.of("status", "IGNORED");
        }
        String customerId = n.path("externalRef").asText();
        Map<String, Object> data = new LinkedHashMap<>();
        data.put("vendorEventId", n.path("eventId").asText());
        data.put("caseId", n.path("caseId").asText());
        data.put("customerId", customerId);
        data.put("riskRating", n.path("riskRating").asText());
        events.publish(Topics.KYC_EVENTS, EventEnvelope.of(type, "atfinity-adapter", null, null, customerId, data));
        return Map.of("status", "RECEIVED");
    }

    /**
     * @param workflowCode the market's Atfinity workflow (RETAIL_KYC_STANDARD or BUSINESS_KYB_STANDARD in the UK)
     * @param identity     the market's sign-up fields for Atfinity to check; none in the UK. Never logged.
     */
    public record OpenCase(@NotBlank String customerId,
                           @NotBlank String subjectName,
                           @NotBlank @Pattern(regexp = "[A-Z][A-Z0-9_]{2,59}") String workflowCode,
                           java.util.Map<String, String> identity) {

        @Override
        public String toString() {
            return "OpenCase[customerId=" + customerId + ", workflowCode=" + workflowCode + ", identity="
                    + (identity == null ? "none" : identity.keySet()) + "]";
        }
    }
}
