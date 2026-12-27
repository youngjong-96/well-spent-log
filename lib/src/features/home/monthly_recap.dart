import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/budget_usage.dart';
import '../../shared/formatters.dart';

final _seenMonthProvider = FutureProvider<String?>(
  (ref) => ref.watch(settingsStoreProvider).getLastSeenRecapMonth(),
);

class MonthlyRecap extends ConsumerWidget {
  const MonthlyRecap({required this.onOpen, super.key});

  final ValueChanged<DateTime> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(currentDateProvider);
    final key = today.toIso8601String().substring(0, 7);
    final seen = ref.watch(_seenMonthProvider);
    if (!seen.hasValue || seen.isLoading || seen.value == key) {
      return const SizedBox.shrink();
    }
    final month = DateTime(today.year, today.month - 1);
    final report = ref.watch(reportProvider(month)).value;
    if (report == null) return const SizedBox.shrink();

    final spent = report.totalExpense;
    final remaining = report.remainingBudget;
    final budget = remaining + spent;
    if (budget == 0 && report.transactions.isEmpty) {
      return const SizedBox.shrink();
    }
    BudgetUsage? top;
    for (final usage in report.budgetUsages) {
      if (usage.spentAmount.amount > (top?.spentAmount.amount ?? 0)) {
        top = usage;
      }
    }
    final summary = budget == 0
        ? '총 ${formatWon(spent)} 사용했어요'
        : '예산 ${formatWon(budget)} 중 ${formatWon(spent)} 사용';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Future<void> finish({bool open = false}) async {
      try {
        await ref.read(settingsStoreProvider).setLastSeenRecapMonth(key);
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('결산 확인 상태를 저장하지 못했어요.')));
        }
      }
      if (!context.mounted) return;
      ref.invalidate(_seenMonthProvider);
      if (open) onOpen(month);
    }

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: 0,
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      semanticContainer: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: InkWell(
        onTap: () => finish(open: true),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 8, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${month.month}월 결산',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: finish,
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              Text(summary),
              if (budget > 0)
                Text(switch (remaining) {
                  > 0 => '${formatWon(remaining)} 아꼈어요',
                  < 0 => '예산보다 ${formatWon(-remaining)} 더 썼어요',
                  _ => '예산에 딱 맞게 썼어요',
                }),
              if (top != null)
                Text(
                  '가장 많이 쓴 카테고리: ${top.categoryName}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '보고서 보기',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
