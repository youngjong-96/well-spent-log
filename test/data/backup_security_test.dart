import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:well_spent_log/src/data/local/app_database.dart';
import 'package:well_spent_log/src/data/services/backup_service.dart';
import 'package:well_spent_log/src/data/settings/settings_store.dart';

import '../support/fake_backup_file_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'JSON backup excludes biometrics and restore ignores injected values',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsStore();
      final database = AppDatabase(
        factory: databaseFactoryFfi,
        databasePath: inMemoryDatabasePath,
      );
      addTearDown(database.close);
      final directory = await Directory.systemTemp.createTemp(
        'backup_security_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final backup = BackupService(
        database,
        exportDirectory: directory,
        fileStore: FakeBackupFileStore(),
      );

      await settings.setBiometricUnlockEnabled(true);
      final file = await backup.createJsonBackup();
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(
        json.keys.where((key) => key.toLowerCase().contains('biometric')),
        isEmpty,
      );

      await settings.setBiometricUnlockEnabled(false);
      await backup.restoreJson(
        utf8.encode(
          jsonEncode({
            ...json,
            'biometricUnlockEnabled': true,
            'biometric_unlock_enabled': true,
          }),
        ),
      );
      expect(await settings.getBiometricUnlockEnabled(), isFalse);
    },
  );
}
