part of 'database_helper.dart';

/// Isolated schema creation, pre-migration rollback snapshots, and v4..v17
/// upgrade migrations for [DatabaseHelper].
extension _DatabaseSchema on DatabaseHelper {
  Future<void> _createDB(Database db, int version) async {
    const idType = 'TEXT PRIMARY KEY';
    const textType = 'TEXT NOT NULL';
    const integerType = 'INTEGER NOT NULL';
    const boolType = 'BOOLEAN NOT NULL';

    await db.execute('''
CREATE TABLE Settings (
  id $textType,
  api_key TEXT,
  base_url TEXT,
  model_name TEXT,
  language TEXT,
  ai_profiles_json TEXT NOT NULL DEFAULT '[]',
  ai_fallback_enabled INTEGER NOT NULL DEFAULT 0,
  appearance TEXT NOT NULL DEFAULT 'system',
  input_send_mode TEXT NOT NULL DEFAULT 'enter',
  workspace_drafts_json TEXT,
  speech_config_json TEXT NOT NULL DEFAULT '{}'
)
''');

    await db.insert('Settings', AppSettings.defaults().toJson());

    await db.execute('''
CREATE TABLE MediaRecords (
  id $idType,
  type $textType,
  content_or_path $textType,
  created_at $textType
)
''');

    await db.execute('''
CREATE TABLE Reminders (
  id $idType,
  record_id TEXT,
  task_title $textType,
  task_summary TEXT,
  quadrant_level $integerType,
  urgency_level TEXT,
  importance_level TEXT,
  trigger_time TEXT,
  trigger_time_origin TEXT NOT NULL DEFAULT 'unknown',
  event_time TEXT,
  recurrence_event_anchor_time TEXT,
  suggested_trigger_time TEXT,
  source_text TEXT,
  capture_proposal_json TEXT,
  word_progress_json TEXT,
  details_json TEXT,
  capture_pending INTEGER NOT NULL DEFAULT 0,
  is_pinned INTEGER NOT NULL DEFAULT 0,
  is_completed $boolType,
  is_recurring INTEGER DEFAULT 0,
  recurrence_rule TEXT DEFAULT 'none',
  recurrence_description TEXT,
  is_emotion_filtered INTEGER DEFAULT 0,
  sub_tasks TEXT,
  created_at TEXT,
  review_level INTEGER DEFAULT 0,
  next_review_at TEXT,
  review_notifications_enabled INTEGER NOT NULL DEFAULT 0,
  original_quadrant_level INTEGER,
  is_dynamically_promoted INTEGER DEFAULT 0,
  linked_task_ids TEXT,
  context_trigger TEXT,
  notice_revision INTEGER NOT NULL DEFAULT 0,
  notice_acknowledged_at TEXT,
  upcoming_dismissed_at TEXT,
  snoozed_at TEXT,
  recurrence_anchor_time TEXT,
  FOREIGN KEY (record_id) REFERENCES MediaRecords (id) ON DELETE CASCADE
)
''');
  }

  Future<void> _preserveUpgradeSnapshot(Database db, int oldVersion) async {
    // Called inside SQLite's migration transaction, before any schema/data edit.
    // This is a logical snapshot, never a copy of an open SQLite file. Failure
    // aborts the upgrade. Unique directories preserve earlier rollback copies.
    final rows = <String, Object?>{
      'version': oldVersion,
      'timestamp': DateTime.now().toIso8601String(),
      'settings': await db.query('Settings'),
      'media_records': await db.query('MediaRecords'),
      'reminders': await db.query('Reminders'),
    };
    final bytes = utf8.encode(jsonEncode(rows));
    final directory = await Directory(
      dirname(db.path),
    ).createTemp('schema-upgrade-v$oldVersion-to-v${DatabaseHelper.schemaVersion}-');
    final file = File(join(directory.path, 'snapshot.json'));
    await file.writeAsBytes(bytes, flush: true);
    final expectedHash = sha256.convert(bytes);
    if (sha256.convert(await file.readAsBytes()) != expectedHash) {
      throw StateError('Upgrade rollback snapshot verification failed.');
    }
    await File(join(directory.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'sourceSchema': oldVersion,
        'targetSchema': DatabaseHelper.schemaVersion,
        'snapshotSha256': expectedHash.toString(),
        'containsCredentials': (rows['settings'] as List).any(
          (row) => (row['api_key'] as String? ?? '').isNotEmpty,
        ),
      }),
      flush: true,
    );
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    await _preserveUpgradeSnapshot(db, oldVersion);
    if (oldVersion < 9) {
      // These columns are new in v9. Let failures roll back the entire
      // migration instead of hiding an incomplete reminder-state schema.
      await db.execute(
        'ALTER TABLE Reminders ADD COLUMN notice_revision INTEGER NOT NULL DEFAULT 0',
      );
      for (final column in [
        'notice_acknowledged_at',
        'upcoming_dismissed_at',
        'snoozed_at',
        'recurrence_anchor_time',
      ]) {
        await db.execute('ALTER TABLE Reminders ADD COLUMN $column TEXT');
      }
    }
    if (oldVersion < 8) {
      final settings = await db.query('Settings');
      for (final row in settings) {
        if (isLegacyBundledCredential(row['api_key'] as String? ?? '')) {
          await db.update(
            'Settings',
            {'api_key': ''},
            where: 'id = ?',
            whereArgs: [row['id']],
          );
        }
      }
    }

