part of 'transaction_form_sheet.dart';

class _Split {
  const _Split(this.total, this.people, this.memo);
  final int total, people;
  final String memo;
  String get expression => '총 ${formatWon(total)} ÷ $people명';
  String get suffix => '총 ${formatWon(total)} · $people명';
  String get annotated => memo.isEmpty ? suffix : '$memo · $suffix';

  String removeAnnotation(String text) {
    if (text == annotated) return memo;
    final index = text.lastIndexOf(suffix);
    if (index < 0) return text;
    final before = text.substring(0, index);
    final after = text.substring(index + suffix.length);
    if (before.endsWith(' · ')) {
      return before.substring(0, before.length - 3) + after;
    }
    if (before.isEmpty) return after.replaceFirst(RegExp(r'^ · '), '');
    return before + after;
  }
}

extension _Division on _TransactionFormSheetState {
  void _beginSplit() {
    _dismissKeyboard();
    _update(() {
      _expanded = null;
      _people = 0;
      _splitting = true;
      _splitError = null;
    });
  }

  void _restore() {
    final split = _applied;
    if (split == null) return;
    _amountController.text = formatAmount(split.total);
    _memoController.text = split.removeAnnotation(_memoController.text);
    _update(() => _applied = null);
  }

  void _applySplit() {
    final total = _applied?.total ?? _amount;
    final old = _applied;
    final memo = _memoController.text;
    final base = old?.removeAnnotation(memo) ?? memo;
    final split = _Split(total, _people, base);
    if (split.annotated.characters.length > 80) {
      _update(() => _splitError = '메모가 80자를 넘어요. 메모를 줄여 주세요.');
      return;
    }
    _update(() {
      _applied = split;
      _amountController.text = formatAmount(total ~/ _people);
      _memoController.text = split.annotated;
      _splitting = false;
    });
  }

  Widget _splitPanel() {
    final total = _applied?.total ?? _amount;
    final valid = _people >= 2;
    final share = valid ? total ~/ _people : 0;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            '나누기 · 나를 포함해 ${_people == 0 ? "–" : _people}명',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          if (!valid)
            const Text('2명 이상 입력해 주세요.')
          else ...[
            Text('총 ${formatWon(total)} ÷ $_people명'),
            Text(
              '내 몫 ${formatWon(share)}',
              style: theme.textTheme.headlineMedium,
            ),
            if (total % _people != 0)
              Text('나머지 ${formatWon(total % _people)} · 1원 미만 버림'),
            if (share == 0) const Text('내 몫이 1원 이상이어야 해요.'),
          ],
          if (_splitError != null)
            Text(
              _splitError!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _update(() => _splitting = false),
                  child: const Text('취소'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: share > 0 ? _applySplit : null,
                  child: const Text('적용하기'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
