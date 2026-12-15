import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/domain/models/budget_period_range.dart';
import 'package:well_spent_log/src/domain/models/budget_usage.dart';
import 'package:well_spent_log/src/domain/models/home_summary.dart';
import 'package:well_spent_log/src/domain/models/money.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/domain/usecases/calculate_daily_allowance.dart';
import 'package:well_spent_log/src/features/home/daily_allowance_tone.dart';
import 'package:well_spent_log/src/features/home/home_screen.dart';
import 'package:well_spent_log/src/shared/formatters.dart';
import 'package:well_spent_log/src/shared/widgets/transaction_list_tile.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  final today = DateTime(2026, 4, 15);
  final currentMonth = DateTime(2026, 4);
  const allowanceHeadline = '오늘부터 하루 12,300원 쓸 수 있어요';

  Future<void> pumpAllowance(
    WidgetTester tester, {
    required DateTime month,
    int totalBudget = 400000,
    bool hideFirst = false,
    int spent = 203200,
    int day = 15,
    ThemeData? theme,
    double textScale = 1,
  }) async {
    final summary = HomeSummary(
      monthlyExpense: Money(spent),
      month: month,
      budgetUsages: [
        for (final id in [1, 2])
          BudgetUsage(
            categoryId: id,
            isHidden: hideFirst && id == 1,
            categoryName: '식비',
            spentAmount: Money.zero,
            budgetAmount: Money(totalBudget ~/ 2),
            colorHex: '#84B6E2',
          ),
      ],
      period: BudgetPeriodRange(
        startDate: month,
        endDate: DateTime(month.year, month.month + 1, 0),
      ),
      monthlyTransactions: const [],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [homeSummaryProvider.overrideWith((ref) async => summary)],
        child: MaterialApp(
          theme: theme ?? AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: HomeScreen(now: () => DateTime(today.year, today.month, day)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('hidden budget stays in the card count and daily allowance', (
    tester,
  ) async {
    await pumpAllowance(tester, month: currentMonth, hideFirst: true);
    expect(find.text(allowanceHeadline), findsOneWidget);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(find.text('숨김'), findsOneWidget);
    expect(find.text('2개'), findsOneWidget);
    final details = find.text('내역 보기').first;
    await tester.ensureVisible(details);
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.text('식비 · 숨김'), findsOneWidget);
  });

  testWidgets('shows the daily amount, calculation and pace for this month', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpAllowance(tester, month: currentMonth);
    expect(find.text(allowanceHeadline), findsOneWidget);
    final hero = find.ancestor(
      of: find.text('이번 달 남은 예산'),
      matching: find.byType(Card),
    );
    expect(hero, findsOneWidget);
    expect(tester.widget<Card>(hero).clipBehavior, Clip.antiAlias);
    for (final text in [allowanceHeadline, '순항 중', '예산 안에서 잘 지내고 있어요.']) {
      expect(
        find.descendant(of: hero, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(
      find.bySemanticsLabel(
        '이번 달 남은 예산 196,800원, 사용한 금액 203,200원, 전체 예산 400,000원',
      ),
      findsOneWidget,
    );
    expect(find.text('예산 안에서 잘 지내고 있어요.'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '$allowanceHeadline. 남은 예산 196,800원을 남은 16일로 나눈 금액이에요. '
        '예산 안에서 잘 지내고 있어요. 순항 중.',
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  for (final month in [DateTime(2026, 3), DateTime(2026, 5)]) {
    testWidgets('hides the daily allowance for month ${month.month}', (
      tester,
    ) async {
      await pumpAllowance(tester, month: month);
      expect(find.textContaining('오늘부터 하루'), findsNothing);
      expect(find.text('예산 안에서 잘 지내고 있어요.'), findsNothing);
    });
  }

  testWidgets('hides the daily allowance when there is no budget', (
    tester,
  ) async {
    await pumpAllowance(tester, month: currentMonth, totalBudget: 0);
    expect(find.textContaining('오늘부터 하루'), findsNothing);
    expect(find.textContaining('천천히 가볼까요?'), findsNothing);
  });

  testWidgets('shows a supportive caution when spending exceeds the budget', (
    tester,
  ) async {
    await pumpAllowance(tester, month: currentMonth, spent: 412300);
    expect(find.text('예산 초과'), findsOneWidget);
    expect(find.text('남은 16일은 천천히 가볼까요?'), findsOneWidget);
    expect(find.text('이번 달 예산을 12,300원 넘었어요.'), findsOneWidget);
    expect(find.textContaining('오늘부터 하루'), findsNothing);
  });

  testWidgets('shows saving pace', (tester) async {
    await pumpAllowance(tester, month: currentMonth, spent: 100000);
    expect(find.text('아끼는 중'), findsOneWidget);
    expect(find.text('지금 속도라면 예산이 넉넉히 남아요. 잘하고 있어요!'), findsOneWidget);
  });

  for (final (day, spent) in [
    (1, 10000),
    (2, 10000),
    (3, 10000),
    (15, 0),
    (30, 200000),
  ]) {
    testWidgets('neutral allowance on day $day with $spent spent', (
      tester,
    ) async {
      await pumpAllowance(tester, month: currentMonth, day: day, spent: spent);
      expect(find.textContaining('오늘부터 하루'), findsOneWidget);
      expect(
        find.text(
          day == 30 ? '오늘은 이번 달 마지막 날이에요. 가볍게 마무리해 봐요.' : '이번 달도 차근차근 시작해 봐요.',
        ),
        findsOneWidget,
      );
      for (final badge in ['아끼는 중', '순항 중', '조금 빨라요', '예산 초과']) {
        expect(find.text(badge), findsNothing);
      }
    });
  }

  for (final brightness in Brightness.values) {
    for (final pace in BudgetPace.values) {
      test('$pace text contrast in $brightness', () {
        final tone = toneFor(pace, brightness);
        expect(
          contrastRatio(tone.foreground, tone.background),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(tone.foreground, tone.pill),
          greaterThanOrEqualTo(4.5),
        );
      });
    }
  }

  for (final theme in [AppTheme.light, AppTheme.dark]) {
    testWidgets('wraps allowance and caution at 1.5 in ${theme.brightness}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpAllowance(
        tester,
        month: currentMonth,
        spent: 250000,
        theme: theme,
        textScale: 1.5,
      );
      final headline = find.text('오늘부터 하루 9,375원 쓸 수 있어요');
      expect(find.text('조금 빨라요'), findsOneWidget);
      final caution = find.text('이번 달은 지출이 조금 빨라요. 남은 날은 천천히 가볼까요?');
      expect(headline, findsOneWidget);
      expect(caution, findsOneWidget);
      expect(tester.getSize(headline).height, greaterThan(30));
      expect(tester.getSize(caution).height, greaterThan(30));
      expect(
        tester.widget<Text>(caution).style?.color,
        toneFor(BudgetPace.fast, theme.brightness).foreground,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    for (final hex in [
      '#D8E8F5',
      '#84B6E2',
      '#294761',
      '#2F6FEB',
      '#123456',
      '#ABCDEF',
    ]) {
      testWidgets('$brightness budget fill contrasts with the track for $hex', (
        tester,
      ) async {
        final month = DateTime(2026, 11);
        final summary = HomeSummary(
          monthlyExpense: const Money(30),
          month: month,
          budgetUsages: [
            BudgetUsage(
              categoryId: 1,
              categoryName: 'Test budget',
              spentAmount: const Money(30),
              budgetAmount: const Money(100),
              colorHex: hex,
            ),
          ],
          period: BudgetPeriodRange(
            startDate: month,
            endDate: DateTime(2026, 11, 30),
          ),
          monthlyTransactions: const [],
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              homeSummaryProvider.overrideWith((ref) async => summary),
            ],
            child: MaterialApp(
              theme: brightness == Brightness.light
                  ? AppTheme.light
                  : AppTheme.dark,
              home: Scaffold(body: HomeScreen(onOpenCategoryDetails: (_) {})),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final bar = tester.widget<LinearProgressIndicator>(
          find.descendant(
            of: find.ancestor(
              of: find.text('Test budget'),
              matching: find.byType(Card),
            ),
            matching: find.byType(LinearProgressIndicator),
          ),
        );
        expect(bar.value, 0.3);
        final fill = bar.color!.computeLuminance();
        final track = bar.backgroundColor!.computeLuminance();
        final contrast = fill > track
            ? (fill + 0.05) / (track + 0.05)
            : (track + 0.05) / (fill + 0.05);
        expect(contrast, greaterThanOrEqualTo(3));
      });
    }
  }

  testWidgets('홈은 요약과 예산만 표시하고 카테고리 내역을 바로 연다', (tester) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int? openedCategory;
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    final summary = HomeSummary(
      monthlyExpense: const Money(35000),
      month: month,
      budgetUsages: const [
        BudgetUsage(
          categoryId: 1,
          categoryName: '식비',
          spentAmount: Money(30000),
          budgetAmount: Money(100000),
          colorHex: '#84B6E2',
        ),
      ],
      period: BudgetPeriodRange(
        startDate: month,
        endDate: DateTime(month.year, month.month + 1, 0),
      ),
      monthlyTransactions: [
        TransactionRecord(
          id: 1,
          type: RecordType.expense,
          occurredAt: DateTime(month.year, month.month, 2),
          amount: 30000,
          memo: '장보기',
          categoryId: 1,
          categoryName: '식비',
        ),
        TransactionRecord(
          id: 2,
          type: RecordType.expense,
          occurredAt: DateTime(month.year, month.month, 1),
          amount: 5000,
          memo: '버스',
          categoryId: 2,
          categoryName: '교통',
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [homeSummaryProvider.overrideWith((ref) async => summary)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: HomeScreen(
              onOpenCategoryDetails: (id) => openedCategory = id,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('이번 달 남은 예산'), findsOneWidget);
    expect(find.text('65,000원'), findsOneWidget);
    expect(find.text('사용한 금액'), findsOneWidget);
    expect(find.text('전체 예산'), findsOneWidget);
    expect(find.text('35,000원'), findsOneWidget);
    expect(find.text('100,000원'), findsOneWidget);
    expect(find.text('35% 사용'), findsOneWidget);
    expect(find.text('이번 달 진행률'), findsOneWidget);
    expect(find.text('${now.day}일 오늘'), findsOneWidget);
    expect(find.text('이번 달 지출 내역'), findsNothing);
    expect(find.byType(TransactionListTile), findsNothing);
    expect(find.text('30%'), findsOneWidget);

    await tester.tap(find.text('식비'));
    await tester.pump();
    expect(find.text('30,000원 / 100,000원'), findsOneWidget);

    await tester.tap(find.text('내역 보기'));
    await tester.pumpAndSettle();
    expect(find.text('장보기'), findsOneWidget);
    expect(find.text('버스'), findsNothing);
    expect(find.text('전체 내역에서 보기'), findsOneWidget);

    await tester.tap(find.text('전체 내역에서 보기'));
    await tester.pumpAndSettle();
    expect(openedCategory, 1);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
