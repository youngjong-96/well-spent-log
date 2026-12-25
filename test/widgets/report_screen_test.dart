import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/domain/models/budget_period_range.dart';
import 'package:well_spent_log/src/domain/models/report_summary.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/features/report/report_screen.dart';
import 'package:well_spent_log/src/shared/formatters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('ko_KR');
    for (final (family, asset) in [
      (
        'Moneygraphy',
        'assets/fonts/Moneygraphy Font/TTF/Moneygraphy-Rounded.ttf',
      ),
      ('NotoSansKR', 'assets/fonts/NotoSansKR-Variable.ttf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
  });

  void checkBreakdown(
    WidgetTester tester,
    String label,
    int amount,
    String share,
  ) {
    expect(tester.takeException(), isNull);
    final heading = tester.getRect(find.text('어디에 썼나요'));
    final caption = find.text(label);
    final bounds = tester.getRect(caption);
    final paragraph = tester.renderObject<RenderParagraph>(caption);
    expect(
      paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: label.length),
          )
          .map((box) => box.top)
          .toSet(),
      hasLength(1),
    );
    expect(bounds.center.dy, closeTo(heading.center.dy, 1));
    expect(bounds.left, greaterThanOrEqualTo(heading.right + 12));
    expect(
      bounds.right,
      closeTo(tester.getSize(find.byType(Scaffold)).width - 16, 1),
    );

    final indicator = find.byType(LinearProgressIndicator).first;
    final row = find
        .ancestor(of: indicator, matching: find.byType(InkWell))
        .first;
    Rect cell(String text) =>
        tester.getRect(find.descendant(of: row, matching: find.text(text)));
    final name = cell('식비');
    final value = cell(formatWon(amount));
    final percent = cell(share);
    final bar = tester.getRect(indicator);
    expect(value.center.dy, closeTo(name.center.dy, 1));
    expect(value.left, greaterThanOrEqualTo(name.right + 7));
    expect(percent.top, greaterThan(value.bottom));
    expect(percent.right, closeTo(value.right, 1));
    expect(bar.center.dy, closeTo(percent.center.dy, 1));
    expect(bar.left, closeTo(name.left, 1));
    expect(percent.left - bar.right, closeTo(8, 1));
  }

  Future<void> pumpAnnual(
    WidgetTester tester,
    List<int> totals, {
    bool populated = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportProvider.overrideWith(
            (ref, month) async => ReportSummary(
              totalExpense: 0,
              comparisonExpense: 0,
              previousMonthExpense: 0,
              remainingBudget: 0,
              period: BudgetPeriodRange(
                startDate: month,
                endDate: DateTime(month.year, month.month + 1, 0),
              ),
              budgetUsages: const [],
              dailyAmounts: const [],
              paymentMethodAmounts: const [],
              transactions: const [],
            ),
          ),

          annualReportProvider.overrideWith(
            (ref, year) async => AnnualSummary(
              year: year,
              monthlyTotals: totals,
              categoryTotals: populated
                  ? const [
                      NamedAmount(name: '생활', amount: 1000),
                      NamedAmount(name: '식비', amount: 3000),
                    ]
                  : const [],
              categoryTrends: populated
                  ? [
                      CategoryAnnualTrend(
                        name: '생활',
                        colorHex: '#84B6E2',
                        monthlyAmounts: List.filled(12, 0)..[1] = 1000,
                      ),
                      CategoryAnnualTrend(
                        name: '식비',
                        colorHex: '#294761',
                        monthlyAmounts: List.filled(12, 0)..[0] = 3000,
                      ),
                    ]
                  : const [],
            ),
          ),
        ],
        child: MaterialApp(
          theme: populated ? AppTheme.dark : AppTheme.light,
          home: Scaffold(body: ReportScreen(now: DateTime(2026, 6, 10))),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('연간'));
    await tester.pumpAndSettle();
  }

  testWidgets('연간 요약은 환불을 반영하고 올해와 지난 해의 평균 기준을 구분한다', (tester) async {
    await pumpAnnual(
      tester,
      List.filled(12, 0)
        ..[0] = -1000
        ..[4] = 121005,
    );
    expect(find.text('2026년 총지출'), findsOneWidget);
    expect(find.text('120,005원'), findsOneWidget);
    expect(find.text('월평균 (6개월)'), findsOneWidget);
    expect(find.text('20,001원'), findsOneWidget);

    expect(find.text('가장 많이 쓴 달 · 5월 121,005원'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 기간'));
    await tester.pumpAndSettle();
    expect(find.text('120,005원'), findsOneWidget);
    expect(find.text('월평균 (12개월)'), findsOneWidget);
    expect(find.text('10,000원'), findsOneWidget);
    expect(find.text('가장 많이 쓴 달 · 5월 121,005원'), findsOneWidget);
  });

  testWidgets(
    'annual breakdown, selectable category chart and table navigation at 360dp',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 2600);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpAnnual(
        tester,
        List.filled(12, 0)
          ..[0] = 3000
          ..[1] = 1000,
        populated: true,
      );
      checkBreakdown(tester, '연간 카테고리 비중', 3000, '75%');
      expect(find.text('가장 큰 비중 · 식비 75%'), findsOneWidget);
      expect(find.byKey(const ValueKey('report-donut')), findsOneWidget);
      expect(
        tester
            .widgetList<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .map((w) => w.value),
        [.75, .25],
      );
      final chips = find.byType(ChoiceChip);
      expect(tester.widget<ChoiceChip>(chips.first).selected, isTrue);
      final first = find.byKey(const ValueKey('report-bar-0'));
      expect(first, findsNWidgets(2));
      expect(tester.getSize(first.last).height, greaterThan(100));
      await tester.tap(chips.last);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chips.last).selected, isTrue);
      expect(tester.getSize(first.last).height, lessThan(5));
      await tester.tap(find.text('표'));
      await tester.pumpAndSettle();
      expect(first, findsOneWidget);
      await tester.tap(find.text('9월').first);
      await tester.pumpAndSettle();
      expect(find.text('2026년 9월'), findsOneWidget);
      expect(find.text('일별 흐름'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('최고 지출이 같은 달을 요약한다', (tester) async {
    await pumpAnnual(
      tester,
      List.filled(12, 0)
        ..[2] = 5000
        ..[4] = 5000,
    );
    expect(find.text('가장 많이 쓴 달 · 3월 외 1개 5,000원'), findsOneWidget);
  });

  testWidgets('지출이 없는 해에도 선택한 달의 월간 보고서를 연다', (tester) async {
    await pumpAnnual(tester, List.filled(12, 0));
    expect(find.byKey(const ValueKey('report-donut')), findsNothing);
    await tester.tap(find.byTooltip('이전 기간'));
    await tester.pumpAndSettle();
    final slot = find.byKey(const ValueKey('report-slot-10'));
    await tester.ensureVisible(slot);
    await tester.pumpAndSettle();
    await tester.tap(slot);
    await tester.pumpAndSettle();
    expect(find.text('2025년 11월'), findsOneWidget);
    expect(find.text('일별 흐름'), findsOneWidget);
    expect(find.text('2026년 총지출'), findsNothing);
  });

  testWidgets('월간 보고서는 같은 이름의 카테고리를 각각 표시하고 차트로 전환한다', (tester) async {
    tester.view.physicalSize = const Size(360, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime.now();
    final month = DateTime(now.year, now.month);
    final firstExpense = TransactionRecord(
      id: 1,
      type: RecordType.expense,
      occurredAt: DateTime(now.year, now.month, 1),
      amount: 10000,
      memo: '장보기',
      categoryId: 1,
      categoryName: '식비',
      paymentMethodId: 1,
      paymentMethodName: '현금',
    );
    final largestExpense = TransactionRecord(
      id: 2,
      type: RecordType.expense,
      occurredAt: DateTime(now.year, now.month, 2),
      amount: 20000,
      memo: '병원',
      categoryId: 2,
      categoryName: '식비',
      paymentMethodId: 1,
      paymentMethodName: '현금',
    );
    (DateTime, int, String)? category;
    String? payment;
    final report = ReportSummary(
      totalExpense: 30000,
      comparisonExpense: 30000,
      previousMonthExpense: 20000,
      previousComparisonEndDay: 28,
      remainingBudget: 70000,
      period: BudgetPeriodRange(
        startDate: month,
        endDate: DateTime(now.year, now.month + 1, 0),
      ),
      budgetUsages: const [],
      dailyAmounts: [
        DailyAmount(date: firstExpense.occurredAt, amount: 10000),
        DailyAmount(date: largestExpense.occurredAt, amount: 20000),
      ],
      paymentMethodAmounts: const [
        NamedAmount(name: '현금', amount: 18000),
        NamedAmount(name: '카드', amount: 12000),
      ],
      transactions: [firstExpense, largestExpense],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportProvider.overrideWith((ref, selectedMonth) async => report),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: ReportScreen(
              now: now,
              onOpenCategoryTransactions: (m, id, name) =>
                  category = (m, id, name),
              onOpenPaymentMethodTransactions: (m, name) => payment = name,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('${now.month}월 총지출'), findsOneWidget);
    expect(find.text('남은 예산'), findsOneWidget);
    expect(find.text('70,000원'), findsOneWidget);
    expect(find.text('지난달 같은 기간보다 50% 증가'), findsOneWidget);
    expect(find.text('하루 평균 ${formatWon(30000 ~/ now.day)}'), findsOneWidget);
    expect(find.text('최대 20,000원 · 병원'), findsOneWidget);
    expect(find.byKey(const ValueKey('report-donut')), findsOneWidget);
    checkBreakdown(tester, '카테고리별 비중', 20000, '67%');
    final bars = find.byType(LinearProgressIndicator);
    expect(
      tester.widgetList<LinearProgressIndicator>(bars).map((w) => w.value),
      [2 / 3, 1 / 3],
    );
    await tester.tap(bars.first);
    expect(category, (month, 2, '식비'));
    await tester.tap(bars.last);
    expect(category, (month, 1, '식비'));
    final stack = find.byKey(const ValueKey('payment-stack'));
    final segments = find.descendant(
      of: stack,
      matching: find.byType(ColoredBox),
    );
    expect(segments, findsNWidgets(2));
    expect(
      tester.getSize(segments.first).width,
      closeTo(tester.getSize(stack).width * .6, .01),
    );
    await tester.tap(find.text('현금'));
    expect(payment, '현금');
    final tooltipMessage = '${now.month}/1 · ${formatWon(10000)}';
    final barTooltip = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == tooltipMessage,
    );
    expect(find.text('지출 상세'), findsNothing);
    expect(find.text(formatWon(10000)), findsWidgets);
    expect(barTooltip, findsOneWidget);
    await tester.tap(barTooltip);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(tooltipMessage), findsOneWidget);

    await tester.tap(find.text('표').first);
    await tester.pumpAndSettle();
    expect(barTooltip, findsNothing);
    expect(find.text(formatWon(10000)), findsNWidgets(2));
    await tester.tap(find.text('차트'));
    await tester.pumpAndSettle();
    expect(barTooltip, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('비교할 지출이 없거나 미래의 달이면 기간에 맞게 안내한다', (tester) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportProvider.overrideWith(
            (ref, month) async => ReportSummary(
              totalExpense: 500,
              comparisonExpense: month.isAfter(currentMonth) ? null : 500,
              previousMonthExpense: 0,
              previousComparisonEndDay: month == currentMonth ? 1 : null,
              remainingBudget: 0,
              period: BudgetPeriodRange(
                startDate: month,
                endDate: DateTime(month.year, month.month + 1, 0),
              ),
              budgetUsages: const [],
              dailyAmounts: const [],
              paymentMethodAmounts: const [],
              transactions: const [],
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ReportScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('지난달 같은 기간 지출 없음'), findsOneWidget);

    await tester.tap(find.byTooltip('이전 기간'));
    await tester.pumpAndSettle();
    expect(find.text('전월 지출 없음'), findsOneWidget);

    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('다음 기간'));
      await tester.pumpAndSettle();
    }
    expect(find.text('아직 시작하지 않은 달이에요'), findsOneWidget);
    expect(find.text('전월 지출 없음'), findsNothing);
    final today = DateTime.now();
    final next = DateTime(today.year, today.month + 1);
    await tester.tap(find.text(formatMonth(next)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('이전 연도'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4월').last);
    await tester.pumpAndSettle();
    expect(find.text(formatMonth(DateTime(next.year - 1, 4))), findsWidgets);
  });

  for (final (width, scale) in [
    for (final width in [320.0, 360.0, 384.0])
      for (final scale in [1.0, 1.3, 1.5]) (width, scale),
    (800.0, 1.5),
  ]) {
    testWidgets('date axes fit at $width dp and scale $scale', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 2400);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            reportProvider.overrideWith(
              (ref, month) async => ReportSummary(
                totalExpense: 0,
                comparisonExpense: 0,
                previousMonthExpense: 0,
                remainingBudget: 0,
                period: BudgetPeriodRange(
                  startDate: month,
                  endDate: DateTime(month.year, month.month + 1, 0),
                ),
                budgetUsages: const [],
                dailyAmounts: const [],
                paymentMethodAmounts: const [],
                transactions: const [],
              ),
            ),
            annualReportProvider.overrideWith(
              (ref, year) async => AnnualSummary(
                year: year,
                monthlyTotals: List.filled(12, 0),
                categoryTotals: const [],
                categoryTrends: [
                  CategoryAnnualTrend(
                    name: '식비',
                    colorHex: '#84B6E2',
                    monthlyAmounts: List.filled(12, 0),
                  ),
                ],
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ReportScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      void verifyTicks(List<String> labels) {
        Finder inChart(Finder finder) => find.descendant(
          of: find.byKey(const ValueKey('period-chart')),
          matching: finder,
        );
        final ticks = inChart(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                  'report-date-tick-',
                ),
          ),
        );
        final elements = ticks.evaluate().toList();
        expect(elements.length, greaterThanOrEqualTo(3));
        final texts = elements
            .map((element) => element.widget as Text)
            .toList();
        final step = labels.indexOf(texts[1].data!);
        expect(step, greaterThan(0));
        final expectedIndices = [
          for (var index = 0; index < labels.length; index += step) index,
        ];
        expect(
          texts.map((text) => text.data),
          expectedIndices.map((index) => labels[index]),
        );

        final spacing =
            tester.getCenter(find.byWidget(texts[1])).dx -
            tester.getCenter(find.byWidget(texts.first)).dx;
        Rect? previous;
        for (final (position, text) in texts.indexed) {
          expect(text.maxLines, 1);
          expect(text.softWrap, isFalse);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.byWidget(text),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final bounds = tester.getRect(find.byWidget(text));
          expect(bounds.left, greaterThanOrEqualTo(0));
          expect(bounds.right, lessThanOrEqualTo(width));
          final bar = inChart(
            find.byKey(ValueKey('report-bar-${expectedIndices[position]}')),
          );
          expect(bounds.center.dx, closeTo(tester.getCenter(bar).dx, 0.01));
          if (previous != null) {
            expect(bounds.left, greaterThan(previous.right));
            expect(
              bounds.center.dx - previous.center.dx,
              closeTo(spacing, 0.01),
            );
          }
          previous = bounds;
        }
        expect(tester.takeException(), isNull);
      }

      final now = DateTime.now();
      var month = DateTime(now.year, now.month);
      // Find a real example of each month length near the initial period.
      final monthsByLength = <int, DateTime>{};
      for (var offset = 0; monthsByLength.length < 4; offset++) {
        for (final delta in [-offset, offset]) {
          final candidate = DateTime(now.year, now.month + delta);
          final length = DateTime(candidate.year, candidate.month + 1, 0).day;
          monthsByLength.putIfAbsent(length, () => candidate);
        }
      }
      for (final entry in monthsByLength.entries) {
        final target = entry.value;
        while (month != target) {
          final delta = month.isBefore(target) ? 1 : -1;
          await tester.tap(find.byTooltip(delta == 1 ? '다음 기간' : '이전 기간'));
          await tester.pumpAndSettle();
          month = DateTime(month.year, month.month + delta);
        }
        verifyTicks([
          for (var day = 1; day <= entry.key; day++) '${month.month}/$day',
        ]);
      }
      final monthLabels = List.generate(12, (index) => '${index + 1}월');
      await tester.tap(find.text('연간'));
      await tester.pumpAndSettle();
      verifyTicks(monthLabels);
      await tester.tap(find.byTooltip('연도 선택'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('이전 연도'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('선택'));
      await tester.pumpAndSettle();
      expect(find.text('${month.year - 1}년'), findsWidgets);
    });
  }

  testWidgets('refunds are drawn below the zero line', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 1800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          reportProvider.overrideWith(
            (ref, month) async => ReportSummary(
              totalExpense: 50,
              comparisonExpense: 50,
              previousMonthExpense: -50,
              remainingBudget: 0,
              period: BudgetPeriodRange(
                startDate: month,
                endDate: DateTime(month.year, month.month + 1, 0),
              ),
              budgetUsages: const [],
              dailyAmounts: [
                DailyAmount(date: month, amount: 100),
                DailyAmount(
                  date: DateTime(month.year, month.month, 2),
                  amount: -50,
                ),
              ],
              paymentMethodAmounts: const [],
              transactions: const [],
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ReportScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('이전 기간'));
    await tester.pumpAndSettle();
    expect(find.text('지난달보다 200% 증가'), findsOneWidget);
    final positive = tester.getRect(find.byKey(const ValueKey('report-bar-0')));
    final negative = tester.getRect(find.byKey(const ValueKey('report-bar-1')));
    expect(negative.top, closeTo(positive.bottom, 0.01));
    expect(negative.height, closeTo(positive.height / 2, 0.01));
    expect(tester.takeException(), isNull);
  });
}
