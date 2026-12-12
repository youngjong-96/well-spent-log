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

  testWidgets('월 변경은 검색과 필터를 유지하고 페이지와 검색 범위 변경은 맨 위로 이동한다', (tester) async {
    final controller = TransactionsScreenController();
    addTearDown(controller.dispose);
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1);
    List<TransactionRecord> rows(DateTime month) => [
      for (var i = 0; i < 25; i++)
        TransactionRecord(
          id: i,
          type: RecordType.expense,
          occurredAt: month,
          amount: 100,
          memo: '커피 $i',
          categoryId: month.year < now.year
              ? 3
              : i == 24
              ? 2
              : 1,
          categoryName: month.year < now.year
              ? '기타'
              : i == 24
              ? '교통'
              : '식비',
          paymentMethodName: month.year < now.year
              ? '기타'
              : i == 23
              ? '현금'
              : '카드',
        ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monthTransactionsProvider.overrideWith((ref, m) async => rows(m)),
          allPeriodTransactionSearchProvider.overrideWith(
            (ref, q) async => rows(now),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: TransactionsScreen(controller: controller)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.openCategory(1);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('카드').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('날짜 최신 순'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('금액 높은 순'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '커피');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('다음 달'));
    await tester.pumpAndSettle();
    expect(
      find.text('${formatMonth(next)} · 검색 결과 23건 · 지출 2,300원'),
      findsOneWidget,
    );
    expect(find.text('커피'), findsOneWidget);
    expect(find.text('금액 높은 순'), findsOneWidget);
    final view = find.byType(CustomScrollView);
    final scroll = tester.widget<CustomScrollView>(view).controller!;
    await tester.scrollUntilVisible(
      find.text('다음'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('다음'));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(find.byType(TextFormField).hitTestable(), findsOneWidget);
    for (final selected in [true, false]) {
      scroll.jumpTo(60);
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilterChip>(find.byType(FilterChip)).selected,
        selected,
      );
      expect(scroll.offset, 0);
    }
    await tester.tap(find.text(formatMonth(next)));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('이전 연도'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('1월'));
    await tester.pumpAndSettle();
    expect(find.text('커피'), findsOneWidget);
    expect(find.text('금액 높은 순'), findsOneWidget);
    expect(
      find.text(
        '${formatMonth(DateTime(next.year - 2, 1))} · 검색 결과 25건 · 지출 2,500원',
      ),
      findsOneWidget,
    );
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
        final monthlySummary =
            '${formatMonth(month)} · 검색 결과 12건 · 지출 108,000원';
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
        expect(find.text('전체 기간 검색 중'), findsOneWidget);
        expect(
          tester.getTopLeft(find.text('지출 검색')).dy,
          greaterThanOrEqualTo(
            tester.getTopLeft(find.byType(CustomScrollView)).dy,
          ),
        );
        expect(find.text('전체 기간 · 검색 결과 1건 · 지출 15,400원'), findsOneWidget);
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
        expect(find.text('전체 기간 · 검색 결과 13건 · 지출 123,400원'), findsOneWidget);

        await search('없는 기록');
        expect(find.text('검색 결과가 없어요'), findsOneWidget);
        expect(hint, findsNothing);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(monthLabel, findsOneWidget);
        expect(hint, findsOneWidget);

        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await tester.tap(find.text('연·월 선택'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('이전 연도'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('12월'));
        await tester.pumpAndSettle();
        expect(tester.widget<FilterChip>(toggle).selected, isFalse);
        expect(find.text('없는 기록'), findsOneWidget);
        expect(
          find.text(formatMonth(DateTime(now.year - 1, 12))),
          findsOneWidget,
        );
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        await search('');
        expect(tester.widget<FilterChip>(toggle).selected, isFalse);
        expect(
          find.text(formatMonth(DateTime(now.year - 1, 12))),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }
}
