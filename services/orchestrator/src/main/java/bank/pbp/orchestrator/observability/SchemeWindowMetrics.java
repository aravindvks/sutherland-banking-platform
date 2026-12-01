package bank.pbp.orchestrator.observability;

import bank.pbp.common.market.MarketPack;
import bank.pbp.common.market.PaymentScheme;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.MultiGauge;
import io.micrometer.core.instrument.Tags;
import java.time.Instant;
import java.util.List;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/**
 * {@code pbp_scheme_window_open{scheme,instant}}: 1 while the market's payment scheme accepts payments, 0 while it
 * is closed, from the market pack's hours and calendar (bank holidays included). The alerts for schemes outside the
 * UK join on it: an instant scheme's payment stuck, a scheme with hours whose payment is stuck, and a payment still
 * QUEUED although its scheme is open (alerts.yml, group "payments-any-market").
 */
@Component
public class SchemeWindowMetrics {

    private final MarketPack market;
    private final MultiGauge open;

    public SchemeWindowMetrics(MarketPack market, MeterRegistry registry) {
        this.market = market;
        this.open = MultiGauge.builder("pbp.scheme.window.open")
                .description("1 while the payment scheme is open, 0 while closed (market pack hours and calendar)")
                .register(registry);
        refresh();
    }

    @Scheduled(fixedDelayString = "${pbp.observability.collect-ms:15000}")
    public void refresh() {
        Instant now = Instant.now();
        List<MultiGauge.Row<?>> rows = market.paymentSchemes().stream()
                .map(s -> MultiGauge.Row.of(Tags.of("scheme", s.code(), "instant", String.valueOf(s.instant())),
                        isOpen(s, now) ? 1 : 0))
                .map(r -> (MultiGauge.Row<?>) r)
                .toList();
        open.register(rows, true);
    }

    boolean isOpen(PaymentScheme s, Instant now) {
        return s.window().always() || s.window().isOpen(now, market.zone(), market.calendar());
    }
}
