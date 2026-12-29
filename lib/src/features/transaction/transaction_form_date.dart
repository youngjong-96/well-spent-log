part of 'transaction_form_sheet.dart';

class _DateSection extends StatelessWidget {
  const _DateSection({
    required this.dateFocus,
    required this.date,
    required this.pickDate,
    required this.setRelativeDate,
  });
  final FocusNode dateFocus;
  final DateTime date;
  final VoidCallback pickDate;
  final ValueChanged<int> setRelativeDate;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          focusNode: dateFocus,
          child: ListenableBuilder(
            listenable: dateFocus,
            builder: (context, _) {
              final focused = dateFocus.hasFocus;
              final scheme = Theme.of(context).colorScheme;
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: focused ? scheme.primary : scheme.outlineVariant,
                    width: focused ? 1.5 : 1,
                  ),
                ),
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('날짜'),
                trailing: Text(formatShortDate(date)),
                onTap: pickDate,
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setRelativeDate(0),
                icon: const Icon(Icons.today_outlined),
                label: const Text('오늘'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => setRelativeDate(-1),
                icon: const Icon(Icons.history),
                label: const Text('어제'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
