import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import '../models/media_record.dart';
import '../models/reminder.dart';
import '../models/settings.dart';
import '../models/legacy_credentials.dart';
import '../models/task_details.dart';
import '../services/security/credential_store.dart';
import '../services/notification_epoch_store.dart';
import '../services/device_window_preferences_store.dart';
import '../services/notification_journal.dart';
import '../services/storage_directory_lease.dart';
import 'schema_14_compatibility.dart';
import 'schema_15_compatibility.dart';
import 'database_location_migrator.dart';

part 'database_access.dart';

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

class DatabaseHelper {
  static const schemaVersion = 17;
  static final DatabaseHelper instance = DatabaseHelper._init();
  Database? _database;
  Future<Database>? _opening;
  Future<void>? _backup;
  Future<void>? _closing;
  _AccessState _accessState = _AccessState.ready;
  int _generation = 0;
  int _activeOperations = 0;
  Completer<void>? _drained;
  DatabaseMaintenanceLease? _maintenance;
  Future<String>? _ownershipOpening;
  String? _ownedDirectory;
  StorageDirectoryLease? _ownershipLock;
  NotificationEpochStore? _notificationEpochStore;
  DeviceWindowPreferencesStore? _deviceWindowPreferences;
  NotificationJournal? _notificationJournal;
  int? _bootstrapGeneration;
  Map<String, Object?>? _bootstrapSettingsRow;
  Map<String, Object?>? _bootstrapDraftsRow;
  List<MediaRecord>? _bootstrapMediaRecords;
  List<Reminder>? _bootstrapReminders;
  static final Map<String, DatabaseHelper> _directoryOwners = {};
  static final Object _operationZoneKey = Object();
  final String? _directory;
  String? _portableOverrideDirectory;
  final DatabaseFactory? _factory;
  final bool migrateNotificationJournal;
  final CredentialStore credentialStore;

  DatabaseHelper._init()
    : _directory = null,
      _factory = null,
      credentialStore = const SystemCredentialStore(),
      migrateNotificationJournal = Platform.isMacOS;

  @visibleForTesting
  DatabaseHelper.forTesting(
    String directory,
    DatabaseFactory factory, {
    this.migrateNotificationJournal = false,
    CredentialStore? credentialStore,
  }) : _directory = directory,
       credentialStore =
           credentialStore ?? MemoryCredentialStore.forTesting(directory),
       _factory = factory;

  /// Background intent storage is outside business data. Isolated helpers keep
  /// every operational sidecar in their temp directory, never user support.
  Future<Directory> get notificationActionQueueDirectory async {
    if (_directory != null) return Directory(_directory);
    final portableRoot = _activeWindowsPortableRoot();
    if (portableRoot != null) {
      await portableRoot.create(recursive: true);
      return portableRoot;
    }
    return await getApplicationSupportDirectory();
  }

