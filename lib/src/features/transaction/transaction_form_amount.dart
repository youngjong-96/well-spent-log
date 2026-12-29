part of 'transaction_form_sheet.dart';

extension _Amount on _TransactionFormSheetState {
  void _changeAmount(int value) {
    if (value < 0) return;
    _update(() {
      _applied = null;
      _amountController.text = formatAmount(value);
    });
    _reveal(_amountKey);
  }

  Widget _amountDisplay() => FormField<int>(
    key: _amountKey,
    validator: (_) => validateTransactionAmount(_amountController.text),
    builder: (field) => Column(
      children: [
        Text('금액', style: Theme.of(context).textTheme.labelMedium),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatWon(_amount),
            style: Theme.of(
              context,
            ).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        if (field.hasError && _amount == 0)
          Text(
            field.errorText!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_applied case final split?)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(split.expression),
              TextButton(onPressed: _beginSplit, child: const Text('수정')),
              TextButton(onPressed: _restore, child: const Text('취소')),
            ],
          ),
        Row(
          children: [
            for (final n in [1000, 5000, 10000])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 34),
                    ),
                    onPressed: () => _changeAmount(_amount + n),
                    child: FittedBox(child: Text('+${formatAmount(n)}')),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
      ],
    ),
  );
}
