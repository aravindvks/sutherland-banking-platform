package bank.pbp.common.observability;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.env.StandardEnvironment;

class ObservabilityDefaultsTest {

    @Test
    void exportsTracesOnlyWhenACollectorIsConfigured() {
        StandardEnvironment env = new StandardEnvironment();
        new ObservabilityDefaults().postProcessEnvironment(env, null);
        assertThat(env.getProperty("management.otlp.tracing.endpoint")).isNull();
        assertThat(env.getProperty("spring.kafka.listener.observation-enabled")).isEqualTo("true");

        StandardEnvironment withCollector = new StandardEnvironment();
        withCollector.getPropertySources().addFirst(new MapPropertySource("test",
                Map.of("OTEL_EXPORTER_OTLP_ENDPOINT", "http://otel-collector:4318/")));
        new ObservabilityDefaults().postProcessEnvironment(withCollector, null);
        assertThat(withCollector.getProperty("management.otlp.tracing.endpoint"))
                .isEqualTo("http://otel-collector:4318/v1/traces");
    }

    @Test
    void serviceSettingsWinOverDefaults() {
        StandardEnvironment env = new StandardEnvironment();
        env.getPropertySources().addFirst(new MapPropertySource("app",
                Map.of("management.tracing.sampling.probability", "0.1")));
        new ObservabilityDefaults().postProcessEnvironment(env, null);
        assertThat(env.getProperty("management.tracing.sampling.probability")).isEqualTo("0.1");
    }

    @Test
    void tagsTheBankOnlyWhenItsCodeIsSet() {
        StandardEnvironment none = new StandardEnvironment();
        new ObservabilityDefaults().postProcessEnvironment(none, null);
        assertThat(none.getProperty("management.metrics.tags.bank")).isNull();
        assertThat(none.getProperty("management.opentelemetry.resource-attributes.pbp.bank")).isNull();

        StandardEnvironment env = new StandardEnvironment();
        env.getPropertySources().addFirst(new MapPropertySource("test", Map.of("PBP_BANK_CODE", " 200001 ")));
        new ObservabilityDefaults().postProcessEnvironment(env, null);
        assertThat(env.getProperty("management.metrics.tags.bank")).isEqualTo("200001");
        assertThat(env.getProperty("management.opentelemetry.resource-attributes.pbp.bank")).isEqualTo("200001");
    }

    @Test
    void pushesMetricsOverOtlpOnlyWhenAskedAndACollectorIsConfigured() {
        StandardEnvironment byDefault = new StandardEnvironment();
        byDefault.getPropertySources().addFirst(new MapPropertySource("test",
                Map.of("OTEL_EXPORTER_OTLP_ENDPOINT", "http://otel-collector:4318")));
        new ObservabilityDefaults().postProcessEnvironment(byDefault, null);
        assertThat(byDefault.getProperty("management.otlp.metrics.export.enabled")).isEqualTo("false");

        StandardEnvironment noCollector = new StandardEnvironment();
        noCollector.getPropertySources().addFirst(new MapPropertySource("test", Map.of("PBP_METRICS_OTLP", "true")));
        new ObservabilityDefaults().postProcessEnvironment(noCollector, null);
        assertThat(noCollector.getProperty("management.otlp.metrics.export.enabled")).isEqualTo("false");

        StandardEnvironment on = new StandardEnvironment();
        on.getPropertySources().addFirst(new MapPropertySource("test", Map.of(
                "OTEL_EXPORTER_OTLP_ENDPOINT", "http://otel-collector:4318/", "PBP_METRICS_OTLP", "TRUE")));
        new ObservabilityDefaults().postProcessEnvironment(on, null);
        assertThat(on.getProperty("management.otlp.metrics.export.enabled")).isEqualTo("true");
        assertThat(on.getProperty("management.otlp.metrics.export.url")).isEqualTo("http://otel-collector:4318/v1/metrics");
    }

    @Test
    void readsTheJourneyFromAWellFormedCorrelationIdOnly() {
        assertThat(CorrelationObservationFilter.journey("COR-PAY-7K2M9QXA4B1D")).contains("PAY");
        assertThat(CorrelationObservationFilter.journey("COR-ONB-ABCDEFGH2345")).contains("ONB");
        assertThat(CorrelationObservationFilter.journey("COR-XYZ-ABCDEFGH2345")).isEmpty();
        assertThat(CorrelationObservationFilter.journey("not-a-correlation-id")).isEmpty();
        assertThat(CorrelationObservationFilter.journey(null)).isEmpty();
    }

    @Test
    void labelsStayBounded() {
        assertThat(FlowMetrics.label("NO_MATCH")).isEqualTo("NO_MATCH");
        assertThat(FlowMetrics.label("payment.completed")).isEqualTo("payment.completed");
        assertThat(FlowMetrics.label("Rejected by compliance: looks like fraud")).isEqualTo("OTHER");
        assertThat(FlowMetrics.label(null)).isEqualTo("NONE");
    }

    @Test
    void addsBucketsAtTheJourneySloThresholds() {
        StandardEnvironment env = new StandardEnvironment();
        new ObservabilityDefaults().postProcessEnvironment(env, null);
        assertThat(env.getProperty("management.metrics.distribution.slo.pbp.payment.completion")).isEqualTo("15s");
        assertThat(env.getProperty("management.metrics.distribution.slo.pbp.ehi.decision")).isEqualTo("1s,2s");
        assertThat(env.getProperty("management.metrics.distribution.slo.pbp.onboarding.decision")).isEqualTo("10m");
        assertThat(env.getProperty("management.metrics.distribution.percentiles-histogram.pbp.onboarding.decision"))
                .isEqualTo("true");
    }
}
