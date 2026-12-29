part of 'transaction_form_sheet.dart';

class _TransactionTypeSection extends StatelessWidget {
  const _TransactionTypeSection({
    required this.isRefund,
    required this.refundBlocked,
    required this.selectType,
  });
  final bool isRefund;
  final bool refundBlocked;
  final ValueChanged<bool> selectType;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              icon: Icon(Icons.payments_outlined),
              label: Text('일반 지출'),
            ),
            ButtonSegment(
              value: true,
              icon: Icon(Icons.replay_outlined),
              label: Text('환불/취소'),
            ),
          ],
          selected: {isRefund},
          onSelectionChanged: (selection) {
            selectType(selection.first);
          },
        ),
        if (refundBlocked)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '이 지출에 연결된 환불이 있어 환불로 바꿀 수 없어요. '
              '최근 삭제에 있는 환불도 포함돼요. 연결된 환불에서 원 지출 연결을 먼저 해제해 주세요.',
            ),
          ),
      ],
    );
  }
}

class _PaymentAndCategoryFields extends StatelessWidget {
  const _PaymentAndCategoryFields({
    required this.options,
    required this.categoryFocus,
    required this.paymentFocus,
    required this.categoryId,
    required this.paymentMethodId,
    required this.dismissKeyboard,
    required this.onCategory,
    required this.onPayment,
  });
  final _FormOptions options;
  final FocusNode categoryFocus;
  final FocusNode paymentFocus;
  final int? categoryId;
  final int? paymentMethodId;
  final VoidCallback dismissKeyboard;
  final ValueChanged<int?> onCategory;
  final ValueChanged<int?> onPayment;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<int>(
          isExpanded: true,
          focusNode: categoryFocus,
          initialValue: categoryId,
          decoration: const InputDecoration(labelText: '카테고리'),
          items: [
            for (final category in options.categories)
              DropdownMenuItem(
                value: category.id,
                child: Row(
                  children: [
                    CategoryIconBadge(
                      name: category.name,
                      colorHex: category.colorHex,
                      size: 28,
                      radius: 8,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        category.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onTap: dismissKeyboard,
          onChanged: onCategory,
          validator: validateTransactionCategory,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          isExpanded: true,
          focusNode: paymentFocus,
          initialValue: paymentMethodId,
          decoration: const InputDecoration(
            labelText: '결제수단',
            prefixIcon: Icon(Icons.credit_card_outlined),
          ),
          items: [
            for (final method in options.methods)
              DropdownMenuItem(
                value: method.id,
                child: Text(
                  method.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onTap: dismissKeyboard,
          onChanged: onPayment,
          validator: validateTransactionPayment,
        ),
      ],
    );
  }
}

class _RefundLink extends StatelessWidget {
  const _RefundLink({
    required this.refundFocus,
    required this.pickRefundSource,
    required this.refundSource,
  });
  final FocusNode refundFocus;
  final VoidCallback pickRefundSource;
  final TransactionRecord? refundSource;
  @override
  Widget build(BuildContext context) {
    return InkWell(
      focusNode: refundFocus,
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
