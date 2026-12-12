import 'package:flutter/material.dart';

import '../category_icon.dart';
import '../category_palette.dart';

class CategoryIconBadge extends StatelessWidget {
  const CategoryIconBadge({
    required this.name,
    this.colorHex,
    this.size = 40,
    this.radius = 12,
    this.iconOverride,
    this.semanticLabel,
    super.key,
  });
  final String? name, colorHex, semanticLabel;
  final double size, radius;
  final IconData? iconOverride;

  @override
  Widget build(BuildContext context) {
    final colors = categoryBadgeColors(
      name: name,
      colorHex: colorHex,
      brightness: Theme.of(context).brightness,
    );
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(
        iconOverride ?? categoryIconFor(name),
        size: size * 0.6,
        color: colors.foreground,
        semanticLabel: semanticLabel,
      ),
    );
    return semanticLabel == null ? ExcludeSemantics(child: badge) : badge;
  }
}
