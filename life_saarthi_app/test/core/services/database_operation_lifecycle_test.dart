import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory directory;
  late DatabaseService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'life_saarthi_operation_lifecycle_',
    );

    await databaseFactoryFfi.setDatabasesPath(directory.path);

    service = DatabaseService.forUser('lifecycle-user');
  });

  tearDown(() async {
    try {
      await service.close();
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('01: operation returns its result', () async {
    final version = await service.runOperation((db) => db.getVersion());

    expect(version, 10);
  });

  test('02: closed session rejects new operations', () async {
    await service.close();

    var executed = false;

    await expectLater(
      service.runOperation((db) async {
        executed = true;
      }),
      throwsStateError,
    );

    expect(executed, isFalse);
  });

  test('03: close waits for an accepted operation', () async {
    final entered = Completer<void>();
    final release = Completer<void>();

    final operation = service.runOperation((db) async {
      entered.complete();

      await release.future;

      return db.getVersion();
    });

    await entered.future;

    var closed = false;

    final closing = service.close().then((_) {
      closed = true;
    });

    try {
      await expectLater(
        service.runOperation((db) => db.getVersion()),
        throwsStateError,
      );

      expect(closed, isFalse);
    } finally {
      release.complete();
    }

    expect(await operation, 10);

    await closing;

    expect(closed, isTrue);
  });

  test('04: failed operation releases close waiter', () async {
    final entered = Completer<void>();
    final release = Completer<void>();

    final operation = service.runOperation<void>((db) async {
      entered.complete();

      await release.future;

      throw StateError('Expected test failure');
    });

    final rejection = expectLater(operation, throwsStateError);

    await entered.future;

    final closing = service.close();

    release.complete();

    await rejection;
    await closing;

    await expectLater(
      service.runOperation((db) => db.getVersion()),
      throwsStateError,
    );
  });

  test('05: close waits for multiple accepted operations', () async {
    final enteredA = Completer<void>();
    final enteredB = Completer<void>();

    final releaseA = Completer<void>();
    final releaseB = Completer<void>();

    final first = service.runOperation((db) async {
      enteredA.complete();

      await releaseA.future;

      return db.getVersion();
    });

    final second = service.runOperation((db) async {
      enteredB.complete();

      await releaseB.future;

      return db.getVersion();
    });

    await Future.wait([enteredA.future, enteredB.future]);

    var closed = false;

    final closing = service.close().then((_) {
      closed = true;
    });

    try {
      releaseA.complete();

      expect(await first, 10);

      expect(closed, isFalse);
    } finally {
      releaseB.complete();
    }

    expect(await second, 10);

    await closing;

    expect(closed, isTrue);
  });

  test('06: accepted operation commits before database closes', () async {
    final entered = Completer<void>();
    final release = Completer<void>();

    final operation = service.runOperation(
      (db) => db.transaction((txn) async {
        await txn.insert('finance_accounts', {
          'id': 'account-a',
          'name': 'Test Cash',
          'account_type': 'cash',
          'opening_balance_paise': 50000,
          'opening_balance_date': '2026-12-07',
          'created_at_ms': 0,
          'updated_at_ms': 0,
        });

        entered.complete();

        await release.future;
      }),
    );

    await entered.future;

    final closing = service.close();

    release.complete();

    await operation;
    await closing;

    final reopened = DatabaseService.forUser('lifecycle-user');

    try {
      final rows = await reopened.runOperation(
        (db) => db.query('finance_accounts'),
      );

      expect(rows, hasLength(1));
      expect(rows.single['id'], 'account-a');
      expect(rows.single['opening_balance_paise'], 50000);
    } finally {
      await reopened.close();
    }
  });
}
