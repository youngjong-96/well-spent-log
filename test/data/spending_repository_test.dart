import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/data/services/backup_service.dart';
import 'package:well_spent_log/src/data/services/notification_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/transaction_draft.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';

import '../support/fake_backup_file_store.dart';

class _Alerts extends NotificationService {
  final thresholds = <int>[];
  bool fail = false;
  bool allowed = true;
  @override
  Future<bool> showBudgetAlert({
    required int id,
    required String categoryName,
    required int threshold,
  }) async {
    if (fail) throw StateError('Notification unavailable');
    if (!allowed) return false;
    thresholds.add(threshold);
    return true;
  }
}

void main() {
  test('CSV protects text fields and keeps signed amounts numeric', () {
    for (final prefix in ['=', '+', '-', '@', '\t', '\r']) {
      for (final space in ['', '  ']) {
        final value = '$space${prefix}1 추가 주문';
        final safe = '"\'$value"';
        expect(
          csvTransactionRow(
            occurredAt: '날짜 미상',
            label: value,
            amount: -12345,
            category: value,
            paymentMethod: value,
            memo: value,
          ),
          '"날짜 미상",$safe,"-12345",$safe,$safe,$safe',
        );
      }
    }
  });

  test('CSV preserves wall time and converts zoned dates to local minutes', () {
    final local = DateTime(2026, 12, 12, 13, 4, 12);
    for (final date in [
      '2026-12-12T13:04:12.000',
      local.toUtc().toIso8601String(),
      local
          .toUtc()
          .add(const Duration(hours: 9))
          .toIso8601String()
          .replaceFirst('Z', '+09:00'),
    ]) {
      expect(
        csvTransactionRow(
          occurredAt: date,
          label: '환불',
          amount: 12345,
          category: '식비',
          paymentMethod: '카드',
          memo: ' 점심 + 커피',
        ),
        '"2026-12-12 13:04","환불","12345","식비","카드"," 점심 + 커피"',
      );
    }
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late AppDatabase database;
  late FinanceRepository repository;
  late _Alerts alerts;
  final month = DateTime(2026, 11);
  late DateTime alertNow;
  setUp(() async {
    alertNow = month;
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    alerts = _Alerts();
    repository = FinanceRepository(
      database: database,
      settingsStore: SettingsStore(),
      notificationService: alerts,
      alertClock: () => alertNow,
    );
    await repository.initialize();
  });
  tearDown(() async {
    repository.dispose();
    await database.close();
  });

  Future<List<int>> categoryIds() async => [
    for (final item in await repository.listCategories()) item.id,
  ];

  test(
    'category order persists across budget views and backup restore',
    () async {
      final original = await categoryIds();
      final ids = original.reversed.toList();
      await repository.reorderCategories(ids);
      expect(await categoryIds(), ids);
      final home = await repository.getHomeSummary(month);
      final report = await repository.getReport(month);
      expect(home.budgetUsages.map((usage) => usage.categoryId), ids);
      expect(report.budgetUsages.map((usage) => usage.categoryId), ids);

      final dir = await Directory.systemTemp.createTemp('category_backup_');
      addTearDown(() => dir.delete(recursive: true));
      final service = BackupService(
        database,
        exportDirectory: dir,
        fileStore: FakeBackupFileStore(),
      );
      final bytes = await (await service.createJsonBackup()).readAsBytes();
      await repository.reorderCategories(original);
      expect(await categoryIds(), original);
      await service.restoreJson(bytes);
      expect(await categoryIds(), ids);
    },
  );

  test(
    'hidden categories retain their slots and stale orders are ignored',
    () async {
      final original = await categoryIds();
      final hidden = (await repository.listCategories())[1];
      await repository.setCategoryActive(hidden.id, false);
      final ids = (await categoryIds()).reversed.toList();
      await repository.reorderCategories(ids);
      await repository.reorderCategories(original);
      await repository.reorderCategories([...ids.skip(1), ids.last]);
      await repository.reorderCategories([...ids.skip(1), -1]);
      expect(await categoryIds(), ids);
      final all = await repository.listCategories(includeInactive: true);
      expect(all.map((item) => item.sortOrder).toSet(), hasLength(all.length));
      expect(all[1].id, hidden.id);
      expect(all[1].sortOrder, hidden.sortOrder);
      await repository.setCategoryActive(hidden.id, true);
      expect(await categoryIds(), [ids.first, hidden.id, ...ids.skip(1)]);
    },
  );

  Future<List<int>> methodIds() async => [
    for (final method in await repository.listPaymentMethods()) method.id,
  ];

  test(
    'payment methods reserve hidden slots and ignore stale orders',
    () async {
      await repository.savePaymentMethod(name: 'A');
      await repository.savePaymentMethod(name: 'B');
      await repository.setPaymentMethodActive(2, false);
      await repository.reorderPaymentMethods([3, 1]);
      expect(await methodIds(), [3, 1]);
      for (final stale in [
        [1, 2, 3],
        [1],
        [1, 1],
        [1, -1],
        [1, 2],
      ]) {
        await repository.reorderPaymentMethods(stale);
        expect(await methodIds(), [3, 1]);
      }
      await repository.savePaymentMethod(name: 'C');
      await repository.setPaymentMethodActive(2, true);
      expect(await methodIds(), [3, 2, 1, 4]);
    },
  );

  test('payment method backups preserve order and fall back to id', () async {
    final dir = await Directory.systemTemp.createTemp('payment_backup_');
    addTearDown(() => dir.delete(recursive: true));
    final service = BackupService(
      database,
      exportDirectory: dir,
      fileStore: FakeBackupFileStore(),
    );
    await repository.savePaymentMethod(name: 'A');
    await repository.savePaymentMethod(name: 'B');
    await repository.reorderPaymentMethods([2, 3, 1]);
    final bytes = await (await service.createJsonBackup()).readAsBytes();
    await repository.reorderPaymentMethods([1, 2, 3]);
    await service.restoreJson(bytes);
    expect(await methodIds(), [2, 3, 1]);
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    expect(data['schemaVersion'], 2);
    final rows = data['payment_methods'] as List;
    for (final row in rows) {
      row.remove('sort_order');
    }
    data['payment_methods'] = rows.reversed.toList();
    for (final version in [2, 1]) {
      data['schemaVersion'] = version;
      await service.restoreJson(utf8.encode(jsonEncode(data)));
      expect(await methodIds(), [1, 2, 3]);
      await repository.reorderPaymentMethods([3, 2, 1]);
      expect(await methodIds(), [3, 2, 1]);
    }
  });

  Future<void> addTemplate(String name) => repository.addTemplate(
    name: name,
    amount: 1000,
    categoryId: 1,
    paymentMethodId: 1,
  );

  Future<List<String>> templateNames() async => [
    for (final item in await repository.listTemplates()) item.name,
  ];

  test(
    'templates keep custom order through edits and prepend new entries',
    () async {
      await addTemplate('A');
      await addTemplate('B');
      final items = await repository.listTemplates();
      expect(items.map((t) => t.name), ['B', 'A']);
      await repository.reorderTemplates([items.last.id, items.first.id]);
      expect(await templateNames(), ['A', 'B']);
      await repository.savePaymentMethod(name: 'Card');
      final method = (await repository.listPaymentMethods()).last;
      await repository.updateTemplate(
        id: items.first.id,
        name: ' Edited ',
        amount: 2500,
        categoryId: 2,
        paymentMethodId: method.id,
      );
      final edited = (await repository.listTemplates()).last;
      expect(edited.id, items.first.id);
      expect(edited.name, 'Edited');
      expect(edited.amount, 2500);
      expect(edited.categoryId, 2);
      expect(edited.paymentMethodId, method.id);
      await addTemplate('C');
      expect(await templateNames(), ['C', 'A', 'Edited']);
    },
  );

  test(
    'backup restores custom order and older formats recover update order',
    () async {
      final dir = await Directory.systemTemp.createTemp('template_backup_');
      addTearDown(() => dir.delete(recursive: true));
      final service = BackupService(
        database,
        exportDirectory: dir,
        fileStore: FakeBackupFileStore(),
      );
      for (final name in ['A', 'B', 'C']) {
        await addTemplate(name);
      }
      await repository.reorderTemplates([2, 3, 1]);
      final bytes = await (await service.createJsonBackup()).readAsBytes();
      await repository.reorderTemplates([1, 2, 3]);
      expect(await templateNames(), ['A', 'B', 'C']);
      await service.restoreJson(bytes);
      expect(await templateNames(), ['B', 'C', 'A']);
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      expect(data['schemaVersion'], 2);
      const days = {'A': '03', 'B': '01', 'C': '02'};
      for (final row in data['expense_templates'] as List) {
        row.remove('sort_order');
        row['updated_at'] = '2026-01-${days[row['name']]}';
      }
      for (final version in [2, 1]) {
        data['schemaVersion'] = version;
        await service.restoreJson(utf8.encode(jsonEncode(data)));
        expect(await templateNames(), ['A', 'C', 'B']);
      }
    },
  );

  TransactionDraft draft(
    int amount, {
    RecordType type = RecordType.expense,
    int? source,
    int method = 1,
    int category = 1,
    DateTime? date,
  }) => TransactionDraft(
    type: type,
    occurredAt: date ?? month,
    amount: amount,
    categoryId: category,
    paymentMethodId: method,
    refundedExpenseId: source,
  );

  for (final deleted in [false, true]) {
    test(
      'linked refund blocks expense conversion (deleted: $deleted)',
      () async {
        final id = await repository.addTransaction(draft(3000));
        TransactionDraft refund(int amount) =>
            draft(amount, type: RecordType.refund, source: id);
        final linked = await repository.addTransaction(refund(500));
        if (deleted) await repository.softDeleteTransaction(linked);
        expect(await repository.hasLinkedRefunds(id), isTrue);
        await expectLater(
          repository.updateTransaction(id, draft(900, type: RecordType.refund)),
          throwsA(isA<LinkedRefundsException>()),
        );
        final source = (await repository.getRefundSourceExpense(id))!;
        expect(source.type, RecordType.expense);
        expect(source.amount, 3000);
        if (deleted) await repository.restoreTransaction(linked);
        Future<TransactionRecord> readRefund() async =>
            (await repository.listTransactions()).singleWhere(
              (r) => r.id == linked,
            );
        expect((await readRefund()).refundedExpenseId, id);
        await repository.updateTransaction(linked, refund(600));
        expect((await readRefund()).amount, 600);
      },
    );
  }

  test('unlinked expense can become a refund and back', () async {
    final id = await repository.addTransaction(draft(3000));
    expect(await repository.hasLinkedRefunds(id), isFalse);
    await repository.updateTransaction(
      id,
      draft(3000, type: RecordType.refund),
    );
    expect(
      (await repository.listTransactions()).single.type,
      RecordType.refund,
    );
    await repository.updateTransaction(id, draft(3000));
    expect(
      (await repository.listTransactions()).single.type,
      RecordType.expense,
    );
  });

  test(
    'refund sources clamp month ends and search all active expenses',
    () async {
      final now = DateTime(2026, 5, 31, 18);
      Future<int> add(DateTime date, String memo) => repository.addTransaction(
        TransactionDraft(
          type: RecordType.expense,
          occurredAt: date,
          amount: 123456,
          categoryId: 1,
          paymentMethodId: 1,
          memo: memo,
        ),
      );
      final old = await add(DateTime(2026, 2, 27, 23, 59), '지난!%_');
      final edge = await add(DateTime(2026, 2, 28), '경계');
      final latest = await add(now, '최근');
      final deleted = await add(now, '지난!%_');
      await repository.softDeleteTransaction(deleted);
      final refund = await repository.addTransaction(
        draft(100, type: RecordType.refund, source: old),
      );
      Future<List<int>> ids([String query = '']) async =>
          (await repository.listRefundSourceExpenses(
            now: now,
            query: query,
          )).map((item) => item.id).toList();
      expect(await ids('  '), [latest, edge]);
      expect(await ids('지난'), [old]);
      expect(await ids('!%_'), [old]);
      expect(await ids('%'), [old]);
      expect(await ids('_'), [old]);
      final linked = (await repository.getRefundSourceExpense(old))!;
      for (final query in [
        linked.categoryName!,
        linked.paymentMethodName!,
        '23,45',
        '2345',
      ]) {
        expect(await ids(query), [latest, edge, old]);
      }
      expect(
        (await repository.getRefundSourceExpense(deleted))!.isDeleted,
        isTrue,
      );
      expect(await repository.getRefundSourceExpense(refund), isNull);
    },
  );

  test(
    'expense edits, refunds, delete and restore work without accounts',
    () async {
      final db = await database.database;
      expect(
        await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE name IN ('accounts', 'account_ledger')",
        ),
        isEmpty,
      );
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      final id = await repository.addTransaction(draft(6000));
      final refund = await repository.addTransaction(
        draft(1000, type: RecordType.refund, source: id),
      );
      expect((await repository.getReport(month)).totalExpense, 5000);
      await repository.updateTransaction(id, draft(8000));
      expect((await repository.getReport(month)).remainingBudget, 3000);
      await repository.softDeleteTransaction(refund);
      await repository.softDeleteTransaction(refund);
      expect((await repository.getReport(month)).totalExpense, 8000);
      await repository.restoreTransaction(refund);
      expect((await repository.getAnnualSummary(2026)).monthlyTotals[10], 7000);
      await expectLater(
        repository.updateTransaction(id, draft(4000, method: -1)),
        throwsArgumentError,
      );
      expect(
        (await repository.listTransactions())
            .singleWhere((row) => row.id == id)
            .amount,
        8000,
      );
      await expectLater(
        repository.addTransaction(draft(0)),
        throwsArgumentError,
      );
      await expectLater(
        db.insert('transactions', {'type': 'income'}),
        throwsA(isA<DatabaseException>()),
      );
    },
  );

  test(
    'user names have no fixed payment type and referenced methods are hidden',
    () async {
      for (final name in ['국민카드', '삼성카드', '네이버페이']) {
        await repository.savePaymentMethod(name: name);
      }
      final method = (await repository.listPaymentMethods()).last;
      await repository.addTemplate(
        name: '커피',
        amount: 4000,
        categoryId: 1,
        paymentMethodId: method.id,
      );
      final id = await repository.addTransaction(
        draft(4000, method: method.id),
      );
      await repository.savePaymentMethod(id: method.id, name: '내 결제수단');
      expect(
        (await repository.listTransactions()).single.paymentMethodName,
        '내 결제수단',
      );
      await repository.removePaymentMethod(method.id);
      expect(
        (await repository.listPaymentMethods()).map((m) => m.id),
        isNot(contains(method.id)),
      );
      expect((await repository.listTransactions()).single.id, id);
      expect(await repository.listTemplates(), isEmpty);
      final unavailable = await repository.listTemplates(
        includeUnavailable: true,
      );
      expect(unavailable.single.name, '커피');
      await repository.removeTemplate(unavailable.single.id);
      expect(await repository.listTemplates(includeUnavailable: true), isEmpty);
      await repository.savePaymentMethod(name: '임시');
      final unused = (await repository.listPaymentMethods()).last;
      await repository.removePaymentMethod(unused.id);
      expect(
        (await repository.listPaymentMethods(
          includeInactive: true,
        )).map((m) => m.id),
        isNot(contains(unused.id)),
      );
      await expectLater(
        repository.savePaymentMethod(name: '  '),
        throwsArgumentError,
      );
    },
  );

  test('alert thresholds reset after refund and can trigger again', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.addTransaction(draft(8000));
    expect(alerts.thresholds, [80]);
    await repository.addTransaction(draft(4000, type: RecordType.refund));
    await repository.addTransaction(draft(1000));
    expect(alerts.thresholds, [80, 50]);
  });

  Future<List<Object?>> historyThresholds() async {
    final db = await database.database;
    final rows = await db.query('alert_history', orderBy: 'threshold');
    return rows.map((row) => row['threshold']).toList();
  }

  final past = DateTime(2026, 10, 31);
  for (final date in [past, DateTime(2026, 12), DateTime(2025, 11)]) {
    test('adding outside the current month skips alerts for $date', () async {
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: date);
      await repository.addTransaction(draft(8000, date: date));
      expect(
        (await repository.getHomeSummary(date)).monthlyExpense.amount,
        8000,
      );
      expect(alerts.thresholds, isEmpty);
      expect(await historyThresholds(), isEmpty);
    });
  }

  test(
    'past budget edit and restore skip alerts and preserve history',
    () async {
      await repository.addTransaction(draft(8000, date: past));
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: past);
      expect(alerts.thresholds, isEmpty);
      expect(await historyThresholds(), isEmpty);
      alertNow = past;
      final id = await repository.addTransaction(draft(2000, date: past));
      expect(alerts.thresholds, [100]);
      alertNow = month;
      await repository.softDeleteTransaction(id);
      expect(await historyThresholds(), [50, 80, 100]);
      await repository.restoreTransaction(id);
      await repository.setBudget(categoryId: 1, amount: 30000, anchor: past);
      expect(await historyThresholds(), [50, 80, 100]);
      expect(alerts.thresholds, [100]);
    },
  );

  test('restoring a past expense with no history stays silent', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: past);
    final id = await repository.addTransaction(draft(8000, date: past));
    await repository.softDeleteTransaction(id);
    await repository.restoreTransaction(id);
    expect(alerts.thresholds, isEmpty);
    expect(await historyThresholds(), isEmpty);
  });

  test(
    'undoing a current deletion triggers the highest threshold again',
    () async {
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      final id = await repository.addTransaction(draft(8000));
      await repository.softDeleteTransaction(id);
      expect(await historyThresholds(), isEmpty);
      await repository.restoreTransaction(id);
      expect(alerts.thresholds, [80, 80]);
      expect(await historyThresholds(), [50, 80]);
    },
  );

  test(
    'moving in and out evaluates only the current side of an edit',
    () async {
      for (final date in [past, month]) {
        await repository.setBudget(categoryId: 1, amount: 10000, anchor: date);
      }
      final id = await repository.addTransaction(draft(8000, date: past));
      await repository.updateTransaction(id, draft(8000));
      expect(alerts.thresholds, [80]);
      expect(await historyThresholds(), [50, 80]);
      await repository.updateTransaction(id, draft(8000, date: past));
      expect(await historyThresholds(), isEmpty);
      expect(alerts.thresholds, [80]);
    },
  );

  test('a jump to 100 notifies only 100 and marks every threshold', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.addTransaction(draft(10000));
    expect(alerts.thresholds, [100]);
    expect(await historyThresholds(), [50, 80, 100]);
  });

  test('a jump to 80 marks 50 and leaves 100 eligible', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.addTransaction(draft(8000));
    expect(alerts.thresholds, [80]);
    expect(await historyThresholds(), [50, 80]);
    await repository.addTransaction(draft(2000));
    expect(alerts.thresholds, [80, 100]);
    expect(await historyThresholds(), [50, 80, 100]);
  });

  test('gradual spending notifies once at each threshold', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.addTransaction(draft(5000));
    expect(alerts.thresholds, [50]);
    await repository.addTransaction(draft(3000));
    expect(alerts.thresholds, [50, 80]);
    await repository.addTransaction(draft(2000));
    expect(alerts.thresholds, [50, 80, 100]);
  });

  test('dropping below 50 after a jump to 100 resets every mark', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.addTransaction(draft(10000));
    expect(await historyThresholds(), [50, 80, 100]);
    await repository.addTransaction(draft(6000, type: RecordType.refund));
    expect(await historyThresholds(), isEmpty);
    await repository.addTransaction(draft(1000));
    expect(alerts.thresholds, [100, 50]);
    expect(await historyThresholds(), [50]);
  });

  test(
    'alert preference defaults to on and persists across store instances',
    () async {
      expect(await SettingsStore().getBudgetAlertsEnabled(), isTrue);
      await SettingsStore().setBudgetAlertsEnabled(false);
      expect(await SettingsStore().getBudgetAlertsEnabled(), isFalse);
    },
  );

  test(
    'alerts are suppressed while off without consuming thresholds',
    () async {
      final settings = SettingsStore();
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      await settings.setBudgetAlertsEnabled(false);
      await repository.addTransaction(draft(8000));
      final db = await database.database;
      expect(alerts.thresholds, isEmpty);
      expect(await db.query('alert_history'), isEmpty);
      await settings.setBudgetAlertsEnabled(true);
      expect(alerts.thresholds, isEmpty);
      await repository.addTransaction(draft(1));
      await repository.addTransaction(draft(1));
      expect(alerts.thresholds, [80]);
    },
  );

  test(
    'category alerts start on and disabling them leaves thresholds eligible',
    () async {
      await repository.addCategory(name: '문화생활', colorHex: '#84B6E2');
      expect(
        (await repository.listCategories()).map((item) => item.alertsEnabled),
        everyElement(isTrue),
      );
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      await repository.setCategoryAlertsEnabled(false, categoryId: 1);
      await repository.addTransaction(draft(10000));
      final db = await database.database;
      expect(alerts.thresholds, isEmpty);
      expect(await db.query('alert_history'), isEmpty);

      await repository.setCategoryAlertsEnabled(true, categoryId: 1);
      expect(alerts.thresholds, isEmpty);
      expect(await db.query('alert_history'), isEmpty);
      await repository.addTransaction(draft(1));
      await repository.addTransaction(draft(1));
      expect(alerts.thresholds, [100]);
      expect(await db.query('alert_history'), hasLength(3));
    },
  );

  test(
    'alert preference round trips and older backups default to on',
    () async {
      final directory = await Directory.systemTemp.createTemp('alert_backup');
      addTearDown(() => directory.delete(recursive: true));
      final service = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );
      final settings = SettingsStore();
      await settings.setBudgetAlertsEnabled(false);
      await repository.setCategoryAlertsEnabled(false, categoryId: 1);
      final file = await service.createJsonBackup();
      final bytes = await file.readAsBytes();
      await settings.setBudgetAlertsEnabled(true);
      await repository.setCategoryAlertsEnabled(true, categoryId: 1);
      await service.restoreJson(bytes);
      expect(await settings.getBudgetAlertsEnabled(), isFalse);
      expect((await repository.listCategories()).first.alertsEnabled, isFalse);
      expect((await repository.listCategories())[1].alertsEnabled, isTrue);
      final legacy = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      legacy.remove('budgetAlertsEnabled');
      for (final category in legacy['categories'] as List) {
        (category as Map).remove('alerts_enabled');
      }
      await service.restoreJson(utf8.encode(jsonEncode(legacy)));
      expect(await settings.getBudgetAlertsEnabled(), isTrue);
      expect((await repository.listCategories()).first.alertsEnabled, isTrue);
    },
  );

  test('expired soft-deleted originals detach surviving refunds', () async {
    final id = await repository.addTransaction(draft(5000));
    await repository.addTransaction(
      draft(1000, type: RecordType.refund, source: id),
    );
    await repository.softDeleteTransaction(id);
    final db = await database.database;
    await db.update(
      'transactions',
      {'deleted_at': '2020-01-01T00:00:00.000'},
      where: 'id = ?',
      whereArgs: [id],
    );
    await repository.purgeExpiredDeletedTransactions();
    expect(
      (await repository.listTransactions()).single.refundedExpenseId,
      isNull,
    );
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('invalid backup rolls back the entire replacement', () async {
    await repository.addTransaction(draft(1234));
    final db = await database.database;
    final data = <String, Object?>{'schemaVersion': 2};
    for (final table in [
      'categories',
      'payment_methods',
      'budget_periods',
      'monthly_budgets',
      'transactions',
      'expense_templates',
      'alert_history',
    ]) {
      data[table] = await db.query(table);
    }
    data['transactions'] = [
      {...(data['transactions']! as List).first as Map, 'category_id': -1},
    ];
    await expectLater(
      BackupService(database).restoreJson(utf8.encode(jsonEncode(data))),
      throwsFormatException,
    );
    expect((await repository.listTransactions()).single.amount, 1234);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test(
    'offline JSON round trip and CSV omit accounts and deleted originals',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'spending_exports_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backup = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );
      await repository.savePaymentMethod(name: '네이버페이');
      final method = (await repository.listPaymentMethods()).last;
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      await repository.addTemplate(
        name: '점심',
        amount: 5000,
        categoryId: 1,
        paymentMethodId: method.id,
      );
      final original = await repository.addTransaction(
        draft(5000, method: method.id),
      );
      await repository.addTransaction(
        draft(
          1000,
          method: method.id,
          type: RecordType.refund,
          source: original,
        ),
      );
      await repository.softDeleteTransaction(original);
      final json = await (await backup.createJsonBackup()).readAsBytes();
      final data = jsonDecode(utf8.decode(json)) as Map;
      expect(data['schemaVersion'], 2);
      expect(data.containsKey('accounts'), isFalse);
      expect(data.containsKey('account_ledger'), isFalse);
      final refund = (data['transactions'] as List).single;
      expect(refund['refunded_expense_id'], isNull);
      expect(refund['amount'], isA<int>());
      expect(refund['amount'], 1000);
      final csv = await (await backup.createCsvExport()).readAsString();
      expect(csv, contains('네이버페이'));
      expect(csv, contains('환불'));
      expect(csv, isNot(contains('5000')));
      expect(csv, isNot(contains('계좌')));
      await repository.addTransaction(draft(999));
      await backup.restoreJson(json);
      expect((await repository.listTransactions()).single.amount, 1000);
      expect((await repository.listTemplates()).single.name, '점심');
      expect((await repository.getReport(month)).remainingBudget, 11000);
      expect(
        await (await database.database).rawQuery('PRAGMA foreign_key_check'),
        isEmpty,
      );
    },
  );

  test('CSV amounts sum to net spending after refunds', () async {
    final directory = await Directory.systemTemp.createTemp('spending_csv_');
    addTearDown(() => directory.delete(recursive: true));
    final backup = BackupService(database, exportDirectory: directory);
    final id = await repository.addTransaction(draft(5000));
    await repository.addTransaction(
      draft(1000, type: RecordType.refund, source: id),
    );

    final lines = await (await backup.createCsvExport()).readAsLines();
    final rows = lines.skip(1).map((line) => line.split(','));
    expect(rows.map((row) => row.sublist(1, 3)), [
      ['"지출"', '"5000"'],
      ['"환불"', '"-1000"'],
    ]);
    final amounts = rows.map((row) => int.parse(row[2].replaceAll('"', '')));
    expect(
      amounts.reduce((a, b) => a + b),
      netExpenseTotal(await repository.listTransactions()),
    );
  });

  test(
    'ZIP contains an unmodified UTF-8 CSV including special memo characters',
    () async {
      final directory = await Directory.systemTemp.createTemp('spending_zip_');
      addTearDown(() => directory.delete(recursive: true));
      final backup = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );
      await repository.addTransaction(
        TransactionDraft(
          type: RecordType.expense,
          occurredAt: month,
          amount: 1234,
          categoryId: 1,
          paymentMethodId: 1,
          memo: '점심, "메모"\n둘째 줄',
        ),
      );
      await repository.addTransaction(draft(1000, type: RecordType.refund));
      final csv = await backup.createCsvExport();
      final expectedBytes = await csv.readAsBytes();
      expect(expectedBytes.take(3), [0xef, 0xbb, 0xbf]);
      expect(utf8.decode(expectedBytes), startsWith('날짜,구분,금액,카테고리,결제수단,메모\n'));
      final zip = await backup.createCsvZipExport();
      final archive = ZipDecoder().decodeBytes(
        await zip.readAsBytes(),
        verify: true,
      );
      expect(archive.files, hasLength(1));
      final file = archive.files.single;
      expect(file.name, endsWith('.csv'));
      expect(file.name, isNot(contains('/')));
      expect(file.content, expectedBytes);
      expect(utf8.decode(file.content), contains('"환불","-1000"'));
      expect(utf8.decode(file.content), contains('"점심, ""메모""\n둘째 줄"'));
    },
  );

  test(
    'alert thresholds are exact for large integers and reset at zero budget',
    () async {
      const budget = 9000000000000000000;
      await repository.setBudget(categoryId: 1, amount: budget, anchor: month);
      await repository.addTransaction(draft(budget ~/ 2 - 1));
      expect(alerts.thresholds, isEmpty);
      await repository.addTransaction(draft(1));
      expect(alerts.thresholds, [50]);

      await repository.setBudget(categoryId: 1, amount: 0, anchor: month);
      expect(
        (await database.database).query('alert_history'),
        completion(isEmpty),
      );
      await repository.setBudget(categoryId: 1, amount: budget, anchor: month);
      expect(alerts.thresholds, [50, 50]);
    },
  );

  test(
    'denied notifications clear all new marks and retry the highest threshold',
    () async {
      await repository.setBudget(categoryId: 1, amount: 100, anchor: month);
      alerts.allowed = false;
      await repository.addTransaction(draft(80));
      expect(await historyThresholds(), isEmpty);
      expect(alerts.thresholds, isEmpty);

      alerts.allowed = true;
      await repository.addTransaction(draft(20));
      expect(alerts.thresholds, [100]);
      expect(await historyThresholds(), [50, 80, 100]);
    },
  );

  test(
    'the final active category and payment method cannot be removed',
    () async {
      final categories = await repository.listCategories();
      for (final category in categories.skip(1)) {
        await repository.removeCategory(category.id);
      }
      final methods = await repository.listPaymentMethods();
      for (final method in methods.skip(1)) {
        await repository.removePaymentMethod(method.id);
      }
      await expectLater(
        repository.removeCategory(categories.first.id),
        throwsStateError,
      );
      await expectLater(
        repository.removePaymentMethod(methods.first.id),
        throwsStateError,
      );
      expect(
        (await repository.listCategories()).single.id,
        categories.first.id,
      );
      expect(
        (await repository.listPaymentMethods()).single.id,
        methods.first.id,
      );
    },
  );

  test(
    'a delivery exception preserves the expense and clears all new marks',
    () async {
      await repository.setBudget(categoryId: 1, amount: 100, anchor: month);
      alerts.fail = true;
      final id = await repository.addTransaction(draft(100));
      expect((await repository.listTransactions()).single.id, id);
      expect(await historyThresholds(), isEmpty);

      alerts.fail = false;
      await repository.updateTransaction(id, draft(80));
      expect(alerts.thresholds, [80]);
      expect(await historyThresholds(), [50, 80]);
    },
  );

  test(
    'monthly and annual reports include leap day and exclude the next midnight',
    () async {
      for (final (date, amount) in [
        (DateTime(2023, 12, 31, 23, 59, 59, 999, 999), 1),
        (DateTime(2024), 2),
        (DateTime(2024, 2, 29, 23, 59, 59, 999, 999), 4),
        (DateTime(2024, 3), 8),
      ]) {
        await repository.addTransaction(
          TransactionDraft(
            type: RecordType.expense,
            occurredAt: date,
            amount: amount,
            categoryId: 1,
            paymentMethodId: 1,
          ),
        );
      }
      final january = await repository.getReport(DateTime(2024));
      expect(january.totalExpense, 2);
      expect(january.previousMonthExpense, 1);
      final february = await repository.getReport(DateTime(2024, 2));
      expect(february.dailyAmounts.single.date, DateTime(2024, 2, 29));
      expect(february.totalExpense, 4);
      expect((await repository.getAnnualSummary(2024)).monthlyTotals.take(3), [
        2,
        4,
        8,
      ]);
    },
  );

  test(
    'successive backups and CSV exports keep their original files',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'spending_exports_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backup = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );
      final firstBackup = await backup.createJsonBackup();
      final firstCsv = await backup.createCsvExport();
      await repository.addTransaction(draft(1234));
      final secondBackup = await backup.createJsonBackup();
      final secondCsv = await backup.createCsvExport();

      expect(firstBackup.path, isNot(secondBackup.path));
      expect(firstCsv.path, isNot(secondCsv.path));
      expect(
        (jsonDecode(await firstBackup.readAsString()) as Map)['transactions'],
        isEmpty,
      );
      expect(await firstCsv.readAsString(), isNot(contains('1234')));
      expect(await secondCsv.readAsString(), contains('1234'));
    },
  );

  test(
    'concurrent requests create one period and carry budgets forward once',
    () async {
      // Initialize creates the current period before this test runs.
      final now = DateTime.now();
      final sourceMonth = DateTime(now.year, now.month + 1);
      final nextMonth = DateTime(now.year, now.month + 2);
      await repository.setBudget(
        categoryId: 1,
        amount: 100,
        anchor: sourceMonth,
      );
      final periods = await Future.wait([
        for (var i = 0; i < 3; i++) repository.ensureBudgetPeriod(nextMonth),
      ]);
      expect(periods.map((period) => period.id).toSet(), hasLength(1));
      final report = await repository.getReport(nextMonth);
      expect(report.remainingBudget, 100);
    },
  );

  test(
    'reports for missing months leave both budget tables unchanged',
    () async {
      final now = DateTime.now();
      alertNow = now;
      final next = DateTime(now.year, now.month + 1);
      final previous = DateTime(now.year, now.month - 1);
      await repository.setBudget(categoryId: 1, amount: 100000, anchor: now);
      final db = await database.database;
      Future<List<int>> counts() async => [
        for (final table in ['budget_periods', 'monthly_budgets'])
          (await db.rawQuery('SELECT COUNT(*) AS n FROM $table')).single['n']
              as int,
      ];

      final before = await counts();
      expect((await repository.getReport(next)).remainingBudget, 100000);
      expect(await counts(), before);
      expect((await repository.getReport(previous)).remainingBudget, 0);
      expect(await counts(), before);
    },
  );

  test('next month follows budget edits until its period is created', () async {
    final now = DateTime.now();
    alertNow = now;
    final next = DateTime(now.year, now.month + 1);
    Future<int> nextBudget() async => (await repository.getReport(next))
        .budgetUsages
        .singleWhere((usage) => usage.categoryId == 1)
        .budgetAmount
        .amount;

    await repository.setBudget(categoryId: 1, amount: 100000, anchor: now);
    expect(await nextBudget(), 100000);
    await repository.setBudget(categoryId: 1, amount: 200000, anchor: now);
    expect(await nextBudget(), 200000);
    await repository.ensureBudgetPeriod(next);
    await repository.setBudget(categoryId: 1, amount: 300000, anchor: now);
    expect(await nextBudget(), 200000);
  });

  test(
    'preview includes hidden budgets and only requested month spending',
    () async {
      final now = DateTime.now();
      alertNow = now;
      final next = DateTime(now.year, now.month + 1);
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: now);
      await repository.addTransaction(draft(500, date: now));
      await repository.addTransaction(draft(2500, date: next, category: 2));
      await repository.setCategoryActive(1, false);
      await repository.setCategoryActive(2, false);

      final report = await repository.getReport(next);
      expect(report.period.startDate, next);
      expect(report.period.endDate, DateTime(now.year, now.month + 2, 0));
      expect(report.totalExpense, 2500);
      final hidden = report.budgetUsages.where((usage) => usage.isHidden);
      expect(
        hidden.singleWhere((u) => u.categoryId == 1).budgetAmount.amount,
        10000,
      );
      expect(
        hidden.singleWhere((u) => u.categoryId == 2).spentAmount.amount,
        2500,
      );
    },
  );

  test('hiding a budgeted category preserves home and report totals', () async {
    await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
    await repository.setBudget(categoryId: 2, amount: 5000, anchor: month);
    await repository.addTransaction(draft(2500, category: 2));

    Future<(int, int, int, int)> totals() async {
      final home = await repository.getHomeSummary(month);
      final report = await repository.getReport(month);
      final budget = home.budgetUsages.fold<int>(
        0,
        (sum, usage) => sum + usage.budgetAmount.amount,
      );
      final spent = home.monthlyExpense.amount;
      expect(report.totalExpense, spent);
      return (budget, spent, budget - spent, report.remainingBudget);
    }

    final before = await totals();
    expect(before, (15000, 2500, 12500, 12500));
    await repository.setCategoryActive(2, false);
    expect(await totals(), before);
    final hidden = (await repository.getHomeSummary(
      month,
    )).budgetUsages.singleWhere((usage) => usage.categoryId == 2);
    expect(hidden.isHidden, isTrue);
    expect(hidden.spentAmount.amount, 2500);
    await repository.setCategoryActive(2, true);
    expect(await totals(), before);
    expect(
      (await repository.getHomeSummary(
        month,
      )).budgetUsages.any((u) => u.isHidden),
      isFalse,
    );
  });

  test(
    'hidden categories retain past budgets and skip empty periods',
    () async {
      await repository.setBudget(categoryId: 2, amount: 5000, anchor: past);
      await repository.setBudget(categoryId: 2, amount: 0, anchor: month);
      await repository.setCategoryActive(2, false);
      final report = await repository.getReport(past);
      expect(report.remainingBudget, 5000);
      expect(
        report.budgetUsages.singleWhere((u) => u.categoryId == 2).isHidden,
        isTrue,
      );
      Future<bool> listed() async => (await repository.getHomeSummary(
        month,
      )).budgetUsages.any((u) => u.categoryId == 2);
      expect(await listed(), isFalse);
      await repository.setCategoryActive(2, true);
      expect(await listed(), isTrue);
    },
  );

  test(
    'remaining budget agrees with home when a spent category is hidden',
    () async {
      await repository.setBudget(categoryId: 1, amount: 10000, anchor: month);
      await repository.addTransaction(draft(2500, category: 2));
      await repository.setCategoryActive(2, false);
      final home = await repository.getHomeSummary(month);
      final report = await repository.getReport(month);
      expect(home.monthlyExpense.amount, 2500);
      expect(
        home.budgetUsages
            .singleWhere((u) => u.categoryId == 2)
            .spentAmount
            .amount,
        2500,
      );
      expect(report.totalExpense, home.monthlyExpense.amount);
      expect(report.remainingBudget, 7500);
    },
  );

  test(
    'restore rejects invalid transaction dates and noninteger amounts',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'spending_exports_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backup = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );
      await repository.addTransaction(draft(1234));
      final file = await backup.createJsonBackup();
      final data = jsonDecode(await file.readAsString()) as Map;
      final record = (data['transactions'] as List).single as Map;
      for (final invalid in [
        {...record, 'occurred_at': '2026-invalid'},
        {...record, 'amount': 10.5},
      ]) {
        data['transactions'] = [invalid];
        await expectLater(
          backup.restoreJson(utf8.encode(jsonEncode(data))),
          throwsFormatException,
        );
        expect((await repository.listTransactions()).single.amount, 1234);
      }
    },
  );
}
