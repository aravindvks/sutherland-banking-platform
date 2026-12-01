package bank.pbp.orchestrator.replay;

import io.temporal.api.enums.v1.WorkflowExecutionStatus;
import io.temporal.client.WorkflowClient;
import io.temporal.client.WorkflowClientOptions;
import io.temporal.client.WorkflowExecutionMetadata;
import io.temporal.serviceclient.WorkflowServiceStubs;
import io.temporal.serviceclient.WorkflowServiceStubsOptions;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.stream.Collectors;

/**
 * Saves workflow histories from a running Temporal, for {@link ReplayTest}. Run after a test bank's smoke test
 * ({@code ./gradlew :services:orchestrator:exportReplayHistories -Pout=<dir>}, see .github/workflows/replay-record.yml).
 *
 * <p>Per workflow type it keeps every running workflow (up to {@link #MAX_RUNNING}): those are what a deploy must
 * not break. It also keeps a few finished ones ({@link #MAX_CLOSED}), so each type's complete paths are covered too.
 * Files are written as {@code <out>/<WorkflowType>/<status>-<workflowId>.json}.
 *
 * <p>The histories hold simulator data only: test names, simulator account numbers and card tokens. Never record
 * from an environment with real customers' data.
 */
public final class ExportHistories {

    static final int MAX_RUNNING = 12;
    static final int MAX_CLOSED = 25;

    private ExportHistories() {
    }

    public static void main(String[] args) {
        // The gRPC client leaves threads behind that keep the JVM (and the Gradle task) running: exit explicitly.
        try {
            export(args);
            System.exit(0);
        } catch (Exception e) {
            e.printStackTrace();
            System.exit(1);
        }
    }

    static void export(String[] args) throws Exception {
        String target = args.length > 0 ? args[0] : "localhost:7233";
        String namespace = args.length > 1 ? args[1] : "pbp-local";
        Path out = Path.of(args.length > 2 ? args[2] : "build/replay-histories");

        WorkflowServiceStubs stubs = WorkflowServiceStubs.newServiceStubs(
                WorkflowServiceStubsOptions.newBuilder().setTarget(target).build());
        try {
            WorkflowClient client = WorkflowClient.newInstance(stubs,
                    WorkflowClientOptions.newBuilder().setNamespace(namespace).build());
            Map<String, List<WorkflowExecutionMetadata>> byType = client.listExecutions("")
                    .filter(m -> !m.getWorkflowType().startsWith("temporal-sys"))
                    .collect(Collectors.groupingBy(WorkflowExecutionMetadata::getWorkflowType, TreeMap::new,
                            Collectors.toList()));
            Map<String, String> summary = new LinkedHashMap<>();
            for (var entry : byType.entrySet()) {
                List<WorkflowExecutionMetadata> all = entry.getValue().stream()
                        .sorted(Comparator.comparing(WorkflowExecutionMetadata::getStartTime))
                        .toList();
                List<WorkflowExecutionMetadata> running = all.stream()
                        .filter(m -> m.getStatus() == WorkflowExecutionStatus.WORKFLOW_EXECUTION_STATUS_RUNNING)
                        .limit(MAX_RUNNING).toList();
                List<WorkflowExecutionMetadata> closed = all.stream()
                        .filter(m -> m.getStatus() != WorkflowExecutionStatus.WORKFLOW_EXECUTION_STATUS_RUNNING)
                        .limit(MAX_CLOSED).toList();
                Path dir = out.resolve(entry.getKey());
                Files.createDirectories(dir);
                for (WorkflowExecutionMetadata m : concat(running, closed)) {
                    String status = m.getStatus().name().replace("WORKFLOW_EXECUTION_STATUS_", "").toLowerCase();
                    String json = client.fetchHistory(m.getExecution().getWorkflowId(), m.getExecution().getRunId())
                            .toJson(true);
                    String name = status + "-" + m.getExecution().getWorkflowId().replaceAll("[^A-Za-z0-9._-]", "_");
                    Files.writeString(dir.resolve(name + ".json"), json);
                }
                summary.put(entry.getKey(), running.size() + " running, " + closed.size() + " finished");
            }
            summary.forEach((type, counts) -> System.out.println("replay.export " + type + ": " + counts));
            if (summary.isEmpty()) {
                throw new IllegalStateException("No workflows found in namespace " + namespace + " at " + target);
            }
        } finally {
            stubs.shutdown();
        }
    }

    private static <T> List<T> concat(List<T> a, List<T> b) {
        return java.util.stream.Stream.concat(a.stream(), b.stream()).toList();
    }
}
