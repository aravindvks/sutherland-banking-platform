package bank.pbp.common.crypto;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import javax.crypto.Cipher;
import javax.crypto.Mac;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Encrypts single fields that must not sit in clear in the outbox, Kafka or Temporal history: customers' identity
 * numbers at sign-up (SSN, Emirates ID, TRN, cédula). AES-256-GCM with a random 96-bit IV; the field's name is
 * authenticated with it, so a value cannot be moved to another field. The BFF encrypts; the Atfinity adapter decrypts
 * just before calling Atfinity; nothing between them sees the clear value.
 *
 * <p>Keys come from {@code PBP_FIELD_ENCRYPTION_KEYS} as {@code kid:base64[,kid:base64...]}, each a 32-byte key. The
 * first encrypts; all decrypt, so a new key can be put first while values under the old one are still in flight.
 * A value reads {@code enc:v1:<kid>:<base64 of IV and ciphertext>}.
 */
public final class FieldCipher {

    public static final String PREFIX = "enc:v1:";
    private static final int IV_BYTES = 12;
    private static final int TAG_BITS = 128;
    private static final SecureRandom RANDOM = new SecureRandom();

    private final String currentKid;
    private final Map<String, SecretKey> keys;

    private FieldCipher(String currentKid, Map<String, SecretKey> keys) {
        this.currentKid = currentKid;
        this.keys = keys;
    }

    /** Reads {@code kid:base64[,kid:base64...]}; the first key encrypts. Messages never include key material. */
    public static FieldCipher parse(String spec) {
        if (spec == null || spec.isBlank()) {
            throw new IllegalArgumentException("no field encryption keys");
        }
        Map<String, SecretKey> keys = new LinkedHashMap<>();
        String first = null;
        for (String entry : spec.split(",")) {
            String e = entry.trim();
            int colon = e.indexOf(':');
            if (colon < 1) {
                throw new IllegalArgumentException("field encryption key must be kid:base64");
            }
            String kid = e.substring(0, colon);
            if (!kid.matches("[A-Za-z0-9_-]{1,32}")) {
                throw new IllegalArgumentException("field encryption key id must be 1 to 32 letters, digits, - or _");
            }
            byte[] key;
            try {
                key = Base64.getDecoder().decode(e.substring(colon + 1));
            } catch (IllegalArgumentException bad) {
                throw new IllegalArgumentException("field encryption key " + kid + " is not base64");
            }
            if (key.length != 32) {
                throw new IllegalArgumentException("field encryption key " + kid + " must be 32 bytes");
            }
            if (keys.put(kid, new SecretKeySpec(key, "AES")) != null) {
                throw new IllegalArgumentException("field encryption key id " + kid + " is listed twice");
            }
            if (first == null) {
                first = kid;
            }
        }
        return new FieldCipher(first, Map.copyOf(keys));
    }

    public static boolean isEncrypted(String value) {
        return value != null && value.startsWith(PREFIX);
    }

    /** Encrypts a value for one field; the field name is authenticated with it. */
    public String encrypt(String field, String value) {
        try {
            byte[] iv = new byte[IV_BYTES];
            RANDOM.nextBytes(iv);
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.ENCRYPT_MODE, keys.get(currentKid), new GCMParameterSpec(TAG_BITS, iv));
            c.updateAAD(field.getBytes(StandardCharsets.UTF_8));
            byte[] ct = c.doFinal(value.getBytes(StandardCharsets.UTF_8));
            byte[] out = ByteBuffer.allocate(iv.length + ct.length).put(iv).put(ct).array();
            return PREFIX + currentKid + ":" + Base64.getEncoder().encodeToString(out);
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("field encryption failed", e);
        }
    }

    /** Decrypts a value written by {@link #encrypt} for the same field. Fails without revealing anything of the value. */
    public String decrypt(String field, String value) {
        if (!isEncrypted(value)) {
            throw new IllegalArgumentException(field + " is not encrypted");
        }
        String rest = value.substring(PREFIX.length());
        int colon = rest.indexOf(':');
        SecretKey key = colon < 1 ? null : keys.get(rest.substring(0, colon));
        if (key == null) {
            throw new IllegalArgumentException(field + " is encrypted under a key this service does not have");
        }
        try {
            byte[] in = Base64.getDecoder().decode(rest.substring(colon + 1));
            if (in.length <= IV_BYTES) {
                throw new IllegalArgumentException(field + " is not a valid encrypted value");
            }
            Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
            c.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(TAG_BITS, in, 0, IV_BYTES));
            c.updateAAD(field.getBytes(StandardCharsets.UTF_8));
            return new String(c.doFinal(in, IV_BYTES, in.length - IV_BYTES), StandardCharsets.UTF_8);
        } catch (GeneralSecurityException | IllegalArgumentException e) {
            throw new IllegalArgumentException(field + " could not be decrypted");
        }
    }

    /** Every value encrypted under its own key name. */
    public Map<String, String> encryptValues(Map<String, String> values) {
        Map<String, String> out = new LinkedHashMap<>();
        values.forEach((k, v) -> out.put(k, v == null ? null : encrypt(k, v)));
        return out;
    }

    /** Every value decrypted; all must be encrypted. */
    public Map<String, String> decryptValues(Map<String, String> values) {
        Map<String, String> out = new LinkedHashMap<>();
        values.forEach((k, v) -> out.put(k, v == null ? null : decrypt(k, v)));
        return out;
    }

    /**
     * A keyed fingerprint of a value (HMAC-SHA256 under the current key), for comparing requests without storing
     * anything a guess could be checked against: a plain hash of a 9-digit number can be reversed by trying them all.
     */
    public String fingerprint(String field, String value) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(keys.get(currentKid).getEncoded(), "HmacSHA256"));
            mac.update(field.getBytes(StandardCharsets.UTF_8));
            mac.update((byte) 0);
            return "fp:" + currentKid + ":" + Base64.getEncoder().withoutPadding()
                    .encodeToString(mac.doFinal(value.getBytes(StandardCharsets.UTF_8)));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException("fingerprint failed", e);
        }
    }

    @Override
    public String toString() {
        return "FieldCipher[current=" + currentKid + ", keys=" + keys.keySet() + "]";
    }
}
