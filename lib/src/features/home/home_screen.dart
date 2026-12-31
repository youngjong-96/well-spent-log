import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/budget_usage.dart';
import '../../domain/models/transaction_record.dart';
import '../../domain/usecases/calculate_daily_allowance.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/category_icon_badge.dart';
import '../../shared/widgets/budget_progress_tile.dart';
import '../../shared/widgets/transaction_list_tile.dart';
import '../../shared/widgets/transaction_undo_flow.dart';
import '../transaction/transaction_form_sheet.dart';
import 'daily_allowance_tone.dart';
import 'monthly_recap.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    this.onOpenCategoryDetails,
    this.onOpenRecap,
    this.now,
    super.key,
  });

  final ValueChanged<DateTime>? onOpenRecap;

  final ValueChanged<int>? onOpenCategoryDetails;
  final DateTime Function()? now;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(currentDateProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(homeSummaryProvider);
    final currentDate = ref.watch(currentDateProvider);
    final today = widget.now?.call() ?? currentDate;
    return RefreshIndicator(
      onRefresh: () {
        ref.read(currentDateProvider.notifier).refresh();
        return ref.refresh(homeSummaryProvider.future);
      },
      child: summary.when(
        loading: () => const _LoadingBody(),
        error: (error, stackTrace) =>
            _ErrorBody(onRetry: () => ref.invalidate(homeSummaryProvider)),
        data: (data) {
          final totalBudget = data.budgetUsages.fold<int>(
            0,
            (sum, usage) => sum + usage.budgetAmount.amount,
          );
          final allowance = calculateDailyAllowance(
            month: data.month,
            today: today,
            totalBudget: totalBudget,
            spent: data.monthlyExpense.amount,
          );
          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          '잘쓸결심',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ),
                      _MonthChip(month: data.month),
                    ],
                  ),
                ),
              ),
              if (widget.onOpenRecap case final open?)
                SliverToBoxAdapter(child: MonthlyRecap(onOpen: open)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: _BudgetSummary(
                    allowance: allowance,
                    month: data.month,
                    today: today,
                    spentAmount: data.monthlyExpense.amount,
                    totalBudget: totalBudget,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      const _SectionTitle(title: '카테고리별 예산'),
                      Text(
                        '${data.budgetUsages.length}개 · 사용률 · 남은 금액',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (data.budgetUsages.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('관리에서 카테고리와 예산을 설정해 주세요.'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  sliver: SliverToBoxAdapter(
                    child: Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: Theme.of(context).colorScheme.surface,
                      clipBehavior: Clip.antiAlias,
                      semanticContainer: false,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        children: [
                          for (final usage in data.budgetUsages) ...[
                            if (usage != data.budgetUsages.first)
                              const Divider(
                                height: 1,
                                indent: 58,
                                endIndent: 14,
                              ),
                            _BudgetCategoryRow(
                              usage: usage,
                              onViewDetails: () => _showCategoryDetails(usage),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              const SliverPadding(
                padding: EdgeInsets.only(bottom: 120),
                sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showCategoryDetails(BudgetUsage usage) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => _CategoryDetailsSheet(
        categoryId: usage.categoryId,
        onDelete: _confirmDelete,
        onOpenFullList: widget.onOpenCategoryDetails == null
            ? null
            : () {
                Navigator.pop(sheetContext);
                widget.onOpenCategoryDetails!(usage.categoryId);
              },
      ),
    );
  }

  Future<void> _confirmDelete(TransactionRecord record) {
    final repository = ref.read(financeRepositoryProvider);
    return confirmTransactionDeletion(
      context: context,
      delete: () => repository.softDeleteTransaction(record.id),
      restore: () => repository.restoreTransaction(record.id),
    );
  }
}

class _CategoryDetailsSheet extends ConsumerWidget {
  const _CategoryDetailsSheet({
    required this.categoryId,
    required this.onDelete,
    required this.onOpenFullList,
  });

  final int categoryId;
  final Future<void> Function(TransactionRecord) onDelete;
  final VoidCallback? onOpenFullList;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(homeSummaryProvider);
    return FractionallySizedBox(
      heightFactor: 0.9,
      child: summary.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, stackTrace) => Center(
          child: OutlinedButton.icon(
            onPressed: () => ref.invalidate(homeSummaryProvider),
            icon: const Icon(Icons.refresh),
            label: const Text('내역 다시 불러오기'),
          ),
        ),
        data: (data) {
          BudgetUsage? usage;
          for (final item in data.budgetUsages) {
            if (item.categoryId == categoryId) {
              usage = item;
              break;
            }
          }
          if (usage == null) {
            return const Center(child: Text('카테고리 정보를 찾을 수 없어요.'));
          }
          final records =
              data.monthlyTransactions
                  .where((record) => record.categoryId == categoryId)
                  .toList()
                ..sort((a, b) {
                  final date = b.occurredAt.compareTo(a.occurredAt);
                  return date != 0 ? date : b.id.compareTo(a.id);
                });
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      usage.isHidden
                          ? '${usage.categoryName} · 숨김'
                          : usage.categoryName,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${data.month.month}월 사용 ${usage.spentAmount.format()} · '
                      '예산 ${usage.budgetAmount.format()} · ${usage.usedPercent}%',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${data.month.month}월 1일–${data.period.endDate.day}일 · '
                      '총 ${records.length}건',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: records.isEmpty
                    ? const Center(child: Text('이번 달에 해당 카테고리 내역이 없어요.'))
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: records.length,
                        separatorBuilder: (context, index) =>
                            const Divider(height: 1, indent: 72),
                        itemBuilder: (context, index) {
                          final record = records[index];
                          return TransactionListTile(
                            record: record,
                            onEdit: () =>
                                TransactionFormSheet.edit(context, record),
                            onDelete: () => onDelete(record),
                          );
                        },
                      ),
              ),
              if (onOpenFullList != null)
                SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: FilledButton.icon(
                    onPressed: onOpenFullList,
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('전체 내역에서 보기'),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MonthChip extends StatelessWidget {
  const _MonthChip({required this.month});

  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.calendar_today_outlined,
            size: 16,
            color: scheme.secondary,
          ),
          const SizedBox(width: 6),
          Text(
            '${month.month}월',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.secondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetSummary extends StatelessWidget {
  final DailyAllowance? allowance;
  final DateTime month, today;
  const _BudgetSummary({
    required this.month,
    required this.today,
    required this.allowance,
    required this.spentAmount,
    required this.totalBudget,
  });

  final int spentAmount;
  final int totalBudget;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final remaining = totalBudget - spentAmount;
    final remainingLabel = totalBudget == 0
        ? '예산 미설정'
        : remaining < 0
        ? '${formatWon(remaining.abs())} 초과'
        : formatWon(remaining);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      semanticContainer: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label:
                '이번 달 남은 예산 $remainingLabel, '
                '사용한 금액 ${formatWon(spentAmount)}, '
                '전체 예산 ${formatWon(totalBudget)}',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '이번 달 남은 예산',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      remainingLabel,
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(
                            fontSize: 34,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            fontWeight: FontWeight.w800,
                            color: remaining < 0
                                ? scheme.secondary
                                : scheme.onPrimaryContainer,
                          ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: totalBudget == 0
                                ? '이번 달 '
                                : '${formatWon(totalBudget)} 중 ',
                          ),
                          TextSpan(
                            text: formatWon(spentAmount),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          const TextSpan(text: ' 사용'),
                        ],
                      ),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _BudgetComparison(
            month: month,
            today: today,
            budget: totalBudget,
            spent: spentAmount,
            allowance: allowance,
          ),
        ],
      ),
    );
  }
}

class _DailyAllowanceStrip extends StatelessWidget {
  const _DailyAllowanceStrip({required this.allowance});

  final DailyAllowance allowance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = toneFor(allowance.pace, theme.brightness);
    final badge = tone.badge;
    final amount = allowance.dailyAmount;
    final parts = allowance.message.split('. ');
    final headline = amount == null
        ? '${parts.first}.'
        : '오늘부터 하루 ${formatWon(amount)} 쓸 수 있어요';
    final description = amount == null
        ? allowance.message
        : '$headline. '
              '남은 예산 ${formatWon(allowance.remainingBudget)}을 남은 ${allowance.remainingDays}일로 나눈 금액이에요. ${allowance.message}';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: badge == null ? description : '$description $badge.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amount == null ? headline : '오늘부터 하루 ${formatWon(amount)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: tone.foreground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (badge != null)
                Container(
                  decoration: ShapeDecoration(
                    color: tone.pill,
                    shape: const StadiumBorder(),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  child: Text(
                    badge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tone.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (amount == null && parts.length > 1) ...[
            const SizedBox(height: 6),
            Text(
              parts.skip(1).join('. '),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: tone.foreground,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetComparison extends StatefulWidget {
  @override
  State<_BudgetComparison> createState() => _BudgetComparisonState();
  const _BudgetComparison({
    required this.month,
    required this.today,
    required this.budget,
    required this.spent,
    required this.allowance,
  });
  final DateTime month, today;
  final int budget, spent;
  final DailyAllowance? allowance;
}

class _BudgetComparisonState extends State<_BudgetComparison> {
  bool expanded = false;
  int get budget => widget.budget;
  int get spent => widget.spent;
  String _summary(int offset, int used, int datePercent, int remainingDays) {
    if (budget == 0) {
      return '관리에서 예산을 설정하면 날짜와 비교해 드려요';
    }
    if (offset > 0) {
      return '아직 시작하지 않은 달이에요';
    }
    final excess = spent - budget;
    if (offset < 0) {
      return excess > 0
          ? '지난 달 예산을 ${formatWon(excess)} 넘었어요'
          : '지난 달의 예산 $used%를 사용했어요';
    }
    final difference = used - datePercent;
    final message = switch (excess) {
      > 0 => '예산을 ${formatWon(excess)} 넘었어요',
      0 => '예산을 모두 썼어요',
      _ when difference == 0 => '날짜 흐름과 예산 사용이 비슷해요',
      _ => '날짜보다 예산 ${difference.abs()}%p ${difference < 0 ? '덜' : '더'} 썼어요',
    };
    return '$message · 남은 $remainingDays일';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final month = widget.month;
    final today = widget.today;
    final allowance = widget.allowance;
    final tone = toneFor(
      allowance?.pace ?? BudgetPace.starting,
      theme.brightness,
    );
    final offset = (month.year - today.year) * 12 + month.month - today.month;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final elapsed = offset < 0
        ? 1.0
        : offset > 0
        ? 0.0
        : today.day / days;
    final datePercent = (elapsed * 100).round();
    final used = budget == 0 ? 0 : spent * 100 ~/ budget;
    final summary = _summary(offset, used, datePercent, days - today.day + 1);
    TableRow bar(String label, double value, String text, Color color) =>
        TableRow(
          children: [
            Text(label),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              child: BudgetProgressBar(value: value, color: color),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(text),
            ),
          ],
        );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: Color.alphaBlend(
          theme.brightness == Brightness.dark ? Colors.white10 : Colors.white54,
          tone.background,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: DefaultTextStyle(
        style: theme.textTheme.bodySmall!.copyWith(
          color: tone.foreground,
          fontWeight: FontWeight.w600,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (allowance case final daily?) ...[
              const SizedBox(height: 12),
              _DailyAllowanceStrip(allowance: daily),
              const SizedBox(height: 10),
              Divider(height: 1, color: tone.foreground.withValues(alpha: .15)),
            ],
            Semantics(
              button: true,
              expanded: expanded,
              child: InkWell(
                onTap: () => setState(() => expanded = !expanded),
                child: SizedBox(
                  height: 48,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Text(expanded ? '날짜·예산 비교 접기' : '날짜·예산 비교 보기'),
                        Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: 18,
                          color: tone.foreground,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              alignment: Alignment.topCenter,
              curve: Curves.easeInOut,
              child: !expanded
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Table(
                          defaultVerticalAlignment:
                              TableCellVerticalAlignment.middle,
                          columnWidths: const {
                            0: IntrinsicColumnWidth(),
                            2: MinColumnWidth(
                              IntrinsicColumnWidth(),
                              FractionColumnWidth(.44),
                            ),
                          },
                          children: [
                            bar(
                              '날짜',
                              elapsed,
                              '$datePercent% 지남',
                              scheme.onSurfaceVariant,
                            ),
                            bar(
                              '예산',
                              budget == 0 ? 0 : (spent / budget).clamp(0, 1),
                              budget == 0 ? '예산 없음' : '$used% 사용',
                              used >= 100 ? scheme.secondary : scheme.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(summary),
                        const SizedBox(height: 12),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetCategoryRow extends StatelessWidget {
  const _BudgetCategoryRow({required this.usage, required this.onViewDetails});
  final BudgetUsage usage;

  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = usage.usedRatio.clamp(0.0, 1.0);
    final remaining = usage.budgetAmount.amount - usage.spentAmount.amount;
    final status = remaining < 0 ? '초과' : '남음';
    final progressColor = ratio >= 1
        ? scheme.secondary
        : colorFromHex(usage.colorHex);
    final hasBudget = usage.budgetAmount.amount > 0;
    final text = Theme.of(context).textTheme;
    final spent = usage.spentAmount.format();
    final budget = hasBudget ? usage.budgetAmount.format() : '예산 미설정';
    return Semantics(
      button: true,
      label: '${usage.categoryName} 내역 보기',
      value: [
        if (usage.isHidden) '숨김',
        spent,
        budget,
        if (hasBudget)
          '${usage.usedPercent}% 사용, ${formatWon(remaining.abs())} $status',
      ].join(', '),
      excludeSemantics: true,
      onTap: onViewDetails,
      child: InkWell(
        onTap: onViewDetails,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CategoryIconBadge(
                name: usage.categoryName,
                colorHex: usage.colorHex,
                size: 32,
                radius: 10,
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            usage.categoryName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (usage.isHidden) Text('숨김', style: text.labelSmall),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 6,
                            child: BudgetProgressBar(
                              value: ratio,
                              color: progressColor,
                            ),
                          ),
                        ),
                        if (hasBudget) ...[
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 48),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${usage.usedPercent}%',
                                style: text.labelSmall,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FittedBox(
                  alignment: Alignment.centerRight,
                  fit: BoxFit.scaleDown,
                  child: Row(
                    children: [
                      Text(
                        hasBudget ? formatWon(remaining.abs()) : budget,
                        style: text.bodyMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontWeight: FontWeight.w800,
                          color: hasBudget && remaining < 0
                              ? scheme.secondary
                              : scheme.onSurface,
                        ),
                      ),
                      if (hasBudget) ...[
                        const SizedBox(width: 4),
                        Text(
                          status,
                          style: text.labelSmall?.copyWith(
                            color: remaining < 0
                                ? scheme.secondary
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(title, style: Theme.of(context).textTheme.titleMedium);
  }
}

class _LoadingBody extends StatelessWidget {
  const _LoadingBody();

  @override
  Widget build(BuildContext context) {
    return const CustomScrollView(
      physics: AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
      ],
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('데이터를 불러오지 못했어요.'),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('다시 시도'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
