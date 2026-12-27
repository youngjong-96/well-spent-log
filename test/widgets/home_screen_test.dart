import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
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

class _HomeRepository extends Fake implements FinanceRepository {
  final anchors = <DateTime>[];

  @override
  Stream<int> get changes => const Stream.empty();

  @override
  Future<HomeSummary> getHomeSummary([DateTime? anchorDate]) async {
    final date = anchorDate!;
    anchors.add(date);
    final month = DateTime(date.year, date.month);
    return HomeSummary(
      month: month,
      monthlyExpense: Money(0),
      budgetUsages: [
        BudgetUsage(
          categoryId: 1,
          categoryName: '식비',
          spentAmount: Money(0),
          budgetAmount: Money(930000),
          colorHex: '#84B6E2',
        ),
      ],
      period: BudgetPeriodRange(
        startDate: month,
        endDate: DateTime(date.year, date.month + 1, 0),
      ),
      monthlyTransactions: const [],
    );
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  late DateTime now;
  late _HomeRepository repository;

  Future<void> pumpHome(WidgetTester tester, DateTime start) async {
    now = start;
    repository = _HomeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          financeRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: Scaffold(body: HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> resumeAt(WidgetTester tester, DateTime date) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = date;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  testWidgets('resume refreshes the month and allowance only on a new date', (
    tester,
  ) async {
    await pumpHome(tester, DateTime(2026, 12, 31, 20));
    expect(find.text('12월'), findsOneWidget);
    await resumeAt(tester, DateTime(2026, 12, 31, 23));
    expect(repository.anchors, [DateTime(2026, 12, 31)]);

    await resumeAt(tester, DateTime(2027, 1, 1, 8));
    expect(repository.anchors.last, DateTime(2027, 1, 1));
    expect(find.text('1월'), findsOneWidget);
    expect(find.text('오늘부터 하루 30,000원'), findsOneWidget);
  });

  testWidgets('resume refreshes the summary within the same month', (
    tester,
  ) async {
    await pumpHome(tester, DateTime(2027, 1, 1));
    await resumeAt(tester, DateTime(2027, 1, 2, 9));
    expect(repository.anchors.last, DateTime(2027, 1, 2));
    expect(find.text('오늘부터 하루 31,000원'), findsOneWidget);
  });

  testWidgets('pull to refresh advances today without a resume', (
    tester,
  ) async {
    await pumpHome(tester, DateTime(2026, 12, 31));
    now = DateTime(2027, 1, 1, 1);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(repository.anchors.last, DateTime(2027, 1, 1));
    expect(find.text('오늘부터 하루 30,000원'), findsOneWidget);
  });

  final today = DateTime(2026, 4, 15);
  final currentMonth = DateTime(2026, 4);
  const allowanceHeadline = '오늘부터 하루 12,300원';

  Future<void> pumpAllowance(
    WidgetTester tester, {
    required DateTime month,
    int totalBudget = 400000,
    bool hideFirst = false,
    int spent = 203200,
    int firstSpent = 0,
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
            categoryName: id == 1 ? '식비' : '교통',
            spentAmount: Money(id == 1 ? firstSpent : 0),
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

  Future<void> openComparison(WidgetTester tester) async {
    await tester.tap(find.text('날짜·예산 비교 보기'));
    await tester.pumpAndSettle();
    expect(find.text('날짜·예산 비교 접기'), findsOneWidget);
  }

  testWidgets('category over budget', (tester) async {
    await pumpAllowance(
      tester,
      month: currentMonth,
      spent: 212000,
      firstSpent: 212000,
    );
    expect(find.text('106%'), findsOneWidget);
    expect(find.text('12,000원'), findsOneWidget);
    expect(find.text('초과'), findsOneWidget);
  });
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
    expect(find.text('2개 · 사용률 · 남은 금액'), findsOneWidget);
    final details = find.bySemanticsLabel('식비 내역 보기');
    final first = tester.getTopLeft(details);
    final second = tester.getTopLeft(find.bySemanticsLabel('교통 내역 보기'));
    expect(first.dy, lessThan(second.dy));
    expect(first.dx, second.dx);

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
    void checkCollapsed() {
      expect(find.text('날짜·예산 비교 보기'), findsOneWidget);
      for (final label in ['날짜', '예산', '날짜 흐름과 예산 사용이 비슷해요 · 남은 16일']) {
        expect(find.text(label), findsNothing);
      }
      expect(
        find.descendant(
          of: hero,
          matching: find.byType(LinearProgressIndicator),
        ),
        findsNothing,
      );
    }

    checkCollapsed();
    await openComparison(tester);
    expect(hero, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.byType(LinearProgressIndicator)),
      findsNWidgets(2),
    );
    for (final label in [
      '날짜',
      '예산',
      '50% 지남',
      '50% 사용',
      '날짜 흐름과 예산 사용이 비슷해요 · 남은 16일',
    ]) {
      expect(
        find.descendant(of: hero, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(tester.widget<Card>(hero).clipBehavior, Clip.antiAlias);
    for (final text in [allowanceHeadline, '순항 중']) {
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
    expect(find.text('예산 안에서 잘 지내고 있어요.'), findsNothing);
    expect(
      find.bySemanticsLabel(
        '$allowanceHeadline 쓸 수 있어요. 남은 예산 196,800원을 남은 16일로 나눈 금액이에요. '
        '예산 안에서 잘 지내고 있어요. 순항 중.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('날짜·예산 비교 접기'));
    await tester.pumpAndSettle();
    checkCollapsed();

    semantics.dispose();
  });

  for (final month in [DateTime(2026, 3), DateTime(2026, 5)]) {
    testWidgets('hides the daily allowance for month ${month.month}', (
      tester,
    ) async {
      await pumpAllowance(tester, month: month);
      await openComparison(tester);
      expect(find.text(month.month == 3 ? '100% 지남' : '0% 지남'), findsOneWidget);
      expect(
        find.text(month.month == 3 ? '지난 달의 예산 50%를 사용했어요' : '아직 시작하지 않은 달이에요'),
        findsOneWidget,
      );
      expect(find.textContaining('오늘부터 하루'), findsNothing);
      expect(find.text('예산 안에서 잘 지내고 있어요.'), findsNothing);
    });
  }

  testWidgets('hides the daily allowance when there is no budget', (
    tester,
  ) async {
    await pumpAllowance(tester, month: currentMonth, totalBudget: 0);
    expect(find.text('이번 달 203,200원 사용'), findsOneWidget);
    expect(find.text('예산 미설정'), findsNWidgets(3));
    await openComparison(tester);
    expect(find.text('예산 없음'), findsOneWidget);
    expect(find.text('관리에서 예산을 설정하면 날짜와 비교해 드려요'), findsOneWidget);
    expect(find.textContaining('오늘부터 하루'), findsNothing);
    expect(find.textContaining('천천히 가볼까요?'), findsNothing);
  });

  testWidgets('shows a supportive caution when spending exceeds the budget', (
    tester,
  ) async {
    await pumpAllowance(tester, month: currentMonth, spent: 412300);
    await openComparison(tester);
    expect(find.text('예산을 12,300원 넘었어요 · 남은 16일'), findsOneWidget);
    expect(find.text('103% 사용'), findsOneWidget);
    expect(
      tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .elementAt(1)
          .value,
      1,
    );
    expect(find.text('예산 초과'), findsOneWidget);
    expect(find.text('남은 16일은 천천히 가볼까요?'), findsOneWidget);
    expect(find.text('이번 달 예산을 12,300원 넘었어요.'), findsOneWidget);
    expect(find.textContaining('오늘부터 하루'), findsNothing);
  });

  for (final (month, spent, message) in [
    (4, 100000, '날짜보다 예산 25%p 덜 썼어요 · 남은 16일'),
    (4, 250000, '날짜보다 예산 12%p 더 썼어요 · 남은 16일'),
    (4, 400000, '예산을 모두 썼어요 · 남은 16일'),
    (3, 410000, '지난 달 예산을 10,000원 넘었어요'),
  ]) {
    testWidgets(message, (tester) async {
      await pumpAllowance(tester, month: DateTime(2026, month), spent: spent);
      await openComparison(tester);
      expect(find.text(message), findsOneWidget);
    });
  }
  testWidgets('shows saving pace', (tester) async {
    await pumpAllowance(tester, month: currentMonth, spent: 100000);
    expect(find.text('아끼는 중'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('지금 속도라면 예산이 넉넉히 남아요')),
      findsOneWidget,
    );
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
        find.bySemanticsLabel(
          RegExp(day == 30 ? '오늘은 이번 달 마지막 날' : '이번 달도 차근차근'),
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
      final headline = find.text('오늘부터 하루 9,375원');
      expect(find.text('조금 빨라요'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('이번 달은 지출이 조금 빨라요')), findsOneWidget);
      expect(
        tester.widget<Text>(headline).style?.color,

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
    expect(find.text('사용한 금액'), findsNothing);
    expect(find.text('전체 예산'), findsNothing);
    expect(find.text('100,000원 중 35,000원 사용'), findsOneWidget);
    await openComparison(tester);
    expect(find.text('35% 사용'), findsOneWidget);
    await tester.ensureVisible(find.text('식비'));

    expect(find.text('이번 달 진행률'), findsNothing);
    expect(find.text('카테고리별 예산'), findsOneWidget);
    expect(find.text('이번 달 지출 내역'), findsNothing);
    expect(find.byType(TransactionListTile), findsNothing);
    expect(find.text('30%'), findsOneWidget);

    expect(find.text('70,000원'), findsOneWidget);
    expect(find.text('남음'), findsOneWidget);
    await tester.tap(find.text('식비'));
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
