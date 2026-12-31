import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../data/repositories/finance_repository.dart';
import '../../domain/models/category.dart';
import '../../domain/models/expense_template.dart';
import '../../domain/models/payment_method.dart';
import '../../domain/models/transaction_draft.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/category_icon_badge.dart';
import '../../shared/widgets/transaction_undo_flow.dart';
import '../onboarding/first_record_tour.dart';
import '../onboarding/onboarding_style.dart';
import 'refund_source_picker_sheet.dart';
import 'transaction_form_validation.dart';
part 'transaction_form_keypad.dart';
part 'transaction_form_actions.dart';
part 'transaction_form_amount.dart';
part 'transaction_form_date.dart';
part 'transaction_form_memo.dart';
part 'transaction_form_onboarding.dart';
part 'transaction_form_quick_load.dart';
part 'transaction_form_selection.dart';

class TransactionFormSheet extends ConsumerStatefulWidget {
  const TransactionFormSheet({
    this.record,
    this.onAmountSaved,
    this.onboarding = false,
    this.onOnboardingSaved,
    this.onOnboardingClose,
    super.key,
  });

  final TransactionRecord? record;
  final ValueChanged<int>? onAmountSaved;
  final bool onboarding;
  final ValueChanged<int>? onOnboardingSaved;
  final VoidCallback? onOnboardingClose;

  static Future<int?> open(
    BuildContext context, {
    TransactionRecord? record,
    ValueChanged<int>? onAmountSaved,
  }) => Navigator.of(context).push<int>(
    MaterialPageRoute<int>(
      fullscreenDialog: true,
      builder: (_) =>
          TransactionFormSheet(record: record, onAmountSaved: onAmountSaved),
    ),
  );

  static Future<int?> edit(
    BuildContext context,
    TransactionRecord record,
  ) async {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final container = ProviderScope.containerOf(context, listen: false);
    final transactionId = await TransactionFormSheet.open(
      context,
      record: record,
    );
    if (context.mounted && transactionId != null) {
      final flow = TransactionUndoFlow(messenger);
      flow.showUndo(
        message: '수정했어요',
        label: '되돌리기',
        onUndo: () => flow.run(
          operation: () => container
              .read(financeRepositoryProvider)
              .updateTransaction(
                record.id,
                TransactionDraft(
                  type: record.type,
                  occurredAt: record.occurredAt,
                  amount: record.amount,
                  categoryId: record.categoryId,
                  paymentMethodId: record.paymentMethodId,
                  memo: record.memo,
                  refundedExpenseId: record.refundedExpenseId,
                ),
              ),
          failureMessage: '수정을 되돌리지 못했어요.',
          onSuccess: () =>
              flow.show(const SnackBar(content: Text('수정 전 내용으로 되돌렸어요'))),
        ),
      );
    }
    return transactionId;
  }

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _memoController = TextEditingController();
  final _amountFocus = FocusNode();

