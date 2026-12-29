import 'dart:async';
import 'package:well_spent_log/src/shared/widgets/transaction_list_tile.dart';
import 'package:well_spent_log/src/features/transaction/transaction_form_sheet.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/app/well_spent_app.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/data/services/lock_service.dart';
import 'package:well_spent_log/src/data/services/notification_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/budget_period_range.dart';
import 'package:well_spent_log/src/domain/models/budget_usage.dart';
import 'package:well_spent_log/src/domain/models/category.dart';
import 'package:well_spent_log/src/domain/models/expense_template.dart';
import 'package:well_spent_log/src/domain/models/home_summary.dart';
import 'package:well_spent_log/src/domain/models/money.dart';
import 'package:well_spent_log/src/domain/models/payment_method.dart';
import 'package:well_spent_log/src/domain/models/transaction_draft.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/features/calendar/calendar_screen.dart';
import 'package:well_spent_log/src/features/home/home_screen.dart';
import 'package:well_spent_log/src/features/manage/payment_methods_screen.dart';
import 'package:well_spent_log/src/features/manage/security_screen.dart';
import 'package:well_spent_log/src/features/transactions/transactions_screen.dart';
import 'package:well_spent_log/src/shared/formatters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets(
    'loading, failure, retry and form share the initial sheet height',
    (tester) async {
      final repository = _FakeSpendingRepository()
        ..categoryGate = Completer<void>();
      addTearDown(repository.dispose);
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: AppTheme.light,
        settle: false,
      );
      final sheet = find.byType(FractionallySizedBox);
      final height = tester.getSize(sheet).height;
      expect(
        height,
        closeTo(
          tester.renderObject<RenderBox>(sheet).constraints.maxHeight * .96,
          .01,
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        repository.started,
        unorderedEquals([
          'categories',
          'methods',
          'templates',
          'recent',
          'selection',
        ]),
      );
      await tester.pump(const Duration(milliseconds: 500));
      repository.categoryGate!.completeError(StateError('load failed'));
      await tester.pumpAndSettle();
      expect(find.text('입력 정보를 불러오지 못했어요.'), findsOneWidget);
      expect(tester.getSize(sheet).height, height);
      expect(tester.testTextInput.isVisible, isFalse);
      repository.categoryGate = Completer<void>();
      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      repository.categoryGate!.complete();
      await tester.pumpAndSettle();
      expect(tester.getSize(sheet).height, height);
      expect(tester.testTextInput.isVisible, isFalse);
    },
  );

  testWidgets('opening the sheet keeps the keyboard hidden', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    final route = ModalRoute.of(
      tester.element(find.byType(TransactionFormSheet)),
    )!;
    expect(route.animation!.status, AnimationStatus.forward);
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.pumpAndSettle();
    expect(route.animation!.isCompleted, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('opening does not take focus back from memo', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
      settle: false,
    );
    await tester.pump(const Duration(milliseconds: 50));
    final memo = tester
        .widgetList<TextField>(find.byType(TextField))
        .single
        .focusNode!;
    memo.requestFocus();
    await tester.pump();
    expect(memo.hasFocus, isTrue);
    await tester.pumpAndSettle();
    expect(memo.hasFocus, isTrue);
  });

  testWidgets('PIN settings can retry a secure storage read failure', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [lockServiceProvider.overrideWithValue(_RetryLockService())],
        child: const MaterialApp(home: SecurityScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN 확인 다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('PIN 설정'), findsOneWidget);
  });

  testWidgets(
    'editing offers only active options and the original hidden ones',
    (tester) async {
      final repository = _FakeSpendingRepository()..includeHiddenOptions = true;
      addTearDown(repository.dispose);
      final record = TransactionRecord(
        id: 10,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 8, 1),
        amount: 5000,
        memo: 'Lunch',
        categoryId: 2,
        paymentMethodId: 2,
      );
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: AppTheme.light,
        record: record,
      );
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Hidden category 2'), findsOneWidget);
      expect(find.text('Original method'), findsOneWidget);
      await _tap(tester, '카테고리');
      expect(find.byType(ChoiceChip), findsNWidgets(3));
      expect(
        find.widgetWithText(ChoiceChip, 'Hidden category 2'),
        findsOneWidget,
      );
      await _tap(tester, '데이트비용');
      expect(find.byType(ChoiceChip), findsNothing);
      await _tap(tester, '결제수단');
      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(
        find.widgetWithText(ChoiceChip, 'Original method'),
        findsOneWidget,
      );
      await _tap(tester, '현금');
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('현금'), findsOneWidget);
      expect(find.text('데이트비용'), findsOneWidget);
    },
  );

  testWidgets('menu actions invoke edit and delete callbacks', (tester) async {
    var edits = 0;
    var deletes = 0;
    final record = TransactionRecord(
      id: 1,
      type: RecordType.expense,
      occurredAt: DateTime(2026, 8, 1),
      amount: 5000,
      memo: 'lunch',
      categoryName: '식비',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionListTile(
            record: record,
            onEdit: () => edits++,
            onDelete: () => deletes++,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.restaurant_outlined), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    expect(deletes, 1);
    expect(edits, 0);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(edits, 1);
  });

  testWidgets('large expense leaves room for the title and menu', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final record = TransactionRecord(
      id: 1,
      type: RecordType.expense,
      occurredAt: DateTime(2026, 1, 1),
      amount: 9223372036854775807,
      memo: '점심 식사',
    );
    var edited = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionListTile(
            record: record,
            onEdit: () => edited = true,
          ),
        ),
      ),
    );
    final title = tester.getRect(find.text(record.memo));
    final amount = tester.getRect(find.text('-9,223,372,036,854,775,807원'));
    expect(title.width, greaterThan(0));
    expect(title.right, lessThanOrEqualTo(amount.left));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수정'));
    expect(edited, isTrue);
  });

  testWidgets('quick amount does not wrap a max-int input into a negative', (
    tester,
  ) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
    );
    const amount = '9,223,372,036,854,775,807';
    await _digits(tester, amount.replaceAll(',', ''));
    final quickAdd = find.widgetWithText(OutlinedButton, '+1,000');
    await tester.ensureVisible(quickAdd);
    await tester.tap(quickAdd);
    await tester.pump();
    expect(find.text('$amount원'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'restored transaction dates outside the standard range remain editable',
    (tester) async {
      final repository = _FakeSpendingRepository();
      addTearDown(repository.dispose);
      final oldDate = DateTime(1999, 12, 31);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [financeRepositoryProvider.overrideWithValue(repository)],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => TransactionFormSheet.edit(
                    context,
                    TransactionRecord(
                      id: 1,
                      type: RecordType.expense,
                      occurredAt: oldDate,
                      amount: 1000,
                      memo: '이전 지출',
                      categoryId: 9,
                      paymentMethodId: 1,
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final date = find.text('날짜');
      await tester.scrollUntilVisible(
        date,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(date);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DatePickerDialog>(find.byType(DatePickerDialog))
            .initialDate,
        oldDate,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('edit form prefills record and updates instead of adding', (
    tester,
  ) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    final record = TransactionRecord(
      id: 42,
      type: RecordType.expense,
      occurredAt: DateTime(2026, 8, 1),
      amount: 5000,
      memo: 'lunch',
      categoryId: 9,
      paymentMethodId: 1,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [financeRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => TransactionFormSheet.edit(context, record),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('5,000원'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('lunch'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('lunch'), findsOneWidget);
    await tester.longPress(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    await _digits(tester, '7000');
    expect(find.text('데이트비용'), findsOneWidget);
    expect(find.text('현금'), findsOneWidget);
    expect(
      find.textContaining(formatShortDate(record.occurredAt)),
      findsOneWidget,
    );

    final save = find.byType(FilledButton);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.updatedId, 42);
    expect(repository.updatedDraft!.amount, 7000);
    expect(repository.updatedDraft!.categoryId, 9);
    expect(repository.updatedDraft!.occurredAt, record.occurredAt);
    expect(repository.savedTransactions, isEmpty);
    expect(find.byType(TransactionFormSheet), findsNothing);
    expect(find.text('수정했어요'), findsOneWidget);
    expect(find.text('되돌리기'), findsOneWidget);
    _expectUndoSnackBar(tester);
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    expect(repository.updatedDrafts.map((draft) => draft.amount), [7000, 5000]);
    expect(find.text('수정 전 내용으로 되돌렸어요'), findsOneWidget);
  });

  testWidgets('custom payment method can be created and renamed', (
    tester,
  ) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [financeRepositoryProvider.overrideWithValue(repository)],
        child: const MaterialApp(home: PaymentMethodsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('결제수단 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '네이버페이');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('네이버페이'), findsOneWidget);
    await tester.tap(find.text('네이버페이'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '국민카드');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(find.text('국민카드'), findsOneWidget);
    expect(find.text('네이버페이'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('저장 실패 시 입력을 유지하고 다시 시도 동작을 제공한다', (tester) async {
    final repository = _FakeSpendingRepository()..failNextSave = true;
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [financeRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<int>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => const TransactionFormSheet(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, '+1,000'));
    await tester.tap(find.widgetWithText(OutlinedButton, '+5,000'));
    await tester.pump();
    expect(find.text('6,000원'), findsOneWidget);
    await _tap(tester, '어제');
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    expect(find.textContaining(formatShortDate(yesterday)), findsOneWidget);

    await tester.tap(_saveButton);
    await tester.pumpAndSettle();

    expect(find.byType(TransactionFormSheet), findsOneWidget);
    expect(find.text('저장하지 못했어요. 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
    tester.widget<SnackBarAction>(find.byType(SnackBarAction)).onPressed();
    await tester.pumpAndSettle();
    expect(find.byType(TransactionFormSheet), findsNothing);
    expect(repository.savedTransactions.single.amount, 6000);
  });

  testWidgets('지출 저장 후 시트 종료와 데이터 갱신이 정상 동작한다', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financeRepositoryProvider.overrideWithValue(repository),
          appInitializationProvider.overrideWith((ref) async {}),
          onboardingNeededProvider.overrideWith((ref) async => false),
          firstRecordHintProvider.overrideWith((ref) async => false),
          lockServiceProvider.overrideWithValue(const _UnlockedLockService()),
        ],
        child: const WellSpentApp(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await _digits(tester, '12000');
    expect(tester.testTextInput.isVisible, isFalse);
    await _tap(tester, '카테고리');

    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('데이트비용'), findsOneWidget);

    await tester.tap(find.text('데이트비용'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);

    final saveButton = _saveButton;
    expect(
      find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: saveButton,
      ),
      findsNothing,
    );
    await tester.ensureVisible(saveButton);
    await tester.pump();
    tester.widget<FilledButton>(saveButton).onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(repository.savedTransactions, hasLength(1));
    expect(repository.savedTransactions.single.categoryId, 9);
    expect(repository.savedTransactions.single.amount, 12000);
    expect(find.text('저장했어요'), findsOneWidget);
    expect(find.text('저장 취소'), findsOneWidget);
    _expectUndoSnackBar(tester);
    expect(tester.takeException(), isNull);
  });

  for (final screen in ['home', 'transactions', 'calendar']) {
    testWidgets('$screen deletion shows a floating undo snackbar', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final month = DateTime(2026, 11);
      final record = TransactionRecord(
        id: 42,
        type: RecordType.expense,
        occurredAt: month,
        amount: 5000,
        memo: '',
        categoryId: 1,
        categoryName: '식비',
      );
      final repository = _FakeSpendingRepository()..transactions = [record];
      addTearDown(repository.dispose);
      final controller = TransactionsScreenController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            financeRepositoryProvider.overrideWithValue(repository),
            monthTransactionsProvider.overrideWith(
              (ref, month) async => repository.transactions,
            ),
            homeSummaryProvider.overrideWith(
              (ref) async => HomeSummary(
                monthlyExpense: const Money(5000),
                month: month,
                budgetUsages: const [
                  BudgetUsage(
                    categoryId: 1,
                    categoryName: '식비',
                    spentAmount: Money(5000),
                    budgetAmount: Money(10000),
                    colorHex: '#84B6E2',
                  ),
                ],
                period: BudgetPeriodRange(
                  startDate: month,
                  endDate: DateTime(2026, 11, 30),
                ),
                monthlyTransactions: repository.transactions,
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: switch (screen) {
                'home' => const HomeScreen(),
                'transactions' => TransactionsScreen(controller: controller),
                _ => CalendarScreen(month: month),
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (screen == 'home') {
        await tester.tap(find.text('식비'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '삭제'));
      await tester.pumpAndSettle();

      expect(repository.deletedId, record.id);
      expect(find.text('삭제했어요'), findsOneWidget);
      expect(find.text('되돌리기'), findsOneWidget);
      _expectUndoSnackBar(tester);
    });
  }

  testWidgets('키패드와 메모를 오가고 저장한다', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
    );
    await _digits(tester, '41');
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    expect(find.text('4원'), findsOneWidget);
    await _digits(tester, '000');
    await _tap(tester, '+1,000');
    expect(find.text('5,000원'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.byType(TextFormField));
    await tester.pumpAndSettle();

    expect(_textField('어떤 지출인가요?', tester).focusNode!.hasFocus, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    final save = _saveButton;
    expect(tester.getSize(save).width, greaterThan(500));
    expect(find.text('÷ 나누기'), findsOneWidget);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.savedTransactions.single.amount, 5000);
    expect(tester.takeException(), isNull);
  });
  testWidgets('existing memo remains editable on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
      record: TransactionRecord(
        id: 42,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 8, 1),
        amount: 5000,
        memo: ' lun ',
        categoryId: 9,
        paymentMethodId: 1,
      ),
    );
    final memo = tester
        .widget<TextFormField>(find.byType(TextFormField))
        .controller!;
    expect(memo.text, ' lun ');
    await tester.enterText(find.byType(TextFormField), ' DINNER ');
    await tester.pumpAndSettle();
    expect(memo.text, ' DINNER ');
    expect(tester.takeException(), isNull);
  });

  testWidgets('메모는 펼쳐진 선택 입력이며 완료로 저장하지 않는다', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
    );
    final memo = find.byType(TextFormField);
    expect(
      tester.getTopLeft(memo).dy,
      greaterThan(tester.getTopLeft(find.text('금액')).dy),
    );
    expect(
      tester.getTopLeft(memo).dy,
      lessThan(tester.getTopLeft(find.text('카테고리')).dy),
    );
    expect(_textField('어떤 지출인가요?', tester).maxLength, 80);
    await _digits(tester, '12000');
    await tester.enterText(memo, List.filled(81, '가').join());
    expect(_textField('어떤 지출인가요?', tester).controller!.text.length, 80);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(repository.savedTransactions, isEmpty);
    expect(find.byType(TransactionFormSheet), findsOneWidget);
    await tester.enterText(memo, '');
    await tester.tap(_saveButton);
    await tester.pumpAndSettle();
    expect(repository.savedTransactions.single.memo, isEmpty);
  });
  testWidgets('키보드 위에서 메모와 저장 버튼이 보이고 메모 단계에서도 저장한다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 850);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.dark,
    );
    await _digits(tester, '5000');
    await _tap(tester, '+1,000');
    final memo = find.byType(TextFormField);
    await tester.tap(memo);
    await tester.pumpAndSettle();
    for (final inset in [80.0, 160.0, 240.0, 320.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    final save = _saveButton;
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(530));
    expect(tester.getTopLeft(memo).dy, greaterThanOrEqualTo(0));
    expect(
      tester.getBottomRight(memo).dy,
      lessThan(tester.getTopLeft(save).dy),
    );
    expect(find.text('÷ 나누기'), findsNothing);

    expect(_textField('어떤 지출인가요?', tester).focusNode!.hasFocus, isTrue);
    await tester.enterText(memo, '커피');
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.savedTransactions.single.amount, 6000);
    expect(repository.savedTransactions.single.memo, '커피');
    expect(tester.takeException(), isNull);
  });

  final old = TransactionRecord(
    id: 7,
    type: RecordType.expense,
    occurredAt: DateTime(2020, 1, 1),
    amount: 3000,
    memo: '지난 커피',
    categoryId: 1,
    categoryName: '식비',
    paymentMethodId: 1,
    paymentMethodName: '카드',
  );
  late final label =
      '${formatShortDate(old.occurredAt)} · 지난 커피 · ${formatWon(old.amount)}';

  for (final editing in [false, true]) {
    testWidgets('환불 원 지출 검색과 연결 해제 (수정: $editing)', (tester) async {
      final repository = _FakeSpendingRepository()
        ..transactions = [
          TransactionRecord(
            id: 8,
            type: RecordType.expense,
            occurredAt: DateTime.now(),
            amount: 5000,
            memo: '',
            categoryName: '교통',
          ),
          old,
        ];
      addTearDown(repository.dispose);
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: editing ? AppTheme.light : AppTheme.dark,
        textScale: 1.5,
        record: editing
            ? TransactionRecord(
                id: 9,
                type: RecordType.refund,
                occurredAt: DateTime.now(),
                amount: 1000,
                memo: '',
                categoryId: 1,
                paymentMethodId: 1,
                refundedExpenseId: old.id,
              )
            : null,
      );

      Future<void> tap(String text) async {
        final target = find.text(text).last;
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      if (!editing) {
        await _digits(tester, '1000');

        await tap('환불');
        await tap('선택 안 함');
        expect(find.text('교통'), findsOneWidget);
        expect(find.widgetWithText(ListTile, '지난 커피'), findsNothing);
        final search = find.byType(TextField).last;
        await tester.enterText(search, '없음');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('검색 결과가 없어요'), findsOneWidget);
        await tester.enterText(search, '지난');
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        await tap('지난 커피');
      }
      expect(find.text('원 지출 연결 (선택)'), findsOneWidget);
      await tap(label);
      final tile = find.widgetWithText(ListTile, '지난 커피');
      expect(tester.widget<ListTile>(tile).selected, isTrue);
      expect(
        find.descendant(of: tile, matching: find.byIcon(Icons.check)),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(label);
      await tap('연결 안 함');
      expect(find.text('선택 안 함'), findsOneWidget);
      if (!editing) {
        await tap('선택 안 함');
        await tap('교통');
        await tester.tap(_saveButton);
        await tester.pumpAndSettle();
        expect(repository.savedTransactions.single.refundedExpenseId, 8);
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final linkedAtSave in [false, true]) {
    testWidgets('연결된 지출의 환불 전환을 차단한다 (저장 직전 연결: $linkedAtSave)', (
      tester,
    ) async {
      final repository = _FakeSpendingRepository();
      addTearDown(repository.dispose);
      final refund = TransactionRecord(
        id: 9,
        type: RecordType.refund,
        occurredAt: DateTime.now(),
        amount: 500,
        memo: '',
        refundedExpenseId: old.id,
      );
      if (!linkedAtSave) repository.transactions = [refund];
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: AppTheme.light,
        record: old,
      );
      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('환불');
      if (linkedAtSave) {
        repository.transactions = [refund];
        await tester.tap(_saveButton);
        await tester.pumpAndSettle();
      }
      expect(
        find.textContaining('이 지출에 연결된 환불이 있어 환불로 바꿀 수 없어요.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {false},
      );
      expect(repository.updatedDrafts, isEmpty);
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      expect(repository.updatedDrafts.single.type, RecordType.expense);
    });
  }

  testWidgets('삭제된 원 지출은 폼에만 남고 다시 고를 수 없다', (tester) async {
    final repository = _FakeSpendingRepository()
      ..transactions = [
        TransactionRecord(
          id: 7,
          type: RecordType.expense,
          occurredAt: old.occurredAt,
          amount: old.amount,
          memo: old.memo,
          deletedAt: DateTime.now(),
        ),
      ];
    addTearDown(repository.dispose);
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.light,
      record: TransactionRecord(
        id: 9,
        type: RecordType.refund,
        occurredAt: DateTime.now(),
        amount: 1000,
        memo: '',
        categoryId: 1,
        paymentMethodId: 1,
        refundedExpenseId: 7,
      ),
    );
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    expect(find.textContaining('삭제된 지출이에요'), findsOneWidget);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
    expect(find.text('최근 3개월 지출이 없어요'), findsOneWidget);
    expect(find.widgetWithText(ListTile, old.memo), findsNothing);
  });

  testWidgets('좁은 화면과 큰 글자에서도 키패드와 저장이 겹치지 않는다', (tester) async {
    final repository = _FakeSpendingRepository();
    addTearDown(repository.dispose);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openExpenseForm(
      tester,
      repository: repository,
      theme: AppTheme.dark,
      textScale: 2,
    );

    expect(find.text('÷ 나누기'), findsOneWidget);
    expect(_saveButton, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'split rejects zero shares and keeps the memo after a manual change',
    (tester) async {
      final repository = _FakeSpendingRepository();
      addTearDown(repository.dispose);
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: AppTheme.light,
      );
      await _digits(tester, '9');
      await _tap(tester, '÷ 나누기');
      await _digits(tester, '102');
      expect(find.text('총 9원 ÷ 10명'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '적용하기'))
            .onPressed,
        isNull,
      );
      expect(tester.widget<FilledButton>(_saveButton).onPressed, isNull);
      await _tap(tester, '취소');
      expect(find.text('9원'), findsOneWidget);
      await _tap(tester, '÷ 나누기');
      await _digits(tester, '3');
      await _tap(tester, '적용하기');
      expect(find.text('총 9원 ÷ 3명'), findsOneWidget);
      await _digits(tester, '0');
      expect(find.text('총 9원 ÷ 3명'), findsNothing);
      await _tap(tester, '환불');
      expect(find.text('÷ 나누기'), findsNothing);
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      final draft = repository.savedTransactions.single;
      expect(draft.amount, 30);
      expect(draft.memo, '총 9원 · 3명');
      expect(draft.type, RecordType.refund);
    },
  );
  for (final scenario in ['save', 'restore', 'limit']) {
    testWidgets('split bill $scenario', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repository = _FakeSpendingRepository();
      addTearDown(repository.dispose);
      await _openExpenseForm(
        tester,
        repository: repository,
        theme: AppTheme.light,
      );
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      expect(find.text('1원 이상 입력해 주세요.'), findsOneWidget);
      await _digits(tester, scenario == 'save' ? '48000' : '10000');
      final memo = scenario == 'limit' ? '가' * 80 : '팀 회식';
      await tester.enterText(find.byType(TextFormField), memo);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await _tap(tester, '÷ 나누기');
      await _digits(tester, '01');
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '적용하기'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pump();
      await _digits(tester, scenario == 'save' ? '4' : '3');
      if (scenario != 'save') {
        expect(find.textContaining('나머지 1원'), findsOneWidget);
      }
      await _tap(tester, '적용하기');
      if (scenario == 'limit') {
        expect(find.textContaining('메모를 줄여 주세요'), findsOneWidget);
        await _tap(tester, '취소');
      } else if (scenario == 'restore') {
        expect(find.text('3,333원'), findsOneWidget);
        await _tap(tester, '수정');
        await _digits(tester, '2');
        await _tap(tester, '적용하기');
        expect(find.text('팀 회식 · 총 10,000원 · 2명'), findsOneWidget);
        await _tap(tester, '취소');
      }
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      final draft = repository.savedTransactions.single;
      expect(draft.amount, scenario == 'save' ? 12000 : 10000);
      expect(draft.memo, scenario == 'save' ? '팀 회식 · 총 48,000원 · 4명' : memo);
    });
  }
}

Finder get _saveButton => find.byKey(const ValueKey('transaction-save'));
Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 350));
}

Future<void> _digits(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(find.text(digit).last);
    await tester.pump();
  }
  await tester.pump(const Duration(milliseconds: 350));
}

void _expectUndoSnackBar(WidgetTester tester) {
  final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
  expect(snackBar.persist, isFalse);
  expect(snackBar.duration, const Duration(seconds: 3));
  expect(snackBar.behavior, SnackBarBehavior.floating);
}

Future<void> _openExpenseForm(
  WidgetTester tester, {
  required FinanceRepository repository,
  required ThemeData theme,
  bool settle = true,
  double textScale = 1,
  TransactionRecord? record,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [financeRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        theme: theme,
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          );
        },
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<int>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => TransactionFormSheet(record: record),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pump();
  if (settle) await tester.pumpAndSettle();
}

TextField _textField(String label, WidgetTester tester) {
  return tester.widget<TextField>(
    find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.labelText == label,
    ),
  );
}

class _UnlockedLockService extends LockService {
  const _UnlockedLockService();

  @override
  Future<bool> hasPin() async => false;
}

class _RetryLockService extends LockService {
  bool _failed = false;

  @override
  Future<bool> hasPin() async {
    if (_failed) return false;
    _failed = true;
    throw StateError('Secure storage unavailable');
  }
}

class _FakeSpendingRepository extends FinanceRepository {
  Completer<void>? categoryGate;
  final started = <String>[];
  _FakeSpendingRepository()
    : super(
        database: AppDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        ),
        settingsStore: SettingsStore(),
        notificationService: NotificationService(),
      );

  final _controller = StreamController<int>.broadcast();
  int _revision = 0;
  int? updatedId;
  int? deletedId;
  TransactionDraft? updatedDraft;
  final updatedDrafts = <TransactionDraft>[];
  bool failNextSave = false;
  bool includeHiddenOptions = false;

  @override
  Future<void> softDeleteTransaction(int id) async {
    deletedId = id;
  }

  @override
  Future<bool> hasLinkedRefunds(int expenseId) async => transactions.any(
    (r) => r.type == RecordType.refund && r.refundedExpenseId == expenseId,
  );

  @override
  Future<void> updateTransaction(int id, TransactionDraft draft) async {
    if (draft.type == RecordType.refund && await hasLinkedRefunds(id)) {
      throw const LinkedRefundsException();
    }
    updatedId = id;
    updatedDraft = draft;
    updatedDrafts.add(draft);
  }

  final savedTransactions = <TransactionDraft>[];
  List<TransactionRecord> transactions = const [];
  final _methods = <PaymentMethod>[
    const PaymentMethod(id: 1, name: '현금', isActive: true),
  ];
  @override
  Stream<int> get changes => _controller.stream;
  @override
  Future<List<PaymentMethod>> listPaymentMethods({
    bool includeInactive = false,
  }) async {
    started.add('methods');
    return [
      ..._methods,
      if (includeInactive && includeHiddenOptions) ...const [
        PaymentMethod(id: 2, name: 'Original method', isActive: false),
        PaymentMethod(id: 3, name: 'Other hidden method', isActive: false),
      ],
    ];
  }

  @override
  Future<List<HiddenPaymentMethod>> listHiddenPaymentMethods() async => [];

  @override
  Future<HiddenPaymentMethod?> findHiddenPaymentMethodByName(
    String name,
  ) async => null;

  @override
  Future<void> savePaymentMethod({int? id, required String name}) async {
    if (id == null) {
      _methods.add(
        PaymentMethod(id: _methods.length + 1, name: name, isActive: true),
      );
    } else {
      final index = _methods.indexWhere((method) => method.id == id);
      _methods[index] = PaymentMethod(id: id, name: name, isActive: true);
    }
    _controller.add(++_revision);
  }

  @override
  Future<List<SpendingCategory>> listCategories({
    bool includeInactive = false,
  }) async {
    started.add('categories');
    await categoryGate?.future;

    return [
      const SpendingCategory(
        id: 1,
        name: '식비',
        colorHex: '#2F6B5F',
        sortOrder: 0,
        isActive: true,
      ),
      const SpendingCategory(
        id: 9,
        name: '데이트비용',
        colorHex: '#B04A82',
        sortOrder: 8,
        isActive: true,
      ),
      if (includeInactive && includeHiddenOptions)
        for (final id in [2, 3])
          SpendingCategory(
            id: id,
            name: 'Hidden category $id',
            colorHex: '#D8E8F5',
            sortOrder: id,
            isActive: false,
          ),
    ];
  }

  @override
  Future<List<ExpenseTemplate>> listTemplates({
    bool includeUnavailable = false,
  }) async {
    started.add('templates');

    return const [];
  }

  @override
  Future<TransactionRecord?> getRefundSourceExpense(int id) async =>
      transactions.where((item) => item.id == id).firstOrNull;

  @override
  Future<List<TransactionRecord>> listRefundSourceExpenses({
    String query = '',
    DateTime? now,
  }) async => transactions
      .where(
        (item) => query.isEmpty
            ? item.occurredAt.year == DateTime.now().year
            : item.memo.contains(query),
      )
      .toList();

  @override
  Future<List<TransactionRecord>> listTransactions({
    DateTime? start,
    DateTime? endExclusive,
    RecordType? type,
    bool includeDeleted = false,
    int? limit,
  }) async {
    started.add('recent');

    return transactions;
  }

  @override
  Future<(int?, int?)> getLastExpenseSelection() async {
    started.add('selection');
    return (1, 1);
  }

  @override
  Future<int> addTransaction(TransactionDraft draft) async {
    if (failNextSave) {
      failNextSave = false;
      throw StateError('test save failure');
    }
    savedTransactions.add(draft);
    _controller.add(savedTransactions.length);
    return savedTransactions.length;
  }

  @override
  void dispose() {
    _controller.close();
    super.dispose();
  }
}
