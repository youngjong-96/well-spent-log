part of 'transaction_form_sheet.dart';

extension _Choices on _TransactionFormSheetState {
  Widget _selectionRows(_FormOptions options) {
    final categories = {for (final c in options.categories) c.id: c};
    Widget? badge(int? id) {
      final c = categories[id];
      return c == null
          ? null
          : CategoryIconBadge(
              name: c.name,
              colorHex: c.colorHex,
              size: 24,
              radius: 7,
            );
    }

    Widget row(
      String label,
      int? selected,
      Map<int, String> items,
      int limit,
      ValueChanged<int> select,
      String? Function(int?) validate, {
      bool icons = false,
    }) {
      final open = _expanded == label;
      final ids = items.keys.take(_all ? items.length : limit).toList();
      if (selected != null &&
          items.containsKey(selected) &&
          !ids.contains(selected)) {
        ids.last = selected;
      }
      return FormField<int>(
        validator: (_) => validate(selected),
        builder: (field) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                _dismissKeyboard();
                _update(() {
                  _expanded = open ? null : label;
                  _all = false;
                });
                if (!open) _revealRow(field.context);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Text(label),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (icons) ...[
                            badge(selected) ?? const SizedBox(),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              items[selected] ?? '선택',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(open ? Icons.expand_less : Icons.chevron_right),
                  ],
                ),
              ),
            ),
            if (field.hasError && selected == null) Text(field.errorText!),
            if (open)
              Wrap(
                spacing: 6,
                children: [
                  for (final id in ids)
                    ChoiceChip(
                      showCheckmark: false,
                      avatar: icons ? badge(id) : null,
                      label: Text(items[id]!, overflow: TextOverflow.ellipsis),
                      selected: id == selected,
                      onSelected: (_) => _update(() {
                        select(id);
                        _expanded = null;
                      }),
                    ),
                  if (ids.length < items.length)
                    ActionChip(
                      label: const Text('전체 보기'),
                      onPressed: () => _update(() => _all = true),
                    ),
                ],
              ),
          ],
        ),
      );
    }

    return Column(
      children: [
        row(
          '카테고리',
          _categoryId,
          {for (final c in options.categories) c.id: c.name},
          8,
          (id) => _categoryId = id,
          validateTransactionCategory,
          icons: true,
        ),
        const Divider(height: 1),
        row(
          '결제수단',
          _paymentMethodId,
          {for (final m in options.methods) m.id: m.name},
          6,
          (id) => _paymentMethodId = id,
          validateTransactionPayment,
        ),
        const Divider(height: 1),
      ],
    );
  }

  void _revealRow(BuildContext target) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (target.mounted) Scrollable.ensureVisible(target);
    });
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
          labelText: '원 지출 연결 (선택)',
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
