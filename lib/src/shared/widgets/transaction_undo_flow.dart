import 'package:flutter/material.dart';

import 'undo_snack_bar.dart';

Future<void> confirmTransactionDeletion({
  required BuildContext context,
  required Future<void> Function() delete,
  required Future<void> Function() restore,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('이 내역을 삭제할까요?'),
      content: const Text('삭제한 내역은 2개월 동안 관리 탭의 ‘최근 삭제한 내역’에서 복원할 수 있어요.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('삭제'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final flow = TransactionUndoFlow(
    ScaffoldMessenger.of(context),
    isActive: () => context.mounted,
  );
  await flow.run(
    operation: delete,
    failureMessage: '삭제하지 못했어요.',
    onSuccess: () => flow.showUndo(
      message: '삭제했어요',
      label: '되돌리기',
      onUndo: () =>
          flow.run(operation: restore, failureMessage: '내역을 되돌리지 못했어요.'),
    ),
  );
}

class TransactionUndoFlow {
  const TransactionUndoFlow(this._messenger, {bool Function()? isActive})
    : _isActive = isActive;

  final ScaffoldMessengerState _messenger;
  final bool Function()? _isActive;

  bool get _canShow => _messenger.mounted && (_isActive?.call() ?? true);

  void show(SnackBar snackBar) {
    if (!_canShow) return;
    _messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(snackBar);
  }

  void showUndo({
    required String message,
    required String label,
    required VoidCallback onUndo,
  }) {
    show(
      buildUndoSnackBar(
        content: Text(message),
        action: SnackBarAction(label: label, onPressed: onUndo),
      ),
    );
  }

  Future<void> run({
    required Future<void> Function() operation,
    required String failureMessage,
    VoidCallback? onSuccess,
  }) async {
    if (!_canShow) return;
    try {
      await operation();
    } catch (_) {
      show(
        SnackBar(
          content: Text(failureMessage),
          behavior: SnackBarBehavior.floating,
          persist: false,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: '다시 시도',
            onPressed: () => run(
              operation: operation,
              failureMessage: failureMessage,
              onSuccess: onSuccess,
            ),
          ),
        ),
      );
      return;
    }
    if (_canShow) onSuccess?.call();
  }
}
