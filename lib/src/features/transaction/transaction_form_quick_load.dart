part of 'transaction_form_sheet.dart';

class _QuickLoadSection extends StatelessWidget {
  const _QuickLoadSection({
    required this.options,
    required this.applyTemplate,
    required this.applyRecent,
  });
  final _FormOptions options;
  final ValueChanged<ExpenseTemplate> applyTemplate;
  final ValueChanged<TransactionRecord> applyRecent;
  @override
  Widget build(BuildContext context) {
    Widget choice(String name, IconData icon, VoidCallback onPressed) {
      final label = Text(name, maxLines: 1, overflow: TextOverflow.ellipsis);
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ActionChip(
          side: BorderSide.none,
          shape: const StadiumBorder(),
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? Theme.of(context).colorScheme.surfaceContainerHighest
              : const Color(0xfff2f4f6),
          avatar: Icon(icon, size: 18),
          label: label,
          onPressed: onPressed,
        ),
      );
    }

    final children = [
      for (final template in options.templates)
        choice(
          template.name,
          Icons.bookmark_outline,
          () => applyTemplate(template),
        ),
      for (final record in options.recentExpenses.take(3))
        choice(
          record.memo.isEmpty ? record.categoryName ?? '최근 지출' : record.memo,
          Icons.history,
          () => applyRecent(record),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('빠른 불러오기', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(width: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: children),
        ),
      ],
    );
  }
}
