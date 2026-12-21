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

// AT-06 sub-step 3 Phase 3B (D12, approved proposal section 8.1):
// composition tests for the behavior-preserving insertTransferInTransaction
// extraction. The public createTransfer API and every validation must be
// unchanged; these tests prove the extracted path commits, rolls back,
// validates, serializes and drains exactly like the owning-transaction path
// it came from — and that a review recording can commit atomically with a
// transfer inside one caller-owned transaction. Isolated host test
// databases only; no schema changes, no ingestion code.

final _date = DateTime(2026, 4, 12, 12);
final _opening = DateTime.utc(2026, 4, 12);
final _now = DateTime.utc(2026, 4, 13, 8, 2, 3, 456);

const _table = FinanceSchema.transactionsTable;

FinanceTransaction _transfer(
  String id, {
  String account = 'cash',
  String destination = 'bank',
  int amount = 125,
  DateTime? date,
  String? note,
}) => FinanceTransaction(
  id: id,
  accountId: account,
  destinationAccountId: destination,
  amountPaise: amount,
  type: FinanceTransactionType.transfer,
  transactionDate: date ?? _date,
  createdAt: _opening,
  updatedAt: _opening,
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

  Future<void> seed() => service.runOperation((db) async {
    for (final spec in [
      ('cash', 100000, false, _opening),
      ('bank', 50000, false, _opening),
      ('archived', 0, true, _opening),
      ('later', 0, false, _opening.add(const Duration(days: 1))),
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
    for (final id in ['income', 'expense']) {
      await db.insert(
        FinanceSchema.categoriesTable,
        FinanceCategory(
          id: id,
          name: id,
          type: id == 'income'
              ? FinanceCategoryType.income
              : FinanceCategoryType.expense,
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
  Future<FinanceTransaction> insertTransferInCallerTransaction(
    FinanceTransaction draft, {
    Future<void> Function(sqflite.Transaction txn)? afterInsert,
  }) => service.runOperation(
    (db) => db.transaction((txn) async {
      final saved = await repository.insertTransferInTransaction(txn, draft);
      if (afterInsert != null) await afterInsert(txn);
      return saved;
    }),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_transfer_composition_',
    );
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    service = DatabaseService.forUser('transfer-composition-test');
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

  test('caller-owned transaction commits the inserted transfer', () async {
    final saved = await insertTransferInCallerTransaction(
      _transfer('tx-1', amount: 2500, note: 'composed'),
    );

    expect(saved.id, 'tx-1');
    expect(saved.type, FinanceTransactionType.transfer);
    expect(saved.destinationAccountId, 'bank');
    expect(saved.createdAt, _now);
    expect(saved.updatedAt, _now);
    expect((await rows()).single, saved.toMap());
    expect((await repository.getTransferById('tx-1'))?.toMap(), saved.toMap());
    expect(await service.runOperation((db) => db.getVersion()), 12);
    expect(
      await service.runOperation(
        (db) => db.rawQuery('PRAGMA foreign_key_check'),
      ),
      isEmpty,
    );
  });

  test('caller-owned transaction moves both account balances', () async {
    await insertTransferInCallerTransaction(_transfer('tx-1', amount: 30000));

    expect(await repository.getAccountBalancePaise('cash'), 70000);
    expect(await repository.getAccountBalancePaise('bank'), 80000);
  });

  // ==========================================
  // ROLLBACK AFTER LEDGER INSERTION
  // ==========================================

  test(
    'rollback after ledger insertion when a subsequent operation fails',
    () async {
      // A subsequent application-level failure rolls the ledger write back.
      await expectLater(
        insertTransferInCallerTransaction(
          _transfer('tx-1', amount: 900),
          afterInsert: (_) async {
            throw StateError('simulated failure after the ledger write');
          },
        ),
        throwsStateError,
      );
      expect(await rows(), isEmpty);
      expect(await repository.getAccountBalancePaise('cash'), 100000);
      expect(await repository.getAccountBalancePaise('bank'), 50000);

      // The same ID is reusable after the rollback.
      final saved = await insertTransferInCallerTransaction(
        _transfer('tx-1', amount: 900),
      );
      expect((await rows()).single['id'], saved.id);
    },
  );

  // ==========================================
  // PUBLIC API UNCHANGED (createTransfer)
  // ==========================================

  test('createTransfer commits through the extracted path', () async {
    final saved = await repository.createTransfer(
      _transfer('tx-1', amount: 4000),
    );

    expect(saved.id, 'tx-1');
    expect((await rows()).single, saved.toMap());
    expect(await repository.getAccountBalancePaise('cash'), 96000);
    expect(await repository.getAccountBalancePaise('bank'), 54000);
  });

  test('createTransfer resolves an identical duplicate command', () async {
    final draft = _transfer('tx-1', amount: 4000, note: 'retry-safe');
    final first = await repository.createTransfer(draft);

    // Same stored payload: the committed row is returned, no second row.
    final retry = await repository.createTransfer(draft);

    expect(retry.id, first.id);
    expect(retry.toMap(), first.toMap());
    expect(await rows(), hasLength(1));
  });

  test('createTransfer rejects a conflicting duplicate payload', () async {
    await repository.createTransfer(_transfer('tx-1', amount: 4000));

    await expectLater(
      repository.createTransfer(_transfer('tx-1', amount: 4001)),
      _issue(FinanceTransactionIssue.duplicate),
    );
    expect(await rows(), hasLength(1));
  });

  test('createTransfer rejects non-transfer drafts', () async {
    await expectLater(
      repository.createTransfer(
        FinanceTransaction(
          id: 'tx-1',
          accountId: 'cash',
          categoryId: 'expense',
          type: FinanceTransactionType.expense,
          amountPaise: 100,
          transactionDate: _date,
          createdAt: _opening,
          updatedAt: _opening,
        ),
      ),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    expect(await rows(), isEmpty);
  });

  // ==========================================
  // EXTRACTION-PATH VALIDATION PARITY
  // ==========================================

  test('insertTransferInTransaction rejects non-transfer drafts', () async {
    await expectLater(
      insertTransferInCallerTransaction(
        FinanceTransaction(
          id: 'tx-1',
          accountId: 'cash',
          categoryId: 'expense',
          type: FinanceTransactionType.expense,
          amountPaise: 100,
          transactionDate: _date,
          createdAt: _opening,
          updatedAt: _opening,
        ),
      ),
      _issue(FinanceTransactionIssue.unsupportedType),
    );
    expect(await rows(), isEmpty);
  });

  test('insertTransferInTransaction resolves identical retries and rejects '
      'conflicts inside the caller transaction', () async {
    final draft = _transfer('tx-1', amount: 700);
    await insertTransferInCallerTransaction(draft);

    // Identical payload: the committed row is returned unchanged.
    final retry = await insertTransferInCallerTransaction(draft);
    expect(retry.id, 'tx-1');
    expect(await rows(), hasLength(1));

    // Conflicting payload: duplicate error propagates to the caller's
    // transaction and nothing new is written.
    await expectLater(
      insertTransferInCallerTransaction(_transfer('tx-1', amount: 701)),
      _issue(FinanceTransactionIssue.duplicate),
    );
    expect(await rows(), hasLength(1));
  });

  test('insertTransferInTransaction validates both accounts', () async {
    await expectLater(
      insertTransferInCallerTransaction(
        _transfer('tx-1', destination: 'ghost'),
      ),
      _issue(FinanceTransactionIssue.accountMissing),
    );
    await expectLater(
      insertTransferInCallerTransaction(_transfer('tx-1', account: 'ghost')),
      _issue(FinanceTransactionIssue.accountMissing),
    );
    await expectLater(
      insertTransferInCallerTransaction(
        _transfer('tx-1', destination: 'archived'),
      ),
      _issue(FinanceTransactionIssue.accountArchived),
    );
    expect(await rows(), isEmpty);
  });

  test('insertTransferInTransaction enforces the opening-date rule', () async {
    // The destination account opens a day after the transfer date.
    await expectLater(
      insertTransferInCallerTransaction(
        _transfer('tx-1', destination: 'later'),
      ),
      _issue(FinanceTransactionIssue.beforeOpeningDate),
    );
    expect(await rows(), isEmpty);
  });

  test('insertTransferInTransaction rejects future-dated transfers', () async {
    await expectLater(
      insertTransferInCallerTransaction(
        _transfer('tx-1', date: DateTime(2026, 4, 14, 9)),
      ),
      _issue(FinanceTransactionIssue.futureDate),
    );
    expect(await rows(), isEmpty);
  });

  // ==========================================
  // SERIALIZATION
  // ==========================================

  test('concurrent transfers on one instance serialize without loss', () async {
    final results = await Future.wait([
      repository.createTransfer(_transfer('tx-1', amount: 1000)),
      repository.createTransfer(_transfer('tx-2', amount: 2000)),
    ]);

    expect(results.map((saved) => saved.id), containsAll(['tx-1', 'tx-2']));
    expect(await rows(), hasLength(2));
    expect(await repository.getAccountBalancePaise('cash'), 97000);
    expect(await repository.getAccountBalancePaise('bank'), 53000);
  });
}
