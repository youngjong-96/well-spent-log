import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/report_summary.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/month_picker_sheet.dart';

import '../../shared/widgets/category_icon_badge.dart';

part 'report_breakdown.dart';

enum _ReportMode { month, year }

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({
    super.key,
    this.now,
    this.initialMonth,
    this.onOpenCategoryTransactions,
    this.onOpenPaymentMethodTransactions,
  });

  final DateTime? now;
  final DateTime? initialMonth;
  final void Function(DateTime month, int id, String name)?
  onOpenCategoryTransactions;
  final void Function(DateTime month, String name)?
  onOpenPaymentMethodTransactions;

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  late DateTime _month;
  _ReportMode _mode = _ReportMode.month;

  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? widget.now ?? DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '보고서',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                SegmentedButton<_ReportMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: _ReportMode.month, label: Text('월간')),
                    ButtonSegment(value: _ReportMode.year, label: Text('연간')),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    setState(() => _mode = selection.first);
                  },
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: _PeriodNavigator(
              month: _month,
              yearOnly: _mode == _ReportMode.year,
              onSelected: (date) => setState(() => _month = date),
              onPrevious: () => _movePeriod(-1),
              onNext: () => _movePeriod(1),
            ),
          ),
        ),
        if (_mode == _ReportMode.month)
          _MonthlyReport(
            now: widget.now ?? DateTime.now(),
            month: _month,
            onOpenCategoryTransactions: widget.onOpenCategoryTransactions,
            onOpenPaymentMethodTransactions:
                widget.onOpenPaymentMethodTransactions,
          )
        else
          _AnnualReport(
            year: _month.year,
            now: widget.now ?? DateTime.now(),
            onMonthSelected: (month) => setState(() {
              _month = month;
              _mode = _ReportMode.month;
            }),
          ),
      ],
    );
  }

  void _movePeriod(int offset) {
    setState(() {
      _month = _mode == _ReportMode.month
          ? DateTime(_month.year, _month.month + offset)
          : DateTime(_month.year + offset, _month.month);
    });
  }
}

