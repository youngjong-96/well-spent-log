import 'dart:ui';

import '../../domain/usecases/calculate_daily_allowance.dart';

typedef DailyAllowanceTone = ({
  Color background,
  Color foreground,
  Color pill,
  String? badge,
});

DailyAllowanceTone toneFor(BudgetPace pace, Brightness brightness) {
  final (badge, light, dark) = switch (pace) {
    BudgetPace.saving => (
      '아끼는 중',
      const Color(0xff135f48),
      const Color(0xff96e6c5),
    ),
    BudgetPace.onTrack => (
      '순항 중',
      const Color(0xff204f89),
      const Color(0xffa8d2ff),
    ),
    BudgetPace.fast => (
      '조금 빨라요',
      const Color(0xff844200),
      const Color(0xffffcd86),
    ),
    BudgetPace.depleted => (
      '예산 초과',
      const Color(0xff972c45),
      const Color(0xffffb4c2),
    ),
    BudgetPace.starting || BudgetPace.wrappingUp => (
      null,
      const Color(0xff424c60),
      const Color(0xffcbd3e2),
    ),
  };
  final isDark = brightness == Brightness.dark;
  final ink = isDark ? dark : light;
  final base = isDark ? const Color(0xff121417) : const Color(0xffffffff);
  Color tint(double alpha) =>
      Color.alphaBlend(ink.withValues(alpha: alpha), base);
  return (
    background: tint(0.08),
    foreground: ink,
    pill: tint(0.17),
    badge: badge,
  );
}
