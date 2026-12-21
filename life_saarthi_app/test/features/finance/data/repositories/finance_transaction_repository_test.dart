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
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
// Capture the production SQL for an EXPLAIN QUERY PLAN assertion.
// ignore: depend_on_referenced_packages, implementation_imports
import 'package:sqflite_common/src/mixin/factory.dart';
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

  group('transaction trash', () {
    test(
      'both transfer effects and ordinary totals are removed and restored once',
      () async {
        final income = await repository.createTransaction(
          _draft('income', type: FinanceTransactionType.income, amount: 400),
        );
        final expense = await repository.createTransaction(
          _draft('expense', amount: 50),
        );
        final transfer = await repository.createTransfer(
          repository.newTransferDraft(
            fromAccountId: 'cash',
            toAccountId: 'bank',
            amountPaise: 125,
            transactionDate: _date,
          ),
        );
        final deleted = await Future.wait([
          for (final row in [income, expense, transfer])
            repository.deleteTransaction(
              row.id,
              expectedUpdatedAt: row.updatedAt,
            ),
        ]);
        expect(await repository.getSummary(), (
          incomePaise: 0,
          expensePaise: 0,
        ));
        expect(await repository.getAccountBalancePaise('bank'), 0);
        expect(await repository.getAccountBalancePaise('cash'), 0);
        expect(
          (await repository.getHistory(includeTransfers: true)).entries,
          isEmpty,
        );
        expect(await repository.getTransactionById(expense.id), isNull);
        expect(await repository.getTransferById(transfer.id), isNull);
        expect(
          await FinanceAccountRepository(
            databaseService: service,
          ).hasTransactions('bank'),
          isTrue,
        );
        await expectLater(
          repository.updateTransaction(expense),
          _issue(FinanceTransactionIssue.deleted),
        );
        await expectLater(
          repository.createTransfer(transfer),
          _issue(FinanceTransactionIssue.deleted),
        );
        final first = await repository.getDeletedHistory(limit: 2);
        final last = await repository.getDeletedHistory(
          after: first.next,
          limit: 2,
        );
        expect(
          [...first.entries, ...last.entries].map((row) => row.id),
          unorderedEquals([income.id, expense.id, transfer.id]),
        );
        expect(last.next, isNull);

        await FinanceAccountRepository(
          databaseService: service,
        ).archiveAccount('bank');
        await service.runOperation(
          (db) => db.update(
            FinanceSchema.categoriesTable,
            {'is_archived': 1},
            where: 'id = ?',
            whereArgs: ['expense'],
          ),
        );
        for (final row in deleted) {
          final restored = await repository.restoreTransaction(
            row.id,
            expectedUpdatedAt: row.updatedAt,
          );
          expect(restored.toMap(), {
            ...row.toMap(),
            'deleted_at_ms': null,
            'updated_at_ms': row.updatedAt.millisecondsSinceEpoch + 1,
          });
          await expectLater(
            repository.restoreTransaction(
              row.id,
              expectedUpdatedAt: row.updatedAt,
            ),
            _issue(FinanceTransactionIssue.stale),
          );
        }
        expect(await repository.getSummary(), (
          incomePaise: 400,
          expensePaise: 50,
        ));
        expect(await repository.getAccountBalancePaise('bank'), 125);
        expect(await repository.getAccountBalancePaise('cash'), 225);
        expect((await repository.getDeletedHistory()).entries, isEmpty);
        expect(
          (await FinanceAccountRepository(
            databaseService: service,
          ).getAccountById('bank'))?.isArchived,
          isTrue,
        );
      },
    );

    test(
      'protects referenced history and restores legacy dates only once eligible',
      () async {
        final original = await repository.createTransaction(_draft('original'));
        final legacy = _draft('future', date: DateTime(2026, 4, 16));
        final refund = FinanceTransaction(
          id: 'dependent',
          accountId: original.accountId,
          categoryId: original.categoryId,
          referenceTransactionId: original.id,
          type: FinanceTransactionType.expenseRefund,
          amountPaise: 5,
          transactionDate: _date,
          createdAt: now,
          updatedAt: now,
        );
        await service.runOperation((db) async {
          await db.insert(FinanceSchema.transactionsTable, legacy.toMap());
          await db.insert(FinanceSchema.transactionsTable, refund.toMap());
        });
        await expectLater(
          repository.deleteTransaction(
            original.id,
            expectedUpdatedAt: original.updatedAt,
          ),
          _issue(FinanceTransactionIssue.referenced),
        );
        final trashed = await repository.deleteTransaction(
          legacy.id,
          expectedUpdatedAt: legacy.updatedAt,
        );
        await expectLater(
          repository.restoreTransaction(
            legacy.id,
            expectedUpdatedAt: trashed.updatedAt,
          ),
          _issue(FinanceTransactionIssue.futureDate),
        );
        expect(
          (await repository.getDeletedHistory()).entries.single.toMap(),
          trashed.toMap(),
        );
        now = DateTime(2026, 4, 16);
        final restored = await repository.restoreTransaction(
          legacy.id,
          expectedUpdatedAt: trashed.updatedAt,
        );
        expect(restored.transactionDate, legacy.transactionDate);
        expect(restored.createdAt, legacy.createdAt);
        expect(
          (await repository.getTransactionById(original.id))?.toMap(),
          original.toMap(),
        );
      },
    );
  });

  group('completed transaction dates', () {
    test(
      'local midnight applies to Income, Expense and Transfer creation',
      () async {
        final midnight = DateTime(2026, 4, 14);
        final todayLater = DateTime(2026, 4, 14, 23, 59).toUtc();
        now = midnight.subtract(const Duration(milliseconds: 1)).toUtc();
        final income = _draft(
          'income-date',
          type: FinanceTransactionType.income,
          date: todayLater,
        );
        final expense = _draft('expense-date', date: todayLater);
        final transfer = repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 1,
          transactionDate: todayLater,
        );
        for (final row in [income, expense]) {
          await expectLater(
            repository.createTransaction(row),
            _issue(FinanceTransactionIssue.futureDate),
          );
        }
        await expectLater(
          repository.createTransfer(transfer),
          _issue(FinanceTransactionIssue.futureDate),
        );
        expect(await rows(), isEmpty);
        now = midnight.toUtc();
        expect(
          (await repository.createTransaction(income)).transactionDate,
          todayLater,
        );
        expect(
          (await repository.createTransaction(expense)).transactionDate,
          todayLater,
        );
        expect(
          (await repository.createTransfer(transfer)).transactionDate,
          todayLater,
        );
        expect(await rows(), hasLength(3));
      },
    );

    test(
      'legacy dates remain visible and note edits preserve exact instants',
      () async {
        final legacy = DateTime(2026, 4, 15, 16, 10).toUtc();
        final income = _draft(
          'legacy-income',
          type: FinanceTransactionType.income,
          date: legacy,
        );
        final expense = _draft('legacy-expense', date: legacy);
        final transfer = repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 1,
          transactionDate: legacy,
        );
        await service.runOperation(
          (db) => db.transaction((txn) async {
            for (final row in [income, expense, transfer]) {
              await txn.insert(FinanceSchema.transactionsTable, row.toMap());
            }
          }),
        );
        expect(
          (await repository.getHistory(
            includeTransfers: true,
            fromInclusive: legacy,
          )).entries,
          hasLength(3),
        );
        for (final row in [income, expense, transfer]) {
          final update = row.isTransfer
              ? repository.updateTransfer
              : repository.updateTransaction;
          final noteOnly = await update(
            FinanceTransaction.fromMap({
              ...row.toMap(),
              'note': 'Historical memo',
            }),
          );
          expect(noteOnly.transactionDate, legacy);
          await expectLater(
            update(
              FinanceTransaction.fromMap({
                ...noteOnly.toMap(),
                'amount_paise': 9,
              }),
            ),
            _issue(FinanceTransactionIssue.futureDate),
          );
          final corrected = await update(
            FinanceTransaction.fromMap({
              ...noteOnly.toMap(),
              'amount_paise': 9,
              'transaction_date_ms': _date.millisecondsSinceEpoch,
            }),
          );
          expect(corrected.id, row.id);
          expect(corrected.createdAt, row.createdAt);
          expect(corrected.amountPaise, 9);
        }
        expect(await rows(), hasLength(3));
      },
    );
  });

  group('derived balances', () {
    test(
      'transfer overflow stays typed and failed update preserves both endpoints',
      () async {
        await service.runOperation(
          (db) => db.update(
            FinanceSchema.accountsTable,
            {'opening_balance_paise': MoneyUtils.maxAbsPaise},
            where: 'id = ?',
            whereArgs: ['bank'],
          ),
        );
        final saved = await repository.createTransfer(
          repository.newTransferDraft(
            fromAccountId: 'cash',
            toAccountId: 'bank',
            amountPaise: 1,
            transactionDate: _date,
          ),
        );
        expect(await repository.getAccountBalancePaise('cash'), -1);
        await expectLater(
          repository.getAccountBalancePaise('bank'),
          _issue(FinanceTransactionIssue.balanceOutOfRange),
        );
        await service.runOperation(
          (db) => db.execute(
            "CREATE TEMP TRIGGER forbid_transfer_update BEFORE UPDATE ON "
            "${FinanceSchema.transactionsTable} BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
          ),
        );
        await expectLater(
          repository.updateTransfer(
            FinanceTransaction.fromMap({
              ...saved.toMap(),
              'account_id': 'bank',
              'destination_account_id': 'cash',
            }),
          ),
          throwsA(isA<sqflite.DatabaseException>()),
        );
        expect(await rows(), [saved.toMap()]);
        expect(await repository.getAccountBalancePaise('cash'), -1);
        await expectLater(
          repository.getAccountBalancePaise('bank'),
          _issue(FinanceTransactionIssue.balanceOutOfRange),
        );
        await repository.createTransfer(
          repository.newTransferDraft(
            fromAccountId: 'bank',
            toAccountId: 'cash',
            amountPaise: 1,
            transactionDate: _date,
          ),
        );
        expect(await repository.getAccountBalancePaise('cash'), 0);
        expect(
          await repository.getAccountBalancePaise('bank'),
          MoneyUtils.maxAbsPaise,
        );
      },
    );

    test(
      'transfer edit swaps and reassigns endpoints with exact conservation and a stale guard',
      () async {
        now = DateTime(2026, 4, 15);
        final draft = repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 129,
          transactionDate: _date.add(const Duration(days: 2)),
        );
        final saved = await repository.createTransfer(draft);
        await service.runOperation(
          (db) => db.execute(
            "CREATE TEMP TRIGGER forbid_noop_transfer BEFORE UPDATE ON "
            "${FinanceSchema.transactionsTable} BEGIN SELECT RAISE(ABORT, 'unexpected write'); END",
          ),
        );
        expect((await repository.updateTransfer(saved)).toMap(), saved.toMap());
        await service.runOperation(
          (db) => db.execute('DROP TRIGGER forbid_noop_transfer'),
        );
        final swapped = await repository.updateTransfer(
          FinanceTransaction.fromMap({
            ...saved.toMap(),
            'account_id': 'bank',
            'destination_account_id': 'cash',
          }),
        );
        expect(swapped.createdAt, saved.createdAt);
        expect(swapped.transactionDate, saved.transactionDate);
        expect(
          swapped.updatedAt.millisecondsSinceEpoch,
          saved.updatedAt.millisecondsSinceEpoch + 1,
        );
        await expectLater(
          repository.updateTransfer(saved),
          _issue(FinanceTransactionIssue.stale),
        );
        expect(await repository.getAccountBalancePaise('cash'), 129);
        expect(await repository.getAccountBalancePaise('bank'), -129);
        final moved = await repository.updateTransfer(
          FinanceTransaction.fromMap({
            ...swapped.toMap(),
            'destination_account_id': 'later',
            'amount_paise': 233,
          }),
        );
        expect(moved.id, saved.id);
        expect(await repository.getAccountBalancePaise('cash'), 0);
        expect(await repository.getAccountBalancePaise('bank'), -233);
        expect(await repository.getAccountBalancePaise('later'), 233);
        expect(await rows(), [moved.toMap()]);
        expect(await repository.getSummary(), (
          incomePaise: 0,
          expensePaise: 0,
        ));
      },
    );

    test('archived or referenced transfers allow only note changes', () async {
      now = DateTime(2026, 4, 15);
      final archived = await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 125,
          transactionDate: _date,
        ),
      );
      await service.runOperation(
        (db) => db.update(
          FinanceSchema.accountsTable,
          {'is_archived': 1},
          where: 'id = ?',
          whereArgs: ['bank'],
        ),
      );
      await expectLater(
        repository.updateTransfer(
          FinanceTransaction.fromMap({...archived.toMap(), 'amount_paise': 1}),
        ),
        _issue(FinanceTransactionIssue.accountArchived),
      );
      final note = await repository.updateTransfer(
        FinanceTransaction.fromMap({...archived.toMap(), 'note': 'kept'}),
      );
      expect(note.destinationAccountId, 'bank');
      expect(await repository.getAccountBalancePaise('bank'), 125);

      final referenced = await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'later',
          amountPaise: 10,
          transactionDate: _date.add(const Duration(days: 2)),
        ),
      );
      final fixture = FinanceTransaction(
        id: 'legacy-reference',
        accountId: 'cash',
        categoryId: 'expense',
        referenceTransactionId: referenced.id,
        type: FinanceTransactionType.expenseRefund,
        amountPaise: 1,
        transactionDate: _date,
        createdAt: now,
        updatedAt: now,
      );
      await service.runOperation(
        (db) => db.insert(FinanceSchema.transactionsTable, fixture.toMap()),
      );
      await expectLater(
        repository.updateTransfer(
          FinanceTransaction.fromMap({
            ...referenced.toMap(),
            'amount_paise': 9,
          }),
        ),
        _issue(FinanceTransactionIssue.referenced),
      );
      final updated = await repository.updateTransfer(
        FinanceTransaction.fromMap({...referenced.toMap(), 'note': 'legacy'}),
      );
      expect(
        (await repository.getTransferById(referenced.id))?.toMap(),
        updated.toMap(),
      );
      expect(updated.amountPaise, 10);
      expect(await repository.getAccountBalancePaise('later'), 10);
      expect((await rows()).any((row) => row['id'] == fixture.id), isTrue);
    });

    test(
      'transfer creation commits one exact row and resolves identical retries',
      () async {
        final draft = repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 129,
          transactionDate: _date,
          note: 'cash funding',
        );
        final results = await Future.wait([
          repository.createTransfer(draft),
          repository.createTransfer(draft),
        ]);
        expect(results.last.toMap(), results.first.toMap());
        expect(results.first.updatedAt, now);
        expect(await rows(), [results.first.toMap()]);
        final conflicting = FinanceTransaction.fromMap({
          ...draft.toMap(),
          'amount_paise': 130,
        });
        await expectLater(
          repository.createTransfer(conflicting),
          _issue(FinanceTransactionIssue.duplicate),
        );
        expect(await rows(), [results.first.toMap()]);
      },
    );

    test(
      'transfer creation rejects invalid endpoints and rolls back a rejected insert',
      () async {
        FinanceTransaction draft(String destination) =>
            repository.newTransferDraft(
              fromAccountId: 'cash',
              toAccountId: destination,
              amountPaise: 1,
              transactionDate: _date,
            );
        expect(() => draft('cash'), throwsArgumentError);
        for (final (account, issue) in [
          ('missing', FinanceTransactionIssue.accountMissing),
          ('archived', FinanceTransactionIssue.accountArchived),
          ('later', FinanceTransactionIssue.beforeOpeningDate),
        ]) {
          await expectLater(
            repository.createTransfer(draft(account)),
            _issue(issue),
          );
        }
        await service.runOperation(
          (db) => db.execute(
            "CREATE TEMP TRIGGER fail_transfer BEFORE INSERT ON "
            "${FinanceSchema.transactionsTable} BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
          ),
        );
        await expectLater(
          repository.createTransfer(draft('bank')),
          throwsA(isA<sqflite.DatabaseException>()),
        );
        expect(await rows(), isEmpty);
      },
    );

    test(
      'filtered totals consume every matching row and report overflow independently',
      () async {
        final inside = _date.add(const Duration(hours: 1));
        for (final (id, type, amount, note) in [
          (
            'income-one',
            FinanceTransactionType.income,
            MoneyUtils.maxAbsPaise,
            'period',
          ),
          ('income-two', FinanceTransactionType.income, 1, 'period'),
          ('expense-one', FinanceTransactionType.expense, 225, 'period'),
          ('excluded', FinanceTransactionType.expense, 500, 'outside'),
        ]) {
          await repository.createTransaction(
            _draft(id, date: inside, type: type, amount: amount, note: note),
          );
        }
        final limited = await repository.getHistory(search: 'period', limit: 1);
        expect(limited.entries, hasLength(1));
        expect(limited.next, isNotNull);
        final totals = await repository.getSummary(
          accountId: 'cash',
          search: 'period',
          fromInclusive: inside,
          beforeExclusive: inside.add(const Duration(minutes: 1)),
        );
        expect(totals, (incomePaise: null, expensePaise: 225));
        expect(
          await repository.getSummary(
            search: 'period',
            type: FinanceTransactionType.expense,
          ),
          (incomePaise: 0, expensePaise: 225),
        );
      },
    );

    test(
      'opening balance and edits contribute exactly once to the correct account',
      () async {
        await service.runOperation(
          (db) => db.update(
            FinanceSchema.accountsTable,
            {'opening_balance_paise': -3},
            where: 'id = ?',
            whereArgs: ['cash'],
          ),
        );
        expect(await repository.getAccountBalancePaise('cash'), -3);
        final credit = await repository.createTransaction(
          _draft('credit', type: FinanceTransactionType.income, amount: 110),
        );
        final debit = await repository.createTransaction(
          _draft('debit', amount: 150),
        );
        expect(await repository.getAccountBalancePaise('cash'), -43);
        final amended = await repository.updateTransaction(
          _draft('debit', amount: 201, version: debit.updatedAt),
        );
        expect(await repository.getAccountBalancePaise('cash'), -94);
        await repository.updateTransaction(
          _draft(
            'debit',
            account: 'bank',
            amount: 201,
            version: amended.updatedAt,
          ),
        );
        expect(await repository.getAccountBalancePaise('cash'), 107);
        expect(await repository.getAccountBalancePaise('bank'), -201);
        await repository.updateTransaction(
          _draft(
            'credit',
            account: 'bank',
            type: FinanceTransactionType.income,
            amount: 110,
            version: credit.updatedAt,
          ),
        );
        expect(await repository.getAccountBalancePaise('cash'), -3);
        expect(await repository.getAccountBalancePaise('bank'), -91);
        expect((await rows()).length, 2);
      },
    );

    test('a SQLite write failure preserves both balances', () async {
      final saved = await repository.createTransaction(_draft('tx'));
      await service.runOperation(
        (db) => db.execute(
          "CREATE TEMP TRIGGER fail_transaction_edit BEFORE UPDATE ON "
          "${FinanceSchema.transactionsTable} BEGIN SELECT RAISE(ABORT, 'test rejection'); END",
        ),
      );
      await expectLater(
        repository.updateTransaction(
          _draft('tx', account: 'bank', amount: 3, version: saved.updatedAt),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );
      expect(await repository.getAccountBalancePaise('cash'), -125);
      expect(await repository.getAccountBalancePaise('bank'), 0);
      expect(await rows(), [saved.toMap()]);
    });

    test(
      'intermediate totals beyond SQLite int64 cancel to exact paise',
      () async {
        await service.runOperation((db) async {
          await db.update(
            FinanceSchema.accountsTable,
            {'opening_balance_paise': 1},
            where: 'id = ?',
            whereArgs: ['cash'],
          );
          final batch = db.batch();
          for (final type in [
            FinanceTransactionType.income,
            FinanceTransactionType.expense,
          ]) {
            for (var index = 0; index < 1025; index++) {
              final row = _draft(
                '${type.name}-$index',
                type: type,
                amount: MoneyUtils.maxAbsPaise,
                date: _date.add(
                  Duration(
                    milliseconds: type == FinanceTransactionType.income
                        ? index
                        : 1025 + index,
                  ),
                ),
              );
              batch.insert(FinanceSchema.transactionsTable, row.toMap());
            }
          }
          await batch.commit(noResult: true);
        });
        expect(await repository.getAccountBalancePaise('cash'), 1);
      },
    );

    test(
      'reports typed overflow for both positive and negative balances',
      () async {
        for (final (id, account, type, sign) in [
          ('credit', 'cash', FinanceTransactionType.income, 1),
          ('debit', 'bank', FinanceTransactionType.expense, -1),
        ]) {
          await repository.createTransaction(
            _draft(
              id,
              account: account,
              type: type,
              amount: MoneyUtils.maxAbsPaise,
            ),
          );
          expect(
            await repository.getAccountBalancePaise(account),
            sign * MoneyUtils.maxAbsPaise,
          );
          await repository.createTransaction(
            _draft('$id-plus-one', account: account, type: type, amount: 1),
          );
          await expectLater(
            repository.getAccountBalancePaise(account),
            _issue(FinanceTransactionIssue.balanceOutOfRange),
          );
        }
        await expectLater(
          repository.getAccountBalancePaise('missing'),
          _issue(FinanceTransactionIssue.accountMissing),
        );
      },
    );

    test(
      'transfers move both balances, corrections net event-period style, and adjustments stay unavailable',
      () async {
        final original = await repository.createTransaction(_draft('original'));
        for (final type in [
          FinanceTransactionType.transfer,
          FinanceTransactionType.expenseRefund,
          FinanceTransactionType.incomeReversal,
          FinanceTransactionType.balanceAdjustment,
        ]) {
          final row = FinanceTransaction(
            id: type.name,
            accountId: 'cash',
            type: type,
            amountPaise: 3,
            destinationAccountId: type == FinanceTransactionType.transfer
                ? 'bank'
                : null,
            categoryId: switch (type) {
              FinanceTransactionType.expenseRefund => 'expense',
              FinanceTransactionType.incomeReversal => 'income',
              _ => null,
            },
            referenceTransactionId: switch (type) {
              FinanceTransactionType.expenseRefund ||
              FinanceTransactionType.incomeReversal => original.id,
              _ => null,
            },
            adjustmentDirection:
                type == FinanceTransactionType.balanceAdjustment
                ? BalanceAdjustmentDirection.decrease
                : null,
            transactionDate: _date,
            createdAt: now,
            updatedAt: now,
          );
          await service.runOperation(
            (db) => db.insert(FinanceSchema.transactionsTable, row.toMap()),
          );
          if (row.isTransfer) {
            expect(await repository.getAccountBalancePaise('cash'), -128);
            expect(await repository.getAccountBalancePaise('bank'), 3);
          } else if (row.type == FinanceTransactionType.expenseRefund) {
            // The refund returns 3 paise to the account (section 18).
            expect(await repository.getAccountBalancePaise('cash'), -122);
            expect(await repository.getAccountBalancePaise('bank'), 0);
          } else if (row.type == FinanceTransactionType.incomeReversal) {
            // The reversal takes 3 paise back (section 18).
            expect(await repository.getAccountBalancePaise('cash'), -128);
            expect(await repository.getAccountBalancePaise('bank'), 0);
          } else {
            // Balance adjustments remain fail-closed (unchanged).
            await expectLater(
              repository.getAccountBalancePaise('cash'),
              _issue(FinanceTransactionIssue.balanceUnavailable),
            );
            expect(await repository.getAccountBalancePaise('bank'), 0);
          }
          // Lookup by ID stays ordinary-only; corrections are immutable
          // outside the delete/restore lifecycle.
          expect(await repository.getTransactionById(row.id), isNull);
          final historyIds = (await repository.getHistory()).entries.map(
            (entry) => entry.id,
          );
          expect(historyIds, contains(original.id));
          if (row.type == FinanceTransactionType.expenseRefund ||
              row.type == FinanceTransactionType.incomeReversal) {
            // Corrections are visible in the default history (section 18).
            expect(historyIds, contains(row.id));
          } else {
            expect(historyIds, [original.id]);
          }
          expect(
            await rows(),
            unorderedEquals([original.toMap(), row.toMap()]),
          );
          await service.runOperation(
            (db) => db.delete(
              FinanceSchema.transactionsTable,
              where: 'id = ?',
              whereArgs: [row.id],
            ),
          );
        }
        expect(await repository.getAccountBalancePaise('cash'), -125);
      },
    );
  });

  group('lookup and history', () {
    test(
      'transfer-aware history uses either endpoint without affecting ordinary totals',
      () async {
        await repository.createTransaction(_draft('expense'));
        final transfer = repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 217,
          transactionDate: _date,
          note: 'reserve %',
        );
        await repository.createTransfer(transfer);
        expect(await repository.getAccountBalancePaise('cash'), -342);
        expect(await repository.getAccountBalancePaise('bank'), 217);
        expect((await repository.getHistory()).entries.single.id, 'expense');
        final global = await repository.getHistory(
          includeTransfers: true,
          limit: 1,
        );
        final tail = await repository.getHistory(
          includeTransfers: true,
          after: global.next,
          limit: 1,
        );
        expect([
          global.entries.single.id,
          tail.entries.single.id,
        ], unorderedEquals(['expense', transfer.id]));
        for (final account in ['cash', 'bank']) {
          final result = await repository.getHistory(
            accountId: account,
            type: FinanceTransactionType.transfer,
            includeTransfers: true,
            search: 'bank',
          );
          expect(result.entries.single.id, transfer.id);
        }
        expect(
          (await repository.getHistory(
            includeTransfers: true,
            categoryId: 'expense',
          )).entries.single.id,
          'expense',
        );
        expect(await repository.getSummary(), (
          incomePaise: 0,
          expensePaise: 125,
        ));
        expect(await repository.getSummary(accountId: 'bank'), (
          incomePaise: 0,
          expensePaise: 0,
        ));
      },
    );

    test(
      'search spans stored history and treats notes and names as literal text',
      () async {
        await service.runOperation((db) async {
          await db.update(
            FinanceSchema.accountsTable,
            {'name': 'Savings % bank'},
            where: 'id = ?',
            whereArgs: ['bank'],
          );
          await db.update(
            FinanceSchema.categoriesTable,
            {'name': 'Salary_2026'},
            where: 'id = ?',
            whereArgs: ['income'],
          );
        });
        await repository.createTransaction(
          _draft('older', note: 'Train % ticket', date: _date),
        );
        await repository.createTransaction(
          _draft(
            'newer',
            note: 'Train full ticket',
            date: _date.add(const Duration(minutes: 1)),
          ),
        );
        await repository.createTransaction(
          _draft(
            'incoming',
            account: 'bank',
            type: FinanceTransactionType.income,
          ),
        );
        final first = await repository.getHistory(limit: 1, accountId: 'cash');
        expect(first.entries.single.id, 'newer');
        final noteMatch = await repository.getHistory(
          search: '  TRAIN %  ',
          limit: 1,
        );
        expect(noteMatch.entries.single.id, 'older');
        final accountMatch = await repository.getHistory(search: 'savings %');
        expect(accountMatch.entries.single.id, 'incoming');
        final categoryMatch = await repository.getHistory(
          search: 'salary_',
          accountId: 'bank',
          type: FinanceTransactionType.income,
        );
        expect(categoryMatch.entries.single.id, 'incoming');
        expect(
          (await repository.getHistory(search: '_', accountId: 'cash')).entries,
          isEmpty,
        );
      },
    );

    test(
      'parameterizes IDs, filters combined fields, and retains archived history',
      () async {
        const id = "expense' OR 1=1 --";
        final date = DateTime(2026, 4, 16, 10);
        now = DateTime(2026, 4, 17);
        final saved = await repository.createTransaction(
          _draft(id, date: date),
        );
        await repository.createTransaction(
          _draft('income', type: FinanceTransactionType.income, date: date),
        );
        await repository.createTransaction(
          _draft('bank-expense', account: 'bank', date: date),
        );
        await repository.createTransaction(
          _draft(
            'before',
            date: date.subtract(const Duration(milliseconds: 1)),
          ),
        );
        final after = date.add(const Duration(milliseconds: 1));
        await repository.createTransaction(_draft('after', date: after));
        await FinanceAccountRepository(
          databaseService: service,
        ).archiveAccount('cash');
        await service.runOperation(
          (db) => db.update(
            FinanceSchema.categoriesTable,
            {'is_archived': 1},
            where: 'id = ?',
            whereArgs: ['expense'],
          ),
        );
        expect(
          (await repository.getTransactionById(id))?.toMap(),
          saved.toMap(),
        );
        expect(await repository.getTransactionById("x' OR 1=1 --"), isNull);
        final page = await repository.getHistory(
          accountId: 'cash',
          categoryId: 'expense',
          type: FinanceTransactionType.expense,
          fromInclusive: date,
          beforeExclusive: after,
        );
        expect(page.entries.map((row) => row.id), [id]);
        expect(page.next, isNull);
      },
    );

    test(
      'date ties and cursor transitions return every row in deterministic order',
      () async {
        for (final id in ['alpha', 'beta', 'gamma', 'delta', 'epsilon']) {
          await repository.createTransaction(_draft(id));
        }
        await repository.createTransaction(
          _draft('before', date: _date.subtract(const Duration(seconds: 1))),
        );
        final ids = <String>[];
        FinanceTransactionCursor? next;
        do {
          final page = await repository.getHistory(
            accountId: 'cash',
            after: next,
            limit: 2,
          );
          ids.addAll(page.entries.map((row) => row.id));
          expect(page.entries.length, lessThanOrEqualTo(2));
          next = page.next;
        } while (next != null);
        expect(ids, ['gamma', 'epsilon', 'delta', 'beta', 'alpha', 'before']);
        await expectLater(repository.getHistory(limit: 0), throwsRangeError);
        await expectLater(repository.getHistory(limit: 101), throwsRangeError);
        await expectLater(
          repository.getHistory(fromInclusive: _date, beforeExclusive: _date),
          throwsArgumentError,
        );
      },
    );

    test('UTC bounds retain spring and fall local-day boundaries', () async {
      now = DateTime(2027, 4, 1);
      // New York's November clock repeats 01:30, which produces two distinct rows.
      final springStart = DateTime.parse('2027-03-14T00:00:00-05:00');
      final springEnd = DateTime.parse('2027-03-15T00:00:00-04:00');
      final fallStart = DateTime.parse('2026-11-01T00:00:00-04:00');
      final fallEnd = DateTime.parse('2026-11-02T00:00:00-05:00');
      expect(springEnd.difference(springStart).inHours, 23);
      expect(fallEnd.difference(fallStart).inHours, 25);
      for (final (id, date) in [
        ('spring-first', springStart),
        ('spring-last', springEnd.subtract(const Duration(milliseconds: 1))),
        ('spring-after', springEnd),
        ('fall-before', fallStart.subtract(const Duration(milliseconds: 1))),
        ('fall-first', fallStart),
        ('fall-early', DateTime.parse('2026-11-01T01:30:00-04:00')),
        ('fall-late', DateTime.parse('2026-11-01T01:30:00-05:00')),
        ('fall-last', fallEnd.subtract(const Duration(milliseconds: 1))),
        ('fall-after', fallEnd),
      ]) {
        await repository.createTransaction(_draft(id, date: date));
      }
      final spring = await repository.getHistory(
        fromInclusive: springStart,
        beforeExclusive: springEnd,
      );
      final fall = await repository.getHistory(
        fromInclusive: fallStart,
        beforeExclusive: fallEnd,
      );
      expect(spring.entries.map((row) => row.id), [
        'spring-last',
        'spring-first',
      ]);
      expect(fall.entries.map((row) => row.id), [
        'fall-last',
        'fall-late',
        'fall-early',
        'fall-first',
      ]);
    });

    test(
      'production history queries use v6 indexes on a populated ledger',
      () async {
        await service.runOperation((db) async {
          final batch = db.batch();
          for (var index = 0; index < 1600; index++) {
            final draft = _draft(
              'seed-$index',
              account: index.isEven ? 'cash' : 'bank',
              type: index % 3 == 0
                  ? FinanceTransactionType.income
                  : FinanceTransactionType.expense,
              date: _date.add(Duration(hours: index)),
            );
            batch.insert(FinanceSchema.transactionsTable, draft.toMap());
          }
          for (var index = 0; index < 400; index++) {
            final destination = switch (index % 4) {
              0 => 'cash',
              1 => 'bank',
              2 => 'later',
              _ => 'archived',
            };
            final transfer = repository.newTransferDraft(
              fromAccountId: destination == 'cash' ? 'bank' : 'cash',
              toAccountId: destination,
              amountPaise: 7,
              transactionDate: _date.add(Duration(hours: index)),
            );
            batch.insert(FinanceSchema.transactionsTable, transfer.toMap());
          }
          await batch.commit(noResult: true);
          await db.execute('ANALYZE');
        });
        final captured = <({String sql, List<Object?> args})>[];
        final factory = buildDatabaseFactory(
          invokeMethod: (method, [arguments]) {
            if (method == 'query' && arguments is Map) {
              final sql = arguments['sql'] as String;
              if (sql.startsWith(
                    'SELECT * FROM ${FinanceSchema.transactionsTable}',
                  ) ||
                  sql.contains('1 AS incoming')) {
                captured.add((
                  sql: sql,
                  args: List<Object?>.from(arguments['arguments'] as List),
                ));
              }
            }
            return (databaseFactoryFfi as SqfliteInvokeHandler)
                .invokeMethod<dynamic>(method, arguments);
          },
        );
        await factory.setDatabasesPath(directory.path);
        sqflite.databaseFactory = factory;
        final inspected = DatabaseService.forUser('transaction-test');
        try {
          final queryRepo = FinanceTransactionRepository(
            databaseService: inspected,
          );
          final before = _date.add(const Duration(days: 12));
          await queryRepo.getHistory(
            accountId: 'cash',
            fromInclusive: _date,
            beforeExclusive: before,
            limit: 10,
          );
          await queryRepo.getHistory(
            categoryId: 'income',
            fromInclusive: _date,
            beforeExclusive: before,
            limit: 10,
          );
          await queryRepo.getHistory(
            fromInclusive: _date,
            beforeExclusive: before,
            limit: 10,
          );
          expect(captured.length, 3);
          final indexes = [
            'idx_finance_tx_account_date',
            'idx_finance_tx_category_date',
            'idx_finance_tx_date',
          ];
          for (final (index, query) in captured.indexed) {
            final plan = await service.runOperation(
              (db) =>
                  db.rawQuery('EXPLAIN QUERY PLAN ${query.sql}', query.args),
            );
            expect(
              plan.map((row) => row['detail']),
              contains(contains(indexes[index])),
            );
            expect(query.sql, contains('LIMIT 11'));
          }
          await queryRepo.getHistory(
            accountId: 'cash',
            includeTransfers: true,
            fromInclusive: _date,
            beforeExclusive: before,
            limit: 10,
          );
          final mixed = captured.last;
          final mixedPlan = await service.runOperation(
            (db) => db.rawQuery('EXPLAIN QUERY PLAN ${mixed.sql}', mixed.args),
          );
          expect(
            mixedPlan.map((row) => row['detail']),
            contains(contains('USING INDEX')),
          );
          expect(mixed.sql, contains('LIMIT 11'));
          await queryRepo.getAccountBalancePaise('cash');
          final balance = captured.last;
          final balancePlan = await service.runOperation(
            (db) =>
                db.rawQuery('EXPLAIN QUERY PLAN ${balance.sql}', balance.args),
          );
          expect(
            balancePlan.map((row) => row['detail']),
            contains(contains('idx_finance_tx_destination_date')),
          );
          expect(
            balancePlan.map((row) => row['detail']),
            contains(contains('idx_finance_tx_account_date')),
          );
        } finally {
          await inspected.close();
          sqflite.databaseFactory = databaseFactoryFfi;
        }
      },
    );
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
