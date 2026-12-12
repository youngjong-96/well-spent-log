import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/domain/usecases/calculate_daily_allowance.dart';

void main() {
  DailyAllowance? calculate(
    DateTime today, {
    DateTime? month,
    int budget = 100000,
    int spent = 0,
  }) => calculateDailyAllowance(
    month: month ?? DateTime(today.year, today.month),
    today: today,
    totalBudget: budget,
    spent: spent,
  );

  for (final (year, month, days) in [
    (2025, 2, 28),
    (2024, 2, 29),
    (2026, 4, 30),
    (2026, 12, 31),
  ]) {
    test('includes today in a $days-day month', () {
      final first = calculate(DateTime(year, month, 1))!;
      expect(first.remainingDays, days);
      expect(first.dailyAmount, 100000 ~/ days);
      expect(first.pace, BudgetPace.starting);

      final last = calculate(DateTime(year, month, days, 23, 59))!;
      expect(last.remainingDays, 1);
      expect(last.dailyAmount, 100000);
      expect(last.pace, BudgetPace.wrappingUp);
      expect(last.message, contains('마지막 날'));
    });
  }

  final midMonth = DateTime(2026, 4, 15);
  test('hides the allowance for past or future months and a zero budget', () {
    expect(calculate(midMonth, month: DateTime(2025, 4)), isNull);
    expect(calculate(midMonth, month: DateTime(2026, 5)), isNull);
    expect(calculate(midMonth, budget: 0, spent: 100), isNull);
  });

  test('floors the amount to whole won, including fractions below one', () {
    expect(calculate(midMonth, budget: 35)!.dailyAmount, 2);
    expect(calculate(midMonth, budget: 1)!.dailyAmount, 0);
  });

  for (final (spent, pace) in [
    (39999, BudgetPace.saving),
    (40000, BudgetPace.saving),
    (40001, BudgetPace.onTrack),
    (59999, BudgetPace.onTrack),
    (60000, BudgetPace.fast),
    (60001, BudgetPace.fast),
    (99999, BudgetPace.fast),
    (100000, BudgetPace.depleted),
  ]) {
    test('$spent won at 50% elapsed is ${pace.name}', () {
      expect(calculate(midMonth, spent: spent)!.pace, pace);
    });
  }

  test('avoids pace judgments before day four or with no spending', () {
    for (final day in [1, 2, 3]) {
      final result = calculate(DateTime(2026, 4, day), spent: 50000)!;
      expect(result.pace, BudgetPace.starting);
      expect(result.message, '이번 달도 차근차근 시작해 봐요.');
    }
    expect(
      calculate(DateTime(2026, 4, 4), spent: 50000)!.pace,
      BudgetPace.fast,
    );
    expect(calculate(midMonth)!.pace, BudgetPace.starting);
  });

  test(
    'keeps the caution when the budget runs out early or on the last day',
    () {
      final used = calculate(DateTime(2026, 4, 1), spent: 100000)!;
      expect(used.remainingBudget, 0);
      expect(used.dailyAmount, isNull);
      expect(used.pace, BudgetPace.depleted);
      expect(used.message, contains('예산을 다 썼어요'));

      final over = calculate(DateTime(2026, 4, 30), spent: 112300)!;
      expect(over.remainingBudget, -12300);
      expect(over.dailyAmount, isNull);
      expect(over.pace, BudgetPace.depleted);
      expect(over.message, contains('12,300원 넘었어요'));
    },
  );
}
