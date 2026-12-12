import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/month_picker_sheet.dart';
import '../../shared/widgets/transaction_list_tile.dart';
import '../../shared/widgets/transaction_undo_flow.dart';
import '../calendar/calendar_screen.dart';
import '../transaction/transaction_form_sheet.dart';

enum _PeriodMode {
  month('월별 보기', '연·월을 골라서 볼 수 있어요'),
  customRange('직접 기간 지정', '시작일과 종료일을 골라요'),
  all('전체 기간', '모든 사용 기간에서 찾아요');

  const _PeriodMode(this.title, this.subtitle);
  final String title;
  final String subtitle;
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

enum _TransactionSort { amountDesc, amountAsc, dateDesc, dateAsc }

class TransactionsScreenController extends ChangeNotifier {
  int? _categoryId;

  int? get categoryId => _categoryId;

  void openCategory(int categoryId) {
    _categoryId = categoryId;
    notifyListeners();
  }
}

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({
    required this.controller,
    this.pickRange = _showRangePicker,
    super.key,
  });

  final TransactionsScreenController controller;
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
  String? _paymentFilter;
  _TransactionSort _sort = _TransactionSort.dateDesc;
  int _page = 0;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    widget.controller.addListener(_handleOpenCategory);
  }

  @override
  void didUpdateWidget(covariant TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleOpenCategory);
      widget.controller.addListener(_handleOpenCategory);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    widget.controller.removeListener(_handleOpenCategory);
    super.dispose();
  }

  void _handleOpenCategory() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _view = _TransactionsView.list;
      _resetSearch();
      _categoryFilterId = widget.controller.categoryId;
      _categoryFilterName = null;
      _paymentFilter = null;
      _page = 0;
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
      _PeriodMode.all when _query.isNotEmpty =>
        allPeriodTransactionSearchProvider(_query),
      _ => null,
    };
    final search = provider == null ? null : ref.watch(provider);
    final records = search?.value ?? monthly;
    final year = DateTime.now().year;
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
      if (!monthlyMode &&
          _categoryFilterId != null &&
          _categoryFilterName != null)
        _categoryFilterId!: _categoryFilterName!,
      for (final record in records)
        if (record.categoryId != null && record.categoryName != null)
          record.categoryId!: record.categoryName!,
    };
    _categoryFilterName ??= categories[_categoryFilterId];
    final paymentNames = {
      if (!monthlyMode && _paymentFilter != null) _paymentFilter!,
      for (final record in records)
        if (_paymentName(record).isNotEmpty) _paymentName(record),
    }.toList()..sort();
    final effectiveCategory = categories.containsKey(_categoryFilterId)
        ? _categoryFilterId
        : null;
    final effectivePayment = paymentNames.contains(_paymentFilter)
        ? _paymentFilter
        : null;
    final normalizedQuery = _query.toLowerCase();
    final filtered = records.where((record) {
      final matchesQuery =
          !monthlyMode ||
          normalizedQuery.isEmpty ||
          record.memo.toLowerCase().contains(normalizedQuery) ||
          (record.categoryName ?? '').toLowerCase().contains(normalizedQuery) ||
          _paymentName(record).toLowerCase().contains(normalizedQuery);
      return matchesQuery &&
          (effectiveCategory == null ||
              record.categoryId == effectiveCategory) &&
          (effectivePayment == null ||
              _paymentName(record) == effectivePayment);
    }).toList()..sort((a, b) => _compareTransactions(a, b, _sort));
    final pageCount = (filtered.length / 10).ceil();
    _page = _page.clamp(0, pageCount == 0 ? 0 : pageCount - 1);
    final pageRecords = filtered.skip(_page * 10).take(10).toList();
    final searching = _query.isNotEmpty;
    final prefix = monthlyMode ? formatMonth(_month) : period;
    final summary = searching || _mode == _PeriodMode.customRange
        ? '$prefix · ${searching ? '검색 결과' : '내역'} ${filtered.length}건 · 지출 ${formatWon(netExpenseTotal(filtered))}'
        : '검색 결과 ${filtered.length}건 · 월 전체 ${records.length}건';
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
              period: period,
              highlighted: !monthlyMode,
              categories: categories,
              categoryFilterId: effectiveCategory,
              paymentNames: paymentNames,
              paymentFilter: effectivePayment,
              sort: _sort,
              onQueryChanged: _updateQuery,
              onScopeChanged: _choosePeriod,
              onCategoryChanged: (value) {
                setState(() {
                  _categoryFilterId = value;
                  _categoryFilterName = categories[value];
                  _page = 0;
                });
              },
              onPaymentChanged: (value) {
                setState(() {
                  _paymentFilter = value;
                  _page = 0;
                });
              },
              onSortChanged: (value) {
                setState(() {
                  _sort = value;
                  _page = 0;
                });
              },
            ),
          ),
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
        else if (_mode == _PeriodMode.all && !searching)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('검색어를 입력해 주세요'),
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
                  ).textTheme.bodySmall?.copyWith(color: scheme.onSurface),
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
          child: SizedBox(height: 120 + MediaQuery.viewInsetsOf(context).bottom),
        ),
      ],
    );
  }

  Future<void> _choosePeriod() async {
    final choice = await showModalBottomSheet<_PeriodMode>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final mode in _PeriodMode.values)
                Semantics(
                  selected: mode == _mode,
                  child: ListTile(
                    title: Text(mode.title),
                    subtitle: Text(mode.subtitle),
                    trailing: mode == _mode ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(context, mode),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _PeriodMode.customRange) {
      await _pickRange();
    } else if (choice == _PeriodMode.month && _mode == choice) {
      await _pickMonth();
    } else {
      _setPeriod(choice);
    }
  }

  Future<void> _pickMonth() async {
    final month = await showMonthPickerSheet(context, initial: _month);
    if (mounted && month != null) _selectMonth(month);
  }

  Future<void> _pickRange() async {
    final first = DateTime(2000);
    final last = DateTime(DateTime.now().year + 5, 12, 31);
    DateTime clip(DateTime date) => date.isBefore(first)
        ? first
        : date.isAfter(last)
        ? last
        : date;
    final initial =
        _customRange ??
        DateTimeRange(
          start: clip(_month),
          end: clip(DateTime(_month.year, _month.month + 1, 0)),
        );
    final range = await widget.pickRange(context, initial, first, last);
    if (mounted && range != null) {
      _setPeriod(_PeriodMode.customRange, range: range);
    }
  }

  void _moveMonth(int offset) =>
      _selectMonth(DateTime(_month.year, _month.month + offset));

  void _selectMonth(DateTime month) =>
      _setPeriod(_PeriodMode.month, month: month);

  void _setPeriod(_PeriodMode mode, {DateTime? month, DateTimeRange? range}) {
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _searchDebounce?.cancel();
    setState(() {
      _query = _searchController.text.trim();
      _month = month ?? _month;
      _mode = mode;
      _customRange = range;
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
    required this.period,
    required this.highlighted,
    required this.categories,
    required this.categoryFilterId,
    required this.paymentNames,
    required this.paymentFilter,
    required this.sort,
    required this.onQueryChanged,
    required this.onScopeChanged,
    required this.onCategoryChanged,
    required this.onPaymentChanged,
    required this.onSortChanged,
    super.key,
  });

  final TextEditingController searchController;
  final String period;
  final bool highlighted;
  final Map<int, String> categories;
  final int? categoryFilterId;
  final List<String> paymentNames;
  final String? paymentFilter;
  final _TransactionSort sort;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onScopeChanged;
  final ValueChanged<int?> onCategoryChanged;
  final ValueChanged<String?> onPaymentChanged;
  final ValueChanged<_TransactionSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextFormField(
          controller: searchController,
          onChanged: onQueryChanged,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: '지출 검색',
            hintText: '메모, 카테고리, 결제수단',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            backgroundColor: highlighted
                ? Theme.of(context).colorScheme.secondaryContainer
                : null,
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    '기간: $period',
                    semanticsLabel: '기간 선택, 현재 $period',
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
            onPressed: onScopeChanged,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int?>(
                key: ValueKey(categoryFilterId),
                initialValue: categoryFilterId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '카테고리'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('전체')),
                  for (final entry in categories.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: onCategoryChanged,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String?>(
                key: ValueKey(paymentFilter),
                initialValue: paymentFilter,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '결제수단'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('전체')),
                  for (final name in paymentNames)
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: onPaymentChanged,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<_TransactionSort>(
          initialValue: sort,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '정렬'),
          items: const [
            DropdownMenuItem(
              value: _TransactionSort.dateDesc,
              child: Text('날짜 최신 순'),
            ),
            DropdownMenuItem(
              value: _TransactionSort.dateAsc,
              child: Text('날짜 오래된 순'),
            ),
            DropdownMenuItem(
              value: _TransactionSort.amountDesc,
              child: Text('금액 높은 순'),
            ),
            DropdownMenuItem(
              value: _TransactionSort.amountAsc,
              child: Text('금액 낮은 순'),
            ),
          ],
          onChanged: (value) {
            if (value != null) onSortChanged(value);
          },
        ),
      ],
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
