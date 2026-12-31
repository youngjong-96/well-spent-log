part of 'transaction_form_sheet.dart';

extension _Memo on _TransactionFormSheetState {
  Widget _memoField() => Column(
    children: [
      TextFormField(
        key: _memoSectionKey,
        controller: _memoController,
        focusNode: _memoFocus,
        maxLength: 80,
        onTapOutside: (_) => _dismissKeyboard(),
        textInputAction: TextInputAction.done,
        onTap: () {
          if (_expanded != null) _update(() => _expanded = null);
        },
        onFieldSubmitted: (_) => _save(),
        decoration: InputDecoration(
          filled: true,
          fillColor: _soft,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: _colors.primary, width: 1.5),
          ),
          hintText: _isRefund ? '예: 사이즈가 맞지 않아 반품' : '예: 점심 김치찌개',
        ),
      ),
      if (_isRefund) ...[
        _RefundLink(
          pickRefundSource: _pickRefundSource,
          refundSource: _refundSource,
        ),
        const SizedBox(height: 6),
        Text(
          '입력한 금액만큼 지출이 줄고 남은 예산이 늘어납니다.',
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    ],
  );
}
