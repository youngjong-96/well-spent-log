part of 'transaction_form_sheet.dart';

extension _DateOptions on _TransactionFormSheetState {
  Widget _dateRow() => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final entry in {'오늘': 0, '어제': -1}.entries)
        _pill(entry.key, () {
          _panel('date');
          _setRelativeDate(entry.value);
        }, selected: _dayLabel == entry.key),
      _pill('날짜 선택', () {
        _panel('date');
        _pickDate();
      }),
    ],
  );
}
