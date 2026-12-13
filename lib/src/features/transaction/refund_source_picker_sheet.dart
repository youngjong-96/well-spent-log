import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/repositories/finance_repository.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/category_icon_badge.dart';

String _title(TransactionRecord item) =>
    item.memo.trim().isEmpty ? item.categoryName ?? '미분류' : item.memo.trim();

String refundSourceLabel(TransactionRecord item) =>
    '${formatShortDate(item.occurredAt)} · ${_title(item)} · ${formatWon(item.amount)}';

/// A null expense clears the link. Dismissing the route returns no pick.
class RefundSourcePick {
  const RefundSourcePick(this.expense);
  final TransactionRecord? expense;
}

Future<RefundSourcePick?> showRefundSourcePickerSheet(
  BuildContext context, {
  required FinanceRepository repository,
  TransactionRecord? selected,
  int? excludeId,
}) => showModalBottomSheet<RefundSourcePick>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: FractionallySizedBox(
      heightFactor: .9,
      child: _Picker(repository, selected, excludeId),
    ),
  ),
);

class _Picker extends StatefulWidget {
  const _Picker(this.repository, this.selected, this.excludeId);
  final FinanceRepository repository;
  final TransactionRecord? selected;
  final int? excludeId;

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  final _controller = TextEditingController();
  Timer? _timer;
  String _query = '';
  late Future<List<TransactionRecord>> _results = _load('');

  Future<List<TransactionRecord>> _load(String query) async {
    final rows = await widget.repository.listRefundSourceExpenses(query: query);
    final selected = widget.selected;
    // Pin an existing link outside the date window, but keep searches exact.
    final pin = query.isEmpty && selected != null && !selected.isDeleted;
    return [
      if (pin) selected,
      for (final row in rows)
        if (row.id != widget.excludeId && (!pin || row.id != selected.id)) row,
    ];
  }

  void _search(String value) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 250), () {
      setState(() {
        _query = value.trim();
        _results = _load(_query);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: FutureBuilder<List<TransactionRecord>>(
        future: _results,
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <TransactionRecord>[];
          return ListView.builder(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 2 + (items.isEmpty ? 1 : items.length),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('원 지출 연결', style: theme.textTheme.titleLarge),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _controller,
                      onChanged: _search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: '메모, 카테고리, 금액으로 찾기',
                        hintMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '최근 3개월 지출을 보여드려요. 검색하면 이전 지출도 찾을 수 있어요.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                );
              }
              if (index == 1) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link_off),
                  title: const Text('연결 안 함'),
                  trailing: widget.selected == null
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () =>
                      Navigator.pop(context, const RefundSourcePick(null)),
                );
              }
              if (items.isEmpty) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                return Center(
                  child: Text(
                    snapshot.hasError
                        ? '지출을 불러오지 못했어요'
                        : _query.isEmpty
                        ? '최근 3개월 지출이 없어요'
                        : '검색 결과가 없어요',
                  ),
                );
              }
              final item = items[index - 2];
              final selected = item.id == widget.selected?.id;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CategoryIconBadge(
                  name: item.categoryName,
                  colorHex: item.categoryColorHex,
                ),
                title: Text(
                  _title(item),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        formatShortDate(item.occurredAt),
                        ?item.paymentMethodName,
                      ].join(' · '),
                    ),
                    Text(
                      formatWon(item.amount),
                      style: theme.textTheme.titleSmall,
                    ),
                  ],
                ),
                selected: selected,
                trailing: selected ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, RefundSourcePick(item)),
              );
            },
          );
        },
      ),
    );
  }
}
