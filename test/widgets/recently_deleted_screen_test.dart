import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/app/well_spent_app.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/repositories/finance_repository.dart';
import 'package:well_spent_log/src/data/services/lock_service.dart';
import 'package:well_spent_log/src/data/services/notification_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/transaction_draft.dart';
import 'package:well_spent_log/src/domain/models/transaction_record.dart';
import 'package:well_spent_log/src/features/manage/recently_deleted_screen.dart';
import 'package:well_spent_log/src/shared/widgets/transaction_list_tile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ko_KR'));
  late AppDatabase database;
  late FinanceRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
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

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [financeRepositoryProvider.overrideWithValue(repository)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const RecentlyDeletedScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('opens the empty state from the Manage tab', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 950));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financeRepositoryProvider.overrideWithValue(repository),
          onboardingNeededProvider.overrideWith((ref) async => false),
          firstRecordHintProvider.overrideWith((ref) async => false),
          lockServiceProvider.overrideWithValue(const _UnlockedLockService()),
        ],
        child: const WellSpentApp(),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('관리'));
    await settle(tester);
    expect(find.text('삭제한 내역을 다시 복원할 수 있어요'), findsOneWidget);
    await tester.tap(find.text('최근 삭제한 내역'));
    await settle(tester);
    expect(find.text('최근 삭제한 내역이 없어요'), findsOneWidget);
    expect(find.text('복원'), findsNothing);
  });

  testWidgets(
    'shows newest deletion first and restores a hidden-category row',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await repository.addCategory(name: '숨긴 카테고리', colorHex: '#123456');
        await repository.savePaymentMethod(name: '숨긴 결제수단');
        final category = (await repository.listCategories()).last;
        final method = (await repository.listPaymentMethods()).last;

        Future<int> add(String memo, int day) => repository.addTransaction(
          TransactionDraft(
            type: RecordType.expense,
            occurredAt: DateTime(2026, 6, day),
            amount: 1234,
            categoryId: category.id,
            paymentMethodId: method.id,
            memo: memo,
          ),
        );

        final older = await add('먼저 삭제한 내역', 20);
        final newer = await add('나중에 삭제한 내역', 10);
        await repository.softDeleteTransaction(older);
        await repository.softDeleteTransaction(newer);
        await (await database.database).update(
          'transactions',
          {'deleted_at': '2026-06-21T09:30:00.000'},
          where: 'id = ?',
          whereArgs: [older],
        );
        await repository.removeCategory(category.id);
        await repository.removePaymentMethod(method.id);
      });

      await mount(tester);
      expect(find.text('2026년 6월 10일'), findsOneWidget);
      expect(find.text('숨긴 카테고리'), findsWidgets);
      expect(find.text('숨긴 결제수단'), findsWidgets);
      expect(find.text('-1,234원'), findsWidgets);
      expect(find.textContaining('삭제한 시각'), findsWidgets);
      expect(
        tester.getTopLeft(find.text('나중에 삭제한 내역')).dy,
        lessThan(tester.getTopLeft(find.text('먼저 삭제한 내역')).dy),
      );
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(find.bySemanticsLabel('나중에 삭제한 내역 -1,234원 복원'), findsOneWidget);
      } finally {
        semantics.dispose();
      }
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('복원').first);
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      final notice = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(notice.behavior, SnackBarBehavior.floating);
      expect(notice.persist, isFalse);
      expect(notice.duration, const Duration(seconds: 3));
      expect(find.text('복원했어요'), findsOneWidget);
      expect(find.text('나중에 삭제한 내역'), findsNothing);
      expect(find.text('먼저 삭제한 내역'), findsOneWidget);

      final restored = (await tester.runAsync(
        repository.listTransactions,
      ))!.single;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TransactionListTile(record: restored)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('나중에 삭제한 내역'), findsOneWidget);
      expect(find.textContaining('숨긴 결제수단'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _UnlockedLockService extends LockService {
  const _UnlockedLockService();

  @override
  Future<bool> hasPin() async => false;
}
