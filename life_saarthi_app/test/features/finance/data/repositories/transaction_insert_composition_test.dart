import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// AT-06 sub-step 2 (D12, approved proposal section 8.1): composition tests
// for the behavior-preserving insertInTransaction extraction. The public
// createTransaction API and every validation must be unchanged; these tests
// prove the extracted path commits, rolls back, validates, serializes and
// drains exactly like the owning-transaction path it came from. Isolated
// host test databases only; no schema changes, no ingestion code.

final _date = DateTime(2026, 4, 12, 12);
final _opening = DateTime.utc(2026, 4, 12);
final _now = DateTime.utc(2026, 4, 13, 8, 2, 3, 456);

const _table = FinanceSchema.transactionsTable;

FinanceTransaction _draft(
  String id, {
  String account = 'cash',
  String? category,
  FinanceTransactionType type = FinanceTransactionType.expense,
  int amount = 125,
  DateTime? date,
  String? note,
}) => FinanceTransaction(
  id: id,
  accountId: account,
  categoryId: category ?? type.name,
  amountPaise: amount,
  type: type,
  transactionDate: date ?? _date,
  createdAt: _opening,
  updatedAt: _opening,
  note: note,
);

Matcher _issue(FinanceTransactionIssue issue) => throwsA(
  isA<FinanceTransactionError>().having((error) => error.issue, 'issue', issue),
);