  /// True when running on Windows outside protected system/installer folders
  /// and `<exe_dir>` is writable for an explicit user-selected `portable_data`
  /// storage directory without modifying `%APPDATA%`.
  bool canOfferWindowsPortableFallback() {
    if (!Platform.isWindows || _directory != null) return false;
    if (_activeWindowsPortableRoot() != null) return false;
    final exeDir = _windowsExecutableDirectory();
    if (exeDir == null) return false;
    final normalized = canonicalize(exeDir);
    for (final envKey in [
      'ProgramFiles',
      'ProgramFiles(x86)',
      'ProgramW6432',
      'SystemRoot',
      'WINDIR',
    ]) {
      final value = Platform.environment[envKey];
      if (value != null && value.isNotEmpty) {
        final root = canonicalize(value);
        if (normalized == root || isWithin(root, normalized)) return false;
      }
    }
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null && localAppData.isNotEmpty) {
      final installedRoot = canonicalize(join(localAppData, 'Programs'));
      if (normalized == installedRoot || isWithin(installedRoot, normalized)) {
        return false;
      }
    }
    try {
      final probe = File(
        join(exeDir, '.dontforget-portable-probe-$pid.tmp'),
      );
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Switches this process to `<exe_dir>\portable_data\databases` after an
  /// explicit user confirmation on [StorageUnavailableScreen], leaving any
  /// existing `%APPDATA%` recovery or migration files completely untouched.
  Future<Directory> activateWindowsPortableDirectory() async {
    if (!Platform.isWindows || _directory != null) {
      throw UnsupportedError('Portable directory mode is Windows-only.');
    }
    final exeDir = _windowsExecutableDirectory();
    if (exeDir == null) {
      throw const FileSystemException('Executable directory unavailable');
    }
    try {
      await _closeDatabase();
    } catch (_) {}
    try {
      await _releaseOwnership();
    } catch (_) {}
    final portableDatabases = Directory(
      join(exeDir, 'portable_data', 'databases'),
    );
    await portableDatabases.create(recursive: true);
    _portableOverrideDirectory = portableDatabases.path;
    _clearBootstrapCache();
    _accessState = _AccessState.ready;
    _generation++;
    return portableDatabases;
  }

  static String? _windowsExecutableDirectory() {
    if (!Platform.isWindows) return null;
    try {
      final exe = Platform.resolvedExecutable;
      if (exe.isEmpty) return null;
      return dirname(exe);
    } catch (_) {
      return null;
    }
  }

  Directory? _activeWindowsPortableRoot() {
    if (!Platform.isWindows || _directory != null) return null;
    if (_portableOverrideDirectory != null) {
      return Directory(dirname(_portableOverrideDirectory!));
    }
    final exeDir = _windowsExecutableDirectory();
    if (exeDir == null) return null;
    final portableRoot = Directory(join(exeDir, 'portable_data'));
    if (Platform.environment['DONTFORGET_PORTABLE'] == '1') {
      return portableRoot;
    }
    try {
      if (portableRoot.existsSync()) return portableRoot;
    } catch (_) {}
    return null;
  }

  /// Device geometry is outside the business DB and its backups. Keep each
  /// operation admitted until file I/O finishes, so maintenance and shutdown
  /// drain it before releasing process ownership. No SQL/schema migration.
  bool get hasAcquiredOwnership => _ownershipLock != null;

  double? tryReadUiScaleSync() {
    if (_accessState != _AccessState.ready || _ownershipLock == null) {
      return null;
    }
    try {
      final store = _deviceWindowPreferences ??= DeviceWindowPreferencesStore(
        _ownershipLock!,
      );
      return store.readUiScaleSync();
    } catch (_) {
      return null;
    }
  }

  bool tryWriteUiScaleSync(double scale) {
    if (_accessState != _AccessState.ready || _ownershipLock == null) {
      return false;
    }
    try {
      final store = _deviceWindowPreferences ??= DeviceWindowPreferencesStore(
        _ownershipLock!,
      );
      store.writeUiScaleSync(scale);
      return true;
    } catch (_) {
      return false;
    }
  }

  ({String? mode})? tryReadNotificationPolicySync() {
    if (_accessState != _AccessState.ready || _ownershipLock == null) {
      return null;
    }
    try {
      final store = _deviceWindowPreferences ??= DeviceWindowPreferencesStore(
        _ownershipLock!,
      );
      return (mode: store.readNotificationPolicySync());
    } catch (_) {
      return null;
    }
  }

  bool tryWriteNotificationPolicySync(String? mode) {
    if (_accessState != _AccessState.ready || _ownershipLock == null) {
      return false;
    }
    try {
      final store = _deviceWindowPreferences ??= DeviceWindowPreferencesStore(
        _ownershipLock!,
      );
      store.writeNotificationPolicySync(mode);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<T> withDeviceWindowPreferences<T>(
    Future<T> Function(DeviceWindowPreferencesStore) action,
  ) => runOperation(captureGeneration(), () async {
    await _acquireOwnership();
    final store = _deviceWindowPreferences ??= DeviceWindowPreferencesStore(
      _ownershipLock!,
    );
    return store.run(action);
  });

  /// Raw handles are only available on an explicitly isolated test helper.
  @visibleForTesting
  Future<Database> get database {
    if (_directory == null) {
      throw StateError('Use scoped database operations.');
    }
    return runOperation(captureGeneration(), _openDatabase);
  }

  DataGeneration captureGeneration() {
    _checkReady();
    return DataGeneration._(this, _generation);
  }

  bool isCurrent(DataGeneration generation) =>
      _accessState == _AccessState.ready &&
      identical(generation._owner, this) &&
      generation._value == _generation;

  void checkGeneration(DataGeneration generation) {
    _checkReady();
    if (!identical(generation._owner, this) ||
        generation._value != _generation) {
      throw const DatabaseAccessException(DatabaseAccessError.staleGeneration);
    }
  }

  void _checkReady() {
    if (_accessState == _AccessState.faulted) {
      throw const DatabaseAccessException(DatabaseAccessError.faulted);
    }
    if (_accessState != _AccessState.ready) {
      throw const DatabaseAccessException(DatabaseAccessError.maintenance);
    }
  }

  /// Includes non-SQL side effects in maintenance draining without opening a DB.
  Future<T> runOperation<T>(
    DataGeneration generation,
    Future<T> Function() operation,
  ) {
    final inherited = Zone.current[_operationZoneKey];
    final nested =
        inherited is _OperationAdmission &&
        inherited.active &&
        identical(inherited.helper, this) &&
        identical(inherited.generation, generation);
    if (!nested) checkGeneration(generation);
    _activeOperations++;
    final admission = _OperationAdmission(this, generation);
    return runZoned(() async {
      try {
        return await operation();
      } finally {
        admission.active = false;
        _activeOperations--;
        if (_activeOperations == 0) {
          _drained?.complete();
          _drained = null;
        }
      }
    }, zoneValues: {_operationZoneKey: admission});
  }

  Future<T> read<T>(
    DataGeneration generation,
    Future<T> Function(DatabaseExecutor) operation,
  ) => runOperation(generation, () async {
    final scope = _ScopedExecutor(await _openDatabase(), writable: false);
    try {
      return await operation(scope);
    } finally {
      await scope.finish();
    }
  });

  void _clearBootstrapCache() {
    _bootstrapGeneration = null;
    _bootstrapSettingsRow = null;
    _bootstrapDraftsRow = null;
    _bootstrapMediaRecords = null;
    _bootstrapReminders = null;
  }

  /// One-shot handoff from StorageBootstrap so initial provider loads avoid
  /// re-scanning and re-parsing all three tables. Any write, maintenance or
  /// close invalidates every remaining slot immediately.
  void cacheBootstrapSnapshot(
    DataGeneration generation, {
    required Map<String, Object?>? defaultSettingsRow,
    required List<MediaRecord> mediaRecords,
    required List<Reminder> reminders,
  }) {
    if (!isCurrent(generation)) return;
    _bootstrapGeneration = generation._value;
    _bootstrapSettingsRow = defaultSettingsRow == null
        ? null
        : Map<String, Object?>.of(defaultSettingsRow);
    _bootstrapDraftsRow = defaultSettingsRow == null
        ? null
        : Map<String, Object?>.of(defaultSettingsRow);
    _bootstrapMediaRecords = List<MediaRecord>.of(mediaRecords);
    _bootstrapReminders = List<Reminder>.of(reminders);
  }

  bool _bootstrapValid(DataGeneration generation) =>
      isCurrent(generation) && _bootstrapGeneration == generation._value;

  /// Non-consuming read of the persisted language from the bootstrap snapshot
  /// so startup subsystems (e.g. NotificationService) initialize directly in
  /// the user's locale without a redundant second initialization pass.
  String? peekBootstrapLanguage(DataGeneration generation) {
    if (!_bootstrapValid(generation)) return null;
    final row = _bootstrapSettingsRow ?? _bootstrapDraftsRow;
    final lang = row?['language'];
    return lang is String && lang.isNotEmpty ? lang : null;
  }

  Map<String, Object?>? takeBootstrapSettingsRow(DataGeneration generation) {
    if (!_bootstrapValid(generation)) {
      _clearBootstrapCache();
      return null;
    }
    final row = _bootstrapSettingsRow;
    _bootstrapSettingsRow = null;
    return row;
  }

  Map<String, Object?>? takeBootstrapDraftsRow(DataGeneration generation) {
    if (!_bootstrapValid(generation)) {
      _clearBootstrapCache();
      return null;
    }
    final row = _bootstrapDraftsRow;
    _bootstrapDraftsRow = null;
    return row;
  }

  List<MediaRecord>? takeBootstrapMediaRecords(DataGeneration generation) {
    if (!_bootstrapValid(generation)) {
      _clearBootstrapCache();
      return null;
    }
    final records = _bootstrapMediaRecords;
    _bootstrapMediaRecords = null;
    return records;
  }

  List<Reminder>? takeBootstrapReminders(DataGeneration generation) {
    if (!_bootstrapValid(generation)) {
      _clearBootstrapCache();
      return null;
    }
    final reminders = _bootstrapReminders;
    _bootstrapReminders = null;
    return reminders;
  }

  int _writeSequence = 0;
  int _lastBackedUpWriteSequence = -1;

  /// Consistent read-only transaction snapshot across tables without dirtying
  /// [_writeSequence] or invalidating [_bootstrapCache].
  Future<T> readTransaction<T>(
    DataGeneration generation,
    Future<T> Function(Transaction) operation,
  ) => runOperation(generation, () async {
    final db = await _openDatabase();
    return db.transaction((txn) async {
      final scope = _ScopedExecutor(txn, writable: false);
      try {
        return await operation(scope);
      } finally {
        await scope.finish();
      }
    });
  });

  Future<T> writeTransaction<T>(
    DataGeneration generation,
    Future<T> Function(Transaction) operation,
  ) => runOperation(generation, () async {
    _clearBootstrapCache();
    final db = await _openDatabase();
    final result = await db.transaction((txn) async {
      final scope = _ScopedExecutor(txn, writable: true);
      try {
        return await operation(scope);
      } finally {
        await scope.finish();
      }
    });
    _writeSequence++;
    return result;
  });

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

  /// Resolves the owned database directory under generation admission so
  /// housekeeping sweeps never touch paths outside the active data store.
  Future<Directory> storageDirectory(DataGeneration generation) =>
      runOperation(generation, () async => Directory(await _acquireOwnership()));

  /// Reads SQLite page allocation and reclaimable freelist size without
  /// modifying the database or altering schema/journal state.
  Future<DatabaseStorageStats> inspectStorageStats(DataGeneration generation) =>
      runOperation(generation, () async {
        final db = await _openDatabase();
        return _readStorageStats(db);
      });

  /// Reclaims deleted SQLite freelist pages via `VACUUM` while preserving
  /// frozen schema version 17, rollback journal mode, and table layout.
  ///
  /// Never invokes `PRAGMA optimize` or creates auxiliary statistics tables.
  Future<DatabaseCompactionResult> compactDatabase(
    DataGeneration generation, {
    int minReclaimableBytes = 0,
  }) => runOperation(generation, () async {
    final db = await _openDatabase();
    final before = await _readStorageStats(db);
    if (before.freelistCount <= 0 ||
        before.reclaimableBytes < minReclaimableBytes) {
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

  Future<void> _waitForOperations() {
    if (_activeOperations == 0) return Future<void>.value();
    return (_drained ??= Completer<void>()).future;
  }

  void _checkOutsideOperation() {
    final admission = Zone.current[_operationZoneKey];
    if (admission is _OperationAdmission &&
        admission.active &&
        identical(admission.helper, this)) {
      throw StateError('Cannot drain a database operation from itself.');
    }
  }

  Future<DatabaseMaintenanceLease> beginMaintenance() {
    _checkOutsideOperation();
    _checkReady();
    _accessState = _AccessState.maintenance;
    _clearBootstrapCache();
    _generation++;
    return _beginMaintenance();
  }

  Future<DatabaseMaintenanceLease> _beginMaintenance() async {
    try {
      await _waitForOperations();
      final directory = await _acquireOwnership();
      return _maintenance = DatabaseMaintenanceLease._(this, directory);
    } catch (_) {
      _accessState = _AccessState.faulted;
      rethrow;
    }
  }

  /// Obtains process ownership before startup inspects a recovery journal.
  /// This does not open, initialize, or migrate the database.
  Future<String> acquireOwnership() =>
      runOperation(captureGeneration(), _acquireOwnership);

  /// Reads only the local notification identity, never business rows. Recovery
  /// needs this sidecar while its SQL gate is closed, including on cold startup.
  /// A live maintenance lease retains exclusive ownership during the file I/O.
  Future<String> readNotificationEpoch() {
    return _notificationOperation(
      _readAdmittedNotificationEpoch,
      _readOwnedNotificationEpoch,
    );
  }

  /// Keeps local platform bookkeeping inside the same process ownership and
  /// maintenance admission as notification epoch reads, including recovery.
  Future<T> withNotificationJournal<T>(
    Future<T> Function(NotificationJournal) action,
  ) {
    Future<T> owned() {
      final directory = _ownedDirectory;
      final ownerKey = directory == null
          ? null
          : (Platform.isWindows ? canonicalize(directory) : directory);
      if (directory == null ||
          _ownershipLock == null ||
          !identical(_directoryOwners[ownerKey], this)) {
        throw const DatabaseAccessException(
          DatabaseAccessError.ownedByAnotherProcess,
        );
      }
      return action(_notificationJournal!);
    }

    Future<T> admitted() async {
      await _acquireOwnership();
      return owned();
    }

    return _notificationOperation(admitted, owned);
  }

  Future<T> _notificationOperation<T>(
    Future<T> Function() admitted,
    Future<T> Function() owned,
  ) {
    if (_accessState == _AccessState.faulted) {
      throw const DatabaseAccessException(DatabaseAccessError.faulted);
    }
    if (_accessState == _AccessState.closing) {
      throw const DatabaseAccessException(DatabaseAccessError.maintenance);
    }
    final inherited = Zone.current[_operationZoneKey];
    if (inherited is _OperationAdmission &&
        inherited.active &&
        identical(inherited.helper, this)) {
      // Already admitted side effects must be able to finish while maintenance
      // waits for them. The nested operation remains part of that same drain.
      return runOperation(inherited.generation, admitted);
    }
    if (_accessState == _AccessState.ready) {
      return runOperation(captureGeneration(), admitted);
    }
    final lease = _maintenance;
    if (_accessState == _AccessState.maintenance && lease != null) {
      return lease._performNotification(owned);
    }
    // A new caller cannot join the gap while earlier operations are draining
    // and no exclusive maintenance lease has been issued yet.
    throw const DatabaseAccessException(DatabaseAccessError.maintenance);
  }

  Future<String> _readAdmittedNotificationEpoch() async {
    await _acquireOwnership();
    return _readOwnedNotificationEpoch();
  }

  Future<String> _readOwnedNotificationEpoch() {
    final directory = _ownedDirectory;
    final ownerKey = directory == null
        ? null
        : (Platform.isWindows ? canonicalize(directory) : directory);
    if (directory == null ||
        _ownershipLock == null ||
        !identical(_directoryOwners[ownerKey], this)) {
      throw const DatabaseAccessException(
        DatabaseAccessError.ownedByAnotherProcess,
      );
    }
    // Cache the serializer, not the identity: every call reads the durable
    // file so an epoch rotated by recovery is visible immediately.
    final store = _notificationEpochStore ??= NotificationEpochStore(
      Directory(directory),
    );
    return store.readOrCreate();
  }

  Future<String> _acquireOwnership() {
    if (_ownedDirectory != null) return Future.value(_ownedDirectory!);
    return _ownershipOpening ??= _lockDirectory().whenComplete(() {
      _ownershipOpening = null;
    });
  }

  Future<String> _lockDirectory() async {
    final directory = await _getDatabaseDirectory();
    final canonical = await StorageDirectoryLease.resolveCanonicalDirectoryPath(
      Directory(directory),
    );
    final ownerKey = Platform.isWindows ? canonicalize(canonical) : canonical;
    if (_directoryOwners.containsKey(ownerKey)) {
      throw const DatabaseAccessException(
        DatabaseAccessError.ownedByAnotherProcess,
      );
    }
    _directoryOwners[ownerKey] = this;
    StorageDirectoryLease? handle;
    try {
      handle = await StorageDirectoryLease.acquire(Directory(canonical));
      try {
        _notificationJournal = await NotificationJournal.openOwned(
          handle,
          migrateLegacy: migrateNotificationJournal,
        );
      } catch (_) {
        throw const DatabaseRecoveryRequiredException();
      }
      _ownershipLock = handle;
      _ownedDirectory = canonical;
      return canonical;
    } catch (error) {
      try {
        await handle?.close();
      } catch (_) {}
      if (identical(_directoryOwners[ownerKey], this)) {
        _directoryOwners.remove(ownerKey);
      }
      if (error is DatabaseRecoveryRequiredException) rethrow;
      throw const DatabaseAccessException(
        DatabaseAccessError.ownedByAnotherProcess,
      );
    }
  }

  Future<void> _releaseOwnership() async {
    final directory = _ownedDirectory;
    final handle = _ownershipLock;
    final journal = _notificationJournal;
    if (handle == null) return;
    Object? firstError;
    StackTrace? firstStack;
    try {
      try {
        await journal?.close();
      } catch (e, st) {
        firstError = e;
        firstStack = st;
      }
      try {
        await handle.close();
      } catch (e, st) {
        firstError ??= e;
        firstStack ??= st;
      }
    } finally {
      _ownershipLock = null;
      _notificationEpochStore = null;
      _deviceWindowPreferences = null;
      _notificationJournal = null;
      _ownedDirectory = null;
      if (directory != null) {
        final ownerKey = Platform.isWindows
            ? canonicalize(directory)
            : directory;
        if (identical(_directoryOwners[ownerKey], this)) {
          _directoryOwners.remove(ownerKey);
        }
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstStack!);
    }
  }

  Future<Database> _openDatabase({
    bool allowRecovery = false,
    bool migrate = true,
  }) async {
    if (_database != null) return _database!;
    final opening = _opening ??= _initDB(
      allowRecovery: allowRecovery,
      migrate: migrate,
    );
    try {
      return _database = await opening;
    } finally {
      if (identical(_opening, opening)) _opening = null;
    }
  }

  Future<String> _getDatabaseDirectory() async {
    if (_directory != null) {
      await Directory(_directory).create(recursive: true);
      return _directory;
    }
    if (Platform.isWindows) {
      final portableRoot = _activeWindowsPortableRoot();
      if (portableRoot != null) {
        final portableDbDir = Directory(join(portableRoot.path, 'databases'));
        await portableDbDir.create(recursive: true);
        return portableDbDir.path;
      }
    }
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final dbDirectory = Platform.isWindows
          ? await _resolveWindowsSystemDatabaseDirectory()
          : await _resolvePosixDesktopDatabaseDirectory();
      // On Windows the sqflite default is relative to the working directory,
      // which varies with shortcuts and protocol activation. Surface the
      // storage screen instead of silently opening a store there.
      if (dbDirectory == null && Platform.isWindows) {
        throw const FileSystemException(
          'No writable database directory is available',
        );
      }
      final target = dbDirectory ?? await sqflite.getDatabasesPath();
      final normalizedTarget = normalize(absolute(target));
      final candidates = [
        for (final candidate in DatabaseLocationMigrator.getLegacyCandidates(
          developmentRoot: _tryCurrentDirectoryPath(),
        ))
          if (!equals(normalize(absolute(candidate)), normalizedTarget))
            candidate,
      ];
      // Resolve migration and recovery before acquiring the selected store.
      // Keep the old working-directory store last, after installed locations.
      return DatabaseLocationMigrator.resolveAndMigrate(
        targetDir: target,
        candidateLegacyDirs: candidates,
      );
    }
    return await sqflite.getDatabasesPath();
  }

  static String? _tryCurrentDirectoryPath() {
    try {
      return Directory.current.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolvePosixDesktopDatabaseDirectory() async {
    try {
      final supportDir = await getApplicationSupportDirectory();
      final directory = Directory(join(supportDir.path, 'databases'));
      await directory.create(recursive: true);
      return directory.path;
    } catch (_) {
      return null;
    }
  }

  /// Resolves the Windows database directory while defending against:
  /// 1. `PathProviderWindows` truncating `GetModuleFileName(..., MAX_PATH)` on
  ///    deep (>260-char) portable extraction directories on Windows 10;
  /// 2. Inaccessible or read-only corporate/redirected Roaming `AppData` when
  ///    no existing database or recovery journal is present there yet.
  Future<String?> _resolveWindowsSystemDatabaseDirectory() async {
    final candidates = <String>[];
    try {
      final supportDir = await getApplicationSupportDirectory();
      final normalizedSupport = normalize(supportDir.path);
      final parts = split(normalizedSupport);
      final hasExpectedIdentity =
          parts.length >= 2 &&
          parts[parts.length - 2].toLowerCase() == 'com.yarnway.dontforget' &&
          parts.last.toLowerCase() == 'dontforget';
      if (hasExpectedIdentity) {
        candidates.add(join(normalizedSupport, 'databases'));
      } else {
        final appData = Platform.environment['APPDATA'];
        if (appData != null && appData.isNotEmpty) {
          candidates.add(
            join(
              appData,
              'com.yarnway.dontforget',
              'DontForget',
              'databases',
            ),
          );
        }
        candidates.add(join(normalizedSupport, 'databases'));
      }
    } catch (_) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        candidates.add(
          join(appData, 'com.yarnway.dontforget', 'DontForget', 'databases'),
        );
      }
    }
    final localAppData =
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'];
    if (localAppData != null && localAppData.isNotEmpty) {
      candidates.add(join(localAppData, 'DontForget', 'databases'));
    }
    // `<exe_dir>\portable_data` is never chosen implicitly. Creating it here
    // would switch every later launch to an empty portable store; the storage
    // screen offers that directory only after explicit user confirmation.

    for (final candidatePath in candidates) {
      final dir = Directory(candidatePath);
      final bool exists;
      try {
        exists = await dir.exists();
      } on FileSystemException {
        continue;
      }
      if (exists) {
        // An existing directory that cannot be listed may still hold the
        // user's database. Fail closed instead of opening an empty store
        // elsewhere and splitting data between two locations.
        final hasExistingEntries = await dir
            .list(followLinks: false)
            .any((entry) => !basename(entry.path).startsWith(_writeProbePrefix));
        if (hasExistingEntries) {
          // Never skip a directory that already holds data or recovery files.
          return dir.path;
        }
      }
      try {
        if (!exists) await dir.create(recursive: true);
        final probe = File(join(dir.path, '$_writeProbePrefix$pid.tmp'));
        await probe.writeAsString('ok', flush: true);
        await probe.delete();
        return dir.path;
      } on FileSystemException {
        continue;
      }
    }
    return null;
  }

  static const _writeProbePrefix = '.dontforget-write-probe-';

  void _initializeFactory() {
    // Initialize FFI for desktop platforms
    if (_factory == null &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<Database> _initDB({
    bool allowRecovery = false,
    bool migrate = true,
  }) async {
    _initializeFactory();
    final dbDir = await _acquireOwnership();
    if (!allowRecovery && await _hasRecoveryJournal(dbDir)) {
      throw const DatabaseRecoveryRequiredException();
    }
    final targetPath = join(dbDir, DatabaseLocationMigrator.databaseFileName);

    // An open failure may be a permission/lock/migration error. Never replace
    // the user's database with an older backup merely because opening failed.
    return (_factory ?? databaseFactory).openDatabase(
      targetPath,
      options: OpenDatabaseOptions(
        version: migrate ? schemaVersion : null,
        readOnly: !migrate,
        onCreate: migrate ? _createDB : null,
        onUpgrade: migrate ? _upgradeDB : null,
        onOpen: migrate
            ? (db) async {
                // Session-only performance pragmas: never alter rollback
                // journal mode, header bytes [18..19], durability, or schema.
                await db.rawQuery('PRAGMA cache_size = -8000');
                await db.rawQuery('PRAGMA temp_store = MEMORY');
                await db.rawQuery('PRAGMA busy_timeout = 5000');
              }
            : null,
        onDowngrade: migrate
            ? (db, oldVersion, newVersion) async {
                throw StateError('Database belongs to a newer app version.');
              }
            : null,
      ),
    );
  }

  static Future<bool> _hasRecoveryJournal(String directory) async =>
      await FileSystemEntity.type(
        join(directory, 'recovery.pending.json'),
        followLinks: false,
      ) !=
      FileSystemEntityType.notFound;

  Future<void> createMirrorBackup() {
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
          'version': schemaVersion,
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
          version: schemaVersion,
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
      await snapshot.writeAsString(jsonEncode(data), flush: true);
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

  Future _createDB(Database db, int version) async {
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
    ).createTemp('schema-upgrade-v$oldVersion-to-v$schemaVersion-');
    final file = File(join(directory.path, 'snapshot.json'));
    await file.writeAsBytes(bytes, flush: true);
    final expectedHash = sha256.convert(bytes);
    if (sha256.convert(await file.readAsBytes()) != expectedHash) {
      throw StateError('Upgrade rollback snapshot verification failed.');
    }
    await File(join(directory.path, 'manifest.json')).writeAsString(
      jsonEncode({
        'sourceSchema': oldVersion,
        'targetSchema': schemaVersion,
        'snapshotSha256': expectedHash.toString(),
        'containsCredentials': (rows['settings'] as List).any(
          (row) => (row['api_key'] as String? ?? '').isNotEmpty,
        ),
      }),
      flush: true,
    );
  }

  Future _upgradeDB(Database db, int oldVersion, int newVersion) async {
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

  static bool _columnMatches(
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

  /// Normal shutdown creates the existing mirror backup unless explicitly
  /// disabled by a caller such as a read-only CLI command.
  Future<void> close({bool createBackup = true}) {
    if (_closing != null) return _closing!;
    _checkOutsideOperation();
    if (_accessState == _AccessState.maintenance) {
      throw const DatabaseAccessException(DatabaseAccessError.maintenance);
    }
    final wasFaulted = _accessState == _AccessState.faulted;
    final pendingBackup = _backup;
    _accessState = wasFaulted ? _AccessState.faulted : _AccessState.closing;
    _clearBootstrapCache();
    _generation++;
    return _closing =
        _close(
          backup: createBackup && !wasFaulted,
          pendingBackup: pendingBackup,
        ).whenComplete(() {
          _closing = null;
          if (_accessState == _AccessState.closing) {
            _accessState = _AccessState.ready;
          }
        });
  }

  Future<void> _close({
    required bool backup,
    required Future<void>? pendingBackup,
  }) async {
    try {
      await _waitForOperations();
      final hadPendingBackup = pendingBackup != null;
      if (pendingBackup != null) await pendingBackup;
      final db = _database;
      // Avoid running a second back-to-back mirror backup when an in-flight
      // createMirrorBackup() already captured the latest write sequence.
      final alreadyFresh =
          hadPendingBackup && _lastBackedUpWriteSequence == _writeSequence;
      if (backup && db != null && !alreadyFresh) {
        await _backupDatabase(db);
      }
    } finally {
      Object? closeError;
      StackTrace? closeStack;
      try {
        await _closeDatabase();
      } catch (e, st) {
        closeError = e;
        closeStack = st;
      }
      try {
        await _releaseOwnership();
      } catch (e, st) {
        closeError ??= e;
        closeStack ??= st;
      }
      if (closeError != null) {
        _accessState = _AccessState.faulted;
        Error.throwWithStackTrace(closeError, closeStack!);
      }
    }
  }

  Future<void> _closeDatabase() async {
    final db = _database;
    if (db == null) return;
    await db.close();
    _database = null;
  }
}
