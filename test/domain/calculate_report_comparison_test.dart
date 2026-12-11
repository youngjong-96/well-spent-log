import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/domain/usecases/calculate_report_comparison.dart';

void main() {
  for (final (today, previousEndDay, previousEndExclusive) in [
    (DateTime(2027, 3, 31), 28, DateTime(2027, 3)),
    (DateTime(2027, 3, 30), 28, DateTime(2027, 3)),
    (DateTime(2027, 3, 29), 28, DateTime(2027, 3)),
    (DateTime(2028, 3, 29), 29, DateTime(2028, 3)),
    (DateTime(2028, 3, 31), 29, DateTime(2028, 3)),
    (DateTime(2028, 1, 31), 31, DateTime(2028, 1)),
    (DateTime(2028, 2, 29), 29, DateTime(2028, 1, 30)),
  ]) {
    test('current comparison through ${today.toIso8601String()}', () {
      final range = calculateReportComparison(today, today: today)!;
      expect(
        range.currentEndExclusive,
        DateTime(today.year, today.month, today.day + 1),
      );
      expect(range.previousComparisonEndDay, previousEndDay);
      expect(range.previousEndExclusive, previousEndExclusive);
    });
  }

  test(
    'past month uses both full months and future month has no comparison',
    () {
      final today = DateTime(2028, 3, 15);
      final range = calculateReportComparison(DateTime(2028, 2), today: today)!;
      expect(range.currentEndExclusive, DateTime(2028, 3));
      expect(range.previousEndExclusive, DateTime(2028, 2));
      expect(range.previousComparisonEndDay, isNull);
      expect(
        calculateReportComparison(DateTime(2028, 4), today: today),
        isNull,
      );
    },
  );
}
