package com.lifesaarthi.app;

import java.util.LinkedHashMap;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

// Narrow trial grammars. Unknown text never leaves the listener.
public final class ReviewAlertParser {
    public static final String PHONEPE = "com.phonepe.app";
    public static final String GPAY = "com.google.android.apps.nbu.paisa.user";
    public static final String YONO = "com.sbi.lotusintouch";

    private static final String AMOUNT = "(?:INR |Rs\\.? ?|₹ ?)([0-9][0-9,]{0,20}(?:\\.[0-9]{1,2})?)";
    private static final String TAIL = "(?: (?:to|from) ([A-Za-z][A-Za-z .'-]{0,39}))?"
        + "(?: (?:a/c|acct) [xX*]{2,8}([0-9]{4}))?"
        + "(?: (?:UPI ref|UTR)[: ]+([0-9]{12}))?(?: at ([0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z))?[.]?";
    private static final Pattern PAYMENT = Pattern.compile("(paid|sent|received|refunded|reversed|transferred) " + AMOUNT + TAIL, Pattern.CASE_INSENSITIVE);
    private static final Pattern BANK = Pattern.compile("(debited|credited|refunded|reversed|transferred) " + AMOUNT + TAIL, Pattern.CASE_INSENSITIVE);
    private static final Pattern EXCLUDED = Pattern.compile("\\b(otp|pin|password|code|verification|request(?:ed)?|pending|processing|declined|failed|unsuccessful|offer|cashback|balance|promo|reminder|reward|incomplete|collect|scheduled)\\b", Pattern.CASE_INSENSITIVE);

    public static Map<String,Object> parse(String source, String title, String body) {
        if (title == null || body == null || title.length() > 60 || body.length() > 240) return null;
        if (EXCLUDED.matcher(title).find() || EXCLUDED.matcher(body).find()) return null;
        boolean bank = YONO.equals(source);
        if (!bank && !PHONEPE.equals(source) && !GPAY.equals(source)) return null;
        // Only explicitly admitted complete titles and bodies. Extra trailing text rejects the alert.
        if (!title.matches("(?i)(Payment successful|Payment received|Transaction successful|Transaction alert|PhonePe|Google Pay|YONO SBI)")) return null;
        if (title.equalsIgnoreCase("Payment received") && !(body.regionMatches(true, 0, "received ", 0, 9)
                || body.regionMatches(true, 0, "credited ", 0, 9))) return null;
        Matcher match = (bank ? BANK : PAYMENT).matcher(body.trim());
        if (!match.matches()) return null;
        Map<String,Object> result = new LinkedHashMap<>();
        result.put("source", source);
        result.put("action", match.group(1).toLowerCase(java.util.Locale.ROOT));
        result.put("amount", match.group(2));
        result.put("party", match.group(3));
        result.put("suffix", match.group(4));
        result.put("reference", match.group(5));
        result.put("eventTime", match.group(6));
        return result;
    }

    // Fail-closed publisher pin verification. An absent, blank or non-matching
    // pin never trusts a source; pins are exact lowercase SHA-256 hex digests.
    public static boolean pinTrusted(String configuredPin, String observedDigest) {
        if (configuredPin == null || configuredPin.isEmpty()
                || observedDigest == null || observedDigest.isEmpty()) {
            return false;
        }
        return configuredPin.equals(observedDigest);
    }

    private ReviewAlertParser() {}
}
