import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/features/transactions/transactions_screen.dart';
import 'package:well_spent_log/src/shared/formatters.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets('내역 탭은 목록과 달력을 전환하고 필터와 네 가지 정렬을 제공한다', (tester) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final controller = TransactionsScreenController();
    addTearDown(controller.dispose);
    final records = [
      TransactionRecord(
        id: 1,
        type: RecordType.expense,
        occurredAt: DateTime(now.year, now.month, 1),
        amount: 30000,
        memo: '큰 식비',
        categoryId: 1,
        categoryName: '식비',
      ),
      TransactionRecord(
        id: 2,
        type: RecordType.expense,
        occurredAt: DateTime(now.year, now.month, 2),
        amount: 5000,
        memo: '작은 교통비',
        categoryId: 2,
        categoryName: '교통',
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monthTransactionsProvider.overrideWith((ref, month) async => records),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: TransactionsScreen(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('내역'), findsOneWidget);
    expect(find.text('지출 검색'), findsOneWidget);
    expect(find.text('날짜 최신 순'), findsOneWidget);
    expect(find.text('작은 교통비'), findsOneWidget);

    await tester.tap(find.text('날짜 최신 순'));
    await tester.pumpAndSettle();
    expect(find.text('날짜 오래된 순'), findsOneWidget);
    expect(find.text('금액 높은 순'), findsOneWidget);
    expect(find.text('금액 낮은 순'), findsOneWidget);
    await tester.tap(find.text('금액 낮은 순'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('작은 교통비')).dy,
      lessThan(tester.getTopLeft(find.text('큰 식비')).dy),
    );

    controller.openCategory(1);
    await tester.pumpAndSettle();
    expect(find.text('큰 식비'), findsOneWidget);
    expect(find.text('작은 교통비'), findsNothing);

    await tester.tap(find.text('달력'));
    await tester.pumpAndSettle();
    expect(find.text('오늘'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets(
      'search scope, totals and empty states at 320dp (dark: $dark)',
      (tester) async {
        tester.view.physicalSize = const Size(320, 1700);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final semantics = tester.ensureSemantics();
        final controller = TransactionsScreenController();
        addTearDown(controller.dispose);
        final now = DateTime.now();
        final month = DateTime(now.year, now.month);
        final monthly = [
          for (var i = 0; i < 11; i++)
            TransactionRecord(
              id: i,
              type: RecordType.expense,
              occurredAt: DateTime(now.year, now.month, i + 1),
              amount: 10000,
              memo: '커피 $i',
            ),
          TransactionRecord(
            id: 11,
            type: RecordType.refund,
            occurredAt: month,
            amount: 2000,
            memo: '커피 환불',
          ),
        ];
        final older = TransactionRecord(
          id: 12,
          type: RecordType.expense,
          occurredAt: DateTime(now.year - 1, now.month, 8),
          amount: 15400,
          memo: '커피 지난 기록',
        );
        final queries = <String>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              monthTransactionsProvider.overrideWith(
                (ref, month) async => monthly,
              ),
              allPeriodTransactionSearchProvider.overrideWith((
                ref,
                query,
              ) async {
                queries.add(query);
                return [
                  for (final record in [...monthly, older])
                    if (record.memo.contains(query)) record,
                ];
              }),
            ],
            child: MaterialApp(
              theme: dark ? AppTheme.dark : AppTheme.light,
              home: Scaffold(body: TransactionsScreen(controller: controller)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byType(TextFormField);
        final toggle = find.byType(FilterChip);
        final monthLabel = find.text(formatMonth(month));
        final hint = find.text('‘전체 기간에서 검색’을 켜서 찾아보세요.');
        Future<void> search(String text) async {
          await tester.enterText(field, text);
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
        }

        expect(tester.widget<FilterChip>(toggle).selected, isFalse);
        expect(find.bySemanticsLabel('전체 기간에서 검색'), findsOneWidget);
        expect(monthLabel, findsOneWidget);
        await search('커피');
        const monthlySummary = '검색 결과 12건 · 지출 108,000원';
        expect(find.text(monthlySummary), findsOneWidget);
        expect(find.bySemanticsLabel(monthlySummary), findsOneWidget);
        expect(find.text('커피 환불'), findsNothing);
        expect(queries, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('다음'));
        await tester.pumpAndSettle();
        expect(find.text('커피 환불'), findsOneWidget);
        expect(find.text(monthlySummary), findsOneWidget);

        await search('커피 지난');
        expect(find.text('검색 결과가 없어요'), findsOneWidget);
        expect(hint, findsOneWidget);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(tester.widget<FilterChip>(toggle).selected, isTrue);
        expect(monthLabel, findsNothing);
        expect(find.text('검색 결과 1건 · 지출 15,400원'), findsOneWidget);
        expect(
          find.text('${formatMonth(older.occurredAt)} 8일'),
          findsOneWidget,
        );

        await tester.enterText(field, '커');
        await tester.pump(const Duration(milliseconds: 100));
        await tester.enterText(field, '커피');
        await tester.pump(const Duration(milliseconds: 200));
        expect(queries, ['커피 지난']);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(queries, ['커피 지난', '커피']);
        expect(tester.widget<FilterChip>(toggle).selected, isTrue);
        expect(find.text('검색 결과 13건 · 지출 123,400원'), findsOneWidget);

        await search('없는 기록');
        expect(find.text('검색 결과가 없어요'), findsOneWidget);
        expect(hint, findsNothing);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(monthLabel, findsOneWidget);
        expect(hint, findsOneWidget);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await search('');
        expect(tester.widget<FilterChip>(toggle).selected, isFalse);
        expect(monthLabel, findsOneWidget);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }
}
