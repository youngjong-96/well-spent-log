import 'dart:async';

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
    this.onboarding = false,
    this.onOnboardingSaved,
    this.onOnboardingClose,
    super.key,
  });

  final TransactionRecord? record;
  final bool onboarding;
  final ValueChanged<int>? onOnboardingSaved;
  final VoidCallback? onOnboardingClose;

  static Future<int?> edit(
    BuildContext context,
    TransactionRecord record,
  ) async {
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final container = ProviderScope.containerOf(context, listen: false);
    final transactionId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => TransactionFormSheet(record: record),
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
  final _categoryFocus = FocusNode();
  final _paymentFocus = FocusNode();
  final _refundFocus = FocusNode();
  final _dateFocus = FocusNode();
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
  final _reviewKey = GlobalKey();
  bool _reviewing = false;
  Timer? _metricsTimer;
  Timer? _focusTimer;
  Animation<double>? _opening;
  bool _focusScheduled = false;
  bool _fieldFocused = false;
  double _keyboardInset = 0;
  bool get _editingMemo => _memoFocus.hasFocus;
  bool _onboardingDetails = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    for (final node in [
      _amountFocus,
      _categoryFocus,
      _paymentFocus,
      _refundFocus,
      _dateFocus,
      _memoFocus,
    ]) {
      node.addListener(_onFieldFocusChanged);
    }
    final record = widget.record;
    if (record != null) {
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
    _metricsTimer?.cancel();
    _focusTimer?.cancel();
    _opening?.removeStatusListener(_onOpeningStatus);
    for (final node in [
      _amountFocus,
      _categoryFocus,
      _paymentFocus,
      _refundFocus,
      _dateFocus,
      _memoFocus,
    ]) {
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

  void _scheduleAmountFocus() {
    if (_focusScheduled) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null) {
        _focusTimer = Timer(const Duration(milliseconds: 350), _focusAmount);
      } else if (animation.isCompleted) {
        _focusAmount();
      } else if (animation.status == AnimationStatus.forward) {
        _opening = animation..addStatusListener(_onOpeningStatus);
      }
    });
  }

  void _onOpeningStatus(AnimationStatus status) {
    _opening?.removeStatusListener(_onOpeningStatus);
    _opening = null;
    if (status == AnimationStatus.completed) _focusAmount();
  }

  void _focusAmount() {
    if (!mounted ||
        _fieldFocused ||
        _reviewing ||
        _amountFocus.hasFocus ||
        _amountKey.currentContext == null ||
        ModalRoute.of(context)?.isCurrent == false ||
        FocusScope.of(context).focusedChild != null) {
      return;
    }
    _amountFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: widget.onboarding
              ? 0
              : MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FutureBuilder<_FormOptions>(
          future: _optionsFuture,
          builder: (context, snapshot) {
            if (widget.onboarding) {
              if (snapshot.hasData) return _buildOnboardingForm(snapshot.data!);
              return SizedBox(
                height: snapshot.hasError ? 320 : 280,
                child: _optionsStatus(snapshot.hasError),
              );
            }
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.92,
              maxChildSize: 0.96,
              minChildSize: 0.6,
              builder: (context, scrollController) {
                if (!snapshot.hasData) {
                  return CustomScrollView(
                    controller: scrollController,
                    slivers: [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _optionsStatus(
                          snapshot.hasError &&
                              snapshot.connectionState == ConnectionState.done,
                        ),
                      ),
                    ],
                  );
                }
                final options = snapshot.data!;
                _scheduleAmountFocus();
                final form = Form(
                  key: _formKey,
                  child: Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      widget.record != null ? '지출 수정' : '지출 추가',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.headlineMedium,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '닫기',
                                    onPressed: () => Navigator.pop(context),
                                    icon: const Icon(Icons.close),
                                  ),
                                ],
                              ),
                              if (widget.record == null &&
                                  (options.templates.isNotEmpty ||
                                      options.recentExpenses.isNotEmpty)) ...[
                                const SizedBox(height: 12),
                                _QuickLoadSection(
                                  options: options,
                                  applyTemplate: _applyTemplate,
                                  applyRecent: _applyRecent,
                                ),
                              ],
                              const SizedBox(height: 20),
                              _AmountField(
                                amountKey: _amountKey,
                                amountController: _amountController,
                                amountFocus: _amountFocus,
                                focusMemo: _focusMemo,
                                dismissKeyboard: _dismissKeyboard,
                              ),
                              const SizedBox(height: 12),
                              _MemoSection(
                                memoSectionKey: _memoSectionKey,
                                memoController: _memoController,
                                memoFocus: _memoFocus,
                                dismissKeyboard: _dismissKeyboard,
                                addAmount: _addAmount,
                                editingMemo: _editingMemo,
                                showReview: _showReview,
                                summary: _editingMemo
                                    ? _selectionSummary(options)
                                    : null,
                              ),
                              const SizedBox(height: 16),
                              SizedBox(key: _reviewKey),
                              _TransactionTypeSection(
                                isRefund: _isRefund,
                                refundBlocked: _refundBlocked,
                                selectType: _selectType,
                              ),
                              const SizedBox(height: 16),
                              _PaymentAndCategoryFields(
                                options: options,
                                categoryFocus: _categoryFocus,
                                paymentFocus: _paymentFocus,
                                categoryId: _categoryId,
                                paymentMethodId: _paymentMethodId,
                                dismissKeyboard: _dismissKeyboard,
                                onCategory: (value) =>
                                    setState(() => _categoryId = value),
                                onPayment: (value) =>
                                    setState(() => _paymentMethodId = value),
                              ),
                              if (_isRefund) ...[
                                const SizedBox(height: 12),
                                _RefundLink(
                                  refundFocus: _refundFocus,
                                  pickRefundSource: _pickRefundSource,
                                  refundSource: _refundSource,
                                ),
                              ],
                              const SizedBox(height: 12),
                              _DateSection(
                                dateFocus: _dateFocus,
                                date: _date,
                                pickDate: _pickDate,
                                setRelativeDate: _setRelativeDate,
                              ),
                              const SizedBox(height: 12),
                              if (_isRefund)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 12),
                                  child: Text(
                                    '입력한 금액만큼 지출이 줄고 남은 예산이 늘어납니다.',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      _FormActions(
                        reviewing: _reviewing,
                        saving: _saving,
                        editingMemo: _editingMemo,
                        showReview: _showReview,
                        focusMemo: _focusMemo,
                        onSave: _save,
                      ),
                    ],
                  ),
                );
                return form;
              },
            );
          },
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
      _amountController.text = formatAmount(template.amount);
      _categoryId = template.categoryId;
      _paymentMethodId = template.paymentMethodId;
      _memoController.text = template.name;
    });
  }

  void _addAmount(int amount) {
    final current = parseAmount(_amountController.text) ?? 0;
    final total = current + amount;
    if (total < current) return;
    _amountController.text = formatAmount(total);
    _amountController.selection = TextSelection.collapsed(
      offset: _amountController.text.length,
    );
  }

  void _setRelativeDate(int dayOffset) {
    _dismissKeyboard();
    final now = DateTime.now();
    setState(() => _date = DateTime(now.year, now.month, now.day + dayOffset));
  }

  void _applyRecent(TransactionRecord record) {
    _dismissKeyboard();
    setState(() {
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
    if (mounted) setState(() => _reviewing = true);
  }

  void _onFieldFocusChanged() {
    if (!mounted) return;
    _fieldFocused = true;
    if (_amountFocus.hasFocus || _memoFocus.hasFocus) {
      setState(() => _reviewing = false);
      _revealEditingField();
    } else {
      setState(() {});
    }
  }

  @override
  void didChangeMetrics() {
    final inset = View.of(context).viewInsets.bottom;
    if (_keyboardInset > 0 && inset == 0 && !_reviewing) {
      _dismissKeyboard();
      setState(() => _reviewing = true);
    }
    _keyboardInset = inset;
    if (widget.onboarding) {
      _revealCurrentField();
      return;
    }
    _metricsTimer?.cancel();
    _metricsTimer = Timer(const Duration(milliseconds: 90), () {
      if (!mounted) return;
      _revealCurrentField(animate: false);
      WidgetsBinding.instance.scheduleFrame();
    });
  }

  void _revealCurrentField({bool animate = true}) {
    if (_reviewing) {
      _reveal(_reviewKey, animate: animate);
    } else {
      _revealEditingField(animate: animate);
    }
  }

  void _revealEditingField({bool animate = true}) {
    if (_reviewing) return;
    _reveal(_editingMemo ? _memoSectionKey : _amountKey, animate: animate);
  }

  void _reveal(GlobalKey key, {bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A focus change or keyboard dismissal can supersede a queued scroll.
      if ((key == _reviewKey) != _reviewing) return;
      final target = key.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.05,
        duration: animate ? const Duration(milliseconds: 200) : Duration.zero,
        curve: Curves.easeOut,
      );
    });
  }

  void _focusMemo() {
    _memoFocus.requestFocus();
    _reveal(_memoSectionKey);
  }

  void _showReview() {
    _dismissKeyboard();
    setState(() => _reviewing = true);
    _reveal(_reviewKey);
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
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(_date.year, _date.month, _date.day);
    final day = date == today
        ? '오늘'
        : date == DateTime(today.year, today.month, today.day - 1)
        ? '어제'
        : formatShortDate(_date);
    return '$category · $method · $day';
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
    if (_saving || !_formKey.currentState!.validate()) {
      return;
    }
    final error = widget.onboarding
        ? validateOnboardingSelection(_categoryId, _paymentMethodId)
        : null;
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
