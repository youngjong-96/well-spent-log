import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/shared/widgets/month_picker_sheet.dart';

void main() {
  for (final theme in [AppTheme.light, AppTheme.dark]) {
    testWidgets('연·월 선택 범위와 강조 표시 320dp ${theme.brightness}', (tester) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      DateTime? picked;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  picked = await showMonthPickerSheet(
                    context,
                    initial: DateTime(2026, 12),
                    firstDate: DateTime(2026, 2, 10),
                    lastDate: DateTime(2027, 3),
                  );
                },
                child: const Text('열기'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      TextButton button(int month) =>
          tester.widget<TextButton>(find.widgetWithText(TextButton, '$month월'));
      expect(button(1).enabled, isFalse);
      expect(button(2).enabled, isTrue);
      expect(
        button(12).style!.backgroundColor!.resolve({}),
        theme.colorScheme.primaryContainer,
      );
      expect(find.bySemanticsLabel('2026년 12월'), findsOneWidget);
      await tester.tap(find.byTooltip('다음 연도'));
      await tester.pumpAndSettle();
      expect(button(4).enabled, isFalse);
      expect(
        tester.widget<IconButton>(find.byType(IconButton).last).onPressed,
        isNull,
      );
      await tester.tap(find.text('3월'));
      await tester.pumpAndSettle();
      expect(picked, DateTime(2027, 3));
      expect(tester.takeException(), isNull);
    });
  }
}
