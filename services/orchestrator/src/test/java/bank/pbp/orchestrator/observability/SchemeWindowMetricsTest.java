package bank.pbp.orchestrator.observability;

import static org.assertj.core.api.Assertions.assertThat;

import bank.pbp.market.uk.UkMarketPack;
import io.micrometer.core.instrument.simple.SimpleMeterRegistry;
import java.math.BigDecimal;
import java.time.LocalTime;
import java.util.Set;
import org.junit.jupiter.api.Test;

/** pbp_scheme_window_open: one row per scheme of the market, instant schemes always open. */
class SchemeWindowMetricsTest {

    @Test
    void oneRowPerSchemeAndInstantSchemesAreOpen() {
        UkMarketPack uk = new UkMarketPack(new BigDecimal("25000.00"), new BigDecimal("10000.00"),
                new BigDecimal("1000000.00"), new BigDecimal("20.00"), LocalTime.of(6, 0), LocalTime.of(17, 30),
                Set.of(), new BigDecimal("5000.00"));
        SimpleMeterRegistry registry = new SimpleMeterRegistry();
        new SchemeWindowMetrics(uk, registry);

        assertThat(registry.get("pbp.scheme.window.open").tags("scheme", "FPS", "instant", "true").gauge().value())
                .isEqualTo(1.0);
        double chaps = registry.get("pbp.scheme.window.open").tags("scheme", "CHAPS", "instant", "false").gauge().value();
        assertThat(chaps).isIn(0.0, 1.0);
        assertThat(registry.get("pbp.scheme.window.open").gauges()).hasSize(uk.paymentSchemes().size());
    }
}
