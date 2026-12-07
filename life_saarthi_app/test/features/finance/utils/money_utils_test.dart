import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

void main() {
  // ==========================================
  // PARSING TESTS
  // ==========================================

  group('MoneyUtils.parseRupees', () {
    test('converts whole rupees into paise', () {
      expect(MoneyUtils.parseRupees('1'), 100);
      expect(MoneyUtils.parseRupees('100'), 10000);
      expect(MoneyUtils.parseRupees('5000'), 500000);
    });

    test('converts fractional rupees exactly', () {
      expect(MoneyUtils.parseRupees('0.01'), 1);
      expect(MoneyUtils.parseRupees('0.10'), 10);
      expect(MoneyUtils.parseRupees('0.99'), 99);
      expect(MoneyUtils.parseRupees('100.5'), 10050);
      expect(MoneyUtils.parseRupees('100.05'), 10005);
    });

    test('accepts Indian grouping and currency symbol', () {
      expect(MoneyUtils.parseRupees('1,23,456.78'), 12345678);

      expect(MoneyUtils.parseRupees('₹1,250.50'), 125050);

      expect(MoneyUtils.parseRupees('1,000'), 100000);
    });

    test('accepts outer whitespace and leading zeros', () {
      expect(MoneyUtils.parseRupees('  100.50  '), 10050);

      expect(MoneyUtils.parseRupees('0001.05'), 105);
    });

    test('negative amounts require explicit permission', () {
      expect(() => MoneyUtils.parseRupees('-100.50'), throwsFormatException);

      expect(MoneyUtils.parseRupees('-100.50', allowNegative: true), -10050);

      expect(
        MoneyUtils.parseRupees('-₹1,250.50', allowNegative: true),
        -125050,
      );
    });

    test('enforces configurable zero amount rule', () {
      expect(MoneyUtils.parseRupees('0'), 0);

      expect(MoneyUtils.parseRupees('0.00'), 0);

      expect(MoneyUtils.parseRupees('-0.00', allowNegative: true), 0);

      expect(
        () => MoneyUtils.parseRupees('0.00', allowZero: false),
        throwsFormatException,
      );
    });

    test('rejects malformed and excessive decimal precision', () {
      for (final input in [
        '100.999',
        '1.234',
        '1.000',
        '100.',
        '.50',
        '1.2.3',
        '.',
      ]) {
        expect(
          () => MoneyUtils.parseRupees(input),
          throwsFormatException,
          reason: 'Input: $input',
        );
      }
    });

    test('rejects invalid comma grouping', () {
      for (final input in [
        '1,2,3',
        '1,,000',
        ',100',
        '100,',
        '12,34',
        '100,000',
        '1,000,000',
      ]) {
        expect(
          () => MoneyUtils.parseRupees(input),
          throwsFormatException,
          reason: 'Input: $input',
        );
      }
    });

    test('rejects unsupported characters and formats', () {
      for (final input in [
        '',
        ' ',
        'abc',
        '12abc',
        'NaN',
        'Infinity',
        '1e5',
        '1 000',
        '+100',
        '₹-100',
        '₹',
        '1_000',
      ]) {
        expect(
          () => MoneyUtils.parseRupees(input),
          throwsFormatException,
          reason: 'Input: $input',
        );
      }
    });

    test('enforces monetary and input length boundaries', () {
      expect(
        MoneyUtils.parseRupees('90071992547409.91'),
        MoneyUtils.maxAbsPaise,
      );

      expect(
        MoneyUtils.parseRupees('-90071992547409.91', allowNegative: true),
        -MoneyUtils.maxAbsPaise,
      );

      expect(
        () => MoneyUtils.parseRupees('90071992547409.92'),
        throwsFormatException,
      );

      expect(
        () => MoneyUtils.parseRupees('-90071992547409.92', allowNegative: true),
        throwsFormatException,
      );

      expect(
        () => MoneyUtils.parseRupees(List.filled(100, '9').join()),
        throwsFormatException,
      );
    });
  });

  // ==========================================
  // SAFE PARSING TESTS
  // ==========================================

  group('MoneyUtils.tryParseRupees', () {
    test('returns paise for valid input', () {
      expect(MoneyUtils.tryParseRupees('150.50'), 15050);

      expect(MoneyUtils.tryParseRupees('-100', allowNegative: true), -10000);
    });

    test('returns null for invalid or disallowed input', () {
      expect(MoneyUtils.tryParseRupees('abc'), isNull);
      expect(MoneyUtils.tryParseRupees('1.999'), isNull);
      expect(MoneyUtils.tryParseRupees('-100'), isNull);

      expect(MoneyUtils.tryParseRupees('0', allowZero: false), isNull);
    });
  });

  // ==========================================
  // FORMATTING TESTS
  // ==========================================

  group('MoneyUtils.formatPaise', () {
    test('always displays two decimal places', () {
      expect(MoneyUtils.formatPaise(0), '₹0.00');
      expect(MoneyUtils.formatPaise(1), '₹0.01');
      expect(MoneyUtils.formatPaise(5), '₹0.05');
      expect(MoneyUtils.formatPaise(50), '₹0.50');
      expect(MoneyUtils.formatPaise(100), '₹1.00');
    });

    test('formats Indian currency grouping correctly', () {
      expect(MoneyUtils.formatPaise(100000), '₹1,000.00');

      expect(MoneyUtils.formatPaise(10000000), '₹1,00,000.00');

      expect(MoneyUtils.formatPaise(123456789), '₹12,34,567.89');
    });

    test('formats negative balances correctly', () {
      expect(MoneyUtils.formatPaise(-50050), '-₹500.50');

      expect(MoneyUtils.formatPaise(-12345678), '-₹1,23,456.78');
    });

    test('supports optional currency symbol and grouping', () {
      expect(
        MoneyUtils.formatPaise(12345678, includeSymbol: false),
        '1,23,456.78',
      );

      expect(
        MoneyUtils.formatPaise(12345678, useGrouping: false),
        '₹123456.78',
      );

      expect(MoneyUtils.toPlainRupees(12345678), '123456.78');

      expect(MoneyUtils.toPlainRupees(-12345678), '-123456.78');
    });

    test('formats maximum amount and rejects overflow', () {
      expect(
        MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise),
        '₹9,00,71,99,25,47,409.91',
      );

      expect(
        () => MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise + 1),
        throwsRangeError,
      );

      expect(
        () => MoneyUtils.formatPaise(-MoneyUtils.maxAbsPaise - 1),
        throwsRangeError,
      );
    });

    test('preserves exact values during round-trip conversion', () {
      for (final amount in [
        0,
        1,
        99,
        100,
        125050,
        -50000,
        123456789,
        MoneyUtils.maxAbsPaise,
        -MoneyUtils.maxAbsPaise,
      ]) {
        final formatted = MoneyUtils.formatPaise(amount);

        final parsed = MoneyUtils.parseRupees(formatted, allowNegative: true);

        expect(parsed, amount);
      }
    });
  });

  // ==========================================
  // SAFE ARITHMETIC TESTS
  // ==========================================

  group('MoneyUtils arithmetic', () {
    test('adds monetary values without precision loss', () {
      expect(MoneyUtils.checkedAdd(10, 20), 30);
      expect(MoneyUtils.checkedAdd(99, 1), 100);
      expect(MoneyUtils.checkedAdd(10000, -5000), 5000);
    });

    test('subtracts monetary values and supports negatives', () {
      expect(MoneyUtils.checkedSubtract(10000, 2500), 7500);

      expect(MoneyUtils.checkedSubtract(1000, 2000), -1000);

      expect(MoneyUtils.checkedSubtract(-1000, -500), -500);
    });

    test('rejects positive and negative result overflow', () {
      final max = MoneyUtils.maxAbsPaise;

      expect(MoneyUtils.checkedAdd(max - 1, 1), max);

      expect(() => MoneyUtils.checkedAdd(max, 1), throwsRangeError);

      expect(() => MoneyUtils.checkedAdd(-max, -1), throwsRangeError);

      expect(() => MoneyUtils.checkedSubtract(-max, 1), throwsRangeError);

      expect(() => MoneyUtils.checkedSubtract(max, -1), throwsRangeError);
    });

    test('rejects operands outside the supported range', () {
      final max = MoneyUtils.maxAbsPaise;

      expect(() => MoneyUtils.checkedAdd(max + 1, 0), throwsRangeError);

      expect(() => MoneyUtils.checkedSubtract(0, -max - 1), throwsRangeError);

      expect(() => MoneyUtils.validatePaise(max + 1), throwsRangeError);
    });
  });
}
