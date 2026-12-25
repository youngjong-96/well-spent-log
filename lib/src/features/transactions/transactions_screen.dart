import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/category_icon_badge.dart';
import '../../shared/widgets/month_picker_sheet.dart';
import '../../shared/widgets/transaction_list_tile.dart';
import '../../shared/widgets/transaction_undo_flow.dart';
import '../calendar/calendar_screen.dart';
import '../transaction/transaction_form_sheet.dart';

enum _PeriodMode {
  month('월별'),
  customRange('직접 지정'),
  all('전체 기간');

  const _PeriodMode(this.title);
  final String title;
}

typedef DateRangePicker =
    Future<DateTimeRange?> Function(
      BuildContext context,
      DateTimeRange initial,
      DateTime first,
      DateTime last,
    );

Future<DateTimeRange?> _showRangePicker(
  BuildContext context,
  DateTimeRange initial,
  DateTime first,
  DateTime last,
) => showDateRangePicker(
  context: context,
  initialDateRange: initial,
  firstDate: first,
  lastDate: last,
  helpText: '기간 선택',
  saveText: '적용',
);

enum _TransactionsView { list, calendar }

enum _TransactionSort {
  dateDesc('날짜 최신 순'),
  dateAsc('날짜 오래된 순'),
  amountDesc('금액 높은 순'),
  amountAsc('금액 낮은 순');

  const _TransactionSort(this.label);
  final String label;
}

class TransactionsScreenController extends ChangeNotifier {
  DateTime? _month;
  String? _categoryName;
  String? _paymentMethod;
  int? _categoryId;

  int? get categoryId => _categoryId;

  void openCategory(int categoryId, {DateTime? month, String? categoryName}) {
    _month = month;
    _categoryId = categoryId;
    _categoryName = categoryName;
    _paymentMethod = null;
    notifyListeners();
  }