class _PeriodNavigator extends StatelessWidget {
  const _PeriodNavigator({
    required this.month,
    required this.yearOnly,
    required this.onSelected,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final bool yearOnly;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: '이전 기간',
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: MonthPickerButton(
            month: month,
            onSelected: onSelected,
            yearOnly: yearOnly,
          ),
        ),
        IconButton(
          tooltip: '다음 기간',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _MonthlyReport extends ConsumerWidget {
  final DateTime now;
  const _MonthlyReport({
    required this.now,
    required this.month,
    this.onOpenCategoryTransactions,
    this.onOpenPaymentMethodTransactions,
  });

  final void Function(DateTime month, int id, String name)?
  onOpenCategoryTransactions;
  final void Function(DateTime month, String name)?
  onOpenPaymentMethodTransactions;

  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(reportProvider(month));
    return report.when(
      loading: () => const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) => SliverFillRemaining(
        child: Center(
          child: OutlinedButton.icon(
            onPressed: () => ref.invalidate(reportProvider(month)),
            icon: const Icon(Icons.refresh),
            label: const Text('보고서 다시 불러오기'),
          ),
        ),
      ),
      data: (data) {
        final dates = List.generate(
          data.period.endDate.day,
          (index) => DateTime(month.year, month.month, index + 1),
        );
        final dailyValues = [
          for (final date in dates)
            data.dailyAmounts
                    .where((item) => DateUtils.isSameDay(item.date, date))
                    .map((item) => item.amount)
                    .firstOrNull ??
                0,
        ];
        final dailyLabels = [
          for (final date in dates) '${date.month}/${date.day}',
        ];
        final categoryTotals = <int?, int>{};
        final records = <int?, TransactionRecord>{};
        for (final record in data.transactions) {
          final id = record.categoryId;
          records[id] = record;
          categoryTotals[id] = (categoryTotals[id] ?? 0) - record.signedAmount;
        }
        final categories = <NamedAmount, int?>{
          for (final e in categoryTotals.entries)
            NamedAmount(
              name: e.key == null
                  ? '미분류'
                  : records[e.key]!.categoryName ?? '미분류',
              amount: e.value,
              colorHex: records[e.key]!.categoryColorHex,
            ): e.key,
        };
        return _reportList([
          _MonthlySummary(now: now, data: data, month: month),
          _Breakdown(
            items: categories.keys.toList(),
            total: data.totalExpense,
            action: (item) {
              final id = categories[item];
              final open = onOpenCategoryTransactions;
              return id == null || open == null
                  ? null
                  : () => open(month, id, item.name);
            },
          ),
          _TableChartView(
            key: ValueKey(month),
            values: dailyValues,
            labels: dailyLabels,
            color: Theme.of(context).colorScheme.primary,
            semanticsLabel: '일별 흐름',
          ),
          _Breakdown(
            items: data.paymentMethodAmounts,
            total: data.totalExpense,
            payments: true,
            action: (item) {
              final open = onOpenPaymentMethodTransactions;
              return item.isUnassigned || open == null
                  ? null
                  : () => open(month, item.name);
            },
          ),
        ]);
      },
    );
  }
}

Widget _reportList(List<Widget> children) => SliverPadding(
  padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
  sliver: SliverList.list(
    children: [
      for (final child in children)
        Padding(padding: const EdgeInsets.only(bottom: 24), child: child),
    ],
  ),
);

List<String> get _months => List.generate(12, (i) => '${i + 1}월');
int _sum(List<int> values) => values.fold(0, (a, b) => a + b);

class _AnnualReport extends ConsumerWidget {
  const _AnnualReport({
    required this.year,
    required this.now,
    required this.onMonthSelected,
  });
  final DateTime now;
  final ValueChanged<DateTime> onMonthSelected;

  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(annualReportProvider(year));
    return report.when(
      loading: () => const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, stackTrace) => SliverFillRemaining(
        child: Center(
          child: OutlinedButton.icon(
            onPressed: () => ref.invalidate(annualReportProvider(year)),
            icon: const Icon(Icons.refresh),
            label: const Text('연간 보고서 다시 불러오기'),
          ),
        ),
      ),
      data: (data) {
        final total = _sum(data.monthlyTotals);
        final categories = [...data.categoryTotals]..sort(_descending);
        final peak = data.monthlyTotals.reduce(math.max);
        final ties = data.monthlyTotals.where((v) => v == peak).length;
        final suffix = ties > 1 ? ' 외 ${ties - 1}개' : '';
        final months = year == now.year ? now.month : 12;
        final trends = [...data.categoryTrends]
          ..sort(
            (a, b) => _sum(b.monthlyAmounts).compareTo(_sum(a.monthlyAmounts)),
          );
        void openMonth(int index) {
          Scrollable.of(context).position.jumpTo(0);
          onMonthSelected(DateTime(year, index + 1));
        }

        return _reportList([
          _Summary(
            title: '$year년 총지출',
            total: total,
            label: '월평균 ($months개월)',
            value: formatWon((total / months).round()),
            chips: [
              if (total > 0)
                _Tag(
                  '가장 많이 쓴 달 · ${data.monthlyTotals.indexOf(peak) + 1}월$suffix ${formatWon(peak)}',
                ),
              if (total > 0 &&
                  categories.isNotEmpty &&
                  categories.first.amount > 0)
                _Tag(
                  '가장 큰 비중 · ${categories.first.name} ${_percent(categories.first.amount, _base(categories, total))}',
                ),
            ],
          ),
          _Breakdown(items: categories, total: total, annual: true),
          _TableChartView(
            key: ValueKey(year),
            values: data.monthlyTotals,
            labels: _months,
            color: const Color(0xff91bce9),
            highlight: year == now.year ? now.month - 1 : null,
            semanticsLabel: '월별 흐름',
            onMonth: openMonth,
          ),
          _CategoryTrend(
            key: ValueKey(year),
            trends: trends,
            onMonth: openMonth,
          ),
        ]);
      },
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.brightness == Brightness.light
          ? Colors.white
          : c.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(padding: const EdgeInsets.all(14), child: child),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color?.withValues(alpha: .11) ?? c.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(color: color ?? c.onSurfaceVariant),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.title,
    required this.total,
    required this.label,
    required this.value,
    required this.chips,
    this.range,
    this.exceeded = false,
  });
  final String title, label, value;
  final String? range;
  final int total;
  final bool exceeded;
  final List<Widget> chips;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return _ReportCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: muted),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatWon(total),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(label, style: muted, textAlign: TextAlign.end),
                    if (value.isNotEmpty)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: exceeded
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (range != null) Text(range!, style: muted),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 6, children: chips),
          ],
        ],
      ),
    );
  }
}

class _MonthlySummary extends StatelessWidget {
  final DateTime now;
  const _MonthlySummary({
    required this.now,
    required this.data,
    required this.month,
  });

