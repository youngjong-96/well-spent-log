import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/services/auto_backup_policy.dart';
import 'package:well_spent_log/src/data/services/backup_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';

import '../support/fake_backup_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('AutoBackupPolicy', () {
    for (final (month, day) in [
      (1, 31),
      (2, 28),
      (3, 31),
      (4, 30),
      (5, 31),
      (6, 30),
      (7, 31),
      (8, 31),
      (9, 30),
      (10, 31),
      (11, 30),
      (12, 31),
    ]) {
      test('2026 month $month uses day $day', () {
        final key = AutoBackupPolicy.monthKey(DateTime(2026, month));
        final previous = AutoBackupPolicy.monthKey(DateTime(2026, month - 1));
        expect(
          AutoBackupPolicy.shouldRunNow(
            DateTime(2026, month, day - 1),
            previous,
            true,
          ),
          isNull,
        );
        expect(
          AutoBackupPolicy.shouldRunNow(
            DateTime(2026, month, day),
            previous,
            true,
          ),
          key,
        );
        expect(
          AutoBackupPolicy.shouldRunNow(DateTime(2026, month, day), key, true),
          isNull,
        );
      });
    }

    test(
      'handles leap years, catch-up, December rollover and disabled backup',
      () {
        final run = AutoBackupPolicy.shouldRunNow;
        expect(run(DateTime(2027, 2, 28), '2027-01', true), '2027-02');
        expect(run(DateTime(2028, 2, 28), '2028-01', true), isNull);
        expect(run(DateTime(2028, 2, 29), '2028-01', true), '2028-02');
        expect(run(DateTime(2026, 12, 31), '2026-11', true), '2026-12');
        expect(run(DateTime(2027, 1, 1), '2026-11', true), '2026-12');
        expect(run(DateTime(2027, 1, 15), '2026-12', true), isNull);
        expect(run(DateTime(2027, 1, 31), null, false), isNull);
      },
    );
  });

  late DateTime now;
  late AppDatabase database;
  late Directory temp;
  late SettingsStore settings;
  late BackupService service;
  late FakeBackupFileStore store;
  late List<String> messages;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 31, 14, 35);
    temp = await Directory.systemTemp.createTemp('backup_automation_');
    addTearDown(() => temp.delete(recursive: true));
    database = AppDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    settings = SettingsStore();
    store = FakeBackupFileStore();
    messages = [];
    service = BackupService(
      database,
      fileStore: store,
      clock: () => now,
      exportDirectory: temp,
      settings: settings,
      logMessage: messages.add,
    );
  });

  Future<void> seedRefund() async {
    final db = await database.database;
    final timestamp = now.toIso8601String();
    final common = {
      'category_id': (await db.query('categories')).first['id'],
      'payment_method_id': (await db.query('payment_methods')).first['id'],
      'occurred_at': timestamp,
      'created_at': timestamp,
      'updated_at': timestamp,
    };
    await db.insert('transactions', {
      ...common,
      'id': 1,
      'type': 'expense',
      'amount': 5000,
    });
    await db.insert('transactions', {
      ...common,
      'id': 2,
      'type': 'refund',
      'amount': 1000,
      'refunded_expense_id': 1,
    });
  }

  test(
    'auto backup round-trips a refund after its original is trashed',
    () async {
      await seedRefund();
      final db = await database.database;
      await db.update('transactions', {
        'deleted_at': now.toIso8601String(),
      }, where: 'id = 1');
      await service.runAutoBackup();
      final bytes = store.files.values.single;
      final data = jsonDecode(utf8.decode(bytes)) as Map;
      final refund = (data['transactions'] as List).single as Map;
      expect(refund, containsPair('refunded_expense_id', null));
      await service.restoreJson(bytes);
      final restored = (await db.query('transactions')).single;
      expect(restored['type'], 'refund');
      expect(restored['amount'], 1000);
      expect(restored['refunded_expense_id'], isNull);
    },
  );

  test('restore detaches only dangling refund links in older JSON', () async {
    await seedRefund();
    final file = await service.createJsonBackup();
    final data = jsonDecode(await file.readAsString()) as Map;
    final rows = data['transactions'] as List;
    final refund = rows.singleWhere((row) => row['type'] == 'refund') as Map;
    rows.insert(0, {...refund, 'id': 3, 'refunded_expense_id': 999});
    await service.restoreJson(utf8.encode(jsonEncode(data)));
    final db = await database.database;
    final refunds = await db.query(
      'transactions',
      where: "type = 'refund'",
      orderBy: 'id',
    );
    expect(refunds.map((row) => row['refunded_expense_id']), [1, null]);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
    'successful auto backups update history, notify once and rotate only auto files',
    () async {
      store.files['복원전_백업_20261231_143500.json'] = Uint8List(0);
      store.files['자동백업_202613.json'] = Uint8List(0);
      store.files['copied_자동백업_202610.json'] = Uint8List(0);
      expect(await service.runAutoBackup(), isTrue);
      expect(await settings.getLastBackupAt(), now);
      expect(await settings.getLastAutoBackupMonthKey(), '2026-12');
      for (final (month, day) in [(1, 31), (2, 28), (3, 31)]) {
        now = DateTime(2027, month, day);
        expect(await service.runAutoBackup(), isFalse);
      }
      expect(await settings.getLastBackupAt(), now);
      expect(await settings.getLastAutoBackupMonthKey(), '2027-03');
      expect(store.deleted, ['자동백업_202612.json']);
      expect(
        store.files.keys,
        unorderedEquals([
          '복원전_백업_20261231_143500.json',
          '자동백업_202613.json',
          'copied_자동백업_202610.json',
          '자동백업_202701.json',
          '자동백업_202702.json',
          '자동백업_202703.json',
        ]),
      );
    },
  );

  test(
    'automatic save failure leaves history untouched and retries next opening',
    () async {
      store.beforeSave = (_, _) async => throw StateError('private test data');
      expect(await service.runAutoBackup(), isFalse);
      expect(await settings.getLastBackupAt(), isNull);
      expect(await settings.getLastAutoBackupMonthKey(), isNull);
      expect(store.files, isEmpty);
      expect(messages, ['Automatic backup failed.']);
      store.beforeSave = null;
      now = DateTime(2027, 1, 1);
      expect(await service.runAutoBackup(), isTrue);
      expect(store.files.keys, ['자동백업_202612.json']);
    },
  );

  test(
    'existing auto backup with a collision suffix prevents a duplicate',
    () async {
      store.files['자동백업_202612 (1).json'] = Uint8List(0);
      await service.runAutoBackup();
      expect(await settings.getLastAutoBackupMonthKey(), '2026-12');
      expect(store.files.keys, ['자동백업_202612 (1).json']);
    },
  );

  Future<List<int>> incomingBackup() async {
    final file = await service.createJsonBackup();
    final incoming =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    (incoming['categories'] as List).first['name'] = 'Restored';
    return utf8.encode(jsonEncode(incoming));
  }

  Future<Object?> categoryName() async =>
      (await (await database.database).query(
        'categories',
        where: 'id = 1',
      )).single['name'];

  test(
    'snapshot reads current data and completes before replacement',
    () async {
      final before = await categoryName();
      await settings.setAutoBackupEnabled(false);
      await settings.setLastAutoBackupMonthKey('2026-11');
      store.beforeSave = (name, bytes) async {
        expect(name, '복원전_백업_20261231_143500.json');
        expect(await categoryName(), before);
        final exported = jsonDecode(utf8.decode(bytes)) as Map;
        expect((exported['categories'] as List).first['name'], before);
      };
      final incoming = await incomingBackup();
      await service.restoreJson(incoming);
      expect(await categoryName(), 'Restored');
      expect(store.files.keys, ['복원전_백업_20261231_143500.json']);
      expect(await settings.getAutoBackupEnabled(), isFalse);
      expect(await settings.getLastAutoBackupMonthKey(), '2026-11');
      expect(await settings.getLastBackupAt(), now);
      store.beforeSave = null;
      await service.restoreJson(incoming);
      expect(store.files.keys, [
        '복원전_백업_20261231_143500.json',
        '복원전_백업_20261231_143500 (1).json',
      ]);
    },
  );

  test(
    'safety rotation runs after save and protects the new file in a timestamp tie',
    () async {
      const base = '복원전_백업_20261231_143500';
      const created = '$base (1).json';
      const auto = '자동백업_202612.json';
      const foreign = '복원전_백업_20200101_000000.json';
      const older = '복원전_백업_20261230_143500.json';
      for (final name in [
        '$base.json',
        '$base (2).json',
        '$base (3).json',
        older,
        auto,
        foreign,
      ]) {
        store.files[name] = Uint8List(0);
      }
      store.foreignFiles.add(foreign);
      store.beforeSafetyList = () {
        expect(store.files[created], isNotEmpty);
        expect(store.deleted, isEmpty);
      };

      final backup = await service.prepareRestore(await incomingBackup());
      expect(await service.restorePrepared(backup), endsWith('/$created'));
      expect(store.deleted, ['$base (2).json', older]);
      expect(
        store.files.keys,
        unorderedEquals([
          '$base.json',
          '$base (3).json',
          created,
          auto,
          foreign,
        ]),
      );
    },
  );

  test('safety cleanup failure still restores data', () async {
    for (var day = 28; day <= 30; day++) {
      store.files['복원전_백업_202612${day}_143500.json'] = Uint8List(0);
    }
    final attempts = <String>[];
    store.beforeSafetyDelete = (id) {
      attempts.add(id);
      throw const FileSystemException('delete failed');
    };

    await service.restoreJson(await incomingBackup());
    expect(await categoryName(), 'Restored');
    expect(attempts, ['복원전_백업_20261228_143500.json']);
    expect(store.files, hasLength(4));
    expect(messages, ['Safety backup cleanup failed.']);
  });

  test(
    'snapshot failure aborts restore without changing current data',
    () async {
      final before = await categoryName();
      var listedForCleanup = false;
      store.beforeSafetyList = () => listedForCleanup = true;
      store.beforeSave = (_, _) async =>
          throw const FileSystemException('disk full');
      await expectLater(
        service.restoreJson(await incomingBackup()),
        throwsA(isA<SafetyBackupException>()),
      );
      expect(await categoryName(), before);
      expect(listedForCleanup, isFalse);
      expect(store.files, isEmpty);
    },
  );

  test(
    'corrupt JSON and invalid database constraints never create a snapshot',
    () async {
      final before = await categoryName();
      await expectLater(
        service.restoreJson(utf8.encode('{')),
        throwsFormatException,
      );
      final incoming = jsonDecode(utf8.decode(await incomingBackup())) as Map;
      (incoming['categories'] as List).add(
        (incoming['categories'] as List).first,
      );
      await expectLater(
        service.restoreJson(utf8.encode(jsonEncode(incoming))),
        throwsA(isA<DatabaseException>()),
      );
      expect(await categoryName(), before);
      expect(store.files, isEmpty);
    },
  );

  test(
    'temp cleanup removes owned exports and leaves fresh and unrelated files',
    () async {
      now = DateTime.now();
      final backup = await service.createJsonBackup();
      final csv = await service.createCsvExport();
      final zip = await service.createCsvZipExport();
      expect((await temp.list().toList()).length, 3);
      final unrelated = await File(
        '${temp.path}/other.json',
      ).writeAsString('{}');
      final stale = now.subtract(const Duration(days: 2));
      await csv.setLastModified(stale);
      await unrelated.setLastModified(stale);
      final outside = await Directory.systemTemp.createTemp('backup_outside_');
      addTearDown(() => outside.delete(recursive: true));
      final outsideFile = await backup.copy(
        '${outside.path}/${backup.uri.pathSegments.last}',
      );
      await service.removeTempExport(outsideFile);
      await service.removeTempExport(backup);
      await service.sweepStaleTempExports();
      expect(await backup.exists(), isFalse);
      expect(await csv.exists(), isFalse);
      expect(await zip.exists(), isTrue);
      expect(await unrelated.exists(), isTrue);
      expect(await outsideFile.exists(), isTrue);
    },
  );
}
