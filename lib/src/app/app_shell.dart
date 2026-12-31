import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/providers.dart';
import '../features/home/home_screen.dart';
import '../features/manage/manage_screen.dart';
import '../features/report/report_screen.dart';
import '../features/transaction/transaction_form_sheet.dart';
import '../features/transactions/transactions_screen.dart';
import '../shared/formatters.dart';
import '../shared/widgets/quick_entry_fab.dart';
import '../shared/widgets/transaction_undo_flow.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/onboarding/coach_mark.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _selectedIndex = 0;
  DateTime? _initialReportMonth;
  bool _onboardingDismissed = false;
  bool _hintDismissed = false;
  bool _autoBackupScheduled = false;
  final _fabCoachKey = GlobalKey();
  late final TransactionsScreenController _transactionsController;

  @override
  void initState() {
    super.initState();
    _transactionsController = TransactionsScreenController();
  }

  @override
  void dispose() {
    _transactionsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialization = ref.watch(appInitializationProvider);
    if (initialization.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (initialization.hasError) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('앱을 시작하지 못했어요.'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => ref.invalidate(appInitializationProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('다시 시도'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final onboarding = ref.watch(onboardingNeededProvider);
    if (!_onboardingDismissed && onboarding.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!_onboardingDismissed && onboarding.hasError) {
      return Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => ref.invalidate(onboardingNeededProvider),
            child: const Text('다시 시도'),
          ),
        ),
      );
    }
    if (!_onboardingDismissed && onboarding.value == true) {
      return OnboardingScreen(
        onFinished: () {
          setState(() => _onboardingDismissed = true);
          ref.invalidate(firstRecordHintProvider);
        },
      );
    }
    if (!_autoBackupScheduled) {
      _autoBackupScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final showNotice = await ref
            .read(backupServiceProvider)
            .runAutoBackup();
        if (!mounted) return;
        ref.invalidate(lastBackupAtProvider);
        if (showNotice) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(
              content: Text('이번 달 자동 백업을 저장했어요.'),
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 2),
            ),
          );
        }
      });
    }
    final screens = [
      HomeScreen(
        onOpenCategoryDetails: _openCategoryDetails,
        onOpenRecap: (month) => setState(() {
          _initialReportMonth = month;
          _selectedIndex = 2;
        }),
      ),
      TransactionsScreen(controller: _transactionsController),
      ReportScreen(
        key: ValueKey(_initialReportMonth),
        initialMonth: _initialReportMonth,
        onOpenCategoryTransactions: (month, id, name) {
          _transactionsController.openCategory(
            id,
            month: month,
            categoryName: name,
          );
          _selectTab(1);
        },
        onOpenPaymentMethodTransactions: (month, name) {
          _transactionsController.openPaymentMethod(month, name);
          _selectTab(1);
        },
      ),
      ManageScreen(visible: _selectedIndex == 3),
    ];
    final shell = Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: IndexedStack(index: _selectedIndex, children: screens),
      ),
      floatingActionButton: QuickEntryFab(
        key: _fabCoachKey,
        onPressed: () => _showExpenseSheet(context),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        padding: EdgeInsets.zero,
        child: Row(
          children: [
            _BottomNavItem(
              label: '홈',
              icon: Icons.home_outlined,
              selectedIcon: Icons.home_rounded,
              selected: _selectedIndex == 0,
              onTap: () => _selectTab(0),
            ),
            _BottomNavItem(
              label: '내역',
              icon: Icons.receipt_long_outlined,
              selectedIcon: Icons.receipt_long_rounded,
              selected: _selectedIndex == 1,
              onTap: () => _selectTab(1),
            ),
            const SizedBox(width: 78),
            _BottomNavItem(
              label: '보고서',
              icon: Icons.bar_chart_outlined,
              selectedIcon: Icons.bar_chart_rounded,
              selected: _selectedIndex == 2,
              onTap: () => _selectTab(2),
            ),
            _BottomNavItem(
              label: '관리',
              icon: Icons.settings_outlined,
              selectedIcon: Icons.settings_rounded,
              selected: _selectedIndex == 3,
              onTap: () => _selectTab(3),
            ),
          ],
        ),
      ),
    );
    final hint = ref.watch(firstRecordHintProvider).value ?? false;
    if (hint && !_hintDismissed) {
      return CoachMark(
        target: _fabCoachKey,
        current: 1,
        total: 1,
        title: '+ 버튼으로 첫 기록을 남겨보세요',
        onNext: _dismissHint,
        onSkip: _dismissHint,
        child: shell,
      );
    }
    return shell;
  }

  void _dismissHint() {
    setState(() => _hintDismissed = true);
  }

  void _selectTab(int index) {
    setState(() => _selectedIndex = index);
  }

  void _openCategoryDetails(int categoryId) {
    _transactionsController.openCategory(categoryId);
    setState(() => _selectedIndex = 1);
  }

  Future<void> _showExpenseSheet(BuildContext context) async {
    _dismissHint();
    late int savedAmount;
    final transactionId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      builder: (context) =>
          TransactionFormSheet(onAmountSaved: (amount) => savedAmount = amount),
    );
    if (!context.mounted || transactionId == null) {
      return;
    }
    final flow = TransactionUndoFlow(
      ScaffoldMessenger.of(context),
      isActive: () => mounted,
    );
    flow.showUndo(
      message: '${formatWon(savedAmount)}을 기록했어요',
      label: '되돌리기',
      onUndo: () => flow.run(
        operation: () => ref
            .read(financeRepositoryProvider)
            .softDeleteTransaction(transactionId),
        failureMessage: '저장을 취소하지 못했어요.',
      ),
    );
  }
}

class _BottomNavItem extends StatelessWidget {
  const _BottomNavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.primary
        : scheme.onSurfaceVariant.withValues(alpha: 0.68);
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label 탭',
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? selectedIcon : icon, color: color, size: 25),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
