package bank.pbp.common.crypto;

import java.util.Optional;

/**
 * The service's field cipher, when it has keys ({@code PBP_FIELD_ENCRYPTION_KEYS}). Services that only pass encrypted
 * values along need none; the BFF and the Atfinity adapter refuse identity fields without one, so a missing key
 * stops sign-up with identity rather than sending it in clear. UK sign-up has no identity fields and never needs it.
 */
public final class FieldEncryption {

    private final FieldCipher cipher;

    public FieldEncryption(String keys) {
        this.cipher = keys == null || keys.isBlank() ? null : FieldCipher.parse(keys);
    }

    public Optional<FieldCipher> cipher() {
        return Optional.ofNullable(cipher);
    }

    /**
     * Counts a sign-up the platform refused because identity could not be encrypted or decrypted:
     * {@code pbp_identity_encryption_failures_total{reason}}, with reason {@code key_missing} (no keys configured)
     * or {@code decrypt_failed} (wrong key, tampered or clear value). Any of these stops onboarding outside the UK,
     * so alerts.yml pages on it (IdentityEncryptionFailing). The value itself is never recorded.
     */
    public static void failure(String reason) {
        io.micrometer.core.instrument.Metrics.counter("pbp.identity.encryption.failures", "reason", reason).increment();
    }
}
