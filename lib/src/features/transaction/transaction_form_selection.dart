part of 'transaction_form_sheet.dart';

extension _Choices on _TransactionFormSheetState {
  Widget _pill(
    String label,
    VoidCallback tap, {
    IconData? icon,
    Widget? badge,
    bool selected = false,
  }) {
    final color = selected ? _colors.primary : _colors.onSurface;
    return Material(
      color: selected ? _colors.primary.withValues(alpha: .1) : _soft,
      shape: StadiumBorder(
        side: selected ? BorderSide(color: color) : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (icon != null) Icon(icon, size: 18, color: color),
              ?badge,
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              if (icon != null)
                Icon(Icons.keyboard_arrow_down, size: 18, color: color),
              if (selected) Icon(Icons.check, size: 16, color: color),
            ],
          ),
        ),
      ),
    );
  }

  void _panel(String name) {
    _dismissKeyboard();
    _update(() => _expanded = _expanded == name ? null : name);
  }

  Widget _selectionRows(_FormOptions o) {
    final method = o.methods.where((m) => m.id == _paymentMethodId).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            spacing: 8,
            children: [
              _pill(
                method?.name ?? '결제수단 선택',
                () => _panel('payment'),
                icon: Icons.credit_card_outlined,
              ),
              _pill(
                _dayLabel,
                () => _panel('date'),
                icon: Icons.calendar_today_outlined,
              ),
            ],
          ),
        ),
        if (_expanded != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _expanded == 'date'
                ? _dateRow()
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final m in o.methods.where((m) => m.isActive))
                        _pill(
                          m.name,
                          () => _update(() {
                            _paymentMethodId = m.id;
                            _expanded = null;
                          }),
                          selected: m.id == _paymentMethodId,
                        ),
                    ],
                  ),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(formatWon(_amount), style: _Steps._bold),
                ),
              ),
            ),
            _pill('금액 수정', _previous),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _categories(_FormOptions o) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            spacing: 18,
            children: [
              Text(
                '카테고리를 누르면 바로 저장돼요',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              Text('옆으로 넘겨 보기', style: Theme.of(context).textTheme.labelSmall),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 7,
            children: [
              for (final c in o.categories)
                _pill(
                  c.name,
                  () {
                    _update(() => _categoryId = c.id);
                    _save();
                  },
                  selected: c.id == _categoryId,
                  badge: CategoryIconBadge(
                    name: c.name,
                    colorHex: c.colorHex,
                    size: 24,
                    radius: 8,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RefundLink extends StatelessWidget {
  const _RefundLink({
    required this.pickRefundSource,
    required this.refundSource,
  });

  final VoidCallback pickRefundSource;
  final TransactionRecord? refundSource;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: pickRefundSource,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: '원 지출 연결 · 선택',
          prefixIcon: const Icon(Icons.link),
          suffixIcon: const Icon(Icons.chevron_right),
          helperMaxLines: 3,
          helperText: refundSource?.isDeleted == true
              ? '삭제된 지출이에요. 연결을 해제하거나 다른 지출을 골라 주세요.'
              : null,
        ),
        child: Text(
          refundSource == null ? '선택 안 함' : refundSourceLabel(refundSource!),
        ),
      ),
    );
  }
}