  final ReportSummary data;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final previous = data.previousMonthExpense;
    final comparedExpense = data.comparisonExpense;
    final previousEndDay = data.previousComparisonEndDay;
    final difference = (comparedExpense ?? 0) - previous;
    final noPreviousExpense = previousEndDay == null
        ? '전월 지출 없음'
        : '지난달 같은 기간 지출 없음';
    final selectedMonth = DateTime(month.year, month.month);
    final currentMonth = DateTime(now.year, now.month);
    final elapsedDays = selectedMonth.isAfter(currentMonth)
        ? 0
        : selectedMonth == currentMonth
        ? now.day
        : data.period.endDate.day;
    final average = elapsedDays == 0 ? 0 : data.totalExpense ~/ elapsedDays;
    TransactionRecord? largest;
    for (final r in data.transactions) {
      if (r.type == RecordType.expense &&
          (largest == null || r.amount > largest.amount)) {
        largest = r;
      }
    }
    final memo = largest?.memo.trim() ?? '';
    final remaining = data.remainingBudget;
    final budget = remaining + data.totalExpense > 0;
    final c = Theme.of(context).colorScheme;
    final prefix = previousEndDay == null ? '지난달보다' : '지난달 같은 기간보다';
    return _Summary(
      title: '${month.month}월 총지출',
      total: data.totalExpense,
      range:
          '예산기간 ${formatShortDate(data.period.startDate)} – ${formatShortDate(data.period.endDate)}',
      label: !budget
          ? '예산 미설정'
          : remaining < 0
          ? '예산 초과'
          : '남은 예산',
      value: budget ? formatWon(remaining.abs()) : '',
      exceeded: remaining < 0,
      chips: [
        if (comparedExpense != null)
          if (difference == 0)
            const _Tag('지난달과 동일')
          else if (previous == 0)
            _Tag(noPreviousExpense)
          else
            _Tag(
              '$prefix ${(difference.abs() * 100 / previous.abs()).round()}% ${difference > 0 ? '증가' : '감소'}',
              color: difference > 0
                  ? c.error
                  : c.brightness == Brightness.light
                  ? Colors.teal.shade800
                  : Colors.tealAccent.shade100,
            ),
        if (elapsedDays > 0)
          _Tag('하루 평균 ${formatWon(average)}')
        else
          const _Tag('아직 시작하지 않은 달이에요'),
        if (largest != null)
          _Tag(
            '최대 ${formatWon(largest.amount)}${memo.isEmpty ? '' : ' · $memo'}',
          ),
      ],
    );
  }
}

class _CategoryTrend extends StatefulWidget {
  const _CategoryTrend({
    super.key,
    required this.trends,
    required this.onMonth,
  });
  final List<CategoryAnnualTrend> trends;
  final ValueChanged<int> onMonth;
  @override
  State<_CategoryTrend> createState() => _CategoryTrendState();
}

class _CategoryTrendState extends State<_CategoryTrend> {
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final trends = widget.trends;
    final current = trends.elementAtOrNull(selected) ?? trends.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('카테고리별 월 추이'),
        _ReportCard(
          current == null
              ? const Text('표시할 지출이 없어요.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (i, t) in trends.indexed)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                showCheckmark: false,
                                label: Text(t.name),
                                selected: current == t,
                                onSelected: (_) => setState(() => selected = i),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _BarChart(
                        key: ValueKey(selected),
                        values: current.monthlyAmounts,
                        labels: _months,
                        color: colorFromHex(current.colorHex),
                        semanticsLabel: '${current.name} 월별 지출',
                        onMonth: widget.onMonth,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.trailing});
  final String title;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    ),
  );
}

class _TableChartView extends StatefulWidget {
  const _TableChartView({
    required this.values,
    required this.labels,
    required this.color,
    required this.semanticsLabel,
    super.key,
    this.highlight,
    this.onMonth,
  });

  final List<int> values;
  final List<String> labels;
  final Color color;
  final String semanticsLabel;
  final int? highlight;
  final ValueChanged<int>? onMonth;

  @override
  State<_TableChartView> createState() => _TableChartViewState();
}

class _TableChartViewState extends State<_TableChartView> {
  bool _showChart = true;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Heading(
        widget.semanticsLabel,
        trailing: FilledButton.tonal(
          onPressed: () => setState(() => _showChart = !_showChart),
          child: Text(_showChart ? '표' : '차트'),
        ),
      ),
      _ReportCard(
        _showChart
            ? _BarChart(
                key: const ValueKey('period-chart'),
                values: widget.values,
                labels: widget.labels,
                color: widget.color,
                semanticsLabel: widget.semanticsLabel,
                highlight: widget.highlight,
                onMonth: widget.onMonth,
              )
            : _ChartDataTable(
                values: widget.values,
                labels: widget.labels,
                rowAction: widget.onMonth == null
                    ? null
                    : (i) =>
                          () => widget.onMonth!(i),
              ),
      ),
    ],
  );
}

