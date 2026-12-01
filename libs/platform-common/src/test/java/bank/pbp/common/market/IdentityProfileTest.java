package bank.pbp.common.market;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;

class IdentityProfileTest {

    private final IdentityProfile profile = new IdentityProfile(
            List.of(new IdentityProfile.Field("taxId", "Tax ID", "\\d{3}-?\\d{2}-?\\d{4}", "must be 9 digits", true),
                    new IdentityProfile.Field("dateOfBirth", "Date of birth", "\\d{4}-\\d{2}-\\d{2}", "must be a date", false)),
            List.of(new IdentityProfile.Field("ein", "EIN", "\\d{2}-?\\d{7}", "must be 9 digits", true)),
            "PERSON_FLOW", "BUSINESS_FLOW");

    @Test
    void ukAsksForNothingMoreAndAcceptsNoIdentity() {
        IdentityProfile uk = IdentityProfile.nameAndEmailOnly("RETAIL_KYC_STANDARD", "BUSINESS_KYB_STANDARD");
        assertThat(uk.problems("INDIVIDUAL", null)).isEmpty();
        assertThat(uk.problems("BUSINESS", Map.of())).isEmpty();
        assertThat(uk.workflow("INDIVIDUAL")).isEqualTo("RETAIL_KYC_STANDARD");
        assertThat(uk.workflow("BUSINESS")).isEqualTo("BUSINESS_KYB_STANDARD");
        assertThat(uk.problems("INDIVIDUAL", Map.of("taxId", "123456789")))
                .containsExactly(Map.entry("taxId", "is not asked for in this market"));
    }

    @Test
    void personAndBusinessHaveTheirOwnFieldsAndWorkflows() {
        assertThat(profile.problems("INDIVIDUAL", Map.of("taxId", "123-45-6789", "dateOfBirth", "1990-04-01"))).isEmpty();
        assertThat(profile.problems("BUSINESS", Map.of("ein", "12-3456789"))).isEmpty();
        assertThat(profile.workflow("INDIVIDUAL")).isEqualTo("PERSON_FLOW");
        assertThat(profile.workflow("BUSINESS")).isEqualTo("BUSINESS_FLOW");
    }

    @Test
    void missingWrongAndUnexpectedFieldsAreReportedWithoutTheirValues() {
        Map<String, String> problems = profile.problems("INDIVIDUAL", Map.of("taxId", "987-65-43", "ein", "12-3456789"));
        assertThat(problems).containsOnly(Map.entry("taxId", "must be 9 digits"),
                Map.entry("dateOfBirth", "is required"), Map.entry("ein", "is not asked for in this market"));
        assertThat(problems.values()).noneMatch(m -> m.contains("987"));
    }
}
