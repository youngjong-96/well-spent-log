part of 'transaction_form_sheet.dart';

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.amountKey,
    required this.amountController,
    required this.amountFocus,
    required this.focusMemo,
    required this.dismissKeyboard,
  });
  final GlobalKey amountKey;
  final TextEditingController amountController;
  final FocusNode amountFocus;
  final VoidCallback focusMemo;
  final VoidCallback dismissKeyboard;
  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: amountKey,
      controller: amountController,
      focusNode: amountFocus,
      keyboardType: TextInputType.number,
      inputFormatters: [const AmountInputFormatter()],
      textInputAction: TextInputAction.next,
      onFieldSubmitted: (_) => focusMemo(),
      onTapOutside: (_) => dismissKeyboard(),
      style: Theme.of(
        context,
      ).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w700),
      decoration: const InputDecoration(
        labelText: '금액',
        suffixText: '원',
        hintText: '0',
      ),
      validator: validateTransactionAmount,
    );
  }
}

class _QuickAmounts extends StatelessWidget {
  const _QuickAmounts({required this.addAmount});
  final ValueChanged<int> addAmount;
  @override
  Widget build(BuildContext context) {
    return TextFieldTapRegion(
      child: Row(
        children: [
          for (final amount in [1000, 5000, 10000]) ...[
            Expanded(
              child: OutlinedButton(
                onPressed: () => addAmount(amount),
                child: Text('+${formatAmount(amount)}'),
              ),
            ),
            if (amount != 10000) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}
