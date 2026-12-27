import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/app_database.dart';
import '../data/repositories/finance_repository.dart';
import '../data/services/backup_service.dart';
import '../data/services/backup_file_store.dart';
import '../data/services/lock_service.dart';
import '../data/services/notification_service.dart';
import '../data/settings/settings_store.dart';
import '../domain/models/category.dart';
import '../domain/models/expense_template.dart';
import '../domain/models/home_summary.dart';
import '../domain/models/payment_method.dart';
import '../domain/models/report_summary.dart';
import '../domain/models/transaction_record.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});

final settingsStoreProvider = Provider<SettingsStore>((ref) {
  return SettingsStore();
});

final weeklyTotalsVisibleProvider =
    AsyncNotifierProvider<WeeklyTotalsVisibleController, bool>(
      WeeklyTotalsVisibleController.new,
    );

class WeeklyTotalsVisibleController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() {
    return ref.watch(settingsStoreProvider).getWeeklyTotalsVisible();
  }

  Future<void> setVisible(bool visible) async {
    final previous = state;
    state = const AsyncLoading<bool>().copyWithPrevious(previous);
    try {
      await ref.read(settingsStoreProvider).setWeeklyTotalsVisible(visible);
      state = AsyncData(visible);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(
  ThemeModeController.new,
);

class ThemeModeController extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    _loadSavedMode();
    return ThemeMode.system;
  }

  Future<void> _loadSavedMode() async {
    final saved = await ref.read(settingsStoreProvider).getThemeMode();
    state = _themeModeFromName(saved);
  }

  Future<void> setMode(ThemeMode mode) async {
    state = mode;
    await ref.read(settingsStoreProvider).setThemeMode(mode.name);
  }
}

ThemeMode _themeModeFromName(String value) {
  return ThemeMode.values.firstWhere(
    (mode) => mode.name == value,
    orElse: () => ThemeMode.system,
  );
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

final budgetAlertsEnabledProvider = FutureProvider<bool>((ref) {
  return ref.watch(settingsStoreProvider).getBudgetAlertsEnabled();
});

final backupFileStoreProvider = Provider<BackupFileStore>(
  (ref) => BackupFileStore.forDevice(),
);

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(
    ref.watch(appDatabaseProvider),
    fileStore: ref.watch(backupFileStoreProvider),
    settings: ref.watch(settingsStoreProvider),
  );
});

final lastBackupAtProvider = FutureProvider<DateTime?>(
  (ref) => ref.watch(settingsStoreProvider).getLastBackupAt(),
);

final lockServiceProvider = Provider<LockService>((ref) {
  return const LockService();
});

final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  final repository = FinanceRepository(
    database: ref.watch(appDatabaseProvider),
    settingsStore: ref.watch(settingsStoreProvider),
    notificationService: ref.watch(notificationServiceProvider),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

final appInitializationProvider = FutureProvider<void>((ref) async {
  await ref.watch(financeRepositoryProvider).initialize();
});

final dataRevisionProvider = StreamProvider<int>((ref) {
  return ref.watch(financeRepositoryProvider).changes;
});

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final currentDateProvider = NotifierProvider<CurrentDateController, DateTime>(
  CurrentDateController.new,
);

class CurrentDateController extends Notifier<DateTime> {
  @override
  DateTime build() => DateUtils.dateOnly(ref.watch(clockProvider)());

  void refresh() {
    final today = DateUtils.dateOnly(ref.read(clockProvider)());
    if (today != state) state = today;
  }
}

final homeSummaryProvider = FutureProvider<HomeSummary>((ref) async {
  ref.watch(dataRevisionProvider);
  final today = ref.watch(currentDateProvider);
  return ref.watch(financeRepositoryProvider).getHomeSummary(today);
});

final categoryMemoSuggestionsProvider = FutureProvider.autoDispose
    .family<List<String>, int>((ref, categoryId) {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(financeRepositoryProvider)
          .listCategoryMemoSuggestions(categoryId);
    });

final categoriesProvider = FutureProvider<List<SpendingCategory>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).listCategories();
});

final hiddenCategoriesProvider = FutureProvider<List<HiddenCategory>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).listHiddenCategories();
});

final paymentMethodsProvider = FutureProvider<List<PaymentMethod>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).listPaymentMethods();
});

final hiddenPaymentMethodsProvider = FutureProvider<List<HiddenPaymentMethod>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).listHiddenPaymentMethods();
});

final templatesProvider = FutureProvider<List<ExpenseTemplate>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref
      .watch(financeRepositoryProvider)
      .listTemplates(includeUnavailable: true);
});

final monthTransactionsProvider =
    FutureProvider.family<List<TransactionRecord>, DateTime>((
      ref,
      month,
    ) async {
      ref.watch(dataRevisionProvider);
      final start = DateTime(month.year, month.month);
      return ref
          .watch(financeRepositoryProvider)
          .listTransactions(
            start: start,
            endExclusive: DateTime(start.year, start.month + 1),
          );
    });

typedef TransactionRange = ({
  DateTime start,
  DateTime endExclusive,
  String query,
});

final rangeTransactionsProvider = FutureProvider.autoDispose
    .family<List<TransactionRecord>, TransactionRange>((ref, range) {
      ref.watch(dataRevisionProvider);
      final repository = ref.watch(financeRepositoryProvider);
      return range.query.isEmpty
          ? repository.listTransactions(
              start: range.start,
              endExclusive: range.endExclusive,
            )
          : repository.searchTransactions(
              range.query,
              start: range.start,
              endExclusive: range.endExclusive,
            );
    });

final allPeriodTransactionSearchProvider = FutureProvider.autoDispose
    .family<List<TransactionRecord>, String>((ref, query) async {
      ref.watch(dataRevisionProvider);
      final repository = ref.watch(financeRepositoryProvider);
      return query.isEmpty
          ? repository.listTransactions()
          : repository.searchTransactions(query);
    });

final reportProvider = FutureProvider.family<ReportSummary, DateTime>((
  ref,
  month,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).getReport(month);
});

final annualReportProvider = FutureProvider.family<AnnualSummary, int>((
  ref,
  year,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(financeRepositoryProvider).getAnnualSummary(year);
});

final onboardingNeededProvider = FutureProvider<bool>((ref) async {
  await ref.watch(appInitializationProvider.future);
  return !await ref.read(settingsStoreProvider).getOnboardingCompleted();
});

final firstRecordHintProvider = FutureProvider<bool>((ref) async {
  final settings = ref.watch(settingsStoreProvider);
  final pending = await settings.getFirstRecordHintPending();
  if (pending) await settings.setFirstRecordHintPending(false);
  return pending;
});
