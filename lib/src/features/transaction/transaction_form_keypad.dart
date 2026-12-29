part of 'transaction_form_sheet.dart';

extension _Keypad on _TransactionFormSheetState {
  void _digit(int digit) {
    if (_splitting) {
      if (_people < 10) {
        _update(() {
          _people = _people * 10 + digit;
          _splitError = null;
        });
      }
    } else {
      final next = int.tryParse('$_amount$digit');
      if (next != null) _changeAmount(next);
    }
  }

  void _erase({bool clear = false}) {
    if (_splitting) {
      _update(() {
        _people = clear ? 0 : _people ~/ 10;
        _splitError = null;
      });
    } else {
      _changeAmount(clear ? 0 : _amount ~/ 10);
    }
  }

  Widget _keypad() {
    final colors = Theme.of(context).colorScheme;
    Widget key(
      Widget label,
      VoidCallback? tap, {
      bool erase = false,
      bool divide = false,
    }) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: SizedBox(
          height: 48,
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: divide
                  ? colors.primaryContainer
                  : colors.surfaceContainerLow,
              foregroundColor: divide ? colors.primary : colors.onSurface,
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
    Widget digit(int n) => key(
      Text(
        '$n',
        style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
      ),
      () => _digit(n),
    );
    return Column(
      children: [
        for (int i = 1; i <= 7; i += 3)
          Row(children: [digit(i), digit(i + 1), digit(i + 2)]),
        Row(
          children: [
            if (_isRefund || _splitting)
              const Spacer()
            else
              key(
                const Text('÷ 나누기'),
                _amount > 0 ? _beginSplit : null,
                divide: true,
              ),
            digit(0),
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