/// Raw ledger row for the types that have no public creation method yet
/// (finding recorded for AT-06 sub-step 3). Mirrors FinanceTransaction
/// .toMap() shape and the existing raw-fixture precedent in the repository
/// tests.
Map<String, Object?> _ledgerMap({
  required String id,
  required String accountId,
  required String type,
  required int amount,
  String? categoryId,
  String? referenceTransactionId,
  String? adjustmentDirection,
}) => {
  'id': id,
  'account_id': accountId,
  'category_id': categoryId,
  'reference_transaction_id': referenceTransactionId,
  'transaction_type': type,
  'amount_paise': amount,
  'adjustment_direction': adjustmentDirection,
  'transaction_date_ms': _date.millisecondsSinceEpoch,
  'created_at_ms': _now.millisecondsSinceEpoch,
  'updated_at_ms': _now.millisecondsSinceEpoch,
};

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;
  late FinanceTransactionRepository repository;

  Future<void> seed() => service.runOperation((db) async {
    for (final spec in [
      ('cash', 100000, false, _opening),
      ('bank', 50000, false, _opening),
      ('archived', 0, true, _opening),
      ('later', 0, false, _opening.add(const Duration(days: 1))),
      ('corrections', 0, false, _opening),
    ]) {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: spec.$1,
          name: spec.$1,
          type: FinanceAccountType.cash,
          openingBalancePaise: spec.$2,
          openingBalanceDate: spec.$4,
          isArchived: spec.$3,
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
      service.runOperation((db) => db.query(_table));

  /// The established caller-owned composition pattern: one runOperation,
  /// one transaction, the extracted insertion plus any follow-up work.
  Future<FinanceTransaction> insertInCallerTransaction(
    FinanceTransaction draft, {
    Future<void> Function(sqflite.Transaction txn)? afterInsert,
  }) => service.runOperation(
    (db) => db.transaction((txn) async {
      final saved = await repository.insertInTransaction(txn, draft);
      if (afterInsert != null) await afterInsert(txn);
      return saved;
    }),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_insert_composition_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('composition-test');
    repository = FinanceTransactionRepository(
      databaseService: service,
      clock: () => _now,
    );
    await seed();
  });

  tearDown(() async {
    await service.close();
    await directory.delete(recursive: true);
  });

  // ==========================================
  // SUCCESSFUL COMPOSITION
  // ==========================================

  test('caller-owned transaction commits the inserted ledger entry', () async {
    final draft = _draft(
      'tx-1',
      account: 'cash',
      type: FinanceTransactionType.expense,
      amount: 2500,
    );

    final saved = await insertInCallerTransaction(draft);

    expect(saved.id, 'tx-1');
    expect(saved.createdAt, _now);
    expect(saved.updatedAt, _now);
    expect((await rows()).single, saved.toMap());
    expect(
      (await repository.getTransactionById('tx-1'))?.toMap(),
      saved.toMap(),
    );
    expect(await service.runOperation((db) => db.getVersion()), 12);
    expect(
      await service.runOperation(
        (db) => db.rawQuery('PRAGMA foreign_key_check'),
      ),
      isEmpty,
    );
  });

  // ==========================================
  // ROLLBACK AFTER LEDGER INSERTION
  // ==========================================

  test(
    'rollback after ledger insertion when a subsequent operation fails',
    () async {
      // A subsequent application-level failure rolls the ledger write back.
      await expectLater(
        insertInCallerTransaction(
          _draft('tx-1', amount: 900),
          afterInsert: (_) async {
            throw StateError('simulated failure after the ledger write');
          },
        ),
        throwsStateError,
      );
      expect(await rows(), isEmpty);

      // A subsequent database-level failure (schema CHECK on a second write)
      // rolls the first write back too: one transaction, one commit.
      await expectLater(
        insertInCallerTransaction(
          _draft('tx-2', amount: 800),
          afterInsert: (txn) => txn.insert(_table, {
            ..._ledgerMap(
              id: 'bad-row',
              accountId: 'cash',
              type: 'expense',
              amount: 0,
              categoryId: 'expense',
            ),
          }),
        ),
        throwsA(isA<sqflite.DatabaseException>()),
      );
      expect(await rows(), isEmpty);

      // The database remains usable and consistent after the rollbacks.
      final survivor = await insertInCallerTransaction(
        _draft('tx-3', amount: 700),
      );

      expect(survivor.id, 'tx-3');
      expect(await rows(), hasLength(1));
      expect(
        await service.runOperation(
          (db) => db.rawQuery('PRAGMA foreign_key_check'),
        ),
        isEmpty,
      );
    },
  );

  // ==========================================
  // VALIDATION WITHOUT PARTIAL WRITES
  // ==========================================

  test(
    'validation failures write nothing and roll back same-transaction writes',
    () async {
      // Pre-committed row for the duplicate case.
      await repository.createTransaction(_draft('existing', amount: 100));

      final cases = <(FinanceTransaction, FinanceTransactionIssue)>[
        (_draft('existing', amount: 200), FinanceTransactionIssue.duplicate),
        (
          _draft('no-account', account: 'missing'),
          FinanceTransactionIssue.accountMissing,
        ),
        (
          _draft('archived-account', account: 'archived'),
          FinanceTransactionIssue.accountArchived,
        ),
        (
          _draft('no-category', category: 'missing'),
          FinanceTransactionIssue.categoryMissing,
        ),
        (
          _draft('archived-category', category: 'archived-expense'),
          FinanceTransactionIssue.categoryArchived,
        ),
        (
          _draft('wrong-type-category', category: 'income'),
          FinanceTransactionIssue.categoryTypeMismatch,
        ),
        (
          _draft('before-opening', account: 'later'),
          FinanceTransactionIssue.beforeOpeningDate,
        ),
        (
          _draft('future-date', date: DateTime(2026, 4, 20, 12)),
          FinanceTransactionIssue.futureDate,
        ),
      ];

      for (final (draft, issue) in cases) {
        await expectLater(insertInCallerTransaction(draft), _issue(issue));
        expect(
          await rows(),
          hasLength(1),
          reason: 'partial write leaked for ${draft.id}',
        );
      }

      // A refund draft is rejected as unsupported through the extracted path,
      // with the same issue code the public createTransaction guard raises,
      // and writes nothing. (No public refund creation path exists yet; see
      // the sub-step 3 finding in the development log.)
      final original = await repository.createTransaction(
        _draft('refund-original', amount: 500),
      );

      await expectLater(
        insertInCallerTransaction(
          FinanceTransaction(
            id: 'refund',
            accountId: original.accountId,
            categoryId: original.categoryId,
            referenceTransactionId: original.id,
            type: FinanceTransactionType.expenseRefund,
            amountPaise: 500,
            transactionDate: _date,
            createdAt: _opening,
            updatedAt: _opening,
          ),
        ),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
      expect(await rows(), hasLength(2));

      // A duplicate inside the same transaction rolls back the earlier write
      // of that transaction as well.
      await expectLater(
        service.runOperation(
          (db) => db.transaction((txn) async {
            await repository.insertInTransaction(
              txn,
              _draft('same-tx', amount: 300),
            );
            await repository.insertInTransaction(
              txn,
              _draft('same-tx', amount: 400),
            );
          }),
        ),
        _issue(FinanceTransactionIssue.duplicate),
      );
      expect(await rows(), hasLength(2));
    },
  );

  // ==========================================
  // CONCURRENT TRANSACTION OPERATIONS
  // ==========================================

  test('concurrent caller transactions serialize and both commit', () async {
    final results = await Future.wait([
      insertInCallerTransaction(_draft('conc-1', account: 'cash', amount: 100)),
      insertInCallerTransaction(_draft('conc-2', account: 'bank', amount: 200)),
    ]);

    expect(results.map((saved) => saved.id), containsAll(['conc-1', 'conc-2']));
    expect(
      (await rows()).map((row) => row['id']),
      containsAll(['conc-1', 'conc-2']),
    );

    // Duplicate-ID race: serialized writers mean exactly one commits and
    // the other is rejected by the duplicate guard.
    final raced = await Future.wait([
      insertInCallerTransaction(
        _draft('race', amount: 50),
      ).then((saved) => 'saved', onError: (_) => 'duplicate'),
      insertInCallerTransaction(
        _draft('race', amount: 50),
      ).then((saved) => 'saved', onError: (_) => 'duplicate'),
    ]);

    expect(raced.where((outcome) => outcome == 'saved'), hasLength(1));
    expect(raced.where((outcome) => outcome == 'duplicate'), hasLength(1));
    expect((await rows()).where((row) => row['id'] == 'race'), hasLength(1));

    // A concurrent rollback leaves the committed racer untouched.
    final outcomes = await Future.wait([
      insertInCallerTransaction(
        _draft('keep', amount: 60),
      ).then((saved) => 'committed', onError: (_) => 'failed'),
      insertInCallerTransaction(
        _draft('discard', amount: 70),
        afterInsert: (_) async {
          throw StateError('rollback the second racer');
        },
      ).then((saved) => 'committed', onError: (_) => 'failed'),
    ]);

    expect(outcomes, containsAll(['committed', 'failed']));
    final ids = (await rows()).map((row) => row['id']).toList();

    expect(ids, contains('keep'));
    expect(ids, isNot(contains('discard')));
  });

  // ==========================================
  // PUBLIC API PARITY (BEHAVIOR PRESERVATION)
  // ==========================================

  test(
    'public createTransaction recording is unchanged and matches the extracted path',
    () async {
      final template = _draft(
        'parity',
        account: 'cash',
        type: FinanceTransactionType.expense,
        amount: 1234,
        note: 'parity',
      );
      final viaPublic = await repository.createTransaction(template);

      final viaComposition = await insertInCallerTransaction(
        FinanceTransaction(
          id: 'parity-2',
          accountId: template.accountId,
          categoryId: template.categoryId,
          type: template.type,
          amountPaise: template.amountPaise,
          transactionDate: template.transactionDate,
          createdAt: template.createdAt,
          updatedAt: template.updatedAt,
          note: template.note,
        ),
      );

      // Byte-identical row shape modulo the draft ID.
      expect(viaComposition.toMap(), {...viaPublic.toMap(), 'id': 'parity-2'});

      // The public guards still fire in the same positions, before any write.
      await expectLater(
        repository.createTransaction(template),
        _issue(FinanceTransactionIssue.duplicate),
      );
      await expectLater(
        repository.createTransaction(
          FinanceTransaction(
            id: 'refund-public',
            accountId: 'cash',
            categoryId: 'expense',
            referenceTransactionId: 'nonexistent',
            type: FinanceTransactionType.expenseRefund,
            amountPaise: 100,
            transactionDate: _date,
            createdAt: _opening,
            updatedAt: _opening,
          ),
        ),
        _issue(FinanceTransactionIssue.unsupportedType),
      );
      await expectLater(
        repository.createTransaction(
          FinanceTransaction(
            id: 'trashed',
            accountId: 'cash',
            categoryId: 'expense',
            type: FinanceTransactionType.expense,
            amountPaise: 100,
            transactionDate: _date,
            createdAt: _opening,
            updatedAt: _opening,
            deletedAt: _opening,
          ),
        ),
        _issue(FinanceTransactionIssue.deleted),
      );
      expect(await rows(), hasLength(2));
    },
  );

  // ==========================================
  // ALL SIX LEDGER TYPES
  // ==========================================

  test(
    'all six ledger types persist through the composition pattern',
    () async {
      // Ordinary types through the extracted insertion path.
      await insertInCallerTransaction(
        _draft(
          'c-income',
          account: 'cash',
          category: 'income',
          type: FinanceTransactionType.income,
          amount: 40000,
        ),
      );
      await insertInCallerTransaction(
        _draft('c-expense', account: 'cash', amount: 15000),
      );

      // Transfer through the public transfer path: createTransfer owns its
      // own transaction, and the non-reentrant lock forbids composing it
      // inside a caller transaction.
      final transfer = await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 10000,
          transactionDate: _date,
        ),
      );

      // Refund, reversal and adjustment: raw fixtures carry them through
      // the schema constraints inside the caller transaction (the 3A
      // createRefund/createReversal paths are covered by their own suite;
      // this test pins the composition pattern for all six ledger types).
      await service.runOperation(
        (db) => db.transaction((txn) async {
          await txn.insert(
            _table,
            _ledgerMap(
              id: 'c-refund',
              accountId: 'corrections',
              type: 'expenseRefund',
              amount: 5000,
              categoryId: 'expense',
              referenceTransactionId: 'c-expense',
            ),
          );
          await txn.insert(
            _table,
            _ledgerMap(
              id: 'c-reversal',
              accountId: 'corrections',
              type: 'incomeReversal',
              amount: 8000,
              categoryId: 'income',
              referenceTransactionId: 'c-income',
            ),
          );
          await txn.insert(
            _table,
            _ledgerMap(
              id: 'c-adjustment',
              accountId: 'corrections',
              type: 'balanceAdjustment',
              amount: 2000,
              adjustmentDirection: 'increase',
            ),
          );
        }),
      );

      final all = await rows();

      expect(all, hasLength(6));
      expect(
        all.map((row) => row['id']),
        containsAll([
          'c-income',
          'c-expense',
          transfer.id,
          'c-refund',
          'c-reversal',
          'c-adjustment',
        ]),
      );
      expect(
        await service.runOperation(
          (db) => db.rawQuery('PRAGMA foreign_key_check'),
        ),
        isEmpty,
      );

      // Correction-aware summary (sub-step 3C, proposal section 18): the
      // refund and reversal net into their event-period totals; the
      // adjustment stays excluded (fail-closed, unchanged).
      expect(await repository.getSummary(), (
        incomePaise: 32000,
        expensePaise: 10000,
      ));
      expect(await repository.hasHistoricalDependents('c-expense'), isTrue);
      expect(await repository.hasHistoricalDependents('c-income'), isTrue);
    },
  );

  // ==========================================
  // REFUND AND REVERSAL REFERENCE INTEGRITY
  // ==========================================

  test('refund and reversal reference integrity is enforced', () async {
    // A missing reference is rejected by the schema CHECK; the transaction
    // that carried it rolls back completely.
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => txn.insert(
            _table,
            _ledgerMap(
              id: 'no-ref',
              accountId: 'corrections',
              type: 'expenseRefund',
              amount: 100,
              categoryId: 'expense',
            ),
          ),
        ),
      ),
      throwsA(isA<sqflite.DatabaseException>()),
    );
    expect(await rows(), isEmpty);

    // A reference to a missing original fails the foreign key.
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => txn.insert(
            _table,
            _ledgerMap(
              id: 'ghost-ref',
              accountId: 'corrections',
              type: 'expenseRefund',
              amount: 100,
              categoryId: 'expense',
              referenceTransactionId: 'missing',
            ),
          ),
        ),
      ),
      throwsA(isA<sqflite.DatabaseException>()),
    );
    expect(await rows(), isEmpty);

    // Self-reference is rejected.
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => txn.insert(
            _table,
            _ledgerMap(
              id: 'self-ref',
              accountId: 'corrections',
              type: 'expenseRefund',
              amount: 100,
              categoryId: 'expense',
              referenceTransactionId: 'self-ref',
            ),
          ),
        ),
      ),
      throwsA(isA<sqflite.DatabaseException>()),
    );
    expect(await rows(), isEmpty);

    // A valid refund/reversal chain commits in one caller transaction,
    // including a same-transaction foreign key: the refund references an
    // original inserted by the extracted path in the very same transaction.
    final originalExpense = await insertInCallerTransaction(
      _draft('o-expense', account: 'corrections', amount: 9000),
    );
    final originalIncome = await insertInCallerTransaction(
      _draft(
        'o-income',
        account: 'corrections',
        category: 'income',
        type: FinanceTransactionType.income,
        amount: 7000,
      ),
    );

    await service.runOperation(
      (db) => db.transaction((txn) async {
        await txn.insert(
          _table,
          _ledgerMap(
            id: 'chain-refund',
            accountId: 'corrections',
            type: 'expenseRefund',
            amount: 9000,
            categoryId: 'expense',
            referenceTransactionId: originalExpense.id,
          ),
        );
        await txn.insert(
          _table,
          _ledgerMap(
            id: 'chain-reversal',
            accountId: 'corrections',
            type: 'incomeReversal',
            amount: 7000,
            categoryId: 'income',
            referenceTransactionId: originalIncome.id,
          ),
        );
        await repository.insertInTransaction(
          txn,
          _draft('chain-new', account: 'corrections', amount: 300),
        );
        await txn.insert(
          _table,
          _ledgerMap(
            id: 'chain-refund2',
            accountId: 'corrections',
            type: 'expenseRefund',
            amount: 300,
            categoryId: 'expense',
            referenceTransactionId: 'chain-new',
          ),
        );
      }),
    );

    expect(await repository.hasHistoricalDependents('o-expense'), isTrue);
    expect(await repository.hasHistoricalDependents('o-income'), isTrue);
    expect(await repository.hasHistoricalDependents('chain-new'), isTrue);

    // The referenced originals cannot be deleted: integrity preserved.
    await expectLater(
      repository.deleteTransaction(
        'o-expense',
        expectedUpdatedAt: originalExpense.updatedAt,
      ),
      _issue(FinanceTransactionIssue.referenced),
    );
    expect(
      (await rows()).where((row) => row['id'] == 'o-expense'),
      hasLength(1),
    );

    // An adjustment without a direction is rejected by the schema CHECK.
    await expectLater(
      service.runOperation(
        (db) => db.transaction(
          (txn) => txn.insert(
            _table,
            _ledgerMap(
              id: 'no-direction',
              accountId: 'corrections',
              type: 'balanceAdjustment',
              amount: 500,
            ),
          ),
        ),
      ),
      throwsA(isA<sqflite.DatabaseException>()),
    );
    expect(await rows(), hasLength(6));
  });

  // ==========================================
  // TRANSFER AND BALANCE INTEGRITY
  // ==========================================

  test(
    'transfer and account balances remain consistent inside caller transactions',
    () async {
      // cash opens at 100000, bank at 50000 (seed fixtures).
      await repository.createTransfer(
        repository.newTransferDraft(
          fromAccountId: 'cash',
          toAccountId: 'bank',
          amountPaise: 10000,
          transactionDate: _date,
        ),
      );

      await service.runOperation(
        (db) => db.transaction((txn) async {
          // The ordinary insertion and the ledger snapshot agree inside one
          // transaction: the established readLedgerBalance composition.
          await repository.insertInTransaction(
            txn,
            _draft(
              'balance-income',
              account: 'bank',
              category: 'income',
              type: FinanceTransactionType.income,
              amount: 5000,
            ),
          );
          final bankAccount = (await txn.query(
            FinanceSchema.accountsTable,
            where: 'id = ?',
            whereArgs: ['bank'],
          )).single;
          final cashAccount = (await txn.query(
            FinanceSchema.accountsTable,
            where: 'id = ?',
            whereArgs: ['cash'],
          )).single;

          // 50000 opening + 10000 transfer in + 5000 income.
          expect(
            await FinanceTransactionRepository.readLedgerBalance(
              txn,
              'bank',
              bankAccount,
            ),
            65000,
          );
          // 100000 opening - 10000 transfer out.
          expect(
            await FinanceTransactionRepository.readLedgerBalance(
              txn,
              'cash',
              cashAccount,
            ),
            90000,
          );
        }),
      );

      await service.runOperation(
        (db) => db.transaction((txn) async {
          await repository.insertInTransaction(
            txn,
            _draft('balance-expense', account: 'cash', amount: 2000),
          );
          final cashAccount = (await txn.query(
            FinanceSchema.accountsTable,
            where: 'id = ?',
            whereArgs: ['cash'],
          )).single;

          expect(
            await FinanceTransactionRepository.readLedgerBalance(
              txn,
              'cash',
              cashAccount,
            ),
            88000,
          );
        }),
      );

      // Committed state matches the in-transaction snapshots.
      expect(await repository.getAccountBalancePaise('bank'), 65000);
      expect(await repository.getAccountBalancePaise('cash'), 88000);
      expect(await repository.getSummary(), (
        incomePaise: 5000,
        expensePaise: 2000,
      ));
    },
  );

  // ==========================================
  // SESSION CLOSURE DURING TRANSACTION OPERATIONS
  // ==========================================

  test(
    'session closure drains an in-flight caller transaction and rejects new work',
    () async {
      final entered = Completer<void>();
      final release = Completer<void>();

      // Hold a caller transaction open after the ledger write (the
      // established holdSqlite stall pattern, at the data layer).
      final accepted = service.runOperation(
        (db) => db.transaction((txn) async {
          final saved = await repository.insertInTransaction(
            txn,
            _draft('drain-tx', account: 'cash', amount: 3210),
          );
          entered.complete();
          await release.future;
          return saved;
        }),
      );
      await entered.future;

      // Close is accepted while the transaction is still open; it must wait
      // for the accepted operation instead of cutting underneath it.
      final closing = service.close();
      var closed = false;
      closing.then((_) => closed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
        closed,
        isFalse,
        reason: 'close must drain the accepted transaction first',
      );

      // New operations are rejected once closure has begun.
      await expectLater(service.runOperation((db) async {}), throwsStateError);
      await expectLater(service.database, throwsStateError);

      release.complete();
      final saved = await accepted;
      await closing;

      expect(closed, isTrue);
      expect(saved.id, 'drain-tx');

      // The accepted transaction committed safely and the data survives.
      final reopened = DatabaseService.forUser('composition-test');

      addTearDown(reopened.close);
      expect(
        await reopened.runOperation(
          (db) => db.query(_table, where: 'id = ?', whereArgs: ['drain-tx']),
        ),
        hasLength(1),
      );
      expect(await reopened.runOperation((db) => db.getVersion()), 12);
    },
  );

  // ==========================================
  // NO NESTED-TRANSACTION DEADLOCK
  // ==========================================

  test(
    'composition pattern completes without nested-transaction deadlock',
    () async {
      // sqflite's database lock is non-reentrant (approved proposal section
      // 2.2 fact 2): a nested db.transaction, or a repository method that
      // owns its own transaction such as createTransaction, called inside a
      // held transaction would deadlock. The extraction exists precisely to
      // avoid that; this timeout-guarded composition is the regression guard.
      final saved = await service
          .runOperation(
            (db) => db.transaction(
              (txn) => repository.insertInTransaction(
                txn,
                _draft('nolock-1', account: 'cash', amount: 111),
              ),
            ),
          )
          .timeout(const Duration(seconds: 10));

      expect(saved.id, 'nolock-1');

      // Sequential compositions plus an in-transaction snapshot complete
      // promptly as well.
      await service
          .runOperation(
            (db) => db.transaction((txn) async {
              await repository.insertInTransaction(
                txn,
                _draft('nolock-2', account: 'cash', amount: 222),
              );
              final account = (await txn.query(
                FinanceSchema.accountsTable,
                where: 'id = ?',
                whereArgs: ['cash'],
              )).single;

              expect(
                await FinanceTransactionRepository.readLedgerBalance(
                  txn,
                  'cash',
                  account,
                ),
                greaterThan(0),
              );
            }),
          )
          .timeout(const Duration(seconds: 10));

      expect(
        (await rows()).map((row) => row['id']),
        containsAll(['nolock-1', 'nolock-2']),
      );
    },
  );

  // ==========================================
  // PER-USER ISOLATION
  // ==========================================

  test('per-user isolation is preserved through caller transactions', () async {
    final other = DatabaseService.forUser('composition-other');

    addTearDown(other.close);
    await other.runOperation((db) async {
      await db.insert(
        FinanceSchema.accountsTable,
        FinanceAccount(
          id: 'cash',
          name: 'cash',
          type: FinanceAccountType.cash,
          openingBalancePaise: 0,
          openingBalanceDate: _opening,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
      await db.insert(
        FinanceSchema.categoriesTable,
        FinanceCategory(
          id: 'expense',
          name: 'expense',
          type: FinanceCategoryType.expense,
          createdAt: _opening,
          updatedAt: _opening,
        ).toMap(),
      );
    });

    final otherRepository = FinanceTransactionRepository(
      databaseService: other,
      clock: () => _now,
    );
    final savedOther = await other.runOperation(
      (db) => db.transaction(
        (txn) => otherRepository.insertInTransaction(
          txn,
          _draft('other-user-tx', account: 'cash', amount: 555),
        ),
      ),
    );
    final savedMine = await insertInCallerTransaction(
      _draft('my-user-tx', account: 'cash', amount: 666),
    );

    expect(savedOther.id, 'other-user-tx');
    expect(savedMine.id, 'my-user-tx');

    // Each database sees only its own rows.
    expect((await rows()).map((row) => row['id']), ['my-user-tx']);
    expect(
      await other.runOperation((db) => db.query(_table, columns: ['id'])),
      [
        {'id': 'other-user-tx'},
      ],
    );
  });
}
