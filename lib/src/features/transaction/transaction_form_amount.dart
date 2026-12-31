part of 'transaction_form_sheet.dart';

extension _Amount on _TransactionFormSheetState {
  void _changeAmount(int value) {
    if (value < 0) return;
    _update(() {
      _amountError = false;
      _amountController.text = formatAmount(value);
    });
  }

  Widget _amountDisplay() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            Text(
              formatWon(_amount),
              style: TextStyle(
                fontSize: 48,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontWeight: FontWeight.w800,
                color: _amount == 0 ? _colors.outline : _colors.onSurface,
              ),
            ),
            Container(width: 2, height: 40, color: _colors.primary),
          ],
        ),
      ),
      if (_amountError)
        Text('금액을 입력해 주세요.', style: TextStyle(color: _colors.error)),
      const SizedBox(height: 12),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: 7,
          children: [
            for (final n in [1000, 5000, 10000])
              _pill('+${formatAmount(n)}', () => _changeAmount(_amount + n)),
          ],
        ),
      ),
    ],
  );
}
