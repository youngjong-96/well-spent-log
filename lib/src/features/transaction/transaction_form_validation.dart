import '../../shared/formatters.dart';

String? validateTransactionAmount(String? text) =>
    (parseAmount(text ?? '') ?? 0) <= 0 ? '1원 이상 입력해 주세요.' : null;

String? validateOnboardingAmount(String? text) =>
    validateTransactionAmount(text) == null ? null : '금액을 입력해 주세요.';

String? validateTransactionCategory(int? value) =>
    value == null ? '카테고리를 선택해 주세요.' : null;

String? validateTransactionPayment(int? value) =>
    value == null ? '결제수단을 선택해 주세요.' : null;

String? validateOnboardingSelection(int? categoryId, int? paymentMethodId) =>
    categoryId == null || paymentMethodId == null
    ? '카테고리와 결제수단을 선택해 주세요.'
    : null;
