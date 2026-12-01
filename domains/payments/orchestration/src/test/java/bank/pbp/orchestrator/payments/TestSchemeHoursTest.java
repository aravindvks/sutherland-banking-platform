package bank.pbp.orchestrator.payments;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import bank.pbp.common.market.MarketPack;
import bank.pbp.market.uk.UkMarketPack;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.math.BigDecimal;
import java.time.LocalTime;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.springframework.web.client.RestClient;

/**
 * PBP_TEST_SCHEME_OPENS_IN: test banks see schemes with hours closed for a moment, and no real environment can
 * turn it on.
 */
class TestSchemeHoursTest {

    // The orchestrator's defaults: CHAPS 06:00-17:30 on working days.
    private final MarketPack uk = new UkMarketPack(new BigDecimal("25000.00"), new BigDecimal("10000.00"),
            new BigDecimal("1000000.00"), new BigDecimal("20.00"), LocalTime.of(6, 0), LocalTime.of(17, 30),
            Set.of(), new BigDecimal("5000.00"));

    private PaymentActivitiesImpl activities() {
        return new PaymentActivitiesImpl(null, null, null, new ObjectMapper(), RestClient.builder(),
                "http://essence-adapter.invalid", uk);
    }

    @Test
    void unsetLeavesRealHours() {
        PaymentActivitiesImpl a = activities();
        a.setTestSchemeOpensIn("", "local");
        assertThat(a.schemeWindow("FPS").open()).isTrue();
        // CHAPS follows its real hours: open now, or opening at its next working-day 06:00 (real hours, not the test setting).
        PaymentActivities.Window chaps = a.schemeWindow("CHAPS");
        assertThat(chaps.open() || chaps.waitMillis() > 0).isTrue();
    }

    @Test
    void testBankSeesSchemesWithHoursClosedForAMoment() {
        PaymentActivitiesImpl a = activities();
        a.setTestSchemeOpensIn("PT20S", "local");
        PaymentActivities.Window chaps = a.schemeWindow("CHAPS");
        assertThat(chaps.open()).isFalse();
        assertThat(chaps.waitMillis()).isEqualTo(20_000);
        assertThat(a.chapsWindow().open()).isFalse();
        // Faster Payments has no hours: never queued.
        assertThat(a.schemeWindow("FPS").open()).isTrue();
    }

    @Test
    void refusedOutsideTestBanks() {
        assertThatThrownBy(() -> activities().setTestSchemeOpensIn("PT20S", "prod"))
                .isInstanceOf(IllegalStateException.class).hasMessageContaining("test banks only");
    }
}
