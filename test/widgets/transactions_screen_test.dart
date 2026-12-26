import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/data/services/notification_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/category.dart';
import 'package:well_spent_log/src/domain/models/payment_method.dart';
import 'package:well_spent_log/src/domain/models/transaction_draft.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/features/transactions/transactions_screen.dart';
import 'package:well_spent_log/src/shared/formatters.dart';

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> open(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.tune));
  await tester.pumpAndSettle();
}

Future<void> select(WidgetTester tester, String label) =>
    tap(tester, find.widgetWithText(ChoiceChip, label));
Future<void> apply(WidgetTester tester) => tap(tester, find.text('적용하기'));
Future<void> choose(WidgetTester tester, String current, String option) async {
  await open(tester);
  for (final title in ['월별', '직접 지정', '전체 기간']) {
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, title))
          .selected,
      title == current,
    );
  }
  await select(tester, option);
  await apply(tester);
}

void checkLabel(WidgetTester tester) {
  expect(
    tester.getTopLeft(find.text('지출 검색')).dy,
    greaterThanOrEqualTo(tester.getTopLeft(find.byType(CustomScrollView)).dy),
  );
}

final filterOptions = [
  categoriesProvider.overrideWith(
    (ref) async => [
      for (final (id, name) in [(1, '식비'), (2, '교통')])
        SpendingCategory(
          id: id,
          name: name,
          colorHex: '#112233',
          sortOrder: id,
          isActive: true,
        ),
    ],
  ),
  paymentMethodsProvider.overrideWith(
    (ref) async => const [
      PaymentMethod(id: 1, name: '현금', isActive: true),
      PaymentMethod(id: 2, name: '카드', isActive: true),
    ],
  ),
];

