import 'package:flutter/material.dart';

import '../formatters.dart';

class MonthPickerButton extends StatelessWidget {
  const MonthPickerButton({
    super.key,
    required this.month,
    required this.onSelected,
    this.yearOnly = false,
  });

  final DateTime month;
  final ValueChanged<DateTime> onSelected;
  final bool yearOnly;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: yearOnly ? '연도 선택' : '연·월 선택',
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_drop_down, size: 18),
        label: Text(
          yearOnly ? '${month.year}년' : formatMonth(month),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        onPressed: () async {
          final result = await showMonthPickerSheet(
            context,
            initial: month,
            yearOnly: yearOnly,
          );
          if (context.mounted && result != null) onSelected(result);
        },
      ),
    );
  }
}

Future<DateTime?> showMonthPickerSheet(
  BuildContext context, {
  required DateTime initial,
  DateTime? firstDate,
  DateTime? lastDate,
  bool yearOnly = false,
}) {
  final first = DateTime(firstDate?.year ?? 2000, firstDate?.month ?? 1);
  final last = DateTime(
    lastDate?.year ?? DateTime.now().year + 5,
    lastDate?.month ?? 12,
  );
  assert(!last.isBefore(first));
  var year = initial.year.clamp(first.year, last.year);
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        Widget monthButton(int month) {
          final date = DateTime(year, month);
          final selected = DateUtils.isSameMonth(initial, date);
          final enabled = !date.isBefore(first) && !date.isAfter(last);
          return Expanded(
            child: Semantics(
              selected: selected,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 52),
                  backgroundColor: selected ? colors.primaryContainer : null,
                  foregroundColor: selected ? colors.onPrimaryContainer : null,
                ),
                onPressed: enabled ? () => Navigator.pop(context, date) : null,
                child: Text('$month월', semanticsLabel: '$year년 $month월'),
              ),
            ),
          );
        }

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  yearOnly ? '연도 선택' : '연·월 선택',
                  style: theme.textTheme.titleLarge,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      tooltip: '이전 연도',
                      onPressed: year > first.year
                          ? () => setState(() => year--)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text('$year년', style: theme.textTheme.titleMedium),
                    IconButton(
                      tooltip: '다음 연도',
                      onPressed: year < last.year
                          ? () => setState(() => year++)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                if (yearOnly)
                  FilledButton(
                    onPressed: () =>
                        Navigator.pop(context, DateTime(year, initial.month)),
                    child: const Text('선택'),
                  )
                else
                  for (var start = 1; start <= 12; start += 4)
                    Row(
                      children: [
                        for (var i = 0; i < 4; i++) monthButton(start + i),
                      ],
                    ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
