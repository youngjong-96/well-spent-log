import '../models/money.dart';

enum BudgetPace { starting, saving, onTrack, fast, depleted, wrappingUp }

typedef DailyAllowance = ({
  int remainingBudget,
  int remainingDays,
  int? dailyAmount,
  BudgetPace pace,
  String message,
});

DailyAllowance? calculateDailyAllowance({
  required DateTime month,
  required DateTime today,
  required int totalBudget,
  required int spent,
}) {
  if (totalBudget <= 0 ||
      month.year != today.year ||
      month.month != today.month) {
    return null;
  }

  final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
  final remainingDays = daysInMonth - today.day + 1;
  final remainingBudget = totalBudget - spent;
  final dailyAmount = remainingBudget > 0
      ? remainingBudget ~/ remainingDays
      : null;

  // Compare usage and elapsed time with a common integer denominator so
  // exactly 10 percentage points always lands on the intended boundary.
  final usageLead = 10 * (spent * daysInMonth - today.day * totalBudget);
  final threshold = totalBudget * daysInMonth;
  final pace = switch (remainingBudget) {
    <= 0 => BudgetPace.depleted,
    _ when remainingDays == 1 => BudgetPace.wrappingUp,
    _ when today.day <= 3 || spent == 0 => BudgetPace.starting,
    _ when usageLead <= -threshold => BudgetPace.saving,
    _ when usageLead >= threshold => BudgetPace.fast,
    _ => BudgetPace.onTrack,
  };
  final message = switch (pace) {
    BudgetPace.starting => '이번 달도 차근차근 시작해 봐요.',
    BudgetPace.saving => '지금 속도라면 예산이 넉넉히 남아요. 잘하고 있어요!',
    BudgetPace.onTrack => '예산 안에서 잘 지내고 있어요.',
    BudgetPace.fast => '이번 달은 지출이 조금 빨라요. 남은 날은 천천히 가볼까요?',
    BudgetPace.depleted =>
      remainingBudget < 0
          ? '이번 달 예산을 ${Money(-remainingBudget).format()} 넘었어요. '
                '남은 $remainingDays일은 천천히 가볼까요?'
          : '이번 달 예산을 다 썼어요. 남은 $remainingDays일은 천천히 가볼까요?',
    BudgetPace.wrappingUp => '오늘은 이번 달 마지막 날이에요. 가볍게 마무리해 봐요.',
  };
  return (
    remainingBudget: remainingBudget,
    remainingDays: remainingDays,
    dailyAmount: dailyAmount,
    pace: pace,
    message: message,
  );
}
