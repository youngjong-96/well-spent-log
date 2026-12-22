import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:well_spent_log/src/app/theme/app_theme.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/services/lock_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/domain/models/category.dart';
import 'package:well_spent_log/src/features/manage/manage_screen.dart';

import 'package:well_spent_log/src/data/services/notification_service.dart';

class _Notifications extends NotificationService {
  @override
  Future<bool> hasPermission() async => true;
}

void main() {
  final settings = SettingsStore();
  const lock = LockService();
  late ValueNotifier<bool> visible;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    visible = ValueNotifier(true);
  });
  tearDown(() => visible.dispose());

  Future<void> mount(
    WidgetTester tester, {
    bool dark = false,
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 800);
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: ValueListenableBuilder(
              valueListenable: visible,
              builder: (_, shown, _) => ManageScreen(visible: shown),
            ),
          ),
        ),
        for (final path in ['/manage/backup', '/manage/security'])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(appBar: AppBar(title: Text(path))),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWithValue(_Notifications()),
          categoriesProvider.overrideWith(
            (_) async => [
              for (int i = 0; i < 6; i++)
                SpendingCategory(
                  id: i,
                  name: '항목$i',
                  colorHex: '#DCEBFA',
                  sortOrder: i,
                  isActive: true,
                ),
            ],
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: dark ? AppTheme.dark : AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('관리 그룹 순서와 카드 구성, 활성 개수, 테마 및 버전', (tester) async {
    await mount(tester);
    expect(find.text('화면'), findsNothing);
    const groups = {
      '예산과 기록': ['카테고리와 예산', '결제수단', '빠른 기록 템플릿', '최근 삭제한 내역'],
      '알림': ['예산 알림', '카테고리별 알림'],
      '데이터와 보안': ['백업과 내보내기', '앱 잠금'],
      '화면과 안내': ['화면 모드', '온보딩 다시 보기'],
    };
    var previous = 0.0;
    expect(find.byType(Card), findsNWidgets(4));
    for (final (index, group) in groups.entries.indexed) {
      final y = tester.getTopLeft(find.text(group.key)).dy;
      expect(y, greaterThan(previous));
      previous = y;
      for (final row in group.value) {
        expect(
          find.descendant(
            of: find.byType(Card).at(index),
            matching: find.text(row),
          ),
          findsOneWidget,
        );
      }
    }
    for (final (title, value) in [('카테고리와 예산', '6개'), ('화면 모드', '시스템 설정')]) {
      expect(
        tester.getCenter(find.text(value)).dx,
        greaterThan(tester.getCenter(find.text(title)).dx),
      );
    }
    final version = File('pubspec.yaml')
        .readAsLinesSync()
        .singleWhere((line) => line.startsWith('version: '))
        .split(' ')
        .last
        .split('+');
    expect(
      find.text('잘쓸결심 ${version.first} (${version.last})'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('화면 모드'));
    await tester.tap(find.text('화면 모드'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다크 모드'));
    await tester.pumpAndSettle();
    expect(find.text('다크 모드'), findsOneWidget);
    expect(find.text('시스템 설정'), findsNothing);
  });

  for (final enabled in [true, false]) {
    final state = enabled ? '켜짐' : '꺼짐';
    testWidgets('백업 없음, 자동 백업 $state, PIN 없음', (tester) async {
      await settings.setAutoBackupEnabled(enabled);
      await mount(tester);
      expect(find.text('아직 백업한 적이 없어요 · 자동 백업 $state'), findsOneWidget);
      expect(find.text('미설정'), findsOneWidget);
      expect(find.text('사용 안 함'), findsOneWidget);
      expect(find.text('꺼짐'), findsOneWidget);
    });
    testWidgets('백업 있음, 자동 백업과 지문 $state, 큰 글자 dark=$enabled', (tester) async {
      await settings.setLastBackupAt(DateTime(2026, 3, 7));
      await settings.setAutoBackupEnabled(enabled);
      await lock.setPin('1234');
      await settings.setBiometricUnlockEnabled(enabled);
      await mount(tester, dark: enabled, scale: 2);
      expect(find.text('마지막 백업 3/7 · 자동 백업 $state'), findsOneWidget);
      expect(find.text('정상'), findsOneWidget);
      expect(find.text('PIN 사용 중 · 지문으로 열기 $state'), findsOneWidget);
      expect(find.text('켜짐'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('백업과 잠금 경로에서 돌아오면 변경을 반영한다', (tester) async {
    await mount(tester);
    for (final (title, path) in [
      ('백업과 내보내기', '/manage/backup'),
      ('앱 잠금', '/manage/security'),
    ]) {
      await tester.ensureVisible(find.text(title));
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      expect(find.text(path), findsOneWidget);
      if (path.endsWith('backup')) {
        await settings.setLastBackupAt(DateTime(2026, 12, 2));
        await settings.setAutoBackupEnabled(false);
      } else {
        await lock.setPin('1234');
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('마지막 백업 12/2 · 자동 백업 꺼짐'), findsOneWidget);
    }
    expect(find.text('PIN 사용 중 · 지문으로 열기 꺼짐'), findsOneWidget);
  });

  testWidgets('탭 재진입과 앱 재개 시 상태를 갱신한다', (tester) async {
    await mount(tester);
    visible.value = false;
    await tester.pumpAndSettle();
    await lock.setPin('1234');
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.text('켜짐'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await settings.setBiometricUnlockEnabled(true);
    await settings.setLastBackupAt(DateTime(2026, 1, 1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('정상'), findsOneWidget);
    expect(find.text('PIN 사용 중 · 지문으로 열기 켜짐'), findsOneWidget);
  });
}
