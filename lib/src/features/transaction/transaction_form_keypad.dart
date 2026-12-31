part of 'transaction_form_sheet.dart';

extension _Keypad on _TransactionFormSheetState {
  void _digit(String digit) {
    final next = int.tryParse('$_amount$digit');
    if (next != null) _changeAmount(next);
  }

  void _erase({bool clear = false}) {
    _changeAmount(clear ? 0 : _amount ~/ 10);
  }

  Widget _keypad() {
    final colors = Theme.of(context).colorScheme;
    Widget key(Widget label, VoidCallback tap, {bool erase = false}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: SizedBox(
              height: 48,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: colors.surfaceContainerLow,
                  foregroundColor: colors.onSurface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(4),
                ),
                onPressed: tap,
                onLongPress: erase ? () => _erase(clear: true) : null,
                child: FittedBox(fit: BoxFit.scaleDown, child: label),
              ),
            ),
          ),
        );
    Widget digit(String n) => key(
      Text(
        n,
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
      ),
      () => _digit(n),
    );
    return Column(
      children: [
        for (int i = 1; i <= 7; i += 3)
          Row(children: [digit('$i'), digit('${i + 1}'), digit('${i + 2}')]),
        Row(
          children: [
            digit('00'),
            digit('0'),
            key(
              const Icon(Icons.backspace_outlined, semanticLabel: '지우기'),
              _erase,
              erase: true,
            ),
          ],
        ),
      ],
    );
  }
}
