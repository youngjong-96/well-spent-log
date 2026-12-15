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

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({
    this.onOpenCategoryDetails,
    this.now = DateTime.now,
    super.key,
  });

  final ValueChanged<int>? onOpenCategoryDetails;
  final DateTime Function() now;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final Set<int> _amountCategoryIds = {};
  final _budgetScrollController = ScrollController();

  @override
  void dispose() {
    _budgetScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(homeSummaryProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(homeSummaryProvider.future),
      child: summary.when(
        loading: () => const _LoadingBody(),
        error: (error, stackTrace) =>
            _ErrorBody(onRetry: () => ref.invalidate(homeSummaryProvider)),
        data: (data) {
          final totalBudget = data.budgetUsages.fold<int>(
            0,
            (sum, usage) => sum + usage.budgetAmount.amount,
          );
          final today = widget.now();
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
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: _BudgetSummary(
                    allowance: allowance,
                    spentAmount: data.monthlyExpense.amount,
                    totalBudget: totalBudget,
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverToBoxAdapter(
                  child: _MonthProgressCard(month: data.month, now: today),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      const Expanded(child: _SectionTitle(title: '예산 현황')),
                      Text(
                        '${data.budgetUsages.length}개',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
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
                    child: SizedBox(
                      height: 220,
                      child: ListView.separated(
                        controller: _budgetScrollController,
                        scrollDirection: Axis.horizontal,
                        itemCount: data.budgetUsages.length,
                        separatorBuilder: (context, index) =>
                            const SizedBox(width: 10),
                        itemBuilder: (context, index) {
                          final usage = data.budgetUsages[index];
                          return SizedBox(
                            width: 164,
                            child: _BudgetCategoryCard(
                              usage: usage,
                              showAmount: _amountCategoryIds.contains(
                                usage.categoryId,
                              ),
                              onToggleDisplay: () {
                                setState(() {
                                  if (!_amountCategoryIds.add(
                                    usage.categoryId,
                                  )) {
                                    _amountCategoryIds.remove(usage.categoryId);
                                  }
                                });
                              },
                              onViewDetails: () => _showCategoryDetails(usage),
                            ),
                          );
                        },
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
  const _BudgetSummary({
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
    final ratio = totalBudget == 0 ? 0.0 : spentAmount / totalBudget;
    final usedPercent = totalBudget == 0 ? 0 : (ratio * 100).floor();
    final remainingLabel = totalBudget == 0
        ? '예산 미설정'
        : remaining < 0
        ? '${formatWon(remaining.abs())} 초과'
        : formatWon(remaining);
    final daily = allowance;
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
              padding: const EdgeInsets.all(22),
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
                            fontWeight: FontWeight.w800,
                            color: remaining < 0
                                ? scheme.secondary
                                : scheme.onPrimaryContainer,
                          ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: LinearProgressIndicator(
                          value: ratio.clamp(0, 1),
                          color: ratio >= 1 ? scheme.secondary : scheme.primary,
                          backgroundColor: scheme.surface.withValues(
                            alpha: 0.7,
                          ),
                          minHeight: 9,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        totalBudget == 0 ? '예산 없음' : '$usedPercent% 사용',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Divider(height: 1, color: scheme.outline),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _BudgetMetric(
                          label: '사용한 금액',
                          value: formatWon(spentAmount),
                        ),
                      ),
                      Container(width: 1, height: 44, color: scheme.outline),
                      const SizedBox(width: 20),
                      Expanded(
                        child: _BudgetMetric(
                          label: '전체 예산',
                          value: formatWon(totalBudget),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (daily != null) ...[
            Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
            _DailyAllowanceStrip(allowance: daily),
          ],
        ],
      ),
    );
  }
}

class _BudgetMetric extends StatelessWidget {
  const _BudgetMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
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
    // The depleted message already includes the headline as its first sentence.
    final parts = allowance.message.split('. ');
    final headline = amount == null
        ? '${parts.first}.'
        : '오늘부터 하루 ${formatWon(amount)} 쓸 수 있어요';
    final caption = amount == null
        ? parts.skip(1).join('. ')
        : allowance.message;
    final description = amount == null
        ? allowance.message
        : '$headline. '
              '남은 예산 ${formatWon(allowance.remainingBudget)}을 남은 ${allowance.remainingDays}일로 나눈 금액이에요. ${allowance.message}';
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: badge == null ? description : '$description $badge.',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        color: tone.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  headline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: tone.foreground,
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
            const SizedBox(height: 6),
            Text(
              caption,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: tone.foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthProgressCard extends StatelessWidget {
  const _MonthProgressCard({required this.month, required this.now});

  final DateTime month;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selectedMonth = DateTime(month.year, month.month);
    final currentMonth = DateTime(now.year, now.month);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final isCurrentMonth = selectedMonth == currentMonth;
    final day = selectedMonth.isBefore(currentMonth)
        ? daysInMonth
        : selectedMonth.isAfter(currentMonth)
        ? 1
        : now.day;
    final progress = day / daysInMonth;
    final percent = (progress * 100).round();
    final markerLabel = isCurrentMonth ? '$day일 오늘' : '$day일';

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('이번 달 진행률', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              const markerWidth = 72.0;
              final markerLeft =
                  (constraints.maxWidth - markerWidth) * progress.clamp(0, 1);
              return SizedBox(
                height: 61,
                child: Stack(
                  children: [
                    Positioned(
                      left: markerLeft,
                      top: 0,
                      width: markerWidth,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          markerLabel,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: scheme.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 38,
                      child: LinearProgressIndicator(
                        value: progress,
                        color: scheme.secondary,
                        backgroundColor: scheme.surfaceContainerHighest,
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: Text(
                        '1일',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Text(
                        '$daysInMonth일',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '이번 달의 $percent%가 지났어요',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetCategoryCard extends StatelessWidget {
  const _BudgetCategoryCard({
    required this.usage,
    required this.showAmount,
    required this.onToggleDisplay,
    required this.onViewDetails,
  });

  final BudgetUsage usage;
  final bool showAmount;
  final VoidCallback onToggleDisplay;
  final VoidCallback onViewDetails;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = usage.usedRatio.clamp(0.0, 1.0);
    final progressColor = switch (usage.usedPercent) {
      >= 100 => scheme.secondary,
      >= 80 => scheme.secondary,
      >= 50 => scheme.primary,
      _ => colorFromHex(usage.colorHex),
    };
    final valueText = showAmount
        ? '${usage.spentAmount.format()} / ${usage.budgetAmount.format()}'
        : usage.budgetAmount.amount == 0
        ? '예산 미설정'
        : '${usage.usedPercent}%';

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onToggleDisplay,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryIconBadge(
                    name: usage.categoryName,
                    colorHex: usage.colorHex,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      usage.categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (usage.isHidden)
                    Text('숨김', style: Theme.of(context).textTheme.labelSmall),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 30,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      valueText,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              BudgetProgressBar(value: ratio, color: progressColor),
              const Spacer(),
              const Divider(height: 1),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onViewDetails,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    minimumSize: const Size(0, 40),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('내역 보기'),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right, size: 18),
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
