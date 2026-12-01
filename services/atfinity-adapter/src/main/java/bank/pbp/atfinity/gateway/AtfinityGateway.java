package bank.pbp.atfinity.gateway;

/**
 * What the bank needs from Atfinity, in our own terms. Connectors chosen by
 * {@code vendor.atfinity.mode}: {@code simulator} (default) or {@code sandbox}.
 */
public interface AtfinityGateway {

    /** Opens a KYC or KYB case. {@code customerId} goes to Atfinity as the external reference. */
    /** identity: the market's sign-up fields (Emirates ID, SSN and so on) for the workflow to check; null in the UK. */
    KycCase openCase(String customerId, String subjectName, String workflowCode, java.util.Map<String, String> identity);

    record KycCase(String caseId, String status) {
    }
}
