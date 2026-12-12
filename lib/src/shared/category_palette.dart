import 'package:flutter/material.dart';

import 'category_icon.dart';
import 'formatters.dart';

typedef CategoryBadgeColors = ({
  Color background,
  Color foreground,
  Color accent,
});

const _palette = {
  CategoryGroup.cafe: Color(0xffB76A31),
  CategoryGroup.food: Color(0xffF47621),
  CategoryGroup.bus: Color(0xff2389EE),
  CategoryGroup.life: Color(0xff87AB21),
  CategoryGroup.shop: Color(0xffE74988),
  CategoryGroup.home: Color(0xff5269DA),
  CategoryGroup.subscription: Color(0xff9C46DC),
  CategoryGroup.pet: Color(0xffBD8859),
  CategoryGroup.health: Color(0xff10A867),
  CategoryGroup.culture: Color(0xff7951E6),
  CategoryGroup.gift: Color(0xffF46056),
  CategoryGroup.education: Color(0xffE4A310),
  CategoryGroup.travel: Color(0xff08A8CE),
  CategoryGroup.car: Color(0xff009B98),
  CategoryGroup.other: Color(0xff64748B),
};

Color _accent(String? name, String? hex) {
  final normalized = normalizeCategoryHex(hex ?? '');
  if (normalized != null &&
      !const {'#84B6E2', '#294761', '#D8E8F5'}.contains(normalized)) {
    return colorFromHex(normalized);
  }
  final group = CategoryGroup.match(name);
  if (group != null) return _palette[group]!;
  var hash = 0;
  for (final unit in name!.trim().codeUnits) {
    hash = (37 * hash + unit) % _palette.length;
  }
  return _palette.values.elementAt(hash);
}

CategoryBadgeColors categoryBadgeColors({
  required String? name,
  String? colorHex,
  required Brightness brightness,
}) {
  final accent = _accent(name, colorHex);
  final dark = brightness == Brightness.dark;
  final background = Color.lerp(
    dark ? const Color(0xff161922) : Colors.white,
    accent,
    dark ? 0.25 : 0.16,
  )!;
  final target = dark ? Colors.white : Colors.black;
  var foreground = Color.lerp(accent, target, dark ? 0.45 : 0.18)!;
  while (contrastRatio(foreground, background) < 4.5) {
    foreground = Color.lerp(foreground, target, 0.1)!;
  }
  return (background: background, foreground: foreground, accent: accent);
}
