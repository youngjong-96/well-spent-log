import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/report_summary.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/month_picker_sheet.dart';

enum _ReportMode { month, year }

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({
    super.key,
    this.now,
    this.onOpenCategoryTransactions,
    this.onOpenPaymentMethodTransactions,
  });

  final DateTime? now;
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
    final now = widget.now ?? DateTime.now();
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
        final categoryNames = <int?, String>{};
        for (final record in data.transactions) {
          final categoryId = record.categoryId;
          categoryNames[categoryId] = categoryId == null
              ? '미분류'
              : record.categoryName ?? '미분류';
          final amount = record.type == RecordType.refund
              ? -record.amount
              : record.amount;
          categoryTotals.update(
            categoryId,
            (current) => current + amount,
            ifAbsent: () => amount,
          );
        }
        final categoryEntries = categoryTotals.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        final categoryAmounts = [
          for (final entry in categoryEntries) entry.value,
        ];
        final categoryLabels = [
          for (final entry in categoryEntries) categoryNames[entry.key]!,
        ];
        final paymentValues = [
          for (final item in data.paymentMethodAmounts) item.amount,
        ];
        final paymentLabels = [
          for (final item in data.paymentMethodAmounts) item.name,
        ];
        return SliverList.list(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Text(
                '예산기간 ${formatShortDate(data.period.startDate)}'
                ' - ${formatShortDate(data.period.endDate)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: _SummaryBand(data: data),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              child: _InsightCards(now: now, data: data, month: month),
            ),
            const _ReportSectionTitle(title: '일별 지출 추이'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: _TableChartView(
                values: dailyValues,
                labels: dailyLabels,
                color: Theme.of(context).colorScheme.primary,
                semanticsLabel: '일별 지출 추이',
                dateAxis: true,
              ),
            ),
            const _ReportSectionTitle(title: '카테고리별 지출'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              child: _TableChartView(
                values: categoryAmounts,
                labels: categoryLabels,
                color: Theme.of(context).colorScheme.secondary,
                semanticsLabel: '카테고리별 지출',
                rowAction: (index) {
                  final id = categoryEntries[index].key;
                  final open = onOpenCategoryTransactions;
                  if (id == null || open == null) return null;
                  return () => open(month, id, categoryLabels[index]);
                },
              ),
            ),
            const _ReportSectionTitle(title: '결제수단별 지출'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              child: _TableChartView(
                values: paymentValues,
                labels: paymentLabels,
                color: Theme.of(context).colorScheme.primary,
                semanticsLabel: '결제수단별 지출',
                rowAction: (index) {
                  final item = data.paymentMethodAmounts[index];
                  final open = onOpenPaymentMethodTransactions;
                  if (item.isUnassigned || open == null) return null;
                  return () => open(month, item.name);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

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
      data: (data) => SliverList.list(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: _AnnualSummaryBand(data: data, now: now),
          ),
          const _ReportSectionTitle(title: '월별 지출 추이'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            child: _TableChartView(
              values: data.monthlyTotals,
              labels: List.generate(12, (index) => '${index + 1}월'),
              color: Theme.of(context).colorScheme.secondary,
              semanticsLabel: '$year년 월별 지출 추이',
              rowAction: (index) => () {
                Scrollable.of(context).position.jumpTo(0);
                onMonthSelected(DateTime(year, index + 1));
              },
              dateAxis: true,
            ),
          ),
          const _ReportSectionTitle(title: '카테고리별 연간 지출'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            child: _TableChartView(
              values: [for (final item in data.categoryTotals) item.amount],
              labels: [for (final item in data.categoryTotals) item.name],
              color: Theme.of(context).colorScheme.primary,
              semanticsLabel: '$year년 카테고리별 지출',
            ),
          ),
          const _ReportSectionTitle(title: '카테고리별 월 추이'),
          if (data.categoryTrends.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 120),
              child: Text('표시할 지출이 없어요.'),
            )
          else
            for (var index = 0; index < data.categoryTrends.length; index++)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  index == data.categoryTrends.length - 1 ? 120 : 24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.categoryTrends[index].name,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    _TableChartView(
                      values: data.categoryTrends[index].monthlyAmounts,
                      labels: List.generate(12, (month) => '${month + 1}월'),
                      color: visibleForeground(
                        colorFromHex(data.categoryTrends[index].colorHex),
                        Theme.of(context).scaffoldBackgroundColor,
                        Theme.of(context).colorScheme.primary,
                      ),
                      semanticsLabel:
                          '$year년 ${data.categoryTrends[index].name} 월별 지출',
                      dateAxis: true,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _AnnualSummaryBand extends StatelessWidget {
  const _AnnualSummaryBand({required this.data, required this.now});

  final AnnualSummary data;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final totals = data.monthlyTotals;
    final total = totals.reduce((a, b) => a + b);
    final months = data.year == now.year ? now.month : 12;
    final peak = totals.reduce(math.max);
    final ties = totals.where((amount) => amount == peak).length;
    final suffix = ties > 1 ? ' 외 ${ties - 1}개' : '';
    final color = Theme.of(context).colorScheme.onSurface;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _Metric(
                  label: '연간 총지출',
                  value: formatWon(total),
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Metric(
                  label: '월평균 ($months개월)',
                  value: formatWon((total / months).round()),
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _Metric(
            label: '가장 많이 쓴 달',
            value: peak <= 0
                ? '없음'
                : '${totals.indexOf(peak) + 1}월$suffix · ${formatWon(peak)}',
            color: color,
          ),
        ],
      ),
    );
  }
}

class _SummaryBand extends StatelessWidget {
  const _SummaryBand({required this.data});

  final ReportSummary data;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        runSpacing: 16,
        children: [
          SizedBox(
            width: MediaQuery.sizeOf(context).width / 2 - 40,
            child: _Metric(
              label: '총지출',
              value: formatWon(data.totalExpense),
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          SizedBox(
            width: MediaQuery.sizeOf(context).width - 64,
            child: _Metric(
              label: '남은 예산',
              value: formatWon(data.remainingBudget),
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

class _InsightCards extends StatelessWidget {
  final DateTime now;
  const _InsightCards({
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
    final comparison = previous == 0
        ? (comparedExpense == 0 ? '변화 없음' : noPreviousExpense)
        : '${((difference.abs() / previous.abs()) * 100).round()}% '
              '${difference >= 0 ? '증가' : '감소'}';
    final selectedMonth = DateTime(month.year, month.month);
    final currentMonth = DateTime(now.year, now.month);
    final elapsedDays = selectedMonth.isAfter(currentMonth)
        ? 0
        : selectedMonth == currentMonth
        ? now.day
        : data.period.endDate.day;
    final average = elapsedDays == 0 ? 0 : data.totalExpense ~/ elapsedDays;
    final expenses =
        data.transactions
            .where((record) => record.type == RecordType.expense)
            .toList()
          ..sort((a, b) => b.amount.compareTo(a.amount));
    final largest = expenses.firstOrNull;

    return Column(
      children: [
        _InsightCard(
          icon: Icons.compare_arrows,
          label: previousEndDay == null ? '전월 대비' : '지난달 같은 기간 대비',
          value: comparedExpense == null ? '아직 시작하지 않은 달이에요' : comparison,
          description: comparedExpense == null
              ? null
              : formatWon(difference, signed: true),
          caption: previousEndDay == null
              ? null
              : '지난달 1일~$previousEndDay일과 비교해요',
        ),
        const SizedBox(height: 8),
        _InsightCard(
          icon: Icons.calendar_view_day_outlined,
          label: '하루 평균 지출',
          value: formatWon(average),
          description: elapsedDays == 0 ? '아직 시작하지 않은 달' : '$elapsedDays일 기준',
        ),
        const SizedBox(height: 8),
        _InsightCard(
          icon: Icons.arrow_upward,
          label: '가장 큰 지출',
          value: largest == null ? '지출 없음' : formatWon(largest.amount),
          description: largest == null
              ? '기록을 추가하면 표시돼요'
              : (largest.memo.isEmpty
                    ? largest.categoryName ?? '지출'
                    : largest.memo),
        ),
      ],
    );
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.description,
    this.caption,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? description;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.secondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (caption case final text?)
                  Text(text, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (description case final text?) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.end,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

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
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _ReportSectionTitle extends StatelessWidget {
  const _ReportSectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

class _TableChartView extends StatefulWidget {
  const _TableChartView({
    required this.values,
    required this.labels,
    required this.color,
    required this.semanticsLabel,
    this.dateAxis = false,
    this.rowAction,
  });

  final List<int> values;
  final List<String> labels;
  final Color color;
  final String semanticsLabel;
  final bool dateAxis;
  final VoidCallback? Function(int index)? rowAction;

  @override
  State<_TableChartView> createState() => _TableChartViewState();
}

class _TableChartViewState extends State<_TableChartView> {
  bool _showChart = false;

  @override
  void didUpdateWidget(covariant _TableChartView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.semanticsLabel != widget.semanticsLabel ||
        !listEquals(oldWidget.values, widget.values) ||
        !listEquals(oldWidget.labels, widget.labels)) {
      _showChart = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.values.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('표시할 지출이 없어요.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() => _showChart = !_showChart),
            icon: Icon(
              _showChart ? Icons.table_rows_outlined : Icons.bar_chart,
            ),
            label: Text(_showChart ? '표로 보기' : '차트 보기'),
          ),
        ),
        const SizedBox(height: 4),
        if (_showChart)
          _BarChart(
            values: widget.values,
            labels: widget.labels,
            color: widget.color,
            semanticsLabel: widget.semanticsLabel,
            dateAxis: widget.dateAxis,
          )
        else
          _ChartDataTable(
            values: widget.values,
            labels: widget.labels,
            rowAction: widget.rowAction,
          ),
      ],
    );
  }
}

class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.values,
    required this.labels,
    required this.color,
    required this.semanticsLabel,
    this.dateAxis = false,
  });

  final List<int> values;
  final List<String> labels;
  final Color color;
  final String semanticsLabel;
  final bool dateAxis;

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
                    child: Tooltip(
                      message: '${labels[index]} · ${formatWon(values[index])}',
                      triggerMode: TooltipTriggerMode.tap,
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
                                  color: values[index] == 0 ? axisColor : color,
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
        child: dateAxis
            ? _DateAxis(labels: labels, plot: plot)
            : Column(
                children: [
                  Expanded(child: plot),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (var index = 0; index < labels.length; index++)
                        Expanded(
                          child: Text(
                            index == 0 ||
                                    index == labels.length ~/ 2 ||
                                    index == labels.length - 1
                                ? labels[index]
                                : '',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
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
