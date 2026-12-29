import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/features/transaction/transaction_form_validation.dart';

void main() {
  test('amount messages depend on the form', () {
    for (final text in [null, '', '0']) {
      expect(validateTransactionAmount(text), '1원 이상 입력해 주세요.');
      expect(validateOnboardingAmount(text), '금액을 입력해 주세요.');
    }
    expect(validateTransactionAmount('1'), isNull);
    expect(validateOnboardingAmount('1,000'), isNull);
  });
  test('both selections are required', () {
    expect(validateTransactionCategory(null), '카테고리를 선택해 주세요.');
    expect(validateTransactionPayment(null), '결제수단을 선택해 주세요.');
    expect(validateTransactionCategory(1), isNull);
    expect(validateTransactionPayment(2), isNull);
    for (final pair in [(null, 2), (1, null), (null, null)]) {
      expect(
        validateOnboardingSelection(pair.$1, pair.$2),
        '카테고리와 결제수단을 선택해 주세요.',
      );
    }
    expect(validateOnboardingSelection(1, 2), isNull);
  });
}
