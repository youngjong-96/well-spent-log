part of 'transaction_form_sheet.dart';

class _FormActions extends StatelessWidget {
  const _FormActions({
    required this.reviewing,
    required this.saving,
    required this.editingMemo,
    required this.showReview,
    required this.focusMemo,
    required this.onSave,
  });
  final bool reviewing;
  final bool saving;
  final bool editingMemo;
  final VoidCallback showReview;
  final VoidCallback focusMemo;
  final VoidCallback onSave;
  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: TextFieldTapRegion(
          child: Row(
            children: [
              if (!reviewing) ...[
                Expanded(
                  flex: 3,
                  child: OutlinedButton.icon(
                    onPressed: saving
                        ? null
                        : (editingMemo || reviewing ? showReview : focusMemo),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.arrow_downward),
                    label: Text(
                      editingMemo || reviewing ? '분류·결제 확인' : '메모 입력',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: saving ? null : onSave,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  icon: saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(saving ? '저장 중' : '저장'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
