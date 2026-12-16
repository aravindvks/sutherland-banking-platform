package bank.pbp.common.observability;

import bank.pbp.common.correlation.Correlation;
import bank.pbp.common.ids.Ids;
import io.micrometer.common.KeyValue;
import io.micrometer.observation.Observation;
import io.micrometer.observation.ObservationFilter;
import java.util.Optional;

/**
 * Puts the journey's correlation ID on every span as {@code pbp.correlation_id}, so a correlation ID
 * from a screen, log line or problem+json body finds its trace in Tempo. It is a high-cardinality key:
 * it goes on spans only, never on metrics.
 *
 * <p>The journey type in the ID (ONB, PAY, CRD, TXN, CUS or REC) also goes on the span as {@code pbp.journey}, so
 * any backend can group traces by journey (SBP-O11y design). It stays a span attribute too, so existing metric
 * series do not change.
 */
public class CorrelationObservationFilter implements ObservationFilter {

    public static final String KEY = "pbp.correlation_id";
    public static final String JOURNEY_KEY = "pbp.journey";

    /** The journey type in a well-formed correlation ID ({@code COR-PAY-...} gives PAY); empty for anything else. */
    static Optional<String> journey(String correlationId) {
        return Ids.isCorrelationId(correlationId) ? Optional.of(correlationId.substring(4, 7)) : Optional.empty();
    }

    @Override
    public Observation.Context map(Observation.Context context) {
        Correlation.current().ifPresent(id -> {
            context.addHighCardinalityKeyValue(KeyValue.of(KEY, id));
            journey(id).ifPresent(j -> context.addHighCardinalityKeyValue(KeyValue.of(JOURNEY_KEY, j)));
        });
        return context;
    }
}