  void openPaymentMethod(DateTime month, String name) {
    _month = month;
    _categoryId = null;
    _categoryName = null;
    _paymentMethod = name;
    notifyListeners();
  }
}

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({
    required this.controller,
    this.now = DateTime.now,
    this.pickRange = _showRangePicker,
    super.key,
  });

  final TransactionsScreenController controller;
  final DateTime Function() now;
  final DateRangePicker pickRange;

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  late DateTime _month;
  _TransactionsView _view = _TransactionsView.list;
  String _query = '';
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  _PeriodMode _mode = _PeriodMode.month;
  DateTimeRange? _customRange;
  int? _categoryFilterId;
  String? _categoryFilterName;
  String? _categoryHex;
  String? _paymentFilter;
  _TransactionSort _sort = _TransactionSort.dateDesc;
  int _page = 0;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final now = widget.now();
    _month = DateTime(now.year, now.month);
    widget.controller.addListener(_handleOpenTransactions);
  }

  @override
  void didUpdateWidget(covariant TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleOpenTransactions);
      widget.controller.addListener(_handleOpenTransactions);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    widget.controller.removeListener(_handleOpenTransactions);
    super.dispose();
  }

  void _handleOpenTransactions() {
    final request = widget.controller;
    final month = request._month ?? widget.now();
    _updateFilters(() {
      _month = DateTime(month.year, month.month);
      _view = _TransactionsView.list;
      _resetSearch();
      _categoryFilterId = request.categoryId;
      _categoryFilterName = request._categoryName;
      _categoryHex = null;
      _paymentFilter = request._paymentMethod;
    });
  }

  void _resetSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    _query = '';
    _mode = _PeriodMode.month;
    _customRange = null;
  }

  void _updateQuery(String value) {
    final query = value.trim();
    _searchDebounce?.cancel();
    if (query.isEmpty) {
      setState(() {
        _query = '';
        _page = 0;
      });
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 250), () {
        setState(() {
          _query = query;
          _page = 0;
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '내역',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              SegmentedButton<_TransactionsView>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _TransactionsView.list,
                    icon: Icon(Icons.list_alt_outlined),
                    label: Text('목록'),
                  ),
                  ButtonSegment(
                    value: _TransactionsView.calendar,
                    icon: Icon(Icons.calendar_month_outlined),
                    label: Text('달력'),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (selection) {
                  setState(() => _view = selection.first);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _view == _TransactionsView.calendar
              ? CalendarScreen(
                  month: _month,
                  showTitle: false,
                  onMonthChanged: (month) => _month = month,
                )
              : _buildList(),
        ),
      ],
    );
  }

  Widget _buildList() {
    if (_mode != _PeriodMode.month) return _results(const []);
    return ref
        .watch(monthTransactionsProvider(_month))
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stackTrace) => Center(
            child: OutlinedButton.icon(
              onPressed: () =>
                  ref.invalidate(monthTransactionsProvider(_month)),
              icon: const Icon(Icons.refresh),
              label: const Text('내역 다시 불러오기'),
            ),
          ),
          data: _results,
        );
  }

  Widget _results(List<TransactionRecord> monthly) {
    final monthlyMode = _mode == _PeriodMode.month;
    final range = _customRange;
    final provider = switch (_mode) {
      _PeriodMode.customRange => rangeTransactionsProvider((
        start: DateUtils.dateOnly(range!.start),
        endExclusive: DateTime(
          range.end.year,
          range.end.month,
          range.end.day + 1,
        ),
        query: _query,
      )),
      _PeriodMode.all
          when _query.isNotEmpty ||
              _categoryFilterId != null ||
              _paymentFilter != null =>
        allPeriodTransactionSearchProvider(_query),
      _ => null,
    };
    final search = provider == null ? null : ref.watch(provider);
    final records = search?.value ?? monthly;
    final year = widget.now().year;
    final period = switch (_mode) {
      _PeriodMode.month => '월별',
      _PeriodMode.all => '전체 기간',
      _PeriodMode.customRange => formatTransactionRange(
        range!.start,
        range.end,
        currentYear: year,
      ),
    };
    final categories = <int, String>{
      ?_categoryFilterId: _categoryFilterName ?? '선택한 카테고리',
      for (final record in records)
        if (record.categoryId != null && record.categoryName != null)
          record.categoryId!: record.categoryName!,
    };
    final colors = <int, String?>{
      ?_categoryFilterId: _categoryHex,
      for (final record in records)
        if (record.categoryId != null)
          record.categoryId!: record.categoryColorHex,
    };
    _categoryFilterName = categories[_categoryFilterId];
    _categoryHex = colors[_categoryFilterId];
    final paymentNames = {
      ?_paymentFilter,
      for (final record in records)
        if (_paymentName(record).isNotEmpty) _paymentName(record),
    }.toList()..sort();
    final normalizedQuery = _query.toLowerCase();
    final digits = normalizedQuery.replaceAll(',', '');
    final matchAmount = monthlyMode && RegExp(r'^[0-9]+$').hasMatch(digits);
    final filtered = records.where((record) {
      final matchesQuery =
          !monthlyMode ||
          normalizedQuery.isEmpty ||
          record.memo.toLowerCase().contains(normalizedQuery) ||
          (record.categoryName ?? '').toLowerCase().contains(normalizedQuery) ||
          _paymentName(record).toLowerCase().contains(normalizedQuery) ||
          (matchAmount && record.amount.toString().contains(digits));
      return matchesQuery &&
          (_categoryFilterId == null ||
              record.categoryId == _categoryFilterId) &&
          (_paymentFilter == null || _paymentName(record) == _paymentFilter);
    }).toList()..sort((a, b) => _compareTransactions(a, b, _sort));
    final pageCount = (filtered.length / 10).ceil();
    _page = _page.clamp(0, pageCount == 0 ? 0 : pageCount - 1);
    final pageRecords = filtered.skip(_page * 10).take(10).toList();
    final searching = _query.isNotEmpty;
    final prefix = monthlyMode ? formatMonth(_month) : period;
    final chips = <Widget>[
      if (!monthlyMode) _chip(period, () => _selectMonth(_month)),
      if (_categoryFilterName != null)
        _chip(
          _categoryFilterName!,
          () => _updateFilters(() {
            _categoryFilterId = null;
            _categoryFilterName = null;
            _categoryHex = null;
          }),
        ),
      if (_paymentFilter != null)
        _chip(
          _paymentFilter!,
          () => _updateFilters(() => _paymentFilter = null),
        ),
      if (_sort != _TransactionSort.dateDesc)
        _chip(
          _sort.label,
          () => _updateFilters(() => _sort = _TransactionSort.dateDesc),
        ),
    ];
    final summary =
        '$prefix · ${searching || chips.isNotEmpty ? '검색 결과' : '내역'} ${filtered.length}건 · 지출 ${formatWon(netExpenseTotal(filtered))}';
    final scheme = Theme.of(context).colorScheme;

    return CustomScrollView(
      controller: _scrollController,
      key: ValueKey('transactions-${_month.year}-${_month.month}'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          sliver: SliverToBoxAdapter(
            child: monthlyMode
                ? _PeriodNavigator(
                    onSelected: _selectMonth,
                    month: _month,
                    onPrevious: () => _moveMonth(-1),
                    onNext: () => _moveMonth(1),
                  )
                : Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_mode == _PeriodMode.all) ...[
                        const Text('전체 기간 검색 중'),
                        TextButton(
                          onPressed: _pickMonth,
                          child: const Text('연·월 선택'),
                        ),
                      ] else ...[
                        Text(
                          formatTransactionRange(
                            range!.start,
                            range.end,
                            currentYear: year,
                            long: true,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: _pickRange,
                          child: const Text('기간 변경'),
                        ),
                        TextButton(
                          onPressed: () => _selectMonth(_month),
                          child: const Text('월별로'),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        SliverPadding(
          key: const ValueKey('transaction-list-controls'),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: _ListControls(
              key: ValueKey(_month),
              searchController: _searchController,
              chips: chips,
              onQueryChanged: _updateQuery,
              onFilter: () => _showFilters(categories, colors, paymentNames),
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: Column(children: [SizedBox(height: 12), Divider(height: 1)]),
        ),
        if (search?.isLoading == true)
          const SliverToBoxAdapter(
            child: Center(child: CircularProgressIndicator()),
          )
        else if (search?.hasError == true)
          SliverToBoxAdapter(
            child: Center(
              child: OutlinedButton.icon(
                onPressed: () => ref.invalidate(provider!),
                icon: const Icon(Icons.refresh),
                label: const Text('검색 결과 다시 불러오기'),
              ),
            ),
          )
        else if (_mode == _PeriodMode.all && provider == null)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('검색어를 입력하거나 카테고리·결제수단을 선택해 주세요'),
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Semantics(
                label: summary,
                excludeSemantics: true,
                child: Text(
                  summary,
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          if (pageRecords.isEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(searching ? '검색 결과가 없어요' : '조건에 맞는 지출 내역이 없어요.'),
                    if (searching && monthlyMode)
                      const Text('기간을 ‘전체 기간’으로 바꿔서 찾아보세요.'),
                  ],
                ),
              ),
            )
          else
            SliverList.separated(
              itemCount: pageRecords.length,
              separatorBuilder: (context, index) =>
                  const Divider(height: 1, indent: 72),
              itemBuilder: (context, index) {
                final record = pageRecords[index];
                final tile = TransactionListTile(
                  record: record,
                  onEdit: () => TransactionFormSheet.edit(context, record),
                  onDelete: () => _confirmDelete(record),
                );
                if (monthlyMode) return tile;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        '${formatMonth(record.occurredAt)} ${record.occurredAt.day}일',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    tile,
                  ],
                );
              },
            ),
          if (pageCount > 0)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: _page > 0
                          ? () => _changePage(_page - 1)
                          : null,
                      icon: const Icon(Icons.chevron_left),
                      label: const Text('이전'),
                    ),
                    Text('${_page + 1} / $pageCount 페이지'),
                    TextButton.icon(
                      onPressed: _page + 1 < pageCount
                          ? () => _changePage(_page + 1)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                      label: const Text('다음'),
                    ),
                  ],
                ),
              ),
            ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(
            height: 120 + MediaQuery.viewInsetsOf(context).bottom,
          ),
        ),
      ],
    );
  }

  Widget _chip(String label, VoidCallback remove) => InputChip(
    label: Text(label),
    deleteIcon: const Icon(Icons.close, size: 18),
    onDeleted: remove,
    deleteButtonTooltipMessage: '$label 해제',
  );

  Future<void> _showFilters(
    Map<int, String> categories,
    Map<int, String?> colors,
    List<String> payments,
  ) async {
    var mode = _mode;
    var month = _month;
    var range = _customRange;
    var category = _categoryFilterId;
    var selectedName = _categoryFilterName;
    var selectedColor = _categoryHex;
    var payment = _paymentFilter;
    var sort = _sort;

    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final title = Theme.of(context).textTheme.titleMedium;
          Future<void> changeRange() async {
            final picked = await _requestRange(context, month, range);
            if (context.mounted && picked != null) {
              update(() {
                range = picked;
                mode = _PeriodMode.customRange;
              });
            }
          }

          Widget section(String label, List<Widget> choices) => Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: title),
                const SizedBox(height: 4),
                Wrap(spacing: 8, children: choices),
              ],
            ),
          );
          Widget choice(
            String label,
            bool selected,
            VoidCallback select, {
            Widget? avatar,
          }) => ChoiceChip(
            label: Text(label),
            avatar: avatar,
            selected: selected,
            showCheckmark: avatar == null,
            onSelected: (_) => select(),
          );
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('필터', style: Theme.of(context).textTheme.titleLarge),
                      TextButton(
                        onPressed: () => update(() {
                          final now = widget.now();
                          month = DateTime(now.year, now.month);
                          mode = _PeriodMode.month;
                          range = null;
                          category = null;
                          payment = null;
                          sort = _TransactionSort.dateDesc;
                        }),
                        child: const Text('초기화'),
                      ),
                    ],
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          section('기간', [
                            for (final option in _PeriodMode.values)
                              choice(option.title, mode == option, () {
                                if (option == _PeriodMode.customRange &&
                                    range == null) {
                                  changeRange();
                                } else {
                                  update(() => mode = option);
                                }
                              }),
                          ]),
                          if (mode != _PeriodMode.all)
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  mode == _PeriodMode.month
                                      ? formatMonth(month)
                                      : formatTransactionRange(
                                          range!.start,
                                          range!.end,
                                          currentYear: widget.now().year,
                                          long: true,
                                        ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    if (mode == _PeriodMode.customRange) {
                                      return changeRange();
                                    }
                                    final picked = await showMonthPickerSheet(
                                      context,
                                      initial: month,
                                    );
                                    if (context.mounted && picked != null) {
                                      update(() => month = picked);
                                    }
                                  },
                                  child: const Text('변경'),
                                ),
                              ],
                            ),
                          Consumer(
                            builder: (context, ref, _) {
                              final all = mode == _PeriodMode.all;
                              final active = all
                                  ? ref.watch(categoriesProvider).value
                                  : null;
                              final options = <int, String>{
                                if (!all) ...categories,
                                if (active != null)
                                  for (final item in active) item.id: item.name,
                                ?category: selectedName ?? '선택한 카테고리',
                              };
                              final optionColors = <int, String?>{
                                if (!all) ...colors,
                                if (active != null)
                                  for (final item in active)
                                    item.id: item.colorHex,
                                ?category: selectedColor,
                              };
                              final methods = <String>{
                                if (!all)
                                  ...payments
                                else
                                  ...?ref
                                      .watch(paymentMethodsProvider)
                                      .value
                                      ?.map((item) => item.name),
                                ?payment,
                              };
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  section('카테고리', [
                                    choice(
                                      '전체',
                                      category == null,
                                      () => update(() => category = null),
                                    ),
                                    for (final entry in options.entries)
                                      choice(
                                        entry.value,
                                        category == entry.key,
                                        () => update(() {
                                          category = entry.key;
                                          selectedName = entry.value;
                                          selectedColor =
                                              optionColors[entry.key];
                                        }),
                                        avatar: CategoryIconBadge(
                                          name: entry.value,
                                          colorHex: optionColors[entry.key],
                                          size: 24,
                                          radius: 8,
                                        ),
                                      ),
                                  ]),
                                  section('결제수단', [
                                    choice(
                                      '전체',
                                      payment == null,
                                      () => update(() => payment = null),
                                    ),
                                    for (final name in methods)
                                      choice(
                                        name,
                                        payment == name,
                                        () => update(() => payment = name),
                                      ),
                                  ]),
                                ],
                              );
                            },
                          ),
                          section('정렬', [
                            for (final option in _TransactionSort.values)
                              choice(
                                option.label,
                                sort == option,
                                () => update(() => sort = option),
                              ),
                          ]),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('적용하기'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && apply == true) {
      _updateFilters(() {
        _mode = mode;
        _month = month;
        _customRange = range;
        _categoryFilterId = category;
        _categoryFilterName = category == null ? null : selectedName;
        _categoryHex = category == null ? null : selectedColor;
        _paymentFilter = payment;
        _sort = sort;
      });
    }
  }

  Future<void> _pickMonth() async {
    final month = await showMonthPickerSheet(context, initial: _month);
    if (mounted && month != null) _selectMonth(month);
  }

  Future<DateTimeRange?> _requestRange(
    BuildContext context,
    DateTime month,
    DateTimeRange? range,
  ) {
    final first = DateTime(2000);
    final last = DateTime(widget.now().year + 5, 12, 31);
    DateTime clip(DateTime date) => date.isBefore(first)
        ? first
        : date.isAfter(last)
        ? last
        : date;
    final initial =
        range ??
        DateTimeRange(
          start: clip(month),
          end: clip(DateTime(month.year, month.month + 1, 0)),
        );
    return widget.pickRange(context, initial, first, last);
  }

  Future<void> _pickRange() async {
    final range = await _requestRange(context, _month, _customRange);
    if (mounted && range != null) {
      _setPeriod(_PeriodMode.customRange, range: range);
    }
  }

  void _moveMonth(int offset) =>
      _selectMonth(DateTime(_month.year, _month.month + offset));

  void _selectMonth(DateTime month) =>
      _setPeriod(_PeriodMode.month, month: month);

  void _setPeriod(_PeriodMode mode, {DateTime? month, DateTimeRange? range}) {
    _updateFilters(() {
      _month = month ?? _month;
      _mode = mode;
      _customRange = range;
    });
  }

  void _updateFilters(VoidCallback change) {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _searchDebounce?.cancel();
    setState(() {
      _query = _searchController.text.trim();
      change();
      _page = 0;
    });
  }

  void _changePage(int page) {
    setState(() => _page = page);
    _scrollController.jumpTo(0);
  }

  Future<void> _confirmDelete(TransactionRecord record) {
    final repository = ref.read(financeRepositoryProvider);
    return confirmTransactionDeletion(
      context: context,
      delete: () => repository.softDeleteTransaction(record.id),
      restore: () => repository.restoreTransaction(record.id),
    );
  }
}

