package com.lifesaarthi.app;

import java.util.Map;

// Standalone host fixture runner; no Android device, data or credentials required.
public final class ReviewAlertParserFixtures {
    private static int checks;
    private static void check(boolean value) {
        if (!value) throw new AssertionError("Fixture " + (checks + 1));
        checks++;
    }
    public static void main(String[] args) {
        for (String source : new String[]{ReviewAlertParser.PHONEPE, ReviewAlertParser.GPAY, ReviewAlertParser.YONO}) {
            boolean bank = source.equals(ReviewAlertParser.YONO);
            String debit = bank ? "Debited" : "Paid";
            String credit = bank ? "Credited" : "Received";
            String body = debit + " INR 1,23,456.01 to Example Shop a/c XX3456 UPI ref 000000000123 at 2026-12-21T12:34:00Z";
            Map<String,Object> alert = ReviewAlertParser.parse(source, "Transaction successful", body);
            check(alert != null && alert.size() == 7);
            check("1,23,456.01".equals(alert.get("amount")));
            check("3456".equals(alert.get("suffix")));
            check("000000000123".equals(alert.get("reference")));
            check("Example Shop".equals(alert.get("party")));
            check("2026-12-21T12:34:00Z".equals(alert.get("eventTime")));
            check(ReviewAlertParser.parse(source, "Payment received", credit + " INR 0.01") != null);
            check(ReviewAlertParser.parse(source, "Payment received", body) == null);
            for (String kind : new String[]{"Refunded","Reversed","Transferred"}) {
                check(ReviewAlertParser.parse(source, "Transaction alert", kind + " INR 1") != null);
            }
            for (String text : new String[]{"OTP 123456", "Enter UPI PIN", "Payment requested",
                "Pending payment", "Payment failed", "Promotional offer", "Available balance", "Security code"}) {
                check(ReviewAlertParser.parse(source, text, body) == null);
                check(ReviewAlertParser.parse(source, "Transaction alert", body + " " + text) == null);
            }
            check(ReviewAlertParser.parse(source, "Transaction alert", body.replace("XX3456","1234567890123456")) == null);
            check(ReviewAlertParser.parse(source, "Transaction alert", body + " balance INR 1") == null);
            check(ReviewAlertParser.parse("com.example.messages", "Transaction successful", body) == null);
        }
        // Fail-closed publisher certificate pin verification.
        String digest = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        check(!ReviewAlertParser.pinTrusted(null, digest));
        check(!ReviewAlertParser.pinTrusted("", digest));
        check(!ReviewAlertParser.pinTrusted("   ", digest));
        check(!ReviewAlertParser.pinTrusted(digest, null));
        check(!ReviewAlertParser.pinTrusted(digest, ""));
        check(!ReviewAlertParser.pinTrusted("aaaaaaaa" + digest.substring(8), digest));
        check(!ReviewAlertParser.pinTrusted(digest.toUpperCase(java.util.Locale.ROOT), digest));
        check(ReviewAlertParser.pinTrusted(digest, digest));
        // AT-06 sub-step 6 (D14): versioned SHA-256 delivery identity
        // contract (section 6.1). The shared constants below were computed
        // by the platform MessageDigest with a standalone generator run in
        // two separate JVM invocations (byte-identical stdout) and are
        // asserted byte for byte by the pure-Dart implementation in
        // test/features/finance/utils/review_delivery_key_interop_test.dart
        // — a genuine cross-implementation interop proof, not circular.
        String[][] vectors = {
            {ReviewAlertParser.PHONEPE, "0|com.phonepe.app|12345|null|1735689600000",
                "96646e7631d782802d1bcead7130faf16c6e711a96a635893df3b372ed3d3ad7"},
            {ReviewAlertParser.GPAY, "0|com.phonepe.app|12345|null|1735689600000",
                "3b048f14c20031bbbb72a5c3e703ac89bbe70279769fcd6cd01c67b48fb3da10"},
            {ReviewAlertParser.PHONEPE, "0|com.phonepe.app|54321|null|1735689600000",
                "c00efb97ac06d28433ffbdf7e6b9699d020ab156ac4bbfb9b590a04edfbbbc4e"},
            {ReviewAlertParser.YONO, "0|com.sbi.lotusintouch|777|null|1735689600000",
                "cad5f2dbd6bcbe024a06344bb522dd5fec54c19b9a6b35105d5d884b6cbd09b3"},
            {ReviewAlertParser.PHONEPE, "key-\u20B9-\u0930\u0941\u092A\u092F-\uD83C\uDF89",
                "0a1efb6c4d1b7167ee58d5705cc4332080d71cb11e93fb202f2a2b813e042ce8"},
            {ReviewAlertParser.PHONEPE, "",
                "b68eeeda74c10c8e9504dbafd89c2b35b47d8328bf09e6db5894ddf8d8653430"},
        };
        java.util.Set<String> distinct = new java.util.HashSet<>();
        for (String[] vector : vectors) {
            String derived = ReviewDeliveryKeys.of(vector[0], vector[1]);
            check(vector[2].equals(derived));
            check(derived.matches("[0-9a-f]{64}"));
            check(derived.equals(ReviewDeliveryKeys.of(vector[0], vector[1])));
            if (!vector[1].isEmpty()) check(!derived.contains(vector[1]));
            distinct.add(derived);
            // Deterministic stdout for the two-JVM replay comparison: the
            // gate runs this runner twice in separate JVM invocations and
            // compares the captured output byte for byte.
            System.out.println("DELIVERY-VECTOR " + vector[0] + " " + derived);
        }
        check(distinct.size() == vectors.length);
        // Source-scoped: the same key string under two publishers differs.
        check(!ReviewDeliveryKeys.of(vectors[0][0], vectors[0][1])
            .equals(ReviewDeliveryKeys.of(vectors[1][0], vectors[0][1])));
        // Key-scoped: the same publisher under two keys differs.
        check(!ReviewDeliveryKeys.of(vectors[0][0], vectors[0][1])
            .equals(ReviewDeliveryKeys.of(vectors[2][0], vectors[2][1])));
        // Malformed inputs fail closed: a missing source or key is rejected,
        // never silently derived from a partial identity.
        boolean nullSourceRejected = false;
        try { ReviewDeliveryKeys.of(null, "key"); }
        catch (NullPointerException e) { nullSourceRejected = true; }
        check(nullSourceRejected);
        boolean nullKeyRejected = false;
        try { ReviewDeliveryKeys.of(ReviewAlertParser.PHONEPE, null); }
        catch (NullPointerException e) { nullKeyRejected = true; }
        check(nullKeyRejected);
        // The parser map carries only the minimized fields: the raw
        // notification key and tag never leave the parser.
        Map<String,Object> parsed = ReviewAlertParser.parse(ReviewAlertParser.PHONEPE,
            "Transaction successful", "Paid INR 1.00 to Example a/c XX1234");
        check(parsed != null && parsed.keySet().equals(new java.util.LinkedHashSet<>(java.util.Arrays.asList(
            "source", "action", "amount", "party", "suffix", "reference", "eventTime"))));
        // Extended identity for a reused key (section 6.3, Dart
        // _reusedKeyOf): hex( SHA-256( delivery_key U+0000 fingerprint ) ).
        // Both operands are lowercase hex ASCII, so the UTF-8 bytes are the
        // ASCII bytes; the same constant pins the Dart-side formula.
        String fingerprint = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
        String extended = sha256Hex((vectors[0][2] + "\u0000" + fingerprint)
            .getBytes(java.nio.charset.StandardCharsets.UTF_8));
        check("09342b55b13837a41ccc0f806d6258a8887291a99688bcbea6bf228cd3d54029".equals(extended));
        check(extended.equals(sha256Hex((vectors[0][2] + "\u0000" + fingerprint)
            .getBytes(java.nio.charset.StandardCharsets.UTF_8))));
        System.out.println("EXTENDED-IDENTITY " + fingerprint + " " + extended);
        System.out.println(checks + " synthetic parser checks passed");
    }

    private static String sha256Hex(byte[] input) {
        try {
            byte[] out = java.security.MessageDigest.getInstance("SHA-256").digest(input);
            StringBuilder sb = new StringBuilder(64);
            for (byte b : out) {
                sb.append(Character.forDigit((b >> 4) & 0xF, 16));
                sb.append(Character.forDigit(b & 0xF, 16));
            }
            return sb.toString();
        } catch (java.security.NoSuchAlgorithmException e) {
            throw new IllegalStateException(e);
        }
    }
}
