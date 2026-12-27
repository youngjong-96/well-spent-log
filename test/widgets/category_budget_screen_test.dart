import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/domain/models/budget_usage.dart';
import 'package:well_spent_log/src/domain/models/category.dart';
import 'package:well_spent_log/src/domain/models/home_summary.dart';
import 'package:well_spent_log/src/domain/models/money.dart';
import 'package:well_spent_log/src/features/manage/category_budget_screen.dart';

class _Repository extends Fake implements FinanceRepository {
  final revisions = StreamController<int>.broadcast();
  final amounts = {DateTime(2026, 12): 300000, DateTime(2027): 10000};

  @override
  Stream<int> get changes => revisions.stream;

  @override
  Future<List<SpendingCategory>> listCategories({
    bool includeInactive = false,
  }) async => [
    for (final id in [1, 2])
      SpendingCategory(
        id: id,
        name: '항목$id',
        colorHex: '#123456',
        sortOrder: id,
        isActive: true,
      ),
  ];

  @override
  Future<List<HiddenCategory>> listHiddenCategories() async => [];

  @override
  Future<HomeSummary> getHomeSummary([DateTime? anchorDate]) async {
    final month = anchorDate ?? DateTime(2026, 12);
    return HomeSummary(
      month: month,
      monthlyExpense: Money.zero,
      period: HomeSummary.empty.period,
      monthlyTransactions: const [],
      budgetUsages: [
        for (final entry in {
          1: amounts[month] ?? 0,
          2: 200000,
          3: 900000,
        }.entries)
          BudgetUsage(
            categoryId: entry.key,
            categoryName: '항목${entry.key}',
            spentAmount: Money.zero,
            budgetAmount: Money(entry.value),
            colorHex: '#123456',
            isHidden: entry.key == 3,
          ),
      ],
    );
  }

  @override
  Future<void> setBudget({
    required int categoryId,
    required int amount,
    DateTime? anchor,
  }) async {
    expect(categoryId, 1);
    amounts[anchor!] = amount;
    revisions.add(amount);
  }
}

void main() {
  late _Repository repo;
  Future<void> mount(WidgetTester tester) async {
    repo = _Repository();
    addTearDown(repo.revisions.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => DateTime(2026, 12)),
          financeRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: CategoryBudgetScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> edit(WidgetTester tester, String value) async {
    await tester.tap(find.text('항목1'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining(RegExp(r'\+\s*\d|초기화')), findsNothing);
    await tester.enterText(find.byType(TextFormField), value);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
  }

  testWidgets('active budgets update after editing, clearing and adding', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('2026년 12월 총 예산'), findsOneWidget);
    expect(find.text('500,000원'), findsOneWidget);
    await edit(tester, '400000');
    expect(find.text('600,000원'), findsOneWidget);
    await edit(tester, '');
    expect(find.text('200,000원'), findsNWidgets(2));
    await edit(tester, '50000');
    expect(find.text('250,000원'), findsOneWidget);
  });

  testWidgets('month navigation keeps edits in the selected month', (
    tester,
  ) async {
    await mount(tester);
    await tester.tap(find.byTooltip('다음 달'));
    await tester.pumpAndSettle();
    expect(find.text('2027년 1월 총 예산'), findsOneWidget);
    expect(find.text('210,000원'), findsOneWidget);
    await edit(tester, '20000');
    expect(find.text('220,000원'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pumpAndSettle();
    expect(find.text('2026년 12월 총 예산'), findsOneWidget);
    expect(find.text('500,000원'), findsOneWidget);
  });
}
