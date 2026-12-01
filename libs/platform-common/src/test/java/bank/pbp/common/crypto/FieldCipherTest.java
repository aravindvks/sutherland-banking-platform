package bank.pbp.common.crypto;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.Base64;
import java.util.Map;
import org.junit.jupiter.api.Test;

class FieldCipherTest {

    private static final String K1 = "k1:" + Base64.getEncoder().encodeToString(new byte[32]);
    private static final String K2 = "k2:" + Base64.getEncoder().encodeToString("0123456789abcdef0123456789abcdef".getBytes());

    private final FieldCipher cipher = FieldCipher.parse(K1);

    @Test
    void roundTripWithoutTheValueInTheCiphertext() {
        String enc = cipher.encrypt("taxId", "123-45-6789");
        assertThat(enc).startsWith("enc:v1:k1:").doesNotContain("123").doesNotContain("6789");
        assertThat(cipher.decrypt("taxId", enc)).isEqualTo("123-45-6789");
        assertThat(cipher.encrypt("taxId", "123-45-6789")).isNotEqualTo(enc);   // fresh IV each time
    }

    @Test
    void aValueCannotBeMovedToAnotherField() {
        String enc = cipher.encrypt("taxId", "123-45-6789");
        assertThatThrownBy(() -> cipher.decrypt("ein", enc)).hasMessage("ein could not be decrypted");
    }

    @Test
    void tamperingIsDetected() {
        String enc = cipher.encrypt("taxId", "123-45-6789");
        byte[] raw = Base64.getDecoder().decode(enc.substring("enc:v1:k1:".length()));
        raw[raw.length - 1] ^= 1;
        String tampered = "enc:v1:k1:" + Base64.getEncoder().encodeToString(raw);
        assertThatThrownBy(() -> cipher.decrypt("taxId", tampered)).hasMessage("taxId could not be decrypted");
    }

    @Test
    void rotationNewKeyFirstOldStillDecrypts() {
        String underOld = cipher.encrypt("trn", "123456789");
        FieldCipher rotated = FieldCipher.parse(K2 + "," + K1);
        assertThat(rotated.encrypt("trn", "123456789")).startsWith("enc:v1:k2:");
        assertThat(rotated.decrypt("trn", underOld)).isEqualTo("123456789");
        assertThatThrownBy(() -> FieldCipher.parse(K2).decrypt("trn", underOld))
                .hasMessage("trn is encrypted under a key this service does not have");
    }

    @Test
    void clearValuesAreRefused() {
        assertThatThrownBy(() -> cipher.decrypt("taxId", "123-45-6789")).hasMessage("taxId is not encrypted");
    }

    @Test
    void mapsAndFingerprints() {
        Map<String, String> enc = cipher.encryptValues(Map.of("emiratesId", "784-1990-1234567-1"));
        assertThat(FieldCipher.isEncrypted(enc.get("emiratesId"))).isTrue();
        assertThat(cipher.decryptValues(enc)).containsEntry("emiratesId", "784-1990-1234567-1");
        assertThat(cipher.fingerprint("taxId", "123-45-6789")).isEqualTo(cipher.fingerprint("taxId", "123-45-6789"))
                .isNotEqualTo(cipher.fingerprint("ein", "123-45-6789")).doesNotContain("6789");
    }

    @Test
    void badKeysAreRefusedWithoutEchoingThem() {
        assertThatThrownBy(() -> FieldCipher.parse("k1:c2hvcnQ=")).hasMessage("field encryption key k1 must be 32 bytes");
        assertThatThrownBy(() -> FieldCipher.parse("nokid")).hasMessage("field encryption key must be kid:base64");
        assertThatThrownBy(() -> FieldCipher.parse(K1 + "," + K1)).hasMessage("field encryption key id k1 is listed twice");
        assertThat(new FieldEncryption("").cipher()).isEmpty();
        assertThat(FieldCipher.parse(K1).toString()).doesNotContain("AAAA");
    }
}
