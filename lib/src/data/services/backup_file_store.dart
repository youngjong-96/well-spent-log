import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AutoBackupEntry {
  const AutoBackupEntry(this.id, this.name);

  final String id;
  final String name;

  String? get monthKey {
    final match = RegExp(
      r'^자동백업_(\d{4})(0[1-9]|1[0-2])(?: \(\d+\))?\.json$',
    ).firstMatch(name);
    return match == null ? null : '${match[1]}-${match[2]}';
  }
}

abstract interface class BackupFileStore {
  static BackupFileStore forDevice() => Platform.isAndroid
      ? const AndroidBackupFileStore()
      : const _DocumentsBackupFileStore();

  Future<String> locationDescription();
  Future<String> save(String name, Uint8List bytes);
  Future<List<AutoBackupEntry>> listAutoBackups();
  Future<void> delete(AutoBackupEntry entry);

  /// Lists app-created safety backups, newest first.
  Future<List<({String id, String name})>> listSafetyBackups();
  Future<void> deleteSafetyBackup(String id);
}

class AndroidBackupFileStore implements BackupFileStore {
  const AndroidBackupFileStore();

  static const _channel = MethodChannel('well_spent_log/backup_files');

  @override
  Future<String> locationDescription() async {
    return (await _channel.invokeMethod<String>('location'))!;
  }

  @override
  Future<String> save(String name, Uint8List bytes) async => (await _channel
      .invokeMethod<String>('save', {'name': name, 'bytes': bytes}))!;

  @override
  Future<List<AutoBackupEntry>> listAutoBackups() async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('list');
    return [
      for (final row in rows!)
        AutoBackupEntry(row['id']! as String, row['name']! as String),
    ];
  }

  @override
  Future<void> delete(AutoBackupEntry entry) =>
      _channel.invokeMethod<void>('delete', {'id': entry.id});

  @override
  Future<List<({String id, String name})>> listSafetyBackups() async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listSafety',
    );
    return [
      for (final row in rows!)
        (id: row['id']! as String, name: row['name']! as String),
    ];
  }

  @override
  Future<void> deleteSafetyBackup(String id) =>
      _channel.invokeMethod<void>('deleteSafety', {'id': id});
}

// Keep restore available on non-Android platforms using their app documents.
class _DocumentsBackupFileStore implements BackupFileStore {
  const _DocumentsBackupFileStore();

  static final _safetyName = RegExp(r'^복원전_백업_\d{8}_\d{6}(?: \(\d+\))?\.json$');

  Future<Directory> get _directory async => Directory(
    p.join((await getApplicationDocumentsDirectory()).path, '잘쓸결심'),
  );

  @override
  Future<String> locationDescription() async => '${(await _directory).path} 폴더';

  @override
  Future<String> save(String name, Uint8List bytes) async {
    if (name != p.basename(name)) throw ArgumentError('Invalid backup name.');
    final directory = await (await _directory).create(recursive: true);
    var suffix = 0;
    while (true) {
      final candidate = suffix == 0
          ? name
          : '${p.basenameWithoutExtension(name)} ($suffix).json';
      final file = File(p.join(directory.path, candidate));
      try {
        await file.create(exclusive: true);
      } on PathExistsException {
        suffix++;
        continue;
      }
      try {
        await file.writeAsBytes(bytes, flush: true);
        return file.path;
      } catch (_) {
        await file.delete();
        rethrow;
      }
    }
  }

  @override
  Future<List<AutoBackupEntry>> listAutoBackups() async {
    final directory = await _directory;
    if (!await directory.exists()) return [];
    final entries = <AutoBackupEntry>[];
    await for (final file in directory.list(followLinks: false)) {
      if (file is! File) continue;
      final name = p.basename(file.path);
      final entry = AutoBackupEntry(name, name);
      if (entry.monthKey != null) entries.add(entry);
    }
    return entries;
  }

  @override
  Future<void> delete(AutoBackupEntry entry) async {
    if (entry.id != entry.name || entry.monthKey == null) return;
    await _deleteFile(entry.name);
  }

  @override
  Future<List<({String id, String name})>> listSafetyBackups() async {
    final directory = await _directory;
    if (!await directory.exists()) return [];
    final files = <({String name, DateTime modified})>[];
    await for (final file in directory.list(followLinks: false)) {
      final name = p.basename(file.path);
      if (file is File && _safetyName.hasMatch(name)) {
        files.add((name: name, modified: await file.lastModified()));
      }
    }
    files.sort((a, b) => b.modified.compareTo(a.modified));
    return [for (final file in files) (id: file.name, name: file.name)];
  }

  @override
  Future<void> deleteSafetyBackup(String id) async {
    if (_safetyName.hasMatch(id)) await _deleteFile(id);
  }

  Future<void> _deleteFile(String name) async {
    final file = File(p.join((await _directory).path, name));
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  }
}
