package bank.pbp.bff.onboarding;

import bank.pbp.bff.security.Caller;
import jakarta.servlet.http.HttpServletRequest;
import org.springframework.jdbc.core.simple.JdbcClient;
import bank.pbp.bff.IdempotencyStore;
import bank.pbp.common.correlation.Correlation;
import bank.pbp.common.error.VendorErrors;
import bank.pbp.common.events.EventEnvelope;
import bank.pbp.common.events.EventPublisher;
import bank.pbp.common.events.Topics;
import bank.pbp.common.ids.Ids;
import bank.pbp.common.ids.JourneyType;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClient;

/**
 * Sign-up (HLD flow A). POST returns 202 with an onboarding ID at once; the orchestrator runs
 * KYC, account opening and card issue, and GET reports progress.
 */
@RestController
@RequestMapping("/v1/onboarding")
public class OnboardingController {

    private final IdempotencyStore idempotency;
    private final EventPublisher events;
    private final RestClient orchestrator;
    private final Caller caller;
    private final JdbcClient jdbc;
    private final bank.pbp.common.market.MarketPack market;
    private final String bankCode;
    private final bank.pbp.common.crypto.FieldEncryption fieldEncryption;

    public OnboardingController(IdempotencyStore idempotency, EventPublisher events, Caller caller, JdbcClient jdbc,
                                RestClient.Builder builder,
                                @Value("${pbp.services.orchestrator-url}") String orchestratorUrl,
                                bank.pbp.common.market.MarketPack market,
                                @Value("${pbp.bank.code:${pbp.bank.sort-code}}") String bankCode,
                                bank.pbp.common.crypto.FieldEncryption fieldEncryption) {
        this.fieldEncryption = fieldEncryption;
        this.market = market;
        this.bankCode = bankCode;
        this.idempotency = idempotency;
        this.events = events;
        this.caller = caller;
        this.jdbc = jdbc;
        this.orchestrator = builder.clone().baseUrl(orchestratorUrl).build();
    }

    @PostMapping
    public ResponseEntity<Map<String, Object>> start(@Valid @RequestBody SignUp request,
                                                     @RequestHeader("Idempotency-Key") UUID idempotencyKey,
                                                     HttpServletRequest http) {
        // The market's sign-up fields (none in the UK); messages name the field, never the value.
        Map<String, String> problems = market.identity().problems(request.customerType(), request.identity());
        if (!problems.isEmpty()) {
            Map.Entry<String, String> first = problems.entrySet().iterator().next();
            throw new bank.pbp.common.error.PbpException("GEN-VALID-001", 400, "Request is not valid",
                    "identity." + first.getKey() + " " + first.getValue());
        }
        // Identity numbers leave this method encrypted: the command goes through the outbox, Kafka and Temporal history,
        // and only the Atfinity adapter decrypts. Without a key, sign-up with identity is refused, never sent in clear.
        boolean hasIdentity = request.identity() != null && !request.identity().isEmpty();
        bank.pbp.common.crypto.FieldCipher cipher = hasIdentity ? fieldEncryption.cipher().orElseThrow(() -> {
            bank.pbp.common.crypto.FieldEncryption.failure("key_missing");
            return new bank.pbp.common.error.PbpException("GEN-UNAVAIL-001", 503, "Service unavailable",
                    "Sign-up with identity fields needs field encryption (PBP_FIELD_ENCRYPTION_KEYS)");
        }) : null;
        Map<String, String> encrypted = hasIdentity ? cipher.encryptValues(request.identity()) : null;
        // The idempotency store keeps a hash of the request: identity goes in as keyed fingerprints, so the hash of a
        // 9-digit number cannot be reversed by trying them all. UK requests (no identity) hash exactly as before.
        SignUp forHash = hasIdentity ? new SignUp(request.customerType(), request.name(), request.email(),
                fingerprints(cipher, request.identity())) : request;
        String username = caller.username(http);
        String correlationId = Ids.newCorrelationId(JourneyType.ONB);
        Correlation.set(correlationId);
        Map<String, Object> body = idempotency.once("onboarding:" + idempotencyKey, forHash, () -> {
            Map<String, Object> r = new LinkedHashMap<>();
            r.put("onboardingId", Ids.uuidV7().toString());
            r.put("status", "STARTED");
            r.put("correlationId", correlationId);
            return r;
        }, r -> {
            Map<String, Object> data = new LinkedHashMap<>();
            data.put("onboardingId", r.get("onboardingId"));
            data.put("customerType", request.customerType());
            data.put("name", request.name());
            data.put("email", request.email());
            if (encrypted != null) {
                // Outside the UK: the identity Atfinity checks (docs/design/market-packs.md, 4.5), each value encrypted.
                data.put("identity", encrypted);
            }
            if (caller.authEnabled()) {
                jdbc.sql("INSERT INTO onboarding_owner (onboarding_id, username) VALUES (CAST(:id AS uuid), :u)")
                        .param("id", String.valueOf(r.get("onboardingId"))).param("u", username).update();
            }
            // Keyed by onboarding ID until the customer ID exists.
            events.publish(Topics.ONBOARDING_COMMANDS, EventEnvelope.of("onboarding.start", "bff", correlationId,
                    null, String.valueOf(r.get("onboardingId")), data));
        });
        return ResponseEntity.status(HttpStatus.ACCEPTED)
                .header(Correlation.HEADER, String.valueOf(body.get("correlationId")))
                .body(body);
    }

