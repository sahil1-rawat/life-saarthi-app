import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _date = DateTime(2026, 4, 12, 12);
final _opening = DateTime.utc(2026, 4, 12);

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amount = 125,
  DateTime? date,
  DateTime? version,
  String? note,
}) => FinanceTransaction(
  id: id,
  accountId: account,
  categoryId: category ?? type.name,
  amountPaise: amount,
  type: type,
  transactionDate: date ?? _date,
  createdAt: _opening,
  updatedAt: version ?? _opening,
  note: note,
);

Matcher _issue(FinanceTransactionIssue issue) => throwsA(
  isA<FinanceTransactionError>().having((error) => error.issue, 'issue', issue),
);

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;
  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository repository;
  late DateTime now;

  Future<void> seed(DatabaseService service) =>
      service.runOperation((db) async {
        for (final id in ['cash', 'bank', 'archived', 'later']) {
          await db.insert(
            FinanceSchema.accountsTable,
            FinanceAccount(
              id: id,
              name: id,
              type: FinanceAccountType.cash,
              openingBalancePaise: 0,
              openingBalanceDate: id == 'later'
                  ? _opening.add(const Duration(days: 1))
                  : _opening,
              isArchived: id == 'archived',
              createdAt: _opening,
              updatedAt: _opening,
            ).toMap(),
          );
        }
        for (final id in ['income', 'expense', 'archived-expense']) {
          await db.insert(
            FinanceSchema.categoriesTable,
            FinanceCategory(
              id: id,
              name: id,
              type: id == 'income'
                  ? FinanceCategoryType.income
                  : FinanceCategoryType.expense,
              isArchived: id == 'archived-expense',
              createdAt: _opening,
              updatedAt: _opening,
            ).toMap(),
          );
        }
      });

  Future<List<Map<String, Object?>>> rows() =>
      service.runOperation((db) => db.query(FinanceSchema.transactionsTable));

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_transactions_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('transaction-test');
    now = DateTime.utc(2026, 4, 13, 8, 2, 3, 456);
    repository = FinanceTransactionRepository(
      databaseService: service,
      clock: () => now,
    );
    await seed(service);
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  test(
    'creates both ordinary types and protects the account opening fields',
    () async {
      final accounts = FinanceAccountRepository(databaseService: service);
      final account = (await accounts.getAccountById('cash'))!;
      final persisted = <Map<String, Object?>>[];
      for (final type in [
        FinanceTransactionType.income,
        FinanceTransactionType.expense,
      ]) {
        final saved = await repository.createTransaction(
          _draft(type.name, type: type),
        );
        expect(saved.createdAt, now);
        expect(saved.updatedAt, now);
        expect(saved.transactionDate, _date.toUtc());
        expect(saved.amountPaise, 125);
        persisted.add(saved.toMap());
      }
      expect(await rows(), unorderedEquals(persisted));
      expect(await accounts.hasTransactions('cash'), isTrue);
      await expectLater(
        accounts.updateAccount(account.copyWith(openingBalancePaise: 1)),
        throwsA(
          isA<FinanceAccountUpdateError>().having(
            (error) => error.issue,
            'issue',
            FinanceAccountUpdateIssue.openingProtected,
          ),
        ),
      );
    },
  );

  test(
    'rejects missing, archived, mismatched and pre-opening references atomically',
    () async {
      final invalid = [
        (
          _draft('missing-account', account: 'absent'),
          FinanceTransactionIssue.accountMissing,
        ),
        (
          _draft('archived-account', account: 'archived'),
          FinanceTransactionIssue.accountArchived,
        ),
        (
          _draft('missing-category', category: 'absent'),
          FinanceTransactionIssue.categoryMissing,
        ),
        (
          _draft('archived-category', category: 'archived-expense'),
          FinanceTransactionIssue.categoryArchived,
        ),
        (
          _draft('wrong-type', category: 'income'),
          FinanceTransactionIssue.categoryTypeMismatch,
        ),
        (
          _draft('before-opening', date: DateTime(2026, 4, 11, 23, 59)),
          FinanceTransactionIssue.beforeOpeningDate,
        ),
        (
          _draft('target-opens-later', account: 'later'),
          FinanceTransactionIssue.beforeOpeningDate,
        ),
      ];
      for (final (draft, issue) in invalid) {
        await expectLater(repository.createTransaction(draft), _issue(issue));
      }
      final special = FinanceTransaction(
        id: 'transfer',
        accountId: 'cash',
        destinationAccountId: 'bank',
        type: FinanceTransactionType.transfer,
        amountPaise: 3,
        transactionDate: _date,
        createdAt: now,
        updatedAt: now,
      );
      await expectLater(
        repository.createTransaction(special),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
      expect(await rows(), isEmpty);
    },
  );

  test('concurrent commands sharing an ID keep the first row', () async {
    final created = repository.createTransaction(_draft('the-id', amount: 10));
    final duplicate = expectLater(
      repository.createTransaction(_draft('the-id', amount: 20)),
      _issue(FinanceTransactionIssue.duplicate),
    );
    final saved = await created;
    await duplicate;
    expect(saved.amountPaise, 10);
    expect(await rows(), [saved.toMap()]);
  });

  test(
    'checks stale no-ops, preserves timestamps and advances repeated or backward clocks',
    () async {
      final original = await repository.createTransaction(_draft('tx'));
      final changed = await repository.updateTransaction(
        _draft('tx', amount: 9, account: 'bank', version: original.updatedAt),
      );
      expect(changed.id, original.id);
      expect(changed.createdAt, original.createdAt);
      expect(
        changed.updatedAt.millisecondsSinceEpoch,
        original.updatedAt.millisecondsSinceEpoch + 1,
      );
      await expectLater(
        repository.updateTransaction(
          _draft('tx', amount: 9, account: 'bank', version: original.updatedAt),
        ),
        _issue(FinanceTransactionIssue.stale),
      );
      final unchanged = await repository.updateTransaction(changed);
      expect(unchanged.updatedAt, changed.updatedAt);
      now = _opening;
      final next = await repository.updateTransaction(
        _draft('tx', amount: 12, account: 'bank', version: changed.updatedAt),
      );
      expect(
        next.updatedAt.millisecondsSinceEpoch,
        changed.updatedAt.millisecondsSinceEpoch + 1,
      );
      expect(next.createdAt, original.createdAt);
      await expectLater(
        repository.updateTransaction(
          _draft(
            'tx',
            type: FinanceTransactionType.income,
            version: next.updatedAt,
          ),
        ),
        _issue(FinanceTransactionIssue.immutableType),
      );
      expect(await rows(), [next.toMap()]);
    },
  );

  test(
    'concurrent edits with the same version commit exactly one amendment',
    () async {
      final original = await repository.createTransaction(_draft('tx'));
      final first = repository.updateTransaction(
        _draft('tx', amount: 7, version: original.updatedAt),
      );
      final stale = expectLater(
        repository.updateTransaction(
          _draft('tx', amount: 8, version: original.updatedAt),
        ),
        _issue(FinanceTransactionIssue.stale),
      );
      expect((await first).amountPaise, 7);
      await stale;
      expect((await rows()).single['amount_paise'], 7);
    },
  );

  test(
    'archive races preserve committed references and limit edits to notes',
    () async {
      final accounts = FinanceAccountRepository(databaseService: service);
      final original = await repository.createTransaction(_draft('tx'));
      final archive = accounts.archiveAccount('cash');
      final rejected = expectLater(
        repository.createTransaction(_draft('too-late')),
        _issue(FinanceTransactionIssue.accountArchived),
      );
      await archive;
      await rejected;
      await expectLater(
        repository.updateTransaction(
          _draft('tx', account: 'bank', version: original.updatedAt),
        ),
        _issue(FinanceTransactionIssue.accountArchived),
      );
      final annotated = await repository.updateTransaction(
        _draft('tx', version: original.updatedAt, note: 'memo'),
      );
      expect(annotated.accountId, original.accountId);
      await accounts.restoreAccount('cash');
      await service.runOperation(
        (db) => db.update(
          FinanceSchema.categoriesTable,
          {'is_archived': 1},
          where: 'id = ?',
          whereArgs: ['expense'],
        ),
      );
      await expectLater(
        repository.updateTransaction(
          _draft('tx', amount: 2, version: annotated.updatedAt),
        ),
        _issue(FinanceTransactionIssue.categoryArchived),
      );
      final cleared = await repository.updateTransaction(
        _draft('tx', version: annotated.updatedAt),
      );
      expect(cleared.note, isNull);
      expect(cleared.categoryId, original.categoryId);
      expect(await rows(), [cleared.toMap()]);
    },
  );

  test(
    'referenced transactions allow notes but preserve financial fields',
    () async {
      final original = await repository.createTransaction(_draft('tx'));
      final refund = FinanceTransaction(
        id: 'refund',
        accountId: 'cash',
        categoryId: 'expense',
        referenceTransactionId: original.id,
        type: FinanceTransactionType.expenseRefund,
        amountPaise: 5,
        transactionDate: _date,
        createdAt: now,
        updatedAt: now,
      );
      await service.runOperation(
        (db) => db.insert(FinanceSchema.transactionsTable, refund.toMap()),
      );
      await expectLater(
        repository.updateTransaction(
          _draft('tx', amount: 1, version: original.updatedAt),
        ),
        _issue(FinanceTransactionIssue.referenced),
      );
      final annotated = await repository.updateTransaction(
        _draft('tx', note: 'memo', version: original.updatedAt),
      );
      expect(annotated.amountPaise, original.amountPaise);
      expect(
        await rows(),
        unorderedEquals([annotated.toMap(), refund.toMap()]),
      );
    },
  );

  test(
    'invalid moves and redates roll back before changing any fields',
    () async {
      final original = await repository.createTransaction(_draft('tx'));
      await expectLater(
        repository.updateTransaction(
          _draft(
            'tx',
            account: 'later',
            note: 'discard',
            version: original.updatedAt,
          ),
        ),
        _issue(FinanceTransactionIssue.beforeOpeningDate),
      );
      await expectLater(
        repository.updateTransaction(
          _draft(
            'tx',
            date: DateTime(2026, 4, 11, 23, 59),
            version: original.updatedAt,
          ),
        ),
        _issue(FinanceTransactionIssue.beforeOpeningDate),
      );
      expect(await rows(), [original.toMap()]);
    },
  );
}
