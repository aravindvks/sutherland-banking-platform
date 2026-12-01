package bank.pbp.bff.payments;

import bank.pbp.bff.security.Caller;
import bank.pbp.common.error.VendorErrors;
import bank.pbp.common.ids.Ids;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClient;

/**
 * Payees and Confirmation of Payee (LLD section 2). The check goes to the Essence adapter; the
 * result and time are stored on the payee and sent with the payment as copResult. What a result
 * means for a payment is decided by the orchestrator, which checks again when it pays.
 */
@RestController
@RequestMapping("/v1/payees")
public class PayeeController {

    private final RestClient essence;
    private final JdbcClient jdbc;
    private final Caller caller;
    private final com.fasterxml.jackson.databind.ObjectMapper mapper;
    private final bank.pbp.common.market.MarketPack market;

    public PayeeController(RestClient.Builder builder, JdbcClient jdbc, Caller caller,
                           @Value("${pbp.services.essence-adapter-url}") String essenceUrl,
                           com.fasterxml.jackson.databind.ObjectMapper mapper,
                           bank.pbp.common.market.MarketPack market) {
        this.essence = builder.clone().baseUrl(essenceUrl).build();
        this.jdbc = jdbc;
        this.caller = caller;
        this.mapper = mapper;
        this.market = market;
    }

    /** Checks a name against an account without saving it. */
    @PostMapping("/confirm")
    public JsonNode confirm(@Valid @RequestBody PayeeDetails body, HttpServletRequest request) {
        caller.customerId(request);
        if (market.nameCheck().isEmpty()) {
            throw new bank.pbp.common.error.PbpException("GEN-VALID-001", 422, "Not supported",
                    "There is no payee name check in this market");
        }
        return check(body);
    }

    @GetMapping
    public List<Map<String, Object>> list(HttpServletRequest request) {
        UUID customerId = caller.customerId(request);
        return jdbc.sql("""
                        SELECT payee_id::text AS "payeeId", name, sort_code AS "sortCode",
                               account_number AS "accountNumber", reference,
                               COALESCE(name_check_result, cop_result) AS "copResult",
                               cop_checked_at::text AS "copCheckedAt", account_identifier::text AS "account"
                        FROM payee WHERE customer_id = :c ORDER BY created_at DESC LIMIT 50""")
                .param("c", customerId).query().listOfRows();
    }

    /**
     * Saves a payee after checking the name where the market has a name check; a payee saved again is checked again.
     * UK payees are keyed by sort code and account number, as before; other markets' by their account identifier.
     */
    @PostMapping
    public Map<String, Object> save(@Valid @RequestBody PayeeDetails body, HttpServletRequest request) {
        UUID customerId = caller.customerId(request);
        if (body.effectiveSortCode() == null || body.effectiveAccountNumber() == null) {
            return saveByAccount(customerId, body);
        }
        JsonNode cop = check(body);
        String result = cop.path("result").asText("UNAVAILABLE");
        String id = jdbc.sql("""
                        INSERT INTO payee (payee_id, customer_id, name, sort_code, account_number, reference,
                                           cop_result, name_check_result, account_identifier, cop_checked_at)
                        VALUES (:id, :c, :name, :sort, :acc, :ref, :cop, :cop, CAST(:account AS jsonb), now())
                        ON CONFLICT (customer_id, sort_code, account_number)
                        DO UPDATE SET name = EXCLUDED.name, reference = EXCLUDED.reference,
                                      cop_result = EXCLUDED.cop_result, name_check_result = EXCLUDED.name_check_result,
                                      account_identifier = EXCLUDED.account_identifier, cop_checked_at = now()
                        RETURNING payee_id::text""")
                .param("id", Ids.uuidV7())
                .param("c", customerId)
                .param("name", body.name())
                .param("sort", body.effectiveSortCode())
                .param("acc", body.effectiveAccountNumber())
                .param("ref", body.reference())
                .param("cop", result)
                .param("account", accountJson(body))
                .query(String.class).single();
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("payeeId", id);
        out.put("name", body.name());
        out.put("sortCode", body.effectiveSortCode());
        out.put("accountNumber", body.effectiveAccountNumber());
        out.put("reference", body.reference());
        out.put("copResult", result);
        out.put("matchedName", cop.path("matchedName").asText(null));
        return out;
    }

