import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:well_spent_log/src/shared/widgets/transaction_undo_flow.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    required Future<void> Function() delete,
    required Future<void> Function() restore,
    ValueNotifier<bool>? visible,
  }) async {
    final button = Builder(
      builder: (context) => TextButton(
        onPressed: () => confirmTransactionDeletion(
          context: context,
          delete: delete,
          restore: restore,
        ),
        child: const Text('열기'),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: visible == null
              ? button
              : ValueListenableBuilder(
                  valueListenable: visible,
                  builder: (_, show, child) => show ? child! : const SizedBox(),
                  child: button,
                ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('cancel leaves the transaction untouched', (tester) async {
    await open(
      tester,
      delete: () async => fail('Unexpected delete'),
      restore: () async => fail('Unexpected restore'),
    );
    expect(find.textContaining('최근 삭제한 내역'), findsOneWidget);
    await tap(tester, '취소');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('confirm deletes and undo restores', (tester) async {
    var deleted = false;
    await open(
      tester,
      delete: () async => deleted = true,
      restore: () async => deleted = false,
    );
    await tap(tester, '삭제');
    expect(deleted, isTrue);
    expect(find.text('삭제했어요'), findsOneWidget);
    await tap(tester, '되돌리기');
    expect(deleted, isFalse);
  });

  testWidgets('failed delete and undo can both be retried', (tester) async {
    var deletes = 0;
    var restores = 0;
    await open(
      tester,
      delete: () async {
        if (++deletes == 1) throw StateError('delete');
      },
      restore: () async {
        if (++restores == 1) throw StateError('restore');
      },
    );
    await tap(tester, '삭제');
    expect(find.text('삭제하지 못했어요.'), findsOneWidget);
    final retry = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(retry.behavior, SnackBarBehavior.floating);
    expect(retry.persist, isFalse);
    expect(retry.duration, const Duration(seconds: 4));
    await tap(tester, '다시 시도');
    expect(deletes, 2);
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, '되돌리기');
    expect(find.text('내역을 되돌리지 못했어요.'), findsOneWidget);
    await tap(tester, '다시 시도');
    expect(restores, 2);
  });

  testWidgets('unmount while confirming prevents deletion', (tester) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await open(
      tester,
      delete: () async => fail('Unexpected delete'),
      restore: () async {},
      visible: visible,
    );
    visible.value = false;
    await tester.pump();
    await tap(tester, '삭제');
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('unmount during deletion suppresses the undo bar', (
    tester,
  ) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    final deletion = Completer<void>();
    await open(
      tester,
      delete: () => deletion.future,
      restore: () async {},
      visible: visible,
    );
    await tap(tester, '삭제');
    visible.value = false;
    await tester.pump();
    deletion.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
  });
}
