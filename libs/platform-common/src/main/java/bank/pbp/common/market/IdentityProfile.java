package bank.pbp.common.market;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * What sign-up collects in a market and which Atfinity workflow checks it (docs/design/market-packs.md, 4.5). The
 * checks themselves are Atfinity's; the pack only names the fields, checks their format and picks the workflow.
 *
 * @param individual         fields asked of a person, beyond name and e-mail
 * @param business           fields asked of a business, beyond name and e-mail
 * @param individualWorkflow Atfinity workflow code for a person
 * @param businessWorkflow   Atfinity workflow code for a business
 */
public record IdentityProfile(List<Field> individual, List<Field> business, String individualWorkflow,
                              String businessWorkflow) {

    public IdentityProfile {
        individual = List.copyOf(individual);
        business = List.copyOf(business);
    }

    /**
     * One field. Messages never include the value, as some fields are identity numbers.
     *
     * @param name      key in the sign-up request's {@code identity} object
     * @param label     what the form shows, e.g. "Social Security number or ITIN"
     * @param pattern   regular expression the value must match; a list of words ("PASSPORT|VOTER_ID") is a choice
     * @param hint      the message when it does not, e.g. "must be 9 digits"
     * @param sensitive an identity number: the form hides it as typed, and it is never logged or shown back
     */
    public record Field(String name, String label, String pattern, String hint, boolean sensitive) {
    }

    public List<Field> fields(String customerType) {
        return "BUSINESS".equals(customerType) ? business : individual;
    }

    public String workflow(String customerType) {
        return "BUSINESS".equals(customerType) ? businessWorkflow : individualWorkflow;
    }

    /** Problems with the identity a customer gave, field name to message; empty when every field is present and valid. */
    public Map<String, String> problems(String customerType, Map<String, String> values) {
        Map<String, String> v = values == null ? Map.of() : values;
        Map<String, String> problems = new LinkedHashMap<>();
        List<Field> wanted = fields(customerType);
        for (Field f : wanted) {
            String value = v.get(f.name());
            if (value == null || value.isBlank()) {
                problems.put(f.name(), "is required");
            } else if (!value.trim().matches(f.pattern())) {
                problems.put(f.name(), f.hint());
            }
        }
        for (String key : v.keySet()) {
            if (wanted.stream().noneMatch(f -> f.name().equals(key))) {
                problems.put(key, "is not asked for in this market");
            }
        }
        return problems;
    }

    /** The UK's profile: name and e-mail only, as sign-up has always been, and today's two Atfinity workflows. */
    public static IdentityProfile nameAndEmailOnly(String individualWorkflow, String businessWorkflow) {
        return new IdentityProfile(List.of(), List.of(), individualWorkflow, businessWorkflow);
    }
}
