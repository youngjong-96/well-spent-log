part of 'transaction_form_sheet.dart';

extension _Memo on _TransactionFormSheetState {
  Widget _memoField() => TextFormField(
    key: _memoSectionKey,
    controller: _memoController,
    focusNode: _memoFocus,
    maxLength: 80,
    onTapOutside: (_) => _dismissKeyboard(),
    textInputAction: TextInputAction.done,
    decoration: InputDecoration(
      isDense: true,
      prefixIcon: const Icon(Icons.edit_outlined, size: 18),
      labelText: '어떤 지출인가요?',
      hintText: '예: 친구와 점심',
      counterText: _memoFocus.hasFocus ? null : '',
    ),
  );
}