  final _memoFocus = FocusNode();
  late Future<_FormOptions> _optionsFuture;
  DateTime _date = DateTime.now();
  int? _categoryId;
  int? _paymentMethodId;
  int? _refundedExpenseId;
  TransactionRecord? _refundSource;
  bool _isRefund = false;
  bool _refundBlocked = false;
  bool _saving = false;
  final _amountKey = GlobalKey();
  final _memoSectionKey = GlobalKey();
  double _keyboardInset = 0;
  String? _expanded;
  bool _details = false;
  bool _amountError = false;
  int get _amount => parseAmount(_amountController.text) ?? 0;
  void _update(VoidCallback change) => setState(change);
  bool _onboardingDetails = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final node in [_amountFocus, _memoFocus]) {
      node.addListener(_onFieldFocusChanged);
    }
    final record = widget.record;
    if (record != null) {
      _details = true;
      _expanded = null;
      _amountController.text = formatAmount(record.amount);
      _memoController.text = record.memo;
      _date = record.occurredAt;
      _categoryId = record.categoryId;
      _paymentMethodId = record.paymentMethodId;
      _isRefund = record.type == RecordType.refund;
      _refundedExpenseId = record.refundedExpenseId;
    }
    _optionsFuture = _loadOptions();
  }

  @override
  void dispose() {
    for (final node in [_amountFocus, _memoFocus]) {
      node.removeListener(_onFieldFocusChanged);
      node.dispose();
    }
    WidgetsBinding.instance.removeObserver(this);
    _amountController.dispose();
    _memoController.dispose();
    super.dispose();
  }

  Future<_FormOptions> _loadOptions() async {
    final repository = ref.read(financeRepositoryProvider);
    final record = widget.record;
    final [
      allCategories as List<SpendingCategory>,
      allMethods as List<PaymentMethod>,
      templates as List<ExpenseTemplate>,
      recentExpenseCandidates as List<TransactionRecord>,
      lastSelection as (int?, int?),
    ] = await Future.wait<Object>([
      repository.listCategories(includeInactive: record != null),
      repository.listPaymentMethods(includeInactive: record != null),
      repository.listTemplates(),
      if (record == null)
        repository.listTransactions(limit: 6, type: RecordType.expense)
      else
        Future.value(<TransactionRecord>[]),
      repository.getLastExpenseSelection(),
    ]);
    if (record?.refundedExpenseId case final int id) {
      _refundSource = await repository.getRefundSourceExpense(id);
    }
    final categories = allCategories
        .where(
          (category) => category.isActive || category.id == record?.categoryId,
        )
        .toList();
    final methods = allMethods
        .where(
          (method) => method.isActive || method.id == record?.paymentMethodId,
        )
        .toList();
    final categoryIds = categories.map((item) => item.id).toSet();
    final paymentMethodIds = methods.map((item) => item.id).toSet();
    final recentExpenses = recentExpenseCandidates
        .where(
          (candidate) =>
              categoryIds.contains(candidate.categoryId) &&
              paymentMethodIds.contains(candidate.paymentMethodId),
        )
        .toList();

    if (widget.record != null) {
      // Keep the original selections, including archived options.
    } else {
      _categoryId = categories.any((item) => item.id == lastSelection.$1)
          ? lastSelection.$1
          : categories.firstOrNull?.id;
      _paymentMethodId = methods.any((item) => item.id == lastSelection.$2)
          ? lastSelection.$2
          : methods.firstOrNull?.id;
    }
    return _FormOptions(
      categories: categories,
      methods: methods,
      templates: templates,
      recentExpenses: recentExpenses,
    );
  }

  Widget _optionsStatus(bool failed) {
    if (!failed) return const Center(child: CircularProgressIndicator());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('입력 정보를 불러오지 못했어요.'),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _optionsFuture = _loadOptions();
                });
              },
              icon: const Icon(Icons.refresh),
              label: const Text('다시 시도'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = FutureBuilder<_FormOptions>(
      future: _optionsFuture,
      builder: (context, snapshot) {
        if (widget.onboarding) {
          if (snapshot.hasData) return _buildOnboardingForm(snapshot.data!);
          return SizedBox(
            height: snapshot.hasError ? 320 : 280,
            child: _optionsStatus(
              snapshot.hasError &&
                  snapshot.connectionState == ConnectionState.done,
            ),
          );
        }
        return snapshot.hasData
            ? _calculator(snapshot.data!)
            : _optionsStatus(
                snapshot.hasError &&
                    snapshot.connectionState == ConnectionState.done,
              );
      },
    );
    if (widget.onboarding) return SafeArea(top: false, child: content);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return PopScope<int>(
      canPop: !_saving && !_details,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !_saving && _details) _previous();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent),
        child: Scaffold(
          backgroundColor: dark ? _colors.surface : Colors.white,
          body: SafeArea(child: content),
        ),
      ),
    );
  }

  void _toggleOnboardingDetails() =>
      setState(() => _onboardingDetails = !_onboardingDetails);
  void _setOnboardingType(bool value) => setState(() => _isRefund = value);
  Future<void> _selectOnboardingOption(
    String label,
    int? selected,
    Map<int, String> choices,
    ValueChanged<int> apply,
  ) async {
    _dismissKeyboard();
    final id = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(label),
        children: [
          for (final choice in choices.entries)
            ListTile(
              title: Text(choice.value),
              trailing: choice.key == selected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, choice.key),
            ),
        ],
      ),
    );
    if (mounted && id != null) setState(() => apply(id));
  }

  void _applyTemplate(ExpenseTemplate template) {
    _dismissKeyboard();
    setState(() {
      _details = true;
      _expanded = null;
      _amountController.text = formatAmount(template.amount);
      _categoryId = template.categoryId;
      _paymentMethodId = template.paymentMethodId;
      _memoController.text = template.name;
    });
  }

  void _setRelativeDate(int dayOffset) {
    _dismissKeyboard();
    final now = DateTime.now();
    setState(() => _date = DateTime(now.year, now.month, now.day + dayOffset));
  }

  void _applyRecent(TransactionRecord record) {
    _dismissKeyboard();
    setState(() {
      _details = true;
      _expanded = null;
      _amountController.text = formatAmount(record.amount);
      _categoryId = record.categoryId;
      _paymentMethodId = record.paymentMethodId;
      _memoController.text = record.memo;
    });
  }

  Future<void> _pickDate() async {
    _dismissKeyboard();
    final now = DateTime.now();
    final earliest = DateTime(2000);
    final latest = DateTime(now.year, now.month, now.day + 365);
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: _date.isAfter(latest) ? _date : latest,
    );
    if (selected != null && mounted) {
      setState(() => _date = selected);
    }
  }

  Future<void> _pickRefundSource() async {
    _dismissKeyboard();
    final result = await showRefundSourcePickerSheet(
      context,
      repository: ref.read(financeRepositoryProvider),
      selected: _refundSource,
      excludeId: widget.record?.id,
    );
    if (!mounted || result == null) return;
    setState(() {
      _refundSource = result.expense;
      _refundedExpenseId = result.expense?.id;
    });
  }

  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onFieldFocusChanged() {
    if (!mounted) return;
    setState(() {});
    if (_memoFocus.hasFocus || _amountFocus.hasFocus) {
      _reveal(_memoFocus.hasFocus ? _memoSectionKey : _amountKey);
    }
  }

  @override
  void didChangeMetrics() {
    final inset = View.of(context).viewInsets.bottom;
    if (_keyboardInset > 0 && inset == 0) _dismissKeyboard();
    _keyboardInset = inset;
    if (inset > 0 && (_memoFocus.hasFocus || _amountFocus.hasFocus)) {
      _reveal(_memoFocus.hasFocus ? _memoSectionKey : _amountKey);
    }
  }

  void _reveal(GlobalKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(target, alignment: .1);
      }
    });
  }

  String _selectionSummary(_FormOptions options) {
    final category =
        options.categories
            .where((item) => item.id == _categoryId)
            .firstOrNull
            ?.name ??
        '카테고리 선택';
    final method =
        options.methods
            .where((item) => item.id == _paymentMethodId)
            .firstOrNull
            ?.name ??
        '결제수단 선택';
    return '$category · $method · $_dayLabel';
  }

  String get _dayLabel {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(_date.year, _date.month, _date.day);
    final day = date == today
        ? '오늘'
        : date == DateTime(today.year, today.month, today.day - 1)
        ? '어제'
        : formatShortDate(_date);
    return day;
  }

  Future<void> _selectType(bool refund) async {
    final record = widget.record;
    final blocked =
        refund &&
        record != null &&
        record.type == RecordType.expense &&
        await ref.read(financeRepositoryProvider).hasLinkedRefunds(record.id);
    if (!mounted || _saving) return;
    setState(() {
      _refundBlocked = blocked;
      _isRefund = refund && !blocked;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!widget.onboarding && _amount <= 0) {
      _previous();
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final error = widget.onboarding
        ? validateOnboardingSelection(_categoryId, _paymentMethodId)
        : validateTransactionCategory(_categoryId) ??
              validateTransactionPayment(_paymentMethodId);
    if (error != null) {
      setState(() => _onboardingDetails = true);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    final amount = parseAmount(_amountController.text)!;
    setState(() => _saving = true);
    try {
      final repository = ref.read(financeRepositoryProvider);
      final draft = TransactionDraft(
        type: _isRefund ? RecordType.refund : RecordType.expense,
        occurredAt: _date,
        amount: amount,
        categoryId: _categoryId,
        paymentMethodId: _paymentMethodId,
        memo: _memoController.text,
        refundedExpenseId: _isRefund ? _refundedExpenseId : null,
      );
      final int id;
      if (widget.record != null) {
        id = widget.record!.id;
        await repository.updateTransaction(id, draft);
      } else {
        id = await repository.addTransaction(draft);
      }
      if (mounted) {
        final onSaved = widget.onOnboardingSaved;
        if (onSaved != null) {
          onSaved(id);
        } else {
          widget.onAmountSaved?.call(amount);
          Navigator.pop(context, id);
        }
      }
    } on LinkedRefundsException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _isRefund = false;
        _refundBlocked = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: const Text('저장하지 못했어요. 다시 시도해 주세요.'),
              action: SnackBarAction(label: '다시 시도', onPressed: _save),
            ),
          );
      }
    }
  }
}

class _FormOptions {
  const _FormOptions({
    required this.categories,
    required this.methods,
    required this.templates,
    required this.recentExpenses,
  });

  final List<SpendingCategory> categories;
  final List<PaymentMethod> methods;
  final List<ExpenseTemplate> templates;
  final List<TransactionRecord> recentExpenses;
}
