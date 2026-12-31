part of 'transaction_form_sheet.dart';

extension _Keypad on _TransactionFormSheetState {
  void _digit(String digit) {
    final next = int.tryParse('$_amount$digit');
    if (next != null) _changeAmount(next);
  }

  void _erase({bool clear = false}) {
    _changeAmount(clear ? 0 : _amount ~/ 10);
  }

  Widget _keypad() => Column(
    children: [
      for (final row in ['123', '456', '789', 'z0x'])
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final k in row.split(''))
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(15),
                    onTap: () =>
                        k == 'x' ? _erase() : _digit(k == 'z' ? '00' : k),
                    onLongPress: k == 'x' ? () => _erase(clear: true) : null,
                    child: Center(
                      child: k == 'x'
                          ? const Icon(
                              Icons.backspace_outlined,
                              semanticLabel: '지우기',
                            )
                          : Text(
                              k == 'z' ? '00' : k,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}
