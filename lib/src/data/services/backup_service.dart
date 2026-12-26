import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../local/app_database.dart';
import '../local/spending_data.dart';
import '../settings/settings_store.dart';
import 'auto_backup_policy.dart';
import 'backup_file_store.dart';

class PreparedBackup {
  const PreparedBackup._(this._data, this._budgetAlertsEnabled);

  final Map<String, Object?> _data;
  final bool _budgetAlertsEnabled;

  DateTime? get exportedAt => switch (_data['exportedAt']) {
    final String value => DateTime.tryParse(value)?.toLocal(),
    _ => null,
  };
  int get transactionCount => (_data['transactions']! as List).length;
  int get categoryCount => (_data['categories']! as List).length;
}

class SafetyBackupException implements Exception {
  const SafetyBackupException();

  @override
  String toString() => '현재 데이터를 안전하게 저장하지 못해서 복원을 취소했어요. 데이터는 그대로예요.';
}

final _csvDate = DateFormat('yyyy-MM-dd HH:mm', 'en_US');
final _formulaPrefix = RegExp(r'^\s*[=+@\t\r-]');

String _csvText(String value) =>
    _formulaPrefix.hasMatch(value) ? "'$value" : value;

String csvTransactionRow({
  required String occurredAt,
  required String label,
  required int amount,
  required String category,
  required String paymentMethod,
  required String memo,
}) {
  final local = DateTime.tryParse(occurredAt)?.toLocal();
  return [
    local == null ? occurredAt : _csvDate.format(local),
    _csvText(label),
    amount.toString(),
    _csvText(category),
    _csvText(paymentMethod),
    _csvText(memo),
  ].map((text) => '"${text.replaceAll('"', '""')}"').join(',');
}

class BackupService {
  BackupService(
    this._appDatabase, {
    Directory? exportDirectory,
    BackupFileStore? fileStore,
    SettingsStore? settings,
    DateTime Function()? clock,
    void Function(String)? logMessage,
  }) : _exportDirectory = exportDirectory,
       _fileStore = fileStore ?? BackupFileStore.forDevice(),
       _settings = settings ?? SettingsStore(),
       _clock = clock ?? DateTime.now,
       _logMessage = logMessage ?? _logBackupMessage;

  final AppDatabase _appDatabase;
  final Directory? _exportDirectory;
  final BackupFileStore _fileStore;
  final SettingsStore _settings;
  final DateTime Function() _clock;
  final void Function(String) _logMessage;
  bool _autoBackupRunning = false;
  bool _restoreRunning = false;
  int _lastTempExportId = 0;

  static const schemaVersion = 2;
  static const _tables = spendingTables;

  static void _logBackupMessage(String message) =>
      developer.log(message, name: 'backup');

  Future<File?> findMigrationBackup() async {
    final db = await _appDatabase.database;
    final file = File('${db.path}.pre-v3.json');
    return await file.exists() ? file : null;
  }

  Future<File> createJsonBackup() async {
    final directory = await _tempDirectory;
    final file = File(
      p.join(directory.path, 'well_spent_log_backup_${_tempTimestamp()}.json'),
    );
    try {
      await file.writeAsBytes(await _exportJson(), flush: true);
      await _settings.setLastBackupAt(_clock());
      return file;
    } catch (_) {
      await removeTempExport(file);
      rethrow;
    }
  }

  Future<Uint8List> _exportJson() async {
    final db = await _appDatabase.database;
    final data = <String, Object?>{
      'schemaVersion': schemaVersion,
      'exportedAt': _clock().toIso8601String(),
      'budgetAlertsEnabled': await _settings.getBudgetAlertsEnabled(),
    };
    await db.transaction((txn) async {
      for (final table in _tables) {
        data[table] = await _rowsForExport(txn, table);
      }
    });
    _detachMissingRefundSources(data);
    return utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
  }

  // Older backups can still reference an original omitted from the export.
  void _detachMissingRefundSources(Map<String, Object?> data) {
    final transactions = data['transactions']! as List;
    if (transactions.any((row) => row is! Map<String, Object?>)) {
      throw const FormatException('transactions 데이터 형식이 잘못됐습니다.');
    }
    final rows = transactions.cast<Map<String, Object?>>();
    final includedIds = rows.map((row) => row['id']).toSet();
    data['transactions'] = rows.map((row) {
      final source = row['refunded_expense_id'];
      if (source == null || includedIds.contains(source)) return row;
      return {...row, 'refunded_expense_id': null};
    }).toList();
  }

  Future<String> backupLocation() => _fileStore.locationDescription();

  /// Returns true only when the first successful backup should be announced.
  Future<bool> runAutoBackup() async {
    final store = _fileStore;
    if (_autoBackupRunning) return false;
    _autoBackupRunning = true;
    try {
      final now = _clock();
      final enabled = await _settings.getAutoBackupEnabled();
      final lastMonth = await _settings.getLastAutoBackupMonthKey();
      final target = AutoBackupPolicy.shouldRunNow(now, lastMonth, enabled);
      if (target == null) return false;
      final entries = await store.listAutoBackups();
      if (!entries.any((entry) => entry.monthKey == target)) {
        await store.save(
          '자동백업_${target.replaceAll('-', '')}.json',
          await _exportJson(),
        );
        await _settings.setLastBackupAt(_clock());
      }
      await _settings.setLastAutoBackupMonthKey(target);
      final showNotice = await _settings.markFirstAutoBackupNotice();
      try {
        final saved =
            (await store.listAutoBackups())
                .where((entry) => entry.monthKey != null)
                .toList()
              ..sort((a, b) => b.monthKey!.compareTo(a.monthKey!));
        for (final entry in saved.skip(3)) {
          await store.delete(entry);
        }
      } catch (_) {
        _logMessage('Automatic backup cleanup failed.');
      }
      return showNotice;
    } catch (_) {
      _logMessage('Automatic backup failed.');
      return false;
    } finally {
      _autoBackupRunning = false;
    }
  }

  Future<File> createCsvExport() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
      SELECT t.occurred_at, t.type, t.amount, c.name AS category,
        pm.name AS payment_method, t.memo
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      LEFT JOIN payment_methods pm ON pm.id = t.payment_method_id
      WHERE t.deleted_at IS NULL
      ORDER BY t.occurred_at, t.id
    ''');
    final buffer = StringBuffer('\uFEFF');
    buffer.writeln('날짜,구분,금액,카테고리,결제수단,메모');
    for (final row in rows) {
      final type = row['type'] as String;
      final amount = row['amount'] as int;
      buffer.writeln(
        csvTransactionRow(
          occurredAt: row['occurred_at'] as String,
          label: _typeLabel(type),
          amount: type == 'refund' ? -amount : amount,
          category: row['category'] as String? ?? '',
          paymentMethod: row['payment_method'] as String? ?? '',
          memo: row['memo'] as String? ?? '',
        ),
      );
    }
    final directory = await _tempDirectory;
    final file = File(
      '${directory.path}${Platform.pathSeparator}'
      'well_spent_log_${_tempTimestamp()}.csv',
    );
    return file.writeAsString(buffer.toString(), flush: true);
  }

  Future<File> createCsvZipExport() async {
    final csv = await createCsvExport();
    try {
      final bytes = await csv.readAsBytes();
      final archive = Archive()
        ..addFile(ArchiveFile(csv.uri.pathSegments.last, bytes.length, bytes));
      final zip = File(p.setExtension(csv.path, '.zip'));
      return await zip.writeAsBytes(ZipEncoder().encode(archive), flush: true);
    } finally {
      await removeTempExport(csv);
    }
  }

  Future<Directory> get _tempDirectory async =>
      _exportDirectory ?? await getTemporaryDirectory();

  static final _tempExportName = RegExp(
    r'^well_spent_log_(?:backup_\d{8}_\d{6}_\d+\.json|\d{8}_\d{6}_\d+\.(?:csv|zip))$',
  );

  Future<void> removeTempExport(File file) async {
    if (!_tempExportName.hasMatch(p.basename(file.path))) return;
    try {
      final directory = await _tempDirectory;
      if (p.equals(
            p.normalize(file.parent.absolute.path),
            p.normalize(directory.absolute.path),
          ) &&
          await FileSystemEntity.type(file.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await file.delete();
      }
    } catch (_) {
      developer.log('Temporary export cleanup failed.', name: 'backup');
    }
  }

  Future<void> sweepStaleTempExports() async {
    try {
      final cutoff = _clock().subtract(const Duration(days: 1));
      final directory = await _tempDirectory;
      // Android share_plus stages a second copy for the receiving app.
      // Leave fresh copies readable by the receiver and sweep stale ones.
      for (final path in [
        directory.path,
        p.join(directory.path, 'share_plus'),
      ]) {
        if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.directory) {
          continue;
        }
        await for (final file in Directory(path).list(followLinks: false)) {
          if (file is File &&
              _tempExportName.hasMatch(p.basename(file.path)) &&
              (await file.lastModified()).isBefore(cutoff)) {
            await file.delete();
          }
        }
      }
    } catch (_) {
      developer.log('Temporary export cleanup failed.', name: 'backup');
    }
  }

  Future<PreparedBackup> prepareRestore(List<int> bytes) async {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, Object?> ||
        ![1, schemaVersion].contains(decoded['schemaVersion'])) {
      throw const FormatException('지원하지 않는 백업 파일입니다.');
    }
    final data = decoded['schemaVersion'] == 1
        ? convertLegacyData(decoded)
        : decoded;
    final budgetAlertsEnabled = decoded['budgetAlertsEnabled'] ?? true;
    if (budgetAlertsEnabled is! bool) {
      throw const FormatException('예산 알림 설정이 올바르지 않아요.');
    }
    for (final table in _tables) {
      if (data[table] is! List) {
        throw FormatException('$table 데이터가 없습니다.');
      }
    }
    _detachMissingRefundSources(data);
    // Use the real SQLite schema in memory to validate constraints before
    // asking for confirmation or writing a safety backup.
    final validation = _appDatabase.createValidationDatabase();
    try {
      await _replaceRows(await validation.database, data);
    } finally {
      await validation.close();
    }
    return PreparedBackup._({
      ...data,
      'exportedAt': decoded['exportedAt'],
    }, budgetAlertsEnabled);
  }

  Future<void> restoreJson(List<int> bytes) async {
    await restorePrepared(await prepareRestore(bytes));
  }

  Future<String> restorePrepared(PreparedBackup backup) async {
    if (_restoreRunning) throw StateError('Restore already in progress.');
    _restoreRunning = true;
    try {
      final String location;
      try {
        location = await _fileStore.save(
          '복원전_백업_${_timestamp(_clock())}.json',
          await _exportJson(),
        );
      } catch (_) {
        throw const SafetyBackupException();
      }
      try {
        final createdName = p.basename(location);
        final saved = await _fileStore.listSafetyBackups();
        // Reserve one slot for the current snapshot even when ordering ties.
        for (final entry
            in saved.where((entry) => entry.name != createdName).skip(2)) {
          await _fileStore.deleteSafetyBackup(entry.id);
        }
      } catch (_) {
        _logMessage('Safety backup cleanup failed.');
      }
      await _replaceRows(await _appDatabase.database, backup._data);
      await _settings.setOnboardingCompleted();
      await _settings.setFirstRecordHintPending(false);
      await _settings.setBudgetAlertsEnabled(backup._budgetAlertsEnabled);
      return location;
    } finally {
      _restoreRunning = false;
    }
  }

  Future<void> _replaceRows(Database db, Map<String, Object?> data) async {
    await db.transaction((txn) async {
      await txn.execute('PRAGMA defer_foreign_keys = ON');
      await txn.update('transactions', {'refunded_expense_id': null});
      var missingTemplateOrder = false;
      var missingPaymentMethodOrder = false;
      for (final table in _tables.reversed) {
        await txn.delete(table);
      }
      for (final table in _tables) {
        final rows = data[table]! as List;
        for (final row in rows) {
          if (row is! Map) {
            throw FormatException('$table 데이터 형식이 잘못됐습니다.');
          }
          final values = Map<String, Object?>.from(row);
          if (table == 'expense_templates' &&
              !values.containsKey('sort_order')) {
            missingTemplateOrder = true;
          }
          if (table == 'payment_methods' && !values.containsKey('sort_order')) {
            missingPaymentMethodOrder = true;
          }
          if (table == 'categories') {
            final enabled = values.putIfAbsent('alerts_enabled', () => 1);
            if (enabled is! int || (enabled != 0 && enabled != 1)) {
              throw const FormatException('카테고리별 알림 설정이 올바르지 않아요.');
            }
          }
          if (table == 'transactions') {
            final date = values['occurred_at'];
            final amount = values['amount'];
            if (date is! String ||
                DateTime.tryParse(date) == null ||
                amount is! int ||
                amount <= 0) {
              throw const FormatException('거래 날짜 또는 금액이 올바르지 않습니다.');
            }
          }
          await txn.insert(
            table,
            values,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        }
      }
      if (missingTemplateOrder) await backfillTemplateOrder(txn);
      if (missingPaymentMethodOrder) await backfillPaymentMethodOrder(txn);
      // Reject deferred violations inside the transaction so replacement rolls
      // back cleanly rather than failing at COMMIT on a platform driver.
      if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw const FormatException('백업 데이터의 연결 정보가 올바르지 않습니다.');
      }
    });
  }

  Future<List<Map<String, Object?>>> _rowsForExport(
    DatabaseExecutor db,
    String table,
  ) {
    if (table == 'transactions') {
      return db.query(table, where: 'deleted_at IS NULL');
    }
    return db.query(table);
  }

  String _tempTimestamp() {
    final now = _clock();
    final id = now.microsecondsSinceEpoch;
    _lastTempExportId = id > _lastTempExportId ? id : _lastTempExportId + 1;
    return '${_timestamp(now)}_$_lastTempExportId';
  }

  String _timestamp(DateTime now) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  String _typeLabel(String type) => switch (type) {
    'expense' => '지출',
    'refund' => '환불',
    _ => type,
  };
}
