abstract final class MoneyUtils {
  static const int maxAbsPaise = 9007199254740991;

  static final BigInt _maxAmount = BigInt.from(maxAbsPaise);

  static final RegExp _rupeePattern = RegExp(
    r'^(?:[0-9]+|[0-9]{1,2}(?:,[0-9]{2})*,[0-9]{3})'
    r'(?:\.[0-9]{1,2})?$',
  );

  // ==========================================
  // RUPEES TO PAISE
  // ==========================================

  static int parseRupees(
    String input, {
    bool allowNegative = false,
    bool allowZero = true,
  }) {
    var value = input.trim();

    if (value.isEmpty || value.length > 64) {
      throw const FormatException('Invalid monetary input.');
    }

    final isNegative = value.startsWith('-');

    if (isNegative) {
      if (!allowNegative) {
        throw const FormatException('Negative amounts are not allowed.');
      }

      value = value.substring(1);
    }

    // Remove optional currency symbol.
    if (value.startsWith('₹')) {
      value = value.substring(1);
    }

    // Validate before removing commas.
    if (!_rupeePattern.hasMatch(value)) {
      throw const FormatException(
        'Enter a valid amount with up to two decimal places.',
      );
    }

    value = value.replaceAll(',', '');

    final parts = value.split('.');

    final wholeRupees = BigInt.parse(parts.first);

    final fractionalPaise = parts.length == 2
        ? BigInt.parse(parts[1].padRight(2, '0'))
        : BigInt.zero;

    var totalPaise = wholeRupees * BigInt.from(100) + fractionalPaise;

    if (isNegative) {
      totalPaise = -totalPaise;
    }

    if (totalPaise.abs() > _maxAmount) {
      throw const FormatException(
        'Amount exceeds the supported monetary limit.',
      );
    }

    if (!allowZero && totalPaise == BigInt.zero) {
      throw const FormatException('Amount must not be zero.');
    }

    return totalPaise.toInt();
  }

  // ==========================================
  // SAFE PARSING
  // ==========================================

  static int? tryParseRupees(
    String input, {
    bool allowNegative = false,
    bool allowZero = true,
  }) {
    try {
      return parseRupees(
        input,
        allowNegative: allowNegative,
        allowZero: allowZero,
      );
    } on FormatException {
      return null;
    }
  }

  // ==========================================
  // AMOUNT VALIDATION
  // ==========================================

  static void validatePaise(int amountPaise) {
    if (amountPaise < -maxAbsPaise || amountPaise > maxAbsPaise) {
      throw RangeError.range(
        amountPaise,
        -maxAbsPaise,
        maxAbsPaise,
        'amountPaise',
      );
    }
  }

  // ==========================================
  // PAISE TO FORMATTED RUPEES
  // ==========================================

  static String formatPaise(
    int amountPaise, {
    bool includeSymbol = true,
    bool useGrouping = true,
  }) {
    validatePaise(amountPaise);

    final isNegative = amountPaise < 0;

    final absolutePaise = amountPaise.abs();

    final wholeRupees = absolutePaise ~/ 100;

    final fractionalPaise = (absolutePaise % 100).toString().padLeft(2, '0');

    final wholePart = useGrouping
        ? _formatIndianGrouping(wholeRupees.toString())
        : wholeRupees.toString();

    final sign = isNegative ? '-' : '';

    final symbol = includeSymbol ? '₹' : '';

    return '$sign$symbol$wholePart.$fractionalPaise';
  }

  // ==========================================
  // PLAIN RUPEE VALUE
  // ==========================================

  /// Formats an exact aggregate that may exceed the limit for a single entry.
  static String formatAggregatePaise(BigInt amountPaise) {
    final absolute = amountPaise.abs();
    final hundred = BigInt.from(100);
    final whole = _formatIndianGrouping((absolute ~/ hundred).toString());
    final fraction = (absolute % hundred).toString().padLeft(2, '0');
    final sign = amountPaise.isNegative ? '-' : '';
    return '$sign₹$whole.$fraction';
  }

  static String toPlainRupees(int amountPaise) {
    return formatPaise(amountPaise, includeSymbol: false, useGrouping: false);
  }

  // ==========================================
  // INDIAN NUMBER GROUPING
  // ==========================================

  static String _formatIndianGrouping(String digits) {
    if (digits.length <= 3) {
      return digits;
    }

    final groups = <String>[];

    var end = digits.length - 3;

    // Last group contains three digits.
    groups.add(digits.substring(end));

    // Remaining groups contain two digits each.
    while (end > 0) {
      final start = end >= 2 ? end - 2 : 0;

      groups.add(digits.substring(start, end));

      end = start;
    }

    return groups.reversed.join(',');
  }

  // ==========================================
  // SAFE ADDITION
  // ==========================================

  static int checkedAdd(int first, int second) {
    validatePaise(first);
    validatePaise(second);

    final result = BigInt.from(first) + BigInt.from(second);

    return _checkedResult(result);
  }

  // ==========================================
  // SAFE SUBTRACTION
  // ==========================================

  static int checkedSubtract(int first, int second) {
    validatePaise(first);
    validatePaise(second);

    final result = BigInt.from(first) - BigInt.from(second);

    return _checkedResult(result);
  }

  static int _checkedResult(BigInt result) {
    if (result.abs() > _maxAmount) {
      throw RangeError('Money calculation exceeds the supported range.');
    }

    return result.toInt();
  }
}
