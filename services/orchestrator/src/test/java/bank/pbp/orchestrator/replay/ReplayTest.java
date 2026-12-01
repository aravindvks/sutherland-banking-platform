package bank.pbp.orchestrator.replay;

import io.temporal.common.WorkflowExecutionHistory;
import io.temporal.testing.WorkflowReplayer;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestFactory;

import java.io.IOException;
import java.net.URISyntaxException;
import java.net.URL;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Stream;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Replays recorded workflow histories against today's workflow code. A deploy must not break a payment, an
 * onboarding, a schedule or a credit card statement already in flight: if a change to a workflow would make
 * Temporal see a different sequence of commands for an old history, this fails with a non-determinism error.
 * Fix that with {@code Workflow.getVersion}, never by re-recording the history.
 *
 * <p>Histories live in {@code src/test/resources/replay/<recorded-from>/<WorkflowType>/*.json}, recorded by
 * {@link ExportHistories} from a UK test bank after its smoke test (.github/workflows/replay-record.yml). Each
 * {@code <recorded-from>} folder is a version of the code that has run; keep old folders, add new ones.
 *
 * <p>The workflows are the UK's (the default market, {@code ActiveMarket}). A history whose workflow type is not in
 * this build (its module is switched off) is skipped.
 */
class ReplayTest {

    /** Every workflow implementation, by class name so a build without a module still compiles and runs. */
    static final List<String> WORKFLOWS = List.of(
            "bank.pbp.orchestrator.payments.PaymentWorkflowImpl",
            "bank.pbp.orchestrator.payments.InboundPaymentWorkflow$Impl",
            "bank.pbp.orchestrator.schedules.ScheduleWorkflow$Impl",
            "bank.pbp.orchestrator.directdebits.DirectDebitWorkflows$MandateImpl",
            "bank.pbp.orchestrator.directdebits.DirectDebitWorkflows$CollectionImpl",
            "bank.pbp.orchestrator.directdebits.DirectDebitWorkflows$ClaimImpl",
            "bank.pbp.orchestrator.onboarding.OnboardingWorkflowImpl",
            "bank.pbp.orchestrator.compliance.ComplianceWorkflow$Impl",
            "bank.pbp.orchestrator.cards.CardControlsWorkflow$Impl",
            "bank.pbp.orchestrator.creditcards.CreditCardWorkflows$ApplicationImpl",
            "bank.pbp.orchestrator.creditcards.CreditCardWorkflows$RepaymentImpl",
            "bank.pbp.orchestrator.creditcards.CreditCardWorkflows$StatementImpl",
            "bank.pbp.orchestrator.creditcards.CreditCardWorkflows$WithdrawalImpl");

    @Test
    void historiesAreRecorded() throws Exception {
        assertThat(histories()).as("recorded histories under src/test/resources/replay").isNotEmpty();
    }

    @TestFactory
    Stream<DynamicTest> everyRecordedHistoryReplays() throws Exception {
        List<Class<?>> available = new ArrayList<>();
        for (String name : WORKFLOWS) {
            try {
                available.add(Class.forName(name));
            } catch (ClassNotFoundException moduleOff) {
                // That domain is not in this build; its histories are skipped below.
            }
        }
        List<String> types = available.stream().map(ReplayTest::workflowType).toList();
        Path root = root();
        return histories().stream()
                .filter(p -> types.contains(p.getParent().getFileName().toString()))
                .map(p -> DynamicTest.dynamicTest(root.relativize(p).toString(), () -> {
                    WorkflowExecutionHistory history = WorkflowExecutionHistory.fromJson(Files.readString(p));
                    WorkflowReplayer.replayWorkflowExecution(history, available.get(0),
                            available.subList(1, available.size()).toArray(Class<?>[]::new));
                }));
    }

    /** The workflow type Temporal records: the simple name of the interface the implementation implements. */
    static String workflowType(Class<?> impl) {
        for (Class<?> i : impl.getInterfaces()) {
            if (i.isAnnotationPresent(io.temporal.workflow.WorkflowInterface.class)) {
                return i.getSimpleName();
            }
        }
        throw new IllegalStateException(impl.getName() + " implements no @WorkflowInterface");
    }

    private static Path root() throws URISyntaxException {
        URL url = ReplayTest.class.getClassLoader().getResource("replay");
        assertThat(url).as("src/test/resources/replay").isNotNull();
        return Path.of(url.toURI());
    }

    private static List<Path> histories() throws URISyntaxException, IOException {
        try (Stream<Path> files = Files.walk(root())) {
            return files.filter(p -> p.toString().endsWith(".json")).sorted().toList();
        }
    }
}
