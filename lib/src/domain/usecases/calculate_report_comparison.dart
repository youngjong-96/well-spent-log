({
  DateTime currentEndExclusive,
  DateTime previousEndExclusive,
  int? previousComparisonEndDay,
})?
calculateReportComparison(DateTime month, {required DateTime today}) {
  final start = DateTime(month.year, month.month);
  final currentMonth = DateTime(today.year, today.month);
  if (start.isAfter(currentMonth)) return null;

  if (start.isBefore(currentMonth)) {
    return (
      currentEndExclusive: DateTime(start.year, start.month + 1),
      previousEndExclusive: start,
      previousComparisonEndDay: null,
    );
  }

  final previousLastDay = DateTime(start.year, start.month, 0).day;
  final previousDay = today.day.clamp(1, previousLastDay);
  return (
    currentEndExclusive: DateTime(start.year, start.month, today.day + 1),
    previousEndExclusive: DateTime(
      start.year,
      start.month - 1,
      previousDay + 1,
    ),
    previousComparisonEndDay: previousDay,
  );
}
