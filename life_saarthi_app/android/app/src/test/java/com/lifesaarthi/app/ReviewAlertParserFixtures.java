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
        System.out.println(checks + " synthetic parser checks passed");
    }
}