    /** A payee outside the UK: no sort code; unique per customer on the account identifier. */
    private Map<String, Object> saveByAccount(UUID customerId, PayeeDetails body) {
        if (market.nameCheck().isPresent()) {
            // No market with a name check has non-UK accounts yet; its lookup comes with that market's name check.
            throw new bank.pbp.common.error.PbpException("GEN-VALID-001", 422, "Not supported",
                    "The payee name check for this market's accounts is not built yet");
        }
        String id = jdbc.sql("""
                        INSERT INTO payee (payee_id, customer_id, name, reference, account_identifier, account_key)
                        VALUES (:id, :c, :name, :ref, CAST(:account AS jsonb), :key)
                        ON CONFLICT (customer_id, account_key) WHERE sort_code IS NULL
                        DO UPDATE SET name = EXCLUDED.name, reference = EXCLUDED.reference,
                                      account_identifier = EXCLUDED.account_identifier
                        RETURNING payee_id::text""")
                .param("id", Ids.uuidV7())
                .param("c", customerId)
                .param("name", body.name())
                .param("ref", body.reference())
                .param("account", accountJson(body))
                .param("key", accountKey(body.identifier()))
                .query(String.class).single();
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("payeeId", id);
        out.put("name", body.name());
        out.put("account", body.identifier().toJson());
        out.put("reference", body.reference());
        out.put("copResult", null);
        return out;
    }

    /** The scheme and fields in a fixed order, e.g. "IBAN|iban=AE07...": two saves of one account give one key. */
    static String accountKey(bank.pbp.common.market.AccountIdentifier id) {
        StringBuilder key = new StringBuilder(id.scheme());
        new java.util.TreeMap<>(id.fields()).forEach((k, v) -> key.append('|').append(k).append('=').append(v));
        return key.toString();
    }

    /** The payee's account as the market's identifier, stored beside the sort code and number (Stage 1 step 4). */
    private String accountJson(PayeeDetails body) {
        try {
            return mapper.writeValueAsString(body.identifier().toJson());
        } catch (com.fasterxml.jackson.core.JsonProcessingException e) {
            throw new IllegalStateException(e);
        }
    }

    private JsonNode check(PayeeDetails body) {
        if (body.effectiveSortCode() == null || body.effectiveAccountNumber() == null) {
            // Saved payees and the name check are UK-shaped (sort code and account number) until other markets'
            // payee storage and name checks are built (docs/design/market-packs.md, 4.3).
            throw new bank.pbp.common.error.PbpException("GEN-VALID-001", 422, "Not supported",
                    "Payees and the name check are not built for this market yet");
        }
        Map<String, Object> req = Map.of("name", body.name(), "sortCode", body.effectiveSortCode(),
                "accountNumber", body.effectiveAccountNumber());
        return VendorErrors.call("essence", "payees.confirm", () -> essence.post().uri("/v1/payees/confirm")
                .body(req).retrieve().body(JsonNode.class));
    }

    /** A payee to check or save; the account in either shape ({@link PayeeAccount}). */
    @ValidAccount
    public record PayeeDetails(@NotBlank @Size(max = 140) String name,
                               String sortCode,
                               String accountNumber,
                               @Size(max = 18) String reference,
                               @jakarta.validation.Valid
                               @com.fasterxml.jackson.annotation.JsonInclude(
                                       com.fasterxml.jackson.annotation.JsonInclude.Include.NON_NULL) AccountBody account)
            implements PayeeAccount {
    }
}
