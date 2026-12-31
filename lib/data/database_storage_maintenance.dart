part of 'database_helper.dart';

/// Snapshot of the primary SQLite database's physical size and free pages.
class DatabaseStorageStats {
  const DatabaseStorageStats({
    required this.databaseBytes,
    required this.pageSize,
    required this.pageCount,
    required this.freelistCount,
  });

  final int databaseBytes;
  final int pageSize;
  final int pageCount;
  final int freelistCount;

  int get reclaimableBytes => freelistCount * pageSize;
}

/// Outcome of an explicit or post-cleanup SQLite `VACUUM` compaction pass.
class DatabaseCompactionResult {
  const DatabaseCompactionResult({
    required this.before,
    required this.after,
    required this.compacted,
  });

  final DatabaseStorageStats before;
  final DatabaseStorageStats after;
  final bool compacted;

  int get reclaimedBytes {
    final delta = before.databaseBytes - after.databaseBytes;
    return delta > 0 ? delta : 0;
  }
}

/// Encodes a plain database snapshot map on a background isolate without
/// capturing any [DatabaseHelper] or SQLite handle in the closure scope.
Future<String> _encodeMirrorSnapshotOffMain(Map<String, Object?> snapshot) =>
    Isolate.run(() => jsonEncode(snapshot));

/// Isolated storage diagnostics, `VACUUM` compaction, idle RAM trimming, and
/// transactional mirror backups for [DatabaseHelper].
extension _DatabaseStorageMaintenance on DatabaseHelper {
  static int _pragmaInt(List<Map<String, Object?>> rows) {
    if (rows.isEmpty || rows.single.isEmpty) return 0;
    final value = rows.single.values.single;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? 0;
  }

  Future<DatabaseStorageStats> _readStorageStats(Database db) async {
    final pageSize = _pragmaInt(await db.rawQuery('PRAGMA page_size'));
    final pageCount = _pragmaInt(await db.rawQuery('PRAGMA page_count'));
    final freelistCount = _pragmaInt(
      await db.rawQuery('PRAGMA freelist_count'),
    );
    var fileBytes = pageCount * pageSize;
    final file = File(db.path);
    if (await file.exists()) {
      fileBytes = await file.length();
    }
    return DatabaseStorageStats(
      databaseBytes: fileBytes,
      pageSize: pageSize,
      pageCount: pageCount,
      freelistCount: freelistCount,
    );
  }

  Future<Directory> _storageDirectoryImpl(DataGeneration generation) =>
      runOperation(generation, () async => Directory(await _acquireOwnership()));

  Future<DatabaseStorageStats> _inspectStorageStatsImpl(
    DataGeneration generation,
  ) => runOperation(generation, () async {
    final db = await _openDatabase();
    return _readStorageStats(db);
  });

  Future<DatabaseCompactionResult> _compactDatabaseImpl(
    DataGeneration generation, {
    int minReclaimableBytes = 0,
    int? maxDatabaseBytes,
  }) => runOperation(generation, () async {
    final db = await _openDatabase();
    final before = await _readStorageStats(db);
    if (before.freelistCount <= 0 ||
        before.reclaimableBytes < minReclaimableBytes ||
        (maxDatabaseBytes != null &&
            before.pageCount * before.pageSize > maxDatabaseBytes)) {
      return DatabaseCompactionResult(
        before: before,
        after: before,
        compacted: false,
      );
    }
    _clearBootstrapCache();
    await db.execute('VACUUM');
    _writeSequence++;
    final after = await _readStorageStats(db);
    return DatabaseCompactionResult(
      before: before,
      after: after,
      compacted: true,
    );
  });

  Future<bool> _releaseIdleMemoryImpl(DataGeneration generation) =>
      runOperation(generation, () async {
        final db = _database;
        if (db == null) return false;
        await db.rawQuery('PRAGMA shrink_memory');
        return true;
      });

  Future<void> _createMirrorBackupEntry() {
    final generation = captureGeneration();
    return _backup ??= runOperation(
      generation,
      _createMirrorBackup,
    ).whenComplete(() => _backup = null);
  }

  Future<void> _createMirrorBackup() async {
    final db = await _openDatabase();
    await _backupDatabase(db);
  }

  Future<void> _backupDatabase(Database db) async {
    final dbDir = await _acquireOwnership();
    final mirrorPath = join(dbDir, 'dont_forget_v3.mirror.db');
    final snapshotPath = join(dbDir, 'ha_snapshot.json');
    final temporary = await Directory(dbDir).createTemp('backup-');
    Database? mirror;
    try {
      // One read transaction includes committed data and keeps all tables
      // from the same point in time. Never copy an open SQLite file directly.
      final capturedWriteSequence = _writeSequence;
      final data = await db.transaction(
        (txn) async => <String, Object?>{
          'version': DatabaseHelper.schemaVersion,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'settings': await txn.query('Settings'),
          'media_records': await txn.query('MediaRecords'),
          'reminders': await txn.query('Reminders'),
        },
      );
      final temporaryMirror = join(temporary.path, 'mirror.db');
      mirror = await (_factory ?? databaseFactory).openDatabase(
        temporaryMirror,
        options: OpenDatabaseOptions(
          version: DatabaseHelper.schemaVersion,
          onCreate: _createDB,
        ),
      );
      await mirror.transaction((txn) async {
        // Bound command memory while avoiding one isolate/platform round trip
        // per row. Every batch still belongs to this single SQL transaction.
        var batch = txn.batch();
        var queued = 0;
        for (final entry in const {
          'Settings': 'settings',
          'MediaRecords': 'media_records',
          'Reminders': 'reminders',
        }.entries) {
          batch.delete(entry.key);
          for (final row in data[entry.value] as List<Map<String, Object?>>) {
            batch.insert(entry.key, row);
            if (++queued == 512) {
              await batch.commit(noResult: true);
              batch = txn.batch();
              queued = 0;
            }
          }
        }
        if (queued > 0) {
          await batch.commit(noResult: true);
        }
      });
      final check = await mirror.rawQuery('PRAGMA integrity_check');
      if (check.length != 1 || check.single.values.single != 'ok') {
        throw StateError('Backup integrity check failed');
      }
      await mirror.close();
      mirror = null;
      final snapshot = File(join(temporary.path, 'snapshot.json'));
      final totalRows =
          (data['settings'] as List).length +
          (data['media_records'] as List).length +
          (data['reminders'] as List).length;
      final encodedSnapshot = totalRows >= 64
          ? await _encodeMirrorSnapshotOffMain(data)
          : jsonEncode(data);
      await snapshot.writeAsString(encodedSnapshot, flush: true);
      // Each artifact replaces its predecessor only after it is complete.
      await File(temporaryMirror).rename(mirrorPath);
      await snapshot.rename(snapshotPath);
      _lastBackedUpWriteSequence = capturedWriteSequence;
    } finally {
      try {
        await mirror?.close();
      } catch (_) {}
      try {
        if (await temporary.exists()) {
          await temporary.delete(recursive: true);
        }
      } catch (_) {}
    }
  }
}
