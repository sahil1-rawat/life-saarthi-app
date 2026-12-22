package com.lifesaarthi.app;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Objects;

// AT-06 sub-step 6 (owner-approved 2026-12-22, decision D14): the
// versioned SHA-256 delivery identity contract (proposal section 6.1):
//
//   delivery_key = hex( SHA-256( "life-saarthi-review-v1" U+0000 source U+0000 notification_key ) )
//
// - Deterministic: a pure function of the source package and the raw key;
//   identical across process death, restarts and JVM instances. No
//   in-memory state participates.
// - Source-scoped: the same key string used by two publishers yields
//   different identities.
// - Version-tagged: the v1 prefix allows a future rotation without
//   colliding with stored keys.
// - Byte-exact UTF-8 canonicalization, no Unicode normalization. Output
//   is exactly 64 lowercase hex characters.
// - The raw notification key participates only inside its own digest; it
//   is never exported or persisted by the listener (the drained map
//   carries the derived identity only).
//
// Interoperability: the pure-Dart Sha256Utils over the same UTF-8 bytes
// must agree byte for byte; shared vectors are asserted in both
// ReviewAlertParserFixtures.java and
// test/features/finance/utils/review_delivery_key_interop_test.dart.
public final class ReviewDeliveryKeys {
    public static final String VERSION_TAG = "life-saarthi-review-v1";

    private ReviewDeliveryKeys() {}

    /**
     * Derives the 64-character lowercase hex delivery key for a qualified
     * source and its raw notification key. Null inputs are rejected
     * fail-closed; the listener only calls this after the source
     * qualification and trust gates.
     */
    public static String of(String source, String notificationKey) {
        Objects.requireNonNull(source, "source");
        Objects.requireNonNull(notificationKey, "notificationKey");
        final MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            // SHA-256 is mandated by the Java platform; unreachable.
            throw new IllegalStateException("SHA-256 unavailable", e);
        }
        final byte[] tag = VERSION_TAG.getBytes(StandardCharsets.UTF_8);
        final byte[] src = source.getBytes(StandardCharsets.UTF_8);
        final byte[] key = notificationKey.getBytes(StandardCharsets.UTF_8);
        digest.update(tag, 0, tag.length);
        digest.update((byte) 0);
        digest.update(src, 0, src.length);
        digest.update((byte) 0);
        digest.update(key, 0, key.length);
        return hex(digest.digest());
    }

    private static String hex(byte[] bytes) {
        final StringBuilder out = new StringBuilder(bytes.length * 2);
        for (final byte b : bytes) {
            out.append(Character.forDigit((b >> 4) & 0xF, 16));
            out.append(Character.forDigit(b & 0xF, 16));
        }
        return out.toString();
    }
}
