import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../application/providers.dart';
import '../../domain/models/transaction_record.dart';
import '../../shared/formatters.dart';
import '../../shared/widgets/category_icon_badge.dart';
import '../../shared/widgets/transaction_undo_flow.dart';

final _deletedTransactionsProvider =
    FutureProvider.autoDispose<List<TransactionRecord>>((ref) {
      ref.watch(dataRevisionProvider);
      return ref.watch(financeRepositoryProvider).listDeletedTransactions();
    });

class RecentlyDeletedScreen extends ConsumerStatefulWidget {
  const RecentlyDeletedScreen({super.key});

  @override
  ConsumerState<RecentlyDeletedScreen> createState() =>
      _RecentlyDeletedScreenState();
}

class _RecentlyDeletedScreenState extends ConsumerState<RecentlyDeletedScreen> {
  final _restoring = <int>{};

  Future<void> _restore(int id) {
    final repository = ref.read(financeRepositoryProvider);
    final flow = TransactionUndoFlow(
      ScaffoldMessenger.of(context),
      isActive: () => mounted,
    );
    return flow.run(
      operation: () async {
        setState(() => _restoring.add(id));
        try {
          await repository.restoreTransaction(id);
        } finally {
          if (mounted) setState(() => _restoring.remove(id));
        }
      },
      failureMessage: '내역을 복원하지 못했어요.',
      onSuccess: () => flow.show(
        const SnackBar(
          content: Text('복원했어요'),
          behavior: SnackBarBehavior.floating,
          persist: false,
          duration: Duration(seconds: 3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deleted = ref.watch(_deletedTransactionsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('최근 삭제한 내역')),
      body: SafeArea(
        child: deleted.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(_deletedTransactionsProvider),
              child: const Text('다시 시도'),
            ),
          ),
          data: (records) {
            if (records.isEmpty) {
              return const Center(child: Text('최근 삭제한 내역이 없어요'));
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: records.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (context, index) {
                final record = records[index];
                return _DeletedTransactionRow(
                  key: ValueKey(record.id),
                  record: record,
                  onRestore: _restoring.contains(record.id)
                      ? null
                      : () => _restore(record.id),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _DeletedTransactionRow extends StatelessWidget {
  const _DeletedTransactionRow({
    super.key,
    required this.record,
    required this.onRestore,
  });

  final TransactionRecord record;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = record.categoryName ?? '카테고리 없음';
    final date = DateFormat('yyyy년 M월 d일').format(record.occurredAt);
    final deletedAt = DateFormat(
      'yyyy년 M월 d일 HH:mm',
    ).format(record.deletedAt!.toLocal());
    final amount = formatWon(record.signedAmount, signed: true);
    final description = record.memo.isEmpty ? category : record.memo;

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date),
                Row(
                  children: [
                    CategoryIconBadge(
                      name: record.categoryName,
                      colorHex: record.categoryColorHex,
                      iconOverride: record.type == RecordType.refund
                          ? Icons.replay_outlined
                          : null,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(category)),
                  ],
                ),
                if (record.memo.isNotEmpty) Text(record.memo),
                Text(amount, style: theme.textTheme.titleMedium),
                Text(record.paymentMethodName ?? '결제수단 없음'),
                Text('삭제한 시각 $deletedAt'),
              ],
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Semantics(
              label: '$description $amount 복원',
              excludeSemantics: true,
              button: true,
              enabled: onRestore != null,
              onTap: onRestore,
              child: TextButton(onPressed: onRestore, child: const Text('복원')),
            ),
          ),
        ],
      ),
    );
  }
}
