part of 'transaction_form_sheet.dart';

extension _Date on _TransactionFormSheetState {
  Widget _dateRow() {
    final now = DateTime.now();
    final prefix = DateUtils.isSameDay(now, _date)
        ? '오늘 · '
        : DateUtils.isSameDay(DateUtils.addDaysToDate(now, -1), _date)
        ? '어제 · '
        : now.year != _date.year
        ? '${_date.year}.'
        : '';
    return InkWell(
      onTap: _pickDate,
      child: Row(
        children: [
          const Text('날짜'),
          for (final i in [0, -1])
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(40, 48),
                padding: EdgeInsets.zero,
              ),
              onPressed: () => _setRelativeDate(i),
              child: Text(i == 0 ? '오늘' : '어제'),
            ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text('$prefix${formatShortDate(_date)}'),
              ),
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}
