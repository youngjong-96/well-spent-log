import 'dart:typed_data';

import 'package:well_spent_log/src/data/services/backup_file_store.dart';

class FakeBackupFileStore implements BackupFileStore {
  final files = <String, Uint8List>{};
  final deleted = <String>[];
  Future<void> Function(String, Uint8List)? beforeSave;

  @override
  Future<String> locationDescription() async => 'Download/잘쓸결심 폴더';

  @override
  Future<String> save(String name, Uint8List bytes) async {
    await beforeSave?.call(name, bytes);
    var savedName = name;
    for (var i = 1; files.containsKey(savedName); i++) {
      savedName = '${name.substring(0, name.length - 5)} ($i).json';
    }
    files[savedName] = bytes;
    return 'Download/잘쓸결심/$savedName';
  }

  @override
  Future<List<AutoBackupEntry>> listAutoBackups() async => [
    // Include all files to check that the service protects unrelated entries.
    for (final name in files.keys) AutoBackupEntry(name, name),
  ];

  @override
  Future<void> delete(AutoBackupEntry entry) async {
    deleted.add(entry.name);
    files.remove(entry.id);
  }
}
