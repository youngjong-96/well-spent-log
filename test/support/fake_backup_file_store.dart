import 'dart:typed_data';

import 'package:well_spent_log/src/data/services/backup_file_store.dart';

class FakeBackupFileStore implements BackupFileStore {
  final files = <String, Uint8List>{};
  final deleted = <String>[];
  final foreignFiles = <String>{};
  Future<void> Function(String, Uint8List)? beforeSave;
  void Function()? beforeSafetyList;
  void Function(String)? beforeSafetyDelete;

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

  @override
  Future<List<({String id, String name})>> listSafetyBackups() async {
    beforeSafetyList?.call();
    final pattern = RegExp(r'^복원전_백업_\d{8}_\d{6}(?: \(\d+\))?\.json$');
    // Model timestamp ordering with ties that can put a collision copy last.
    final names =
        files.keys
            .where(
              (name) => !foreignFiles.contains(name) && pattern.hasMatch(name),
            )
            .toList()
          ..sort((a, b) => b.compareTo(a));
    return [for (final name in names) (id: name, name: name)];
  }

  @override
  Future<void> deleteSafetyBackup(String id) async {
    beforeSafetyDelete?.call(id);
    deleted.add(id);
    files.remove(id);
  }
}
