import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/features/calendar/calendar_screen.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/shared/formatters.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('무지출은 환불만 있는 날을 포함하고 지출과 미래 날짜를 제외한다', (tester) async {
    var now = DateTime(2026, 12, 5, 23, 59, 59);
    TransactionRecord record(int id, int day, RecordType type) =>
        TransactionRecord(
          id: id,
          type: type,
          occurredAt: DateTime(2026, 12, day),
          amount: 100,
          memo: '',
        );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => now),
          monthTransactionsProvider.overrideWith(
            (ref, month) async => month == DateTime(2026, 12)
                ? [
                    record(1, 2, RecordType.refund),
                    record(2, 3, RecordType.expense),
                    record(3, 4, RecordType.expense),
                    record(4, 4, RecordType.refund),
                  ]
                : [],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: CalendarScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('이번 달 무지출 3일'), findsOneWidget);
    expect(find.text(formatAmount(-100)), findsWidgets);
    for (var day = 1; day <= 6; day++) {
      final mark = find.descendant(
        of: find.widgetWithText(InkWell, '$day'),
        matching: find.byIcon(Icons.check_rounded),
      );
      expect(mark, [1, 2, 5].contains(day) ? findsOneWidget : findsNothing);
    }
    now = DateTime(2026, 12, 6);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('이번 달 무지출 4일'), findsOneWidget);
    await tester.tap(find.byTooltip('다음 달'));
    await tester.pumpAndSettle();
    expect(find.textContaining('무지출'), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2027, 1, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('이번 달 무지출 1일'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 달'));
    await tester.pumpAndSettle();
    expect(find.text('12월 무지출 29일'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('주별 합계 표시와 숨기기 (${dark ? 'dark' : 'light'})', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            monthTransactionsProvider.overrideWith((ref, month) async => []),
          ],
          child: MaterialApp(
            theme: dark ? AppTheme.dark : AppTheme.light,
            home: Scaffold(body: CalendarScreen(month: DateTime(2026, 11))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('주별 합계 숨기기'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('weekly-total-5')), findsOneWidget);
      expect(find.byKey(const ValueKey('weekly-total-6')), findsNothing);
      expect(find.text('이달 0원'), findsOneWidget);
      await tester.tap(find.byTooltip('주별 합계 숨기기'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('weekly-total-1')), findsNothing);
      expect(find.byTooltip('주별 합계 표시'), findsOneWidget);
      await tester.tap(find.byTooltip('주별 합계 표시'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('weekly-total-1')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('달력은 좌우 스와이프로 월을 바꾸고 오늘로 돌아온다', (tester) async {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final nextMonth = DateTime(now.year, now.month + 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monthTransactionsProvider.overrideWith((ref, month) async => []),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: CalendarScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(formatMonth(currentMonth)), findsOneWidget);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(-500, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text(formatMonth(nextMonth)), findsOneWidget);

    await tester.tap(find.text(formatMonth(nextMonth)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('이전 연도'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3월'));
    await tester.pumpAndSettle();
    expect(
      find.text(formatMonth(DateTime(nextMonth.year - 1, 3))),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, '오늘'));
    await tester.pumpAndSettle();
    expect(find.text(formatMonth(currentMonth)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calendar cells fit expenses at 320 dp with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final month = DateTime(2024, 2);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monthTransactionsProvider.overrideWith(
            (ref, _) async => [
              TransactionRecord(
                id: 2,
                type: RecordType.refund,
                occurredAt: DateTime(2024, 2, 22),
                amount: 12345678,
                memo: '',
                categoryColorHex: '#84B6E2',
              ),
              TransactionRecord(
                id: 1,
                type: RecordType.expense,
                occurredAt: month,
                amount: 10,
                memo: '',
                categoryColorHex: '#84B6E2',
              ),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: CalendarScreen(month: month)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
