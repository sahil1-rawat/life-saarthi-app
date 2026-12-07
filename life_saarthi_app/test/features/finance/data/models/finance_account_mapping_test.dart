import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/utils/finance_date_utils.dart';

final _now = DateTime.utc(2026, 12, 7, 10);

FinanceAccount createAccount() {
  return FinanceAccount(
    id: 'account-a',
    name: 'SBI Bank',
    type: FinanceAccountType.savings,
    openingBalancePaise: 1000000,
    openingBalanceDate: DateTime(2026, 12, 7),
    bankName: 'State Bank of India',
    lastFourDigits: '0123',
    createdAt: _now,
    updatedAt: _now,
  );
}

void main() {
  group('FinanceDateUtils', () {
    test('date encoding preserves calendar components', () {
      final date = DateTime(2026, 12, 7, 23, 59);

      expect(FinanceDateUtils.encodeDate(date), '2026-12-07');

      expect(FinanceDateUtils.dateOnly(date), DateTime.utc(2026, 12, 7));
    });

    test('valid leap-year date decodes correctly', () {
      expect(
        FinanceDateUtils.decodeDate('2024-02-29'),
        DateTime.utc(2024, 2, 29),
      );
    });

    test('invalid calendar dates are rejected', () {
      for (final value in [
        '2026-02-29',
        '2026-02-30',
        '2026-13-01',
        '2026-00-01',
        '2026-12-00',
        '2026-2-1',
        '0000-01-01',
        'invalid',
        '2026-12-07T00:00:00Z',
      ]) {
        expect(
          () => FinanceDateUtils.decodeDate(value),
          throwsFormatException,
          reason: value,
        );
      }
    });

    test('timestamp round trip preserves instant in UTC', () {
      final local = DateTime(2026, 12, 7, 15, 30);

      final encoded = FinanceDateUtils.encodeTimestamp(local);

      final decoded = FinanceDateUtils.decodeTimestamp(encoded);

      expect(decoded.isUtc, isTrue);
      expect(decoded, local.toUtc());
    });
  });

  group('FinanceAccount mapping', () {
    test('toMap uses exact SQLite column names and values', () {
      final account = createAccount();

      expect(account.toMap(), {
        'id': 'account-a',
        'name': 'SBI Bank',
        'account_type': 'savings',
        'currency': 'inr',
        'opening_balance_paise': 1000000,
        'opening_balance_date': '2026-12-07',
        'bank_name': 'State Bank of India',
        'last_four_digits': '0123',
        'is_archived': 0,
        'created_at_ms': _now.millisecondsSinceEpoch,
        'updated_at_ms': _now.millisecondsSinceEpoch,
      });
    });

    test('serialization round trip preserves account fields', () {
      final original = createAccount();

      final restored = FinanceAccount.fromMap(original.toMap());

      expect(restored.toMap(), original.toMap());
      expect(restored.createdAt.isUtc, isTrue);
      expect(restored.openingBalanceDate.isUtc, isTrue);
    });

    test('archived account and nullable fields round trip', () {
      final original = createAccount().copyWith(
        isArchived: true,
        bankName: null,
        lastFourDigits: null,
      );

      final restored = FinanceAccount.fromMap(original.toMap());

      expect(restored.isArchived, isTrue);
      expect(restored.bankName, isNull);
      expect(restored.lastFourDigits, isNull);
      expect(restored.toMap(), original.toMap());
    });

    test('invalid persisted enum is rejected', () {
      final values = createAccount().toMap()..['account_type'] = 'invalid';

      expect(() => FinanceAccount.fromMap(values), throwsArgumentError);
    });

    test('invalid archive flag is rejected', () {
      final values = createAccount().toMap()..['is_archived'] = 2;

      expect(() => FinanceAccount.fromMap(values), throwsFormatException);
    });

    test('invalid persisted calendar date is rejected', () {
      final values = createAccount().toMap()
        ..['opening_balance_date'] = '2026-02-30';

      expect(() => FinanceAccount.fromMap(values), throwsFormatException);
    });
  });

  group('FinanceAccount copyWith', () {
    test('updates fields without mutating original account', () {
      final original = createAccount();

      final updated = original.copyWith(
        name: 'Salary Account',
        openingBalancePaise: 2000000,
        type: FinanceAccountType.current,
      );

      expect(updated.name, 'Salary Account');
      expect(updated.openingBalancePaise, 2000000);
      expect(updated.type, FinanceAccountType.current);

      expect(original.name, 'SBI Bank');
      expect(original.openingBalancePaise, 1000000);
      expect(original.type, FinanceAccountType.savings);

      expect(updated.id, original.id);
      expect(updated.createdAt, original.createdAt);
      expect(updated.currency, original.currency);
    });

    test('omitted nullable fields remain unchanged', () {
      final original = createAccount();

      final updated = original.copyWith(name: 'Updated Account');

      expect(updated.bankName, original.bankName);
      expect(updated.lastFourDigits, original.lastFourDigits);
    });

    test('nullable fields can explicitly be cleared', () {
      final updated = createAccount().copyWith(
        bankName: null,
        lastFourDigits: null,
      );

      expect(updated.bankName, isNull);
      expect(updated.lastFourDigits, isNull);
    });

    test('copyWith continues to enforce model validation', () {
      expect(() => createAccount().copyWith(name: '   '), throwsArgumentError);

      expect(
        () => createAccount().copyWith(lastFourDigits: '123456'),
        throwsArgumentError,
      );
    });
  });
}
