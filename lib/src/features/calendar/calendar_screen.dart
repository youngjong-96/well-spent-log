import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/usecases/calculate_weekly_totals.dart';
import '../transaction/transaction_form_sheet.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/category_palette.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/month_picker_sheet.dart';
import '../../shared/widgets/transaction_list_tile.dart';
import '../../shared/widgets/transaction_undo_flow.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({
    super.key,
    this.month,
    this.onMonthChanged,
    this.showTitle = true,
  });

  final DateTime? month;
  final ValueChanged<DateTime>? onMonthChanged;
  final bool showTitle;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen>
    with WidgetsBindingObserver {
  Timer? _midnightTimer;

  void _scheduleMidnight() {
    _midnightTimer?.cancel();
    final now = ref.read(clockProvider)();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(midnight.difference(now), _refreshDate);
  }

  void _refreshDate() {
    ref.read(currentDateProvider.notifier).refresh();
    _scheduleMidnight();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnightTimer?.cancel();
    super.dispose();
  }

  late DateTime _month;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(currentDateProvider.notifier).refresh();
    });
    final today = ref.read(clockProvider)();
    _month = widget.month == null
        ? DateTime(today.year, today.month)
        : DateTime(widget.month!.year, widget.month!.month);
    _selectedDate = DateUtils.isSameMonth(_month, today)
        ? DateTime(today.year, today.month, today.day)
        : _month;
  }

  @override
  void didUpdateWidget(covariant CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final requestedMonth = widget.month;
    if (requestedMonth != null &&
        !DateUtils.isSameMonth(requestedMonth, _month)) {
      _month = DateTime(requestedMonth.year, requestedMonth.month);
      _selectedDate = _month;
    }
  }

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(monthTransactionsProvider(_month));
    final currentDate = ref.watch(currentDateProvider);
    return transactions.when(
      skipLoadingOnRefresh: false,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stackTrace) => _CalendarError(
        onRetry: () => ref.invalidate(monthTransactionsProvider(_month)),
      ),
      data: (records) {
        final selectedRecords = records
            .where(
              (record) => DateUtils.isSameDay(record.occurredAt, _selectedDate),
            )
            .toList();
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity.abs() < 200) return;
            _moveMonth(velocity > 0 ? -1 : 1);
          },
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      if (widget.showTitle)
                        Expanded(
                          child: Text(
                            '달력',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        )
                      else
                        const Spacer(),
                      TextButton(onPressed: _goToday, child: const Text('오늘')),
                      IconButton(
                        tooltip: '이전 달',
                        onPressed: () => _moveMonth(-1),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 128),
                        child: MonthPickerButton(
                          month: _month,
                          onSelected: _selectMonth,
                        ),
                      ),
                      IconButton(
                        tooltip: '다음 달',
                        onPressed: () => _moveMonth(1),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                sliver: SliverToBoxAdapter(
                  child: _MonthCalendar(
                    currentDate: currentDate,
                    month: _month,
                    selectedDate: _selectedDate,
                    records: records,
                    onDateSelected: (date) {
                      setState(() => _selectedDate = date);
                    },
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                sliver: SliverToBoxAdapter(
                  child: _WeeklyTotals(month: _month, records: records),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    formatDate(_selectedDate),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              if (selectedRecords.isEmpty)
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 120),
                  sliver: SliverToBoxAdapter(child: Text('이날의 기록이 없어요.')),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.only(bottom: 120),
                  sliver: SliverList.separated(
                    itemCount: selectedRecords.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 1, indent: 72),
                    itemBuilder: (context, index) {
                      final record = selectedRecords[index];
                      return TransactionListTile(
                        record: record,
                        onEdit: () =>
                            TransactionFormSheet.edit(context, record),
                        onDelete: () => _deleteRecord(record),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  void _moveMonth(int offset) =>
      _selectMonth(DateTime(_month.year, _month.month + offset));

  void _selectMonth(DateTime month) {
    setState(() {
      _month = month;
      _selectedDate = _month;
    });
    widget.onMonthChanged?.call(_month);
  }

  void _goToday() {
    final today = ref.read(clockProvider)();
    setState(() {
      _month = DateTime(today.year, today.month);
      _selectedDate = DateTime(today.year, today.month, today.day);
    });
    widget.onMonthChanged?.call(_month);
  }

  Future<void> _deleteRecord(TransactionRecord record) {
    final repository = ref.read(financeRepositoryProvider);
    return confirmTransactionDeletion(
      context: context,
      delete: () => repository.softDeleteTransaction(record.id),
      restore: () => repository.restoreTransaction(record.id),
    );
  }
}

class _MonthCalendar extends StatelessWidget {
  const _MonthCalendar({
    required this.month,
    required this.currentDate,
    required this.selectedDate,
    required this.records,
    required this.onDateSelected,
  });

  final DateTime month;
  final DateTime currentDate;
  final DateTime selectedDate;
  final List<TransactionRecord> records;
  final ValueChanged<DateTime> onDateSelected;

  @override
  Widget build(BuildContext context) {
    final firstDayOffset = DateTime(month.year, month.month).weekday % 7;
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final isCurrentMonth = DateUtils.isSameMonth(month, currentDate);
    final lastDay = isCurrentMonth
        ? currentDate.day
        : month.isBefore(currentDate)
        ? daysInMonth
        : 0;
    final expenseDays = {
      for (final record in records)
        if (record.type == RecordType.expense) record.occurredAt.day,
    };
    final noSpendDays = {
      for (var day = 1; day <= lastDay; day++)
        if (!expenseDays.contains(day)) day,
    };
    final monthLabel = isCurrentMonth ? '이번 달' : '${month.month}월';
    const weekdays = ['일', '월', '화', '수', '목', '금', '토'];
    final dayStyle = Theme.of(context).textTheme.bodyMedium;
    final fontSize = dayStyle?.fontSize ?? 14;
    final scale = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
    return Column(
      children: [
        if (lastDay > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                '$monthLabel 무지출 ${noSpendDays.length}일',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        Row(
          children: [
            for (var index = 0; index < 7; index++)
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: Center(
                    child: Text(
                      weekdays[index],
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: index == 0
                            ? Theme.of(context).colorScheme.secondary
                            : index == 6
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: ((firstDayOffset + daysInMonth + 6) ~/ 7) * 7,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            childAspectRatio: 0.78 / scale.clamp(1.0, double.infinity),
          ),
          itemBuilder: (context, index) {
            final day = index - firstDayOffset + 1;
            if (day < 1 || day > daysInMonth) {
              return const SizedBox.shrink();
            }
            final date = DateTime(month.year, month.month, day);
            final dayRecords = records
                .where((record) => DateUtils.isSameDay(record.occurredAt, date))
                .toList();
            final expenseAmount = dayRecords.fold<int>(
              0,
              (sum, record) => sum - record.signedAmount,
            );
            final colors = dayRecords
                .where(
                  (record) =>
                      record.categoryName != null ||
                      record.categoryColorHex != null,
                )
                .map(
                  (record) => categoryBadgeColors(
                    name: record.categoryName,
                    colorHex: record.categoryColorHex,
                    brightness: Theme.of(context).brightness,
                  ).foreground,
                )
                .toSet()
                .take(3)
                .toList();
            final selected = DateUtils.isSameDay(date, selectedDate);
            final today = DateUtils.isSameDay(date, currentDate);
            final noSpend = noSpendDays.contains(day);
            return Semantics(
              label:
                  '$day일, 지출 ${formatWon(expenseAmount)}, 기록 ${dayRecords.length}건${noSpend ? ', 무지출' : ''}',
              button: true,
              selected: selected,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onDateSelected(date),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 2,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Theme.of(context).colorScheme.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: today
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                          )
                        : null,
                  ),
                  child: Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$day',
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(
                                    fontWeight: selected || today
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                  ),
                            ),
                            if (noSpend)
                              Icon(
                                Icons.check_rounded,
                                size: 13,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Expanded(
                        child: expenseAmount == 0
                            ? const SizedBox.shrink()
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.topCenter,
                                child: Text(
                                  formatAmount(expenseAmount),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final color in colors)
                            Container(
                              width: 5,
                              height: 5,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                color: visibleForeground(
                                  color,
                                  selected
                                      ? Theme.of(
                                          context,
                                        ).colorScheme.primaryContainer
                                      : Theme.of(
                                          context,
                                        ).scaffoldBackgroundColor,
                                  Theme.of(context).colorScheme.primary,
                                ),
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _CalendarError extends StatelessWidget {
  const _CalendarError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: OutlinedButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('달력 다시 불러오기'),
      ),
    );
  }
}

class _WeeklyTotals extends ConsumerWidget {
  const _WeeklyTotals({required this.month, required this.records});

  final DateTime month;
  final List<TransactionRecord> records;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visibility = ref.watch(weeklyTotalsVisibleProvider);
    final visible = visibility.value ?? true;
    final weeks = calculateWeeklyTotals(month, records);
    final total = weeks.fold<int>(0, (sum, week) => sum + week.amount);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = ref.read(clockProvider)();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('주별 합계', style: theme.textTheme.titleMedium),
            IconButton(
              tooltip: visible ? '주별 합계 숨기기' : '주별 합계 표시',
              onPressed: visibility.isLoading
                  ? null
                  : () async {
                      try {
                        await ref
                            .read(weeklyTotalsVisibleProvider.notifier)
                            .setVisible(!visible);
                      } catch (_) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('표시 설정을 저장하지 못했어요.')),
                        );
                      }
                    },
              icon: Icon(visible ? Icons.expand_less : Icons.expand_more),
            ),
            Expanded(
              child: Text(
                '이달 ${formatWon(total)}',
                textAlign: TextAlign.end,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.primary,
                ),
              ),
            ),
          ],
        ),
        if (visible)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < weeks.length; index++) ...[
                  if (index > 0) const Divider(height: 1),
                  Container(
                    key: ValueKey('weekly-total-${index + 1}'),
                    color: weeks[index].contains(today)
                        ? scheme.primaryContainer
                        : scheme.surface,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${index + 1}주차${weeks[index].contains(today) ? '  이번 주' : ''}',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${weeks[index].start.month}/${weeks[index].start.day}~${weeks[index].end.month}/${weeks[index].end.day}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        Flexible(
                          child: Text(
                            formatWon(weeks[index].amount),
                            textAlign: TextAlign.end,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: weeks[index].contains(today)
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