    if (oldVersion < 10) {
      await db.execute(
        "ALTER TABLE Settings ADD COLUMN ai_profiles_json TEXT NOT NULL DEFAULT '[]'",
      );
      await db.execute(
        'ALTER TABLE Settings ADD COLUMN ai_fallback_enabled INTEGER NOT NULL DEFAULT 0',
      );
      for (final row in await db.query('Settings')) {
        final legacy = Map<String, dynamic>.from(row)
          ..remove('ai_profiles_json');
        final migrated = AppSettings.fromJson(legacy).toJson();
        await db.update(
          'Settings',
          {
            'ai_profiles_json': migrated['ai_profiles_json'],
            'ai_fallback_enabled': 0,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    }

    if (oldVersion < 11) {
      await db.execute(
        "ALTER TABLE Settings ADD COLUMN appearance TEXT NOT NULL DEFAULT 'system'",
      );
    }
    if (oldVersion < 12) {
      await db.execute(
        "ALTER TABLE Settings ADD COLUMN input_send_mode TEXT NOT NULL DEFAULT 'enter'",
      );
    }
    if (oldVersion < 13) {
      await db.execute(
        'ALTER TABLE Reminders ADD COLUMN review_notifications_enabled INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (oldVersion < 14) {
      // Historical times cannot be reliably classified from their text.
      await db.execute(
        "ALTER TABLE Reminders ADD COLUMN trigger_time_origin TEXT NOT NULL DEFAULT 'unknown'",
      );
    }
    if (oldVersion < 15) {
      // Version 14 was produced by two independent branches. Never infer its
      // shape from the number alone, or silently upgrade a partial hybrid.
      final shape = oldVersion < 14
          ? Schema14Shape.reminderOrigin
          : await _identifySchema14(db);
      for (final statement in schema14UpgradeStatements(shape)) {
        await db.execute(statement);
      }
    }
    if (oldVersion < 16) {
      final shape = oldVersion < 15
          ? Schema15Shape.recordReminder
          : await _identifySchema15(db);
      for (final statement in schema15UpgradeStatements(shape)) {
        await db.execute(statement);
      }
    }

    if (oldVersion < 17) {
      await db.execute(
        "ALTER TABLE Settings ADD COLUMN speech_config_json TEXT NOT NULL DEFAULT '{}' ",
      );
    }

    if (oldVersion < 4) {
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN is_recurring INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN recurrence_rule TEXT DEFAULT "none"',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN recurrence_description TEXT',
        );
      } catch (_) {}
    }
    if (oldVersion < 5) {
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN is_emotion_filtered INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Reminders ADD COLUMN sub_tasks TEXT');
      } catch (_) {}
      try {
        await db.execute('ALTER TABLE Reminders ADD COLUMN created_at TEXT');
      } catch (_) {}
    }
    if (oldVersion < 6) {
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN review_level INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN next_review_at TEXT',
        );
      } catch (_) {}
    }
    if (oldVersion < 7) {
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN original_quadrant_level INTEGER',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN is_dynamically_promoted INTEGER DEFAULT 0',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN linked_task_ids TEXT',
        );
      } catch (_) {}
      try {
        await db.execute(
          'ALTER TABLE Reminders ADD COLUMN context_trigger TEXT',
        );
      } catch (_) {}
      try {
        await db.execute(
          'UPDATE Reminders SET original_quadrant_level = quadrant_level WHERE original_quadrant_level IS NULL',
        );
      } catch (_) {}
    }
  }

  Future<List<Map<String, Object?>>> _readTableColumns(
    Database db,
    String table,
    int schemaNumber,
  ) async {
    var result = await db.rawQuery('PRAGMA table_xinfo($table)');
    if (result.isEmpty) {
      result = await db.rawQuery('PRAGMA table_info($table)');
    }
    if (result.any((row) => (row['hidden'] ?? 0) != 0)) {
      throw StateError('Unsupported version $schemaNumber database structure.');
    }
    return result;
  }

  bool _columnMatches(
    List<Map<String, Object?>> rows,
    String name,
    String type,
    int notNull,
    Object? defaultValue,
  ) {
    final field = rows.singleWhere((row) => row['name'] == name);
    return (field['type'] as String).toUpperCase() == type &&
        field['notnull'] == notNull &&
        field['dflt_value'] == defaultValue &&
        field['pk'] == 0;
  }

  Future<Schema15Shape> _identifySchema15(Database db) async {
    final settings = await _readTableColumns(db, 'Settings', 15);
    final reminders = await _readTableColumns(db, 'Reminders', 15);
    final shape = identifySchema15(
      settingsColumns: settings.map((r) => r['name'] as String).toSet(),
      reminderColumns: reminders.map((r) => r['name'] as String).toSet(),
    );
    if (shape == null) {
      throw StateError('Unsupported version 15 database structure.');
    }
    if (!_columnMatches(settings, 'workspace_drafts_json', 'TEXT', 0, null)) {
      throw StateError('Unsupported version 15 database structure.');
    }
    for (final name in const [
      'event_time',
      'recurrence_event_anchor_time',
      'suggested_trigger_time',
      'source_text',
      'capture_proposal_json',
      'word_progress_json',
    ]) {
      if (!_columnMatches(reminders, name, 'TEXT', 0, null)) {
        throw StateError('Unsupported version 15 database structure.');
      }
    }
    for (final name in const ['capture_pending', 'is_pinned']) {
      if (!_columnMatches(reminders, name, 'INTEGER', 1, '0')) {
        throw StateError('Unsupported version 15 database structure.');
      }
    }
    final column = reminders.singleWhere(
      (r) =>
          r['name'] ==
          (shape == Schema15Shape.recordReminder
              ? 'trigger_time_origin'
              : 'details_json'),
    );
    if ((column['type'] as String).toUpperCase() != 'TEXT' ||
        column['pk'] != 0 ||
        column['notnull'] != (shape == Schema15Shape.recordReminder ? 1 : 0) ||
        column['dflt_value'] !=
            (shape == Schema15Shape.recordReminder ? "'unknown'" : null)) {
      throw StateError('Unsupported version 15 database structure.');
    }
    if (shape == Schema15Shape.recordReminder) {
      final invalid = await db.rawQuery(
        "SELECT id FROM Reminders WHERE trigger_time_origin NOT IN ('unknown', 'manual', 'aiSuggested') LIMIT 1",
      );
      if (invalid.isNotEmpty) throw StateError('Invalid reminder time origin.');
    } else {
      for (final row in await db.rawQuery(
        'SELECT details_json FROM Reminders WHERE details_json IS NOT NULL',
      )) {
        TaskDetails.decode(row['details_json'] as String);
      }
    }
    return shape;
  }

  Future<Schema14Shape> _identifySchema14(Database db) async {
    final settings = await _readTableColumns(db, 'Settings', 14);
    final reminders = await _readTableColumns(db, 'Reminders', 14);
    final shape = identifySchema14(
      settingsColumns: settings.map((row) => row['name'] as String).toSet(),
      reminderColumns: reminders.map((row) => row['name'] as String).toSet(),
    );
    if (shape == null) {
      throw StateError('Unsupported version 14 database structure.');
    }

    if (shape == Schema14Shape.reminderOrigin) {
      if (!_columnMatches(
        reminders,
        'trigger_time_origin',
        'TEXT',
        1,
        "'unknown'",
      )) {
        throw StateError('Unsupported version 14 database structure.');
      }
      final invalid = await db.rawQuery(
        "SELECT id FROM Reminders WHERE trigger_time_origin NOT IN ('unknown', 'manual', 'aiSuggested') LIMIT 1",
      );
      if (invalid.isNotEmpty) throw StateError('Invalid reminder time origin.');
    } else {
      if (!_columnMatches(settings, 'workspace_drafts_json', 'TEXT', 0, null)) {
        throw StateError('Unsupported version 14 database structure.');
      }
      for (final name in const [
        'event_time',
        'recurrence_event_anchor_time',
        'suggested_trigger_time',
        'source_text',
      ]) {
        if (!_columnMatches(reminders, name, 'TEXT', 0, null)) {
          throw StateError('Unsupported version 14 database structure.');
        }
      }
      for (final name in [
        if (shape.hasProposal) 'capture_proposal_json',
        if (shape.hasWordProgress) 'word_progress_json',
      ]) {
        if (!_columnMatches(reminders, name, 'TEXT', 0, null)) {
          throw StateError('Unsupported version 14 database structure.');
        }
      }
      for (final name in const ['capture_pending', 'is_pinned']) {
        if (!_columnMatches(reminders, name, 'INTEGER', 1, '0')) {
          throw StateError('Unsupported version 14 database structure.');
        }
      }
    }
    return shape;
  }
}
