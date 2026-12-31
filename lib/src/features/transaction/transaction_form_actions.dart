part of 'transaction_form_sheet.dart';

extension _Steps on _TransactionFormSheetState {
  Color get _soft => Theme.of(context).brightness == Brightness.dark
      ? _colors.surfaceContainerHighest
      : const Color(0xfff2f4f6);
  ColorScheme get _colors => Theme.of(context).colorScheme;
  static const _bold = TextStyle(
    fontSize: 25,
    fontFeatures: [FontFeature.tabularFigures()],
    fontWeight: FontWeight.w800,
  );
  void _previous() {
    _dismissKeyboard();
    if (!_details) {
      Navigator.pop(context);
      return;
    }
    _update(() {
      _expanded = null;
      _details = false;
    });
  }

  void _next() {
    if (_amount <= 0) {
      _update(() => _amountError = true);
      return;
    }
    _update(() => _details = true);
    _memoFocus.requestFocus();
  }

  // 한글 받침이 없거나 ㄹ이면 '로'를 쓴다.
  bool _needsEu(String name) {
    if (name.isEmpty) return false;
    final syllable = name.runes.last - 0xAC00;
    if (syllable < 0 || syllable > 0xD7A3 - 0xAC00) return false;
    final batchim = syllable % 28;
    return batchim != 0 && batchim != 8;
  }

  Widget _calculator(_FormOptions o) {
    final name = o.categories
        .where((c) => c.id == _categoryId)
        .firstOrNull
        ?.name;
    final prefix = name == null ? '' : '$name${_needsEu(name) ? '으로' : '로'} ';
    final label = '$prefix${formatWon(_amount)} ${_isRefund ? '환불 ' : ''}저장';
    final style = FilledButton.styleFrom(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      textStyle: Theme.of(context).textTheme.titleMedium!.copyWith(
        fontSize: 16,
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w700,
      ),
    );
    return Form(
      key: _formKey,
      child: LayoutBuilder(
        builder: (_, bounds) => AbsorbPointer(
          absorbing: _saving,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              4,
              20,
              MediaQuery.viewInsetsOf(context).bottom > 0 ? 4 : 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: '뒤로 가기',
                      onPressed: _previous,
                      icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                    ),
                    for (final active in [true, _details])
                      Container(
                        width: 32,
                        height: 5,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: active ? _colors.primary : _soft,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerRight,
                        fit: BoxFit.scaleDown,
                        child: SegmentedButton<bool>(
                          style: SegmentedButton.styleFrom(
                            backgroundColor: _soft,
                            selectedBackgroundColor: _colors.primaryContainer,
                            side: BorderSide.none,
                            visualDensity: VisualDensity.compact,
                          ),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: false, label: Text('지출')),
                            ButtonSegment(value: true, label: Text('환불')),
                          ],
                          selected: {_isRefund},
                          onSelectionChanged: (v) => _selectType(v.first),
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
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      key: ValueKey(_details),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minWidth: box.maxWidth,
                          minHeight: box.maxHeight,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_refundBlocked)
                              const Text(
                                '이 지출에 연결된 환불이 있어 환불로 바꿀 수 없어요. 최근 삭제에 있는 환불도 포함돼요. 연결된 환불에서 원 지출 연결을 먼저 해제해 주세요.',
                              ),
                            SizedBox(height: _details ? 12 : 24),
                            Text(
                              _details
                                  ? (_isRefund ? '어떤 환불인가요?' : '어디에 썼나요?')
                                  : (_isRefund ? '얼마를 환불받았나요?' : '얼마를 썼나요?'),
                              style: _bold,
                            ),
                            const SizedBox(height: 16),
                            if (_details) ...[
                              _selectionRows(o),
                              _memoField(),
                            ] else ...[
                              if (widget.record == null &&
                                  (o.templates.isNotEmpty ||
                                      o.recentExpenses.isNotEmpty))
                                _QuickLoadSection(
                                  options: o,
                                  applyTemplate: _applyTemplate,
                                  applyRecent: _applyRecent,
                                ),
                              SizedBox(
                                height: (box.maxHeight * .32 - 56).clamp(8, 80),
                              ),
                              _amountDisplay(),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (_details)
                  _categories(o)
                else
                  SizedBox(
                    height: (bounds.maxHeight * .35).clamp(
                      bounds.maxHeight < 450 ? 100 : 192,
                      264,
                    ),
                    child: _keypad(),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 52,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FilledButton(
                          style: style.copyWith(
                            backgroundColor: WidgetStatePropertyAll(_soft),
                            foregroundColor: WidgetStatePropertyAll(
                              _colors.onSurface,
                            ),
                          ),
                          onPressed: _previous,
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('이전'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          key: _details ? const Key('transaction-save') : null,
                          style: style,
                          onPressed: _saving
                              ? null
                              : _details
                              ? _save
                              : _next,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_details ? label : '다음'),
                          ),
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
    );
  }
}
