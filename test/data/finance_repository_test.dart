import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/data/services/notification_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/transaction_draft.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late AppDatabase database;
  late FinanceRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'month_start_day': 25});
    database = AppDatabase(
      factory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    repository = FinanceRepository(
      database: database,
      settingsStore: SettingsStore(),
      notificationService: NotificationService(),
    );
    await repository.initialize();
  });

  tearDown(() async {
    repository.dispose();
    await database.close();
  });

  test(
    'memo suggestions rank active category history by count and recency',
    () async {
      final categories = await repository.listCategories();
      final category = categories.first.id;
      final method = (await repository.listPaymentMethods()).first.id;
      final db = await database.database;
      Future<int> add(String memo, int day, {int? other}) async {
        final id = await repository.addTransaction(
          TransactionDraft(
            type: RecordType.expense,
            occurredAt: DateTime(2025, 1, day),
            amount: 100,
            memo: memo,
            categoryId: other ?? category,
            paymentMethodId: method,
          ),
        );
        // Normal writes already trim the memo.
        await db.update(
          'transactions',
          {'memo': memo},
          where: 'id = ?',
          whereArgs: [id],
        );
        return id;
      }

      await add('Coffee', 1);
      await add(' Coffee\t', 2);
      await add('Tea', 5);
      await add('Lunch', 5);
      await add('Bread', 3);
      await add('', 6);
      await add(' \t\n ', 6);
      await add('Other', 6, other: categories.last.id);
      await repository.softDeleteTransaction(await add('Deleted', 7));
      expect(await repository.listCategoryMemoSuggestions(category), [
        'Coffee',
        'Lunch',
        'Tea',
        'Bread',
      ]);
      expect(await repository.listCategoryMemoSuggestions(category, limit: 2), [
        'Coffee',
        'Lunch',
      ]);
    },
  );

  test('목록과 검색은 시작일 자정부터 종료일 마지막 순간까지 포함한다', () async {
    final category = (await repository.listCategories()).first;
    final payment = (await repository.listPaymentMethods()).first;
    final start = DateTime(2025, 12, 30);
    final endExclusive = DateTime(2026);
    final dates = [
      DateTime(2025, 12, 29, 23, 59, 59),
      start,
      DateTime(2025, 12, 31, 23, 59, 59),
      endExclusive.subtract(const Duration(microseconds: 1)),
      endExclusive,
    ];
    for (final date in [...dates, start]) {
      await repository.addTransaction(
        TransactionDraft(
          type: RecordType.expense,
          occurredAt: date,
          amount: 100,
          memo: '경계',
          categoryId: category.id,
          paymentMethodId: payment.id,
        ),
      );
    }
    final duplicate = (await repository.listTransactions()).firstWhere(
      (r) => r.occurredAt == start,
    );
    await repository.softDeleteTransaction(duplicate.id);
    final container = ProviderContainer.test(
      overrides: [financeRepositoryProvider.overrideWithValue(repository)],
    );
    Future<List<TransactionRecord>> load(String query) => container.read(
      rangeTransactionsProvider((
        start: start,
        endExclusive: endExclusive,
        query: query,
      )).future,
    );
    expect(await load('없는 검색어'), isEmpty);
    for (final rows in [
      await load(''),
      await load('경계'),
      await repository.listTransactions(
        start: start,
        endExclusive: endExclusive,
      ),
      await repository.searchTransactions(
        '경계',
        start: start,
        endExclusive: endExclusive,
      ),
    ]) {
      expect(rows.map((r) => r.occurredAt), dates.sublist(1, 4).reversed);
    }
  });

  test(
    'search scopes net totals and matches literal text across joined fields',
    () async {
      await repository.addCategory(name: '기록 50%_!', colorHex: '#123456');
      await repository.savePaymentMethod(name: 'Search Card');
      final categories = await repository.listCategories();
      final taggedCategory = categories.singleWhere(
        (c) => c.name == '기록 50%_!',
      );
      final method = (await repository.listPaymentMethods()).singleWhere(
        (method) => method.name == 'Search Card',
      );
      final month = DateTime(2025, 2);
      final previousMonth = DateTime(2025, 1);
      Future<int> add(
        DateTime date,
        int amount,
        String memo, {
        bool tagged = true,
        RecordType type = RecordType.expense,
      }) => repository.addTransaction(
        TransactionDraft(
          type: type,
          occurredAt: date,
          amount: amount,
          memo: memo,
          categoryId: tagged ? taggedCategory.id : categories.first.id,
          paymentMethodId: method.id,
        ),
      );

      final expense = await add(month, 1000, '점심');
      final refund = await add(month, 250, '환불', type: RecordType.refund);
      final earlier = await add(previousMonth, 300, '기록 50%_!', tagged: false);
      final wildcardLookalike = await add(
        month,
        900,
        '기록 50ab!',
        tagged: false,
      );
      final deleted = await add(month, 600, '삭제');
      await repository.softDeleteTransaction(deleted);

      final monthly = await repository.searchTransactions(
        ' 50%_! ',
        start: month,
        endExclusive: DateTime(2025, 3),
      );
      expect(
        monthly.map((record) => record.id),
        unorderedEquals([expense, refund]),
      );
      expect(netExpenseTotal(monthly), 750);

      final all = await repository.searchTransactions('50%_!');
      expect(
        all.map((record) => record.id),
        unorderedEquals([expense, refund, earlier]),
      );
      expect(netExpenseTotal(all), 1050);
      expect(
        (await repository.searchTransactions(
          'sEaRcH cArD',
        )).map((record) => record.id),
        unorderedEquals([expense, refund, earlier, wildcardLookalike]),
      );
      expect(await repository.searchTransactions('없는 검색어'), isEmpty);

      final current = await add(month, 14500, '저녁');
      final previous = await add(previousMonth, 14500, '아침');
      for (final query in ['14500', '14,500', ' 4,50 ']) {
        final ranged = await repository.searchTransactions(
          query,
          start: month,
          endExclusive: DateTime(2025, 3),
        );
        expect(ranged.map((record) => record.id), [current]);
        final matches = await repository.searchTransactions(query);
        expect(
          matches.map((record) => record.id),
          unorderedEquals([current, previous]),
        );
      }
      expect(await repository.searchTransactions('14500원'), isEmpty);
    },
  );

  test(
    'lists only deleted transactions in deletion order and restores them',
    () async {
      final category = (await repository.listCategories()).first;
      await repository.savePaymentMethod(name: 'Deleted transaction payment');
      final method = (await repository.listPaymentMethods()).last;
      final now = DateTime.now();

      Future<int> add(DateTime date) => repository.addTransaction(
        TransactionDraft(
          type: RecordType.expense,
          occurredAt: date,
          amount: 1000,
          categoryId: category.id,
          paymentMethodId: method.id,
        ),
      );

      expect(await repository.listDeletedTransactions(), isEmpty);
      final active = await add(now);
      final olderDeletion = await add(now);
      final newerDeletion = await add(DateTime(now.year, now.month));
      final tiedDeletion = await add(now);
      await repository.softDeleteTransaction(olderDeletion);
      await repository.softDeleteTransaction(newerDeletion);
      await repository.softDeleteTransaction(tiedDeletion);
      final db = await database.database;
      await db.update(
        'transactions',
        {
          'deleted_at': now
              .subtract(const Duration(hours: 1))
              .toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [olderDeletion],
      );
      await db.update(
        'transactions',
        {'deleted_at': now.toIso8601String()},
        where: 'id IN (?, ?)',
        whereArgs: [newerDeletion, tiedDeletion],
      );
      await repository.removeCategory(category.id);
      await repository.removePaymentMethod(method.id);

      final deleted = await repository.listDeletedTransactions();
      expect(deleted.map((record) => record.id), [
        tiedDeletion,
        newerDeletion,
        olderDeletion,
      ]);
      expect(deleted.first.categoryName, category.name);
      expect(deleted.first.categoryColorHex, category.colorHex);
      expect(deleted.first.paymentMethodName, method.name);
      expect((await repository.listTransactions()).single.id, active);
      expect((await repository.getReport(now)).totalExpense, 1000);
      expect(
        (await repository.getHomeSummary(now)).monthlyExpense.amount,
        1000,
      );

      await repository.restoreTransaction(newerDeletion);
      expect(
        (await repository.listDeletedTransactions()).map((record) => record.id),
        [tiedDeletion, olderDeletion],
      );
      final restored = (await repository.listTransactions()).singleWhere(
        (record) => record.id == newerDeletion,
      );
      expect(restored.deletedAt, isNull);
      expect(restored.categoryName, category.name);
      expect(restored.paymentMethodName, method.name);
      expect(
        (await repository.listCategories()).map((item) => item.id),
        isNot(contains(category.id)),
      );
      expect(
        (await repository.listPaymentMethods()).map((item) => item.id),
        isNot(contains(method.id)),
      );
    },
  );

  test(
    'rejects normalized duplicate active names on create and rename',
    () async {
      await repository.addCategory(name: ' Travel ', colorHex: '#123456');
      final travel = (await repository.listCategories()).last;
      final other = (await repository.listCategories()).first;
      await expectLater(
        repository.addCategory(name: '\tTRAVEL ', colorHex: '#654321'),
        throwsA(isA<DuplicateActiveCategoryName>()),
      );
      await expectLater(
        repository.updateCategory(
          id: other.id,
          name: ' travel ',
          colorHex: '#654321',
        ),
        throwsA(isA<DuplicateActiveCategoryName>()),
      );
      await repository.updateCategory(
        id: travel.id,
        name: ' TRAVEL ',
        colorHex: '#654321',
      );
      final categories = await repository.listCategories();
      expect(categories.first.name, other.name);
      expect(categories.last.name, 'TRAVEL');

      await repository.setCategoryActive(travel.id, false);
      await repository.updateCategory(
        id: other.id,
        name: 'travel',
        colorHex: '#654321',
      );
      expect((await repository.listCategories()).first.name, 'travel');
    },
  );

  test(
    'finds the newest hidden match and counts only live transactions',
    () async {
      final method = (await repository.listPaymentMethods()).first;
      final now = DateTime.now();
      Future<int> createHidden(String name, int liveCount) async {
        await repository.addCategory(name: name, colorHex: '#123456');
        final category = (await repository.listCategories()).last;
        for (var i = 0; i <= liveCount; i++) {
          final id = await repository.addTransaction(
            TransactionDraft(
              type: RecordType.expense,
              occurredAt: now,
              amount: 1000,
              categoryId: category.id,
              paymentMethodId: method.id,
            ),
          );
          if (i == liveCount) await repository.softDeleteTransaction(id);
        }
        await repository.removeCategory(category.id);
        return category.id;
      }

      final olderId = await createHidden('Travel', 1);
      final newerId = await createHidden('TRAVEL', 2);
      final hidden = (await repository.findHiddenCategoryByName(' travel\t'))!;
      expect(hidden.category.id, newerId);
      expect(hidden.transactionCount, 2);
      expect(await repository.findHiddenCategoryByName('unknown'), isNull);
      await repository.setCategoryActive(
        newerId,
        true,
        colorHex: '#654321',
        alertsEnabled: false,
      );
      final restored = (await repository.listCategories()).last;
      expect(restored.id, newerId);
      expect(restored.name, 'TRAVEL');
      expect(restored.sortOrder, hidden.category.sortOrder);
      expect(restored.colorHex, '#654321');
      expect(restored.alertsEnabled, isFalse);
      expect(
        (await repository.findHiddenCategoryByName('travel'))?.category.id,
        olderId,
      );
      await expectLater(
        repository.setCategoryActive(olderId, true),
        throwsA(isA<DuplicateActiveCategoryName>()),
      );
    },
  );

  test(
    'payment methods reject normalized active duplicates on create and rename',
    () async {
      await repository.savePaymentMethod(name: ' Travel ');
      final methods = await repository.listPaymentMethods();
      final travel = methods.last;
      final other = methods.first;

      await expectLater(
        repository.savePaymentMethod(name: '\tTRAVEL '),
        throwsA(isA<DuplicateActivePaymentMethodName>()),
      );
      await expectLater(
        repository.savePaymentMethod(id: other.id, name: ' travel '),
        throwsA(isA<DuplicateActivePaymentMethodName>()),
      );
      await repository.savePaymentMethod(id: travel.id, name: ' TRAVEL ');
      expect((await repository.listPaymentMethods()).last.name, 'TRAVEL');

      await repository.setPaymentMethodActive(travel.id, false);
      await repository.savePaymentMethod(id: other.id, name: 'travel');
      expect((await repository.listPaymentMethods()).first.name, 'travel');
      await expectLater(
        repository.setPaymentMethodActive(travel.id, true),
        throwsA(isA<DuplicateActivePaymentMethodName>()),
      );
    },
  );

  test(
    'payment method reuse keeps the original ID, order, name and template',
    () async {
      final category = (await repository.listCategories()).first;
      await repository.savePaymentMethod(name: 'Travel');
      final original = (await repository.listPaymentMethods()).last;
      for (var i = 0; i < 3; i++) {
        final id = await repository.addTransaction(
          TransactionDraft(
            type: RecordType.expense,
            occurredAt: DateTime.now(),
            amount: 1000,
            categoryId: category.id,
            paymentMethodId: original.id,
          ),
        );
        if (i == 2) await repository.softDeleteTransaction(id);
      }
      await repository.addTemplate(
        name: 'Travel lunch',
        amount: 1000,
        categoryId: category.id,
        paymentMethodId: original.id,
      );
      await repository.removePaymentMethod(original.id);
      expect(await repository.listTemplates(), isEmpty);

      final match = (await repository.findHiddenPaymentMethodByName(
        ' TRAVEL\t',
      ))!;
      expect(match.method.id, original.id);
      expect(match.transactionCount, 2);
      expect(await repository.findHiddenPaymentMethodByName('unknown'), isNull);

      await repository.savePaymentMethod(name: 'TRAVEL');
      final separate = (await repository.listPaymentMethods()).last;
      expect(separate.id, isNot(original.id));
      expect(await repository.listTemplates(), isEmpty);
      await repository.setPaymentMethodActive(separate.id, false);
      expect(
        (await repository.findHiddenPaymentMethodByName('travel'))?.method.id,
        separate.id,
      );

      // A more recently updated method wins even when its ID is lower.
      await repository.setPaymentMethodActive(original.id, false);
      expect(
        (await repository.findHiddenPaymentMethodByName('travel'))?.method.id,
        original.id,
      );

      await repository.savePaymentMethod(name: 'Online');
      final online = (await repository.listPaymentMethods()).last;
      await repository.setPaymentMethodActive(original.id, true);
      final restored = await repository.listPaymentMethods();
      expect(restored[restored.length - 2].id, original.id);
      expect(restored[restored.length - 2].name, 'Travel');
      expect(restored.last.id, online.id);
      expect(
        (await repository.listTemplates()).single.paymentMethodId,
        original.id,
      );
    },
  );

  test(
    'home includes all calendar-month spending sorted by amount, net of refunds',
    () async {
      final category = (await repository.listCategories()).first;
      final method = (await repository.listPaymentMethods()).first;
      Future<int> add(
        DateTime date,
        int amount, {
        RecordType type = RecordType.expense,
      }) => repository.addTransaction(
        TransactionDraft(
          type: type,
          occurredAt: date,
          amount: amount,
          categoryId: category.id,
          paymentMethodId: method.id,
        ),
      );
      for (var i = 1; i <= 21; i++) {
        await add(DateTime(2026, 8, i), i * 1000);
      }
      await add(DateTime(2026, 7, 31, 23, 59), 999999);
      await add(DateTime(2026, 9), 999999);
      final refundId = await add(
        DateTime(2026, 8, 31, 23, 59),
        500,
        type: RecordType.refund,
      );
      final deletedId = await add(DateTime(2026, 8, 5), 888888);
      await repository.softDeleteTransaction(deletedId);
      final summary = await repository.getHomeSummary(DateTime(2026, 8, 15));
      expect(summary.period.startDate, DateTime(2026, 8));
      expect(summary.period.endDate, DateTime(2026, 8, 31));
      expect(
        summary.budgetUsages
            .singleWhere((usage) => usage.categoryId == category.id)
            .spentAmount
            .amount,
        230500,
      );
      expect(summary.monthlyTransactions, hasLength(22));
      expect(summary.monthlyTransactions.first.amount, 21000);
      expect(summary.monthlyTransactions.last.id, refundId);
      expect(
        summary.monthlyTransactions.map((r) => r.amount),
        orderedEquals([for (var i = 21; i >= 1; i--) i * 1000, 500]),
      );
      expect(summary.monthlyExpense.amount, 230500);
      final empty = await repository.getHomeSummary(DateTime(2025, 1));
      expect(empty.monthlyTransactions, isEmpty);
      expect(empty.monthlyExpense.amount, 0);
    },
  );

  test('월 보고서는 선택한 달의 1일부터 말일까지 집계한다', () async {
    final category = (await repository.listCategories()).first;
    final paymentMethod = (await repository.listPaymentMethods()).first;

    for (final (date, amount) in [
      (DateTime(2026, 6, 20), 2000),
      (DateTime(2026, 7, 10), 3000),
      (DateTime(2026, 7, 26), 7000),
      (DateTime(2026, 8, 20), 5000),
    ]) {
      await repository.addTransaction(
        TransactionDraft(
          type: RecordType.expense,
          occurredAt: date,
          amount: amount,
          categoryId: category.id,
          paymentMethodId: paymentMethod.id,
        ),
      );
    }

    final report = await repository.getReport(
      DateTime(2026, 7),
      today: DateTime(2026, 8),
    );

    expect(report.period.startDate, DateTime(2026, 7));
    expect(report.period.endDate, DateTime(2026, 7, 31));
    expect(report.totalExpense, 10000);
    expect(report.comparisonExpense, 10000);
    expect(report.previousMonthExpense, 2000);
    expect(report.previousComparisonEndDay, isNull);
    expect(report.transactions.map((item) => item.amount), [7000, 3000]);
    expect(
      report.dailyAmounts.map((item) => item.date),
      containsAll([DateTime(2026, 7, 10), DateTime(2026, 7, 26)]),
    );
    expect(
      report.dailyAmounts.map((item) => item.date),
      isNot(contains(DateTime(2026, 8, 20))),
    );
  });

  test('이번 달 비교는 양쪽 마감일까지 환불과 삭제를 반영한다', () async {
    final category = (await repository.listCategories()).first;
    final method = (await repository.listPaymentMethods()).first;
    final today = DateTime(2028, 3, 15, 9);
    for (final month in [2, 3]) {
      for (final (day, hour, amount, type, deleted) in [
        (1, 0, 1000, RecordType.expense, false),
        (15, 23, 200, RecordType.expense, false),
        (15, 23, 100, RecordType.refund, false),
        (15, 23, 600, RecordType.expense, true),
        (16, 0, 900, RecordType.expense, false),
      ]) {
        final id = await repository.addTransaction(
          TransactionDraft(
            type: type,
            occurredAt: DateTime(2028, month, day, hour),
            amount: amount,
            categoryId: category.id,
            paymentMethodId: method.id,
          ),
        );
        if (deleted) await repository.softDeleteTransaction(id);
      }
    }

    final report = await repository.getReport(DateTime(2028, 3), today: today);
    expect(report.totalExpense, 2000);
    expect(report.comparisonExpense, 1100);
    expect(report.previousMonthExpense, 1100);
    expect(report.previousComparisonEndDay, 15);

    final future = await repository.getReport(DateTime(2028, 4), today: today);
    expect(future.comparisonExpense, isNull);
    expect(future.previousMonthExpense, 0);
  });
}