class _PeriodNavigator extends StatelessWidget {
  const _PeriodNavigator({
    required this.month,
    required this.onSelected,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: '이전 달',
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left),
        ),
        Flexible(
          child: MonthPickerButton(month: month, onSelected: onSelected),
        ),
        IconButton(
          tooltip: '다음 달',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}

class _ListControls extends StatelessWidget {
  const _ListControls({
    required this.searchController,
    required this.chips,
    required this.onQueryChanged,
    required this.onFilter,
    super.key,
  });

  final TextEditingController searchController;
  final List<Widget> chips;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) {
    final filterLabel = chips.isEmpty ? '필터' : '필터, ${chips.length}개 적용 중';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: searchController,
                  onChanged: onQueryChanged,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: '지출 검색',
                    hintText: '메모, 카테고리, 결제수단, 금액',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: filterLabel,
                excludeFromSemantics: true,
                child: Semantics(
                  label: filterLabel,
                  child: IconButton(
                    onPressed: onFilter,
                    icon: chips.isEmpty
                        ? const Icon(Icons.tune)
                        : Badge(
                            label: ExcludeSemantics(
                              child: Text('${chips.length}'),
                            ),
                            child: const Icon(Icons.tune),
                          ),
                  ),
                ),
              ),
            ],
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: chips),
          ],
        ],
      ),
    );
  }
}

String _paymentName(TransactionRecord record) {
  return record.paymentMethodName ?? '';
}

int _compareTransactions(
  TransactionRecord a,
  TransactionRecord b,
  _TransactionSort sort,
) {
  int compareAmount(bool descending) {
    final amount = descending
        ? b.amount.compareTo(a.amount)
        : a.amount.compareTo(b.amount);
    return amount != 0 ? amount : b.occurredAt.compareTo(a.occurredAt);
  }

  int compareDate(bool descending) {
    final date = descending
        ? b.occurredAt.compareTo(a.occurredAt)
        : a.occurredAt.compareTo(b.occurredAt);
    return date != 0 ? date : b.amount.compareTo(a.amount);
  }

  return switch (sort) {
    _TransactionSort.amountDesc => compareAmount(true),
    _TransactionSort.amountAsc => compareAmount(false),
    _TransactionSort.dateDesc => compareDate(true),
    _TransactionSort.dateAsc => compareDate(false),
  };
}