class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.values,
    required this.labels,
    required this.color,
    required this.semanticsLabel,
    super.key,
    this.highlight,
    this.onMonth,
  });

  final List<int> values;
  final List<String> labels;
  final Color color;
  final String semanticsLabel;
  final int? highlight;
  final ValueChanged<int>? onMonth;

  @override
  Widget build(BuildContext context) {
    final maxValue = values.fold<int>(0, math.max);
    final minValue = values.fold<int>(0, math.min);
    final range = math.max(1.0, maxValue.toDouble() - minValue.toDouble());
    final baseline = minValue == 0 ? 1.0 : maxValue / range;
    final plot = LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final zero = height * baseline;
        final axisColor = Theme.of(context).colorScheme.outlineVariant;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (minValue < 0)
              Positioned(
                top: zero.clamp(0.0, height - 1),
                left: 0,
                right: 0,
                height: 1,
                child: ColoredBox(color: axisColor),
              ),
            Row(
              children: [
                for (var index = 0; index < values.length; index++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      key: ValueKey('report-slot-$index'),
                      onTap: onMonth == null ? null : () => onMonth!(index),
                      child: Tooltip(
                        message:
                            '${labels[index]} · ${formatWon(values[index])}',
                        triggerMode: onMonth == null
                            ? TooltipTriggerMode.tap
                            : TooltipTriggerMode.longPress,
                        preferBelow: false,
                        child: Semantics(
                          button: true,
                          label: '${labels[index]} ${formatWon(values[index])}',
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned(
                                left: 1,
                                right: 1,
                                top: values[index] < 0
                                    ? zero
                                    : math.max(
                                        0,
                                        zero -
                                            height *
                                                math.max(
                                                  0.02,
                                                  values[index] / range,
                                                ),
                                      ),
                                bottom: values[index] < 0
                                    ? math.max(
                                        0,
                                        height -
                                            zero +
                                            height * (values[index] / range),
                                      )
                                    : height - zero,
                                child: DecoratedBox(
                                  key: ValueKey('report-bar-$index'),
                                  decoration: BoxDecoration(
                                    color: index == highlight
                                        ? Theme.of(context).colorScheme.primary
                                        : values[index] == 0
                                        ? axisColor
                                        : color,
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
    return Semantics(
      label:
          '$semanticsLabel, 최대 ${formatWon(maxValue)}, '
          '합계 ${formatWon(values.fold(0, (sum, value) => sum + value))}',
      child: SizedBox(
        height: 184,
        child: _DateAxis(labels: labels, plot: plot),
      ),
    );
  }
}

class _DateAxis extends StatelessWidget {
  const _DateAxis({required this.labels, required this.plot});

  final List<String> labels;
  final Widget plot;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double labelWidth = 0;
    double labelHeight = 0;
    for (final label in labels) {
      painter.text = TextSpan(text: label, style: style);
      painter.layout();
      labelWidth = math.max(labelWidth, painter.width.ceilToDouble());
      labelHeight = math.max(labelHeight, painter.height);
    }
    painter.dispose();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final tickWidth = math.min(width, labelWidth);
        // Inset the plot just enough to center even the edge labels on bars.
        final slotWidth = labels.length == 1
            ? width
            : math.min(
                width / labels.length,
                (width - tickWidth) / (labels.length - 1),
              );
        final inset = (width - slotWidth * labels.length) / 2;
        final steps = labels.length <= 12
            ? const [1, 2, 3, 4, 6]
            : const [2, 5, 7, 10, 14];
        final tickStep = steps.firstWhere(
          (step) => step * slotWidth >= tickWidth + 8,
          orElse: () => labels.length,
        );

        return Column(
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: plot,
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: labelHeight,
              child: Stack(
                children: [
                  for (var index = 0; index < labels.length; index += tickStep)
                    Positioned(
                      left: inset + slotWidth * (index + 0.5) - tickWidth / 2,
                      width: tickWidth,
                      child: Text(
                        labels[index],
                        key: ValueKey('report-date-tick-$index'),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ChartDataTable extends StatelessWidget {
  const _ChartDataTable({
    required this.values,
    required this.labels,
    this.rowAction,
  });
  final VoidCallback? Function(int index)? rowAction;

  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < values.length; index++)
          _buildRow(context, index),
      ],
    );
  }

  Widget _buildRow(BuildContext context, int index) {
    final onTap = rowAction?.call(index);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(labels[index])),
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                formatWon(values[index]),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}
