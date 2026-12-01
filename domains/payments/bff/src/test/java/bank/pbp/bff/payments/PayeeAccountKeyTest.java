package bank.pbp.bff.payments;

import static org.assertj.core.api.Assertions.assertThat;

import bank.pbp.common.market.AccountIdentifier;
import java.util.LinkedHashMap;
import java.util.Map;
import org.junit.jupiter.api.Test;

/** Payees outside the UK are unique per customer on this key, so field order must not matter. */
class PayeeAccountKeyTest {

    @Test
    void sameAccountSameKeyWhateverTheFieldOrder() {
        Map<String, String> a = new LinkedHashMap<>();
        a.put("routingNumber", "021000021");
        a.put("accountNumber", "000123456789");
        a.put("accountType", "CHECKING");
        Map<String, String> b = new LinkedHashMap<>();
        b.put("accountType", "CHECKING");
        b.put("accountNumber", "000123456789");
        b.put("routingNumber", "021000021");
        assertThat(PayeeController.accountKey(new AccountIdentifier("US_ABA", a)))
                .isEqualTo(PayeeController.accountKey(new AccountIdentifier("US_ABA", b)))
                .isEqualTo("US_ABA|accountNumber=000123456789|accountType=CHECKING|routingNumber=021000021");
    }

    @Test
    void differentAccountsDifferentKeys() {
        assertThat(PayeeController.accountKey(new AccountIdentifier("IBAN", Map.of("iban", "AE070331234567890123456"))))
                .isNotEqualTo(PayeeController.accountKey(new AccountIdentifier("IBAN", Map.of("iban", "AE420260001015333439101"))));
    }
}
