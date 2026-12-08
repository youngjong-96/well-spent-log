import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/application/providers.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/services/backup_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';
import 'package:well_spent_log/src/features/manage/backup_screen.dart';

import '../support/fake_backup_file_store.dart';

const _encryptionNotice =
    '백업 파일은 암호화되지 않아서, 폰 잠금을 풀 수 있으면 파일 앱에서 앱 PIN 없이 열 수 있어요.';

class _Backup extends BackupService {
  _Backup({
    FakeBackupFileStore? store,
    this.prepared,
    this.shareFile,
    Directory? directory,
  }) : super(
         AppDatabase(
           factory: databaseFactoryFfi,
           databasePath: inMemoryDatabasePath,
         ),
         fileStore: store ?? FakeBackupFileStore(),
         exportDirectory: directory,
       );
  final PreparedBackup? prepared;
  final File? shareFile;
  bool restoreCalled = false;

  @override
  Future<PreparedBackup> prepareRestore(List<int> bytes) async => prepared!;
  @override
  Future<String> restorePrepared(PreparedBackup backup) async {
    restoreCalled = true;
    return 'test.json';
  }

  @override
  Future<File?> findMigrationBackup() async => null;
  @override
  Future<File> createCsvExport() async =>
      File('${Directory.systemTemp.path}/test_export.csv');
  @override
  Future<File> createCsvZipExport() async =>
      File('${Directory.systemTemp.path}/test_export.zip');
  @override
  Future<File> createJsonBackup() async =>
      shareFile ?? File('${Directory.systemTemp.path}/test_backup.json');

  @override
  Future<void> sweepStaleTempExports() async {}

  @override
  Future<void> removeTempExport(File file) async {
    if (file == shareFile) file.deleteSync();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const channel = MethodChannel('dev.fluttercommunity.plus/share');
  final calls = <MethodCall>[];
  String result = 'com.kakao.talk';
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    result = 'com.kakao.talk';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return result;
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> open(
    WidgetTester tester, {
    _Backup? service,
    Future<XFile?> Function()? pickBackup,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backupServiceProvider.overrideWithValue(service ?? _Backup()),
        ],
        child: MaterialApp(home: BackupScreen(pickBackup: pickBackup)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'temporary JSON remains during sharing and is removed on dismissal',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('backup_share_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final file = File(
        '${directory.path}/well_spent_log_backup_20261231_143500_123.json',
      )..writeAsStringSync('{}');
      final service = _Backup(shareFile: file, directory: directory);
      var shareStarted = false;
      final dismiss = Completer<String>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) {
            shareStarted = true;
            return dismiss.future;
          });

      await open(tester, service: service);
      await tester.tap(find.text('전체 백업 내보내기'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('계속'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shareStarted, isTrue);
      expect(file.existsSync(), isTrue);
      dismiss.complete('');
      await tester.pumpAndSettle();
      expect(file.existsSync(), isFalse);
      expect(find.text('공유를 취소했어요.'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('shows last backup and persists the auto backup switch', (
    tester,
  ) async {
    final settings = SettingsStore();
    await settings.setLastBackupAt(DateTime(2026, 12, 31));
    await open(tester);
    expect(find.text('마지막 백업: 2026.12.31'), findsOneWidget);
    final toggle = find.widgetWithText(SwitchListTile, '월말 자동 백업');
    final notice = find.text(_encryptionNotice);
    expect(notice, findsOneWidget);
    expect(
      tester.getTopLeft(notice).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(toggle).dy),
    );
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(await settings.getAutoBackupEnabled(), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });

  testWidgets(
    'restore dialog shows backup details and cancel leaves data alone',
    (tester) async {
      final store = FakeBackupFileStore();
      final prepared = await tester.runAsync(() async {
        final database = AppDatabase(
          factory: databaseFactoryFfi,
          databasePath: inMemoryDatabasePath,
        );
        final directory = await Directory.systemTemp.createTemp(
          'backup_dialog_',
        );
        try {
          final service = BackupService(
            database,
            exportDirectory: directory,
            fileStore: store,
            clock: () => DateTime(2026, 12, 31),
          );
          final file = await service.createJsonBackup();
          return await service.prepareRestore(await file.readAsBytes());
        } finally {
          await database.close();
          await directory.delete(recursive: true);
        }
      });
      final service = _Backup(store: store, prepared: prepared);
      await open(
        tester,
        service: service,
        pickBackup: () async => XFile.fromData(utf8.encode('{}')),
      );
      final restore = find.text('JSON 백업 가져오기');
      await tester.scrollUntilVisible(restore, 150);
      await tester.tap(restore);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('백업 날짜: 2026.12.31'), findsOneWidget);
      expect(find.textContaining('거래 0건 · 카테고리'), findsOneWidget);
      expect(find.textContaining('현재 기록·카테고리·예산·설정'), findsOneWidget);
      expect(find.textContaining('Download/잘쓸결심 폴더'), findsWidgets);
      expect(find.textContaining('복원전_백업_'), findsOneWidget);
      expect(find.textContaining('안전 백업은 최근 3개까지 보관해요.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text(_encryptionNotice),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('되돌릴 수 있어요'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(service.restoreCalled, isFalse);
      expect(store.files, isEmpty);
    },
  );

  for (final (label, mime, extension) in [
    ('CSV 파일 공유', 'application/octet-stream', '.csv'),
    ('ZIP으로 공유', 'application/zip', '.zip'),
  ]) {
    testWidgets(
      '$label sends a file attachment to the Android sharing channel',
      (tester) async {
        await open(tester);
        await tester.tap(find.text('거래내역 내보내기'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('계속'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(calls.single.method, 'share');
        final args = calls.single.arguments as Map;
        expect(args['mimeTypes'], [mime]);
        expect((args['paths'] as List).single, endsWith(extension));
        // Do not convert private CSV content into a chat message.
        expect(args.containsKey('text'), isFalse);
        expect(
          find.text('파일 공유를 요청했어요. 전송 결과는 공유 앱에서 확인해 주세요.'),
          findsOneWidget,
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets('JSON still shares as JSON and cancelling is reported', (
    tester,
  ) async {
    result = '';
    await open(tester);
    await tester.tap(find.text('전체 백업 내보내기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('계속'));
    await tester.pumpAndSettle();
    expect((calls.single.arguments as Map)['mimeTypes'], ['application/json']);
    expect(find.text('공유를 취소했어요.'), findsOneWidget);
    expect(find.textContaining('파일 공유를 요청했어요.'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('cancelling export consent never opens a share sheet', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('거래내역 내보내기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.text('CSV 파일 공유'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