    private static Map<String, String> fingerprints(bank.pbp.common.crypto.FieldCipher cipher, Map<String, String> values) {
        Map<String, String> out = new java.util.TreeMap<>();
        values.forEach((k, v) -> out.put(k, v == null ? null : cipher.fingerprint(k, v.trim())));
        return out;
    }

    @GetMapping("/{onboardingId}")
    public JsonNode status(@PathVariable UUID onboardingId, HttpServletRequest http) {
        JsonNode status = VendorErrors.call("orchestrator", "onboarding.status", () -> orchestrator.get()
                .uri("/v1/onboarding/{id}", onboardingId).retrieve().body(JsonNode.class));
        // When sign-up completes, link the login that started it to the new customer.
        if (caller.authEnabled() && "COMPLETED".equals(status.path("status").asText())) {
            String username = caller.username(http);
            boolean owner = jdbc.sql("SELECT count(*) FROM onboarding_owner WHERE onboarding_id = :id AND username = :u")
                    .param("id", onboardingId).param("u", username).query(Long.class).single() > 0;
            if (owner) {
                caller.link(username, UUID.fromString(status.path("customerId").asText()), "onboarding:" + onboardingId);
            }
        }
        // Outside the UK, the new account as the market writes it (routing number, IBAN and so on), for the customer
        // to give to people who pay them. UK status is unchanged: sort code and account number.
        String accountNumber = status.path("accountNumber").asText(null);
        if (status instanceof com.fasterxml.jackson.databind.node.ObjectNode node && accountNumber != null
                && !bank.pbp.common.market.AccountIdentifier.ORIGINAL_SHAPE_SCHEME.equals(market.accountIdentifiers().scheme())) {
            market.accountIdentifiers().ownAccount(bankCode, accountNumber)
                    .ifPresent(id -> node.set("identifier", new com.fasterxml.jackson.databind.ObjectMapper().valueToTree(id.toJson())));
        }
        return status;
    }

    /**
     * @param identity the market's sign-up fields ({@code MarketPack.identity()}); none in the UK. Left out of the
     *                 request's JSON when absent, so UK requests hash for idempotency exactly as before.
     */
    public record SignUp(@NotBlank @Pattern(regexp = "INDIVIDUAL|BUSINESS") String customerType,
                         @NotBlank @Size(max = 140) String name,
                         @NotBlank @Email String email,
                         @com.fasterxml.jackson.annotation.JsonInclude(
                                 com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL)
                         Map<String, String> identity) {

        /** Identity numbers are never printed (records print every component by default). */
        @Override
        public String toString() {
            return "SignUp[customerType=" + customerType + ", name=" + name + ", email=" + email + ", identity="
                    + (identity == null ? "none" : identity.keySet()) + "]";
        }
    }
}
