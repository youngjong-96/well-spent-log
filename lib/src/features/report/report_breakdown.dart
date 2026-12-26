part of 'report_screen.dart';

int _descending(NamedAmount a, NamedAmount b) => b.amount.compareTo(a.amount);

// Refund-only balances remain visible, but cannot occupy a slice.
int _base(List<NamedAmount> items, int total) => math.max(
  total,
  items.fold<int>(0, (sum, item) => sum + math.max(0, item.amount)),
);
double _ratio(int amount, int base) =>
    base == 0 ? 0 : math.max(0, amount) / base;
String _percent(int amount, int base) =>
    '${(_ratio(amount, base) * 100).round()}%';

class _Breakdown extends StatelessWidget {
  const _Breakdown({
    required this.items,
    required this.total,
    this.annual = false,
    this.payments = false,
    this.action,
  });
  final List<NamedAmount> items;
  final int total;
  final bool annual, payments;
  final VoidCallback? Function(NamedAmount)? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final sorted = [...items]..sort(_descending);
    final base = _base(sorted, total);
    final slices = [
      for (final (i, item) in sorted.indexed)
        _Slice(
          item,
          _ratio(item.amount, base),
          item.colorHex == null
              ? HSVColor.fromAHSV(
                  1,
                  (210 + i * 137.5) % 360,
                  .56,
                  theme.brightness == Brightness.dark ? 0.95 : .8,
                ).toColor()
              : colorFromHex(item.colorHex!),
        ),
    ];
    final positive = slices.where((s) => s.ratio > 0).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          payments ? '결제수단' : '어디에 썼나요',
          trailing: payments
              ? null
              : Text(
                  annual ? '연간 카테고리 비중' : '카테고리별 비중',
                  style: muted,
                  softWrap: false,
                  textAlign: TextAlign.end,
                ),
        ),
        if (slices.isEmpty)
          const _ReportCard(Text('표시할 지출이 없어요.'))
        else ...[
          if (!payments && positive.isNotEmpty) ...[
            _ReportCard(
              Row(
                children: [
                  Expanded(flex: 5, child: _Donut(positive)),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 6,
                    child: Column(
                      children: [
                        for (final slice in positive)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                slice.dot,
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    slice.item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                Text(
                                  slice.percent,
                                  style: theme.textTheme.labelMedium,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          _ReportCard(
            Column(
              children: [
                if (payments && positive.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        height: 12,
                        child: Row(
                          key: const ValueKey('payment-stack'),
                          children: [
                            for (final s in positive)
                              Expanded(
                                flex: s.item.amount,
                                child: ColoredBox(
                                  color: s.color,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                for (final (i, slice) in slices.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: .55,
                      ),
                    ),
                  _BreakdownRow(
                    slice: slice,
                    payment: payments,
                    onTap: action?.call(slice.item),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Donut extends StatelessWidget {
  const _Donut(this.positive);
  final List<_Slice> positive;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 160),
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            key: const ValueKey('report-donut'),
            painter: _DonutPainter(
              positive,
              theme.colorScheme.surfaceContainerHighest,
            ),
            child: Center(
              child: FractionallySizedBox(
                widthFactor: .64,
                heightFactor: .58,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('가장 많이', style: muted),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          positive.first.item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        positive.first.percent,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Slice {
  const _Slice(this.item, this.ratio, this.color);
  final NamedAmount item;
  final double ratio;
  final Color color;
  String get percent => '${(ratio * 100).round()}%';
  Widget get dot => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.slice,
    required this.payment,
    required this.onTap,
  });
  final _Slice slice;
  final bool payment;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = slice.item;
    final nameAndAmount = LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(
            child: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * .65),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                formatWon(item.amount),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final percent = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 34),
      child: Text(
        slice.percent,
        textAlign: TextAlign.end,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            if (payment)
              slice.dot
            else
              CategoryIconBadge(
                name: item.name,
                colorHex: item.colorHex,
                size: 32,
                radius: 10,
              ),
            const SizedBox(width: 10),
            if (payment) ...[
              Expanded(child: nameAndAmount),
              const SizedBox(width: 8),
              percent,
            ] else
              Expanded(
                child: Column(
                  children: [
                    nameAndAmount,
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: LinearProgressIndicator(
                            value: slice.ratio,
                            minHeight: 5,
                            color: slice.color,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                        const SizedBox(width: 8),
                        percent,
                      ],
                    ),
                  ],
                ),
              ),
            if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: theme.colorScheme.outline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter(this.slices, this.track);
  final List<_Slice> slices;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * .13;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawOval(rect, paint);
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep = 2 * math.pi * slice.ratio;
      canvas.drawArc(rect, start, sweep, false, paint..color = slice.color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.track != track;
}
