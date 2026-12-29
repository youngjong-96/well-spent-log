part of 'transaction_form_sheet.dart';

extension _OnboardingForm on _TransactionFormSheetState {
  Widget _buildOnboardingForm(_FormOptions options) {
    final category = options.categories
        .where((item) => item.id == _categoryId)
        .firstOrNull;
    final method = options.methods
        .where((item) => item.id == _paymentMethodId)
        .firstOrNull;
    final now = DateTime.now();
    final dateLabel = DateUtils.isSameDay(now, _date)
        ? '오늘 · ${_date.month}월 ${_date.day}일'
        : formatShortDate(_date);
    void toggleDetails() => _toggleOnboardingDetails();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        firstRecordHeader(live: true),
        Expanded(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: onboardingSurface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          firstRecordSheetTitle(
                            onClose: _saving ? null : widget.onOnboardingClose,
                          ),
                          const SizedBox(height: 11),
                          firstRecordField(
                            '금액',
                            TextFormField(
                              key: _amountKey,
                              controller: _amountController,
                              focusNode: _amountFocus,
                              keyboardType: TextInputType.number,
                              inputFormatters: [const AmountInputFormatter()],
                              style: onboardingType(34, bold: true),
                              decoration: InputDecoration(
                                hintText: '0',
                                hintStyle: onboardingType(
                                  34,
                                  color: onboardingMuted,
                                  bold: true,
                                ),
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                              ),
                              onTapOutside: (_) => _dismissKeyboard(),
                              validator: validateOnboardingAmount,
                            ),
                            height: 80,
                            trailing: const Text('원'),
                          ),
                          const SizedBox(height: 11),
                          firstRecordField(
                            '어떤 지출인가요?',
                            TextFormField(
                              key: _memoSectionKey,
                              controller: _memoController,
                              focusNode: _memoFocus,
                              maxLength: 80,
                              style: onboardingType(20, bold: true),
                              decoration: InputDecoration(
                                hintText: '예: 친구와 점심',
                                hintStyle: onboardingType(
                                  20,
                                  color: onboardingMuted,
                                  bold: true,
                                ),
                                counterText: '',
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                              ),
                              textInputAction: TextInputAction.done,
                              onTapOutside: (_) => _dismissKeyboard(),
                            ),
                            height: 72,
                            trailing: const Icon(Icons.edit, size: 20),
                          ),
                          const SizedBox(height: 11),
                          firstRecordSummary(
                            _selectionSummary(options),
                            _onboardingDetails,
                            onTap: toggleDetails,
                          ),
                          if (_onboardingDetails) ...[
                            const SizedBox(height: 11),
                            firstRecordType(
                              _isRefund,
                              onChanged: (value) => _setOnboardingType(value),
                            ),
                            const SizedBox(height: 6),
                            firstRecordDetail(
                              '카테고리',
                              category?.name ?? '카테고리 선택',
                              Icons.expand_more,
                              onTap: () =>
                                  _selectOnboardingOption('카테고리', _categoryId, {
                                    for (final item in options.categories)
                                      item.id: item.name,
                                  }, (id) => _categoryId = id),
                            ),
                            const SizedBox(height: 6),
                            firstRecordDetail(
                              '결제수단',
                              method?.name ?? '결제수단 선택',
                              Icons.expand_more,
                              onTap: () => _selectOnboardingOption(
                                '결제수단',
                                _paymentMethodId,
                                {
                                  for (final item in options.methods)
                                    item.id: item.name,
                                },
                                (id) => _paymentMethodId = id,
                              ),
                            ),
                            if (_isRefund &&
                                options.recentExpenses.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              firstRecordDetail(
                                '원 지출 연결',
                                _refundedExpenseId == null ? '선택 안 함' : '연결됨',
                                Icons.expand_more,
                                onTap: () => _selectOnboardingOption(
                                  '원 지출 연결',
                                  _refundedExpenseId ?? 0,
                                  {
                                    0: '선택 안 함',
                                    for (final item in options.recentExpenses)
                                      item.id:
                                          '${item.memo.isEmpty ? item.categoryName : item.memo} · ${formatWon(item.amount)}',
                                  },
                                  (id) =>
                                      _refundedExpenseId = id == 0 ? null : id,
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            firstRecordDetail(
                              '날짜',
                              dateLabel,
                              Icons.chevron_right,
                              onTap: _pickDate,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 128,
                          child: onboardingButton(
                            _onboardingDetails ? '분류·결제 접기' : '분류·결제 확인',
                            toggleDetails,
                            secondary: true,
                            icon: _onboardingDetails
                                ? Icons.expand_less
                                : Icons.expand_more,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 100,
                          child: onboardingButton(
                            _saving ? '저장 중' : '저장',
                            _saving ? null : _save,
                            icon: Icons.check,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
