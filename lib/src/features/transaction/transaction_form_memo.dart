part of 'transaction_form_sheet.dart';

class _MemoSection extends StatelessWidget {
  const _MemoSection({
    required this.memoSectionKey,
    required this.memoController,
    required this.memoFocus,
    required this.dismissKeyboard,
    required this.addAmount,
    required this.editingMemo,
    required this.showReview,
    required this.summary,
  });
  final GlobalKey memoSectionKey;
  final TextEditingController memoController;
  final FocusNode memoFocus;
  final VoidCallback dismissKeyboard;
  final ValueChanged<int> addAmount;
  final bool editingMemo;
  final VoidCallback showReview;
  final String? summary;
  @override
  Widget build(BuildContext context) {
    return Column(
      key: memoSectionKey,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: memoController,
          focusNode: memoFocus,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => dismissKeyboard(),
          onTapOutside: (_) => dismissKeyboard(),
          decoration: const InputDecoration(
            labelText: '어떤 지출인가요?',
            hintText: '예: 친구와 점심',
            prefixIcon: Icon(Icons.edit_note_outlined),
          ),
        ),
        const SizedBox(height: 8),
        _QuickAmounts(addAmount: addAmount),
        if (editingMemo) ...[
          const SizedBox(height: 12),
          TextFieldTapRegion(
            child: Material(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: const ValueKey('transaction-summary'),
                onTap: showReview,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    summary!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