void main() {
  test('두 날짜가 모두 올해일 때만 연도를 생략한다', () {
    final end = DateTime(2026, 12, 12);
    String label(int year, {bool long = false}) => formatTransactionRange(
      DateTime(2026, 11, 2),
      end,
      currentYear: year,
      long: long,
    );
    expect(label(2026), '11/2 ~ 12/12');
    expect(label(2026, long: true), '11월 2일 ~ 12월 12일');
    expect(label(2027), '2026.11.2 ~ 2026.12.12');
    expect(label(2027, long: true), '2026년 11월 2일 ~ 2026년 12월 12일');
  });

  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets('월별, 전체 기간, 직접 지정에서 쉼표가 있는 금액과 없는 금액을 검색한다', (tester) async {
    final now = DateTime(2026, 12, 12);
    final controller = TransactionsScreenController();
    addTearDown(controller.dispose);
    sqfliteFfiInit();
    SharedPreferences.setMockInitialValues({});
    final database = AppDatabase(
      factory: databaseFactoryFfiNoIsolate,
      databasePath: inMemoryDatabasePath,
    );
    addTearDown(database.close);
    final repository = FinanceRepository(
      database: database,
      settingsStore: SettingsStore(),
      notificationService: NotificationService(),
    );
    addTearDown(repository.dispose);
    await tester.runAsync(() async {
      await repository.initialize();
      final category = (await repository.listCategories()).first.id;
      final method = (await repository.listPaymentMethods()).first.id;
      for (final (date, amount, memo) in [
        (now, 14500, '점심'),
        (now, 3500, '간식'),
        (DateTime(2026, 11), 14500, '지난달 저녁'),
      ]) {
        await repository.addTransaction(
          TransactionDraft(
            type: RecordType.expense,
            occurredAt: date,
            amount: amount,
            memo: memo,
            categoryId: category,
            paymentMethodId: method,
          ),
        );
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [financeRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          home: Scaffold(
            body: TransactionsScreen(
              controller: controller,
              now: () => now,
              pickRange: (_, initial, first, last) async =>
                  DateTimeRange(start: now, end: now),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('메모, 카테고리, 결제수단, 금액'), findsOneWidget);
    var current = '월별';
    for (final period in ['월별', '전체 기간', '직접 지정']) {
      if (period != current) await choose(tester, current, period);
      current = period;
      for (final query in ['14500', '14,500', ' 4,50 ']) {
        await tester.enterText(find.byType(TextFormField), query);
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pumpAndSettle();
        expect(find.text('점심'), findsOneWidget);
        expect(find.text('간식'), findsNothing);
        expect(
          find.text('지난달 저녁'),
          period == '전체 기간' ? findsOneWidget : findsNothing,
        );
      }
    }
  });

  for (final (filter, total) in [('교통', '3,000'), ('카드', '5,000')]) {
    testWidgets('전체 기간에서 검색어 없이 $filter 필터로 지난달 내역을 조회한다', (tester) async {
      final now = DateTime(2026, 12, 12);
      final controller = TransactionsScreenController();
      addTearDown(controller.dispose);
      final rows = [
        for (final (id, category, payment) in [
          (1, 2, '현금'),
          (2, 2, '카드'),
          (3, 1, '카드'),
          (4, 1, '현금'),
        ])
          TransactionRecord(
            id: id,
            type: RecordType.expense,
            occurredAt: id == 4 ? now : DateTime(2026, 11, id),
            amount: id * 1000,
            memo: '내역 $id',
            categoryId: category,
            categoryName: category == 2 ? '교통' : '식비',
            paymentMethodName: payment,
          ),
      ];
      final queries = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...filterOptions,
            monthTransactionsProvider.overrideWith(
              (ref, m) async => [rows.last],
            ),
            allPeriodTransactionSearchProvider.overrideWith((ref, q) async {
              queries.add(q);
              return rows.where((row) => row.memo.contains(q)).toList();
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: TransactionsScreen(controller: controller, now: () => now),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await open(tester);
      expect(find.text(filter), findsNothing);
      await select(tester, '전체 기간');
      for (final label in ['교통', '카드']) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }
      await select(tester, '금액 높은 순');
      await apply(tester);
      expect(find.text('검색어를 입력하거나 카테고리·결제수단을 선택해 주세요'), findsOneWidget);
      expect(queries, isEmpty);
      await open(tester);
      await select(tester, filter);
      await apply(tester);
      expect(queries, ['']);
      expect(find.text('전체 기간 · 검색 결과 2건 · 지출 $total원'), findsOneWidget);
      expect(find.text('내역 2'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '내역 2');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('전체 기간 · 검색 결과 1건 · 지출 2,000원'), findsOneWidget);
    });
  }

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
    expect(find.byTooltip('필터'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);
    expect(find.byType(InputChip), findsNothing);
    expect(find.byType(DropdownButtonFormField<String?>), findsNothing);
    expect(
      find.text('${formatMonth(now)} · 내역 2건 · 지출 35,000원'),
      findsOneWidget,
    );
    expect(find.text('작은 교통비'), findsOneWidget);

    await open(tester);
    expect(find.text('날짜 최신 순'), findsOneWidget);
    expect(find.text('날짜 오래된 순'), findsOneWidget);
    expect(find.text('금액 높은 순'), findsOneWidget);
    expect(find.text('금액 낮은 순'), findsOneWidget);
    await select(tester, '금액 낮은 순');
    await apply(tester);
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
          rangeTransactionsProvider.overrideWith(
            (ref, range) async => rows(now),
          ),
          ...filterOptions,
          allPeriodTransactionSearchProvider.overrideWith(
            (ref, q) async => rows(now),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: TransactionsScreen(
              controller: controller,
              pickRange: (_, initial, first, last) async => DateTimeRange(
                start: DateTime(now.year, 11, 2),
                end: DateTime(now.year, 12, 12),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.openCategory(1);
    await tester.pumpAndSettle();
    await open(tester);
    await select(tester, '카드');
    await select(tester, '금액 높은 순');
    await apply(tester);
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
    var current = '월별';
    for (final (option, label, prefix) in [
      ('직접 지정', '11/2 ~ 12/12', '11/2 ~ 12/12'),
      ('전체 기간', '전체 기간', '전체 기간'),
      ('월별', '월별', formatMonth(next)),
    ]) {
      scroll.jumpTo(60);
      await tester.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      await choose(tester, current, option);
      current = option;
      if (option != '월별') expect(find.text(label), findsOneWidget);
      expect(find.text('$prefix · 검색 결과 23건 · 지출 2,300원'), findsOneWidget);
      expect(find.text('금액 높은 순'), findsOneWidget);
      expect(find.text('커피 0'), findsOneWidget);
      expect(scroll.offset, 0);
    }
    await open(tester);
    await tap(tester, find.text('변경'));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byTooltip('이전 연도'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('1월'));
    await tester.pumpAndSettle();
    await apply(tester);
    expect(find.text('커피'), findsOneWidget);
    expect(find.text('금액 높은 순'), findsOneWidget);
    expect(
      find.text(
        '${formatMonth(DateTime(next.year - 2, 1))} · 검색 결과 0건 · 지출 0원',
      ),
      findsOneWidget,
    );
  });

  testWidgets('필터 취소, 개별 해제와 초기화는 검색어를 유지해요', (tester) async {
    final controller = TransactionsScreenController();
    addTearDown(controller.dispose);
    final now = DateTime(2026, 12, 12);
    final rows = [
      TransactionRecord(
        id: 1,
        type: RecordType.expense,
        occurredAt: now,
        amount: 100,
        memo: '점심',
        categoryId: 1,
        categoryName: '식비',
        paymentMethodName: '현금',
      ),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          monthTransactionsProvider.overrideWith((ref, m) async => rows),
          ...filterOptions,
          allPeriodTransactionSearchProvider.overrideWith(
            (ref, q) async => rows,
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: TransactionsScreen(controller: controller, now: () => now),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('이전 달'));
    expect(find.byType(Badge), findsNothing);
    await tester.enterText(find.byType(TextFormField), '점심');
    await tester.pump(const Duration(milliseconds: 300));
    await open(tester);
    for (final option in ['전체 기간', '식비', '현금', '금액 높은 순']) {
      await select(tester, option);
    }
    await apply(tester);
    expect(find.byTooltip('필터, 4개 적용 중'), findsOneWidget);
    expect(find.bySemanticsLabel('필터, 4개 적용 중'), findsOneWidget);
    expect(find.widgetWithText(Badge, '4'), findsOneWidget);
    await open(tester);
    await tap(tester, find.text('초기화'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(4));
    await tap(tester, find.byTooltip('전체 기간 해제'));
    expect(find.text('2026년 11월'), findsOneWidget);
    expect(find.byTooltip('필터, 3개 적용 중'), findsOneWidget);
    for (final label in ['식비', '현금', '금액 높은 순']) {
      await tap(tester, find.byTooltip('$label 해제'));
      expect(find.widgetWithText(InputChip, label), findsNothing);
    }
    expect(find.byType(Badge), findsNothing);
    await open(tester);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '날짜 최신 순'))
          .selected,
      isTrue,
    );
    for (final option in ['전체 기간', '식비', '현금', '금액 높은 순']) {
      await select(tester, option);
    }
    await apply(tester);
    await open(tester);
    await tap(tester, find.text('초기화'));
    await apply(tester);
    expect(find.byType(InputChip), findsNothing);
    expect(find.byType(Badge), findsNothing);
    expect(find.text('2026년 12월 · 검색 결과 1건 · 지출 100원'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text,
      '점심',
    );
  });

  testWidgets('직접 지정한 기간의 조회가 실패하면 같은 조건으로 다시 불러온다', (tester) async {
    final controller = TransactionsScreenController();
    addTearDown(controller.dispose);
    final calls = <TransactionRange>[];
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          monthTransactionsProvider.overrideWith((ref, m) async => []),
          rangeTransactionsProvider.overrideWith((ref, range) async {
            calls.add(range);
            if (calls.length == 1) throw StateError('조회 실패');
            await Future<void>.delayed(const Duration(seconds: 1));
            return [];
          }),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: TransactionsScreen(
              controller: controller,
              pickRange: (_, initial, first, last) async => initial,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await choose(tester, '월별', '직접 지정');
    await tester.tap(find.text('검색 결과 다시 불러오기'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    expect(calls, [calls.first, calls.first]);
    expect(find.textContaining('검색 결과 0건 · 지출 0원'), findsOneWidget);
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
              categoryName: '카페/간식',
              categoryId: 1,
              paymentMethodName: '신용카드',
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
        final range = DateTimeRange(
          start: DateTime(now.year - 1, 1, 1),
          end: DateTime(now.year, 12, 31),
        );
        DateTimeRange? answer;
        final initials = <DateTimeRange>[];
        final requests = <TransactionRange>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              monthTransactionsProvider.overrideWith(
                (ref, month) async => monthly,
              ),
              rangeTransactionsProvider.overrideWith((ref, request) async {
                requests.add(request);
                return [
                  older,
                  monthly.first,
                ].where((r) => r.memo.contains(request.query)).toList();
              }),
              ...filterOptions,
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
              home: Scaffold(
                body: TransactionsScreen(
                  controller: controller,
                  pickRange: (_, initial, first, last) async {
                    expect(first, DateTime(2000));
                    expect(last, DateTime(now.year + 5, 12, 31));
                    initials.add(initial);
                    return answer;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = find.byType(TextFormField);
        final monthLabel = find.text(formatMonth(month));
        final hint = find.text('기간을 ‘전체 기간’으로 바꿔서 찾아보세요.');
        Future<void> search(String text) async {
          await tester.enterText(field, text);
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
        }

        expect(find.byTooltip('필터'), findsOneWidget);
        expect(find.byIcon(Icons.tune), findsOneWidget);
        expect(monthLabel, findsOneWidget);
        await search('커피');
        checkLabel(tester);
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
        await choose(tester, '월별', '전체 기간');
        expect(find.text('전체 기간'), findsOneWidget);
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
        expect(find.text('전체 기간'), findsOneWidget);
        expect(find.text('전체 기간 · 검색 결과 13건 · 지출 123,400원'), findsOneWidget);

        await search('없는 기록');
        expect(find.text('검색 결과가 없어요'), findsOneWidget);
        expect(hint, findsNothing);
        await choose(tester, '전체 기간', '월별');
        expect(monthLabel, findsOneWidget);
        expect(hint, findsOneWidget);

        await choose(tester, '월별', '전체 기간');
        await tester.tap(find.text('연·월 선택'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('이전 연도'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('12월'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('필터'), findsOneWidget);
        expect(find.text('없는 기록'), findsOneWidget);
        expect(
          find.text(formatMonth(DateTime(now.year - 1, 12))),
          findsOneWidget,
        );
        await choose(tester, '월별', '전체 기간');
        await search('');
        expect(find.text('전체 기간'), findsOneWidget);
        expect(find.text('검색어를 입력하거나 카테고리·결제수단을 선택해 주세요'), findsOneWidget);
        await choose(tester, '전체 기간', '직접 지정');
        expect(find.text('전체 기간'), findsOneWidget);
        expect(
          initials.single,
          DateTimeRange(
            start: DateTime(now.year - 1, 12),
            end: DateTime(now.year - 1, 12, 31),
          ),
        );
        answer = range;
        await choose(tester, '전체 기간', '직접 지정');
        final label = '${now.year - 1}.1.1 ~ ${now.year}.12.31';
        expect(find.text(label), findsOneWidget);
        expect(
          find.text('${now.year - 1}년 1월 1일 ~ ${now.year}년 12월 31일'),
          findsOneWidget,
        );
        expect(requests.single, (
          start: range.start,
          endExclusive: DateTime(now.year + 1),
          query: '',
        ));
        expect(find.text('$label · 검색 결과 2건 · 지출 25,400원'), findsOneWidget);
        expect(
          find.text('${formatMonth(older.occurredAt)} 8일'),
          findsOneWidget,
        );
        await search('지난');
        checkLabel(tester);
        expect(requests.last.query, '지난');
        expect(
          find.bySemanticsLabel('$label · 검색 결과 1건 · 지출 15,400원'),
          findsOneWidget,
        );
        answer = null;
        await tester.tap(find.text('기간 변경'));
        await tester.pumpAndSettle();
        expect(initials.last, range);
        expect(find.text('지난'), findsOneWidget);
        await search('');
        expect(find.text('$label · 검색 결과 2건 · 지출 25,400원'), findsOneWidget);
        await tester.tap(find.text('월별로'));
        await tester.pumpAndSettle();
        expect(
          find.text(formatMonth(DateTime(now.year - 1, 12))),
          findsOneWidget,
        );
        await choose(tester, '월별', '전체 기간');
        controller.openCategory(1);
        await tester.pumpAndSettle();
        expect(monthLabel, findsOneWidget);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      },
    );
  }
}
