part of 'transaction_form_sheet.dart';

extension _Calculator on _TransactionFormSheetState {
  Widget _calculator(_FormOptions options) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
        final pinned = constraints.maxHeight >= 440;
        final pad = _keypad();
        return AbsorbPointer(
          absorbing: _saving,
          child: Form(
            key: _formKey,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      widget.record == null ? '지출 추가' : '지출 수정',
                                      style: theme.textTheme.headlineMedium,
                                    ),
                                  ),
                                ),
                              ),
                              if (!_splitting)
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: SizedBox(
                                      width: 128,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: SegmentedButton<bool>(
                                          showSelectedIcon: false,
                                          segments: const [
                                            ButtonSegment(
                                              value: false,
                                              label: Text('지출'),
                                            ),
                                            ButtonSegment(
                                              value: true,
                                              label: Text('환불'),
                                            ),
                                          ],
                                          selected: {_isRefund},
                                          onSelectionChanged: (v) =>
                                              _selectType(v.first),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              IconButton(
                                tooltip: '닫기',
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                          if (_refundBlocked)
                            const Text(
                              '이 지출에 연결된 환불이 있어 환불로 바꿀 수 없어요. 최근 삭제에 있는 환불도 포함돼요. 연결된 환불에서 원 지출 연결을 먼저 해제해 주세요.',
                            ),
                          if (_splitting)
                            _splitPanel()
                          else ...[
                            if (widget.record == null &&
                                (options.templates.isNotEmpty ||
                                    options.recentExpenses.isNotEmpty))
                              _QuickLoadSection(
                                options: options,
                                applyTemplate: _applyTemplate,
                                applyRecent: _applyRecent,
                              ),
                            const SizedBox(height: 12),
                            _amountDisplay(),
                            _memoField(),
                            _selectionRows(options),
                            _dateRow(),
                            if (_isRefund) ...[
                              _RefundLink(
                                pickRefundSource: _pickRefundSource,
                                refundSource: _refundSource,
                              ),
                              Text(
                                '입력한 금액만큼 지출이 줄고 남은 예산이 늘어납니다.',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ],
                          if (!keyboard && !pinned) pad,
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                  if (!keyboard && pinned) pad,
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('transaction-save'),
                        onPressed: _saving || _splitting ? null : _save,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _saving
                                ? '저장 중'
                                : _splitting
                                ? '나누기를 적용하거나 취소해 주세요.'
                                : '✓ ${formatWon(_amount)} ${_isRefund ? "환불 " : ""}저장',
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
