import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/database_helper.dart';
import 'storage_hygiene_service.dart';

/// Outcome of a startup storage maintenance pass (ephemeral sweep + optional
/// SQLite freelist compaction).
class StartupMaintenanceSummary {
  const StartupMaintenanceSummary({
    this.hygiene = const StorageHygieneReport(),
    this.compaction,
  });

  final StorageHygieneReport hygiene;
  final DatabaseCompactionResult? compaction;

  int get totalReclaimedBytes =>
      hygiene.reclaimedBytes + (compaction?.reclaimedBytes ?? 0);
}

/// Decoupled architectural coordinator for storage hygiene, automatic idle
/// SQLite freelist compaction, image cache budgeting, and idle RAM trimming.
///
/// Keeps lifecycle orchestration out of [MyApp] and guarantees every database
/// operation stays strictly bounded by [DataGeneration].
class StorageMaintenanceCoordinator {
  StorageMaintenanceCoordinator({
    required this.database,
    StorageHygieneService? hygieneService,
    Future<Directory?> Function()? tempDirectoryProvider,
    Directory? Function()? systemTempDirectoryProvider,
    Directory? Function()? logsDirectoryProvider,
    DateTime Function()? clock,
    this.autoCompactThresholdBytes = 128 * 1024,
    this.idleTrimCooldown = const Duration(seconds: 30),
  }) : _hygiene = hygieneService ?? StorageHygieneService(clock: clock),
       _tempDirectoryProvider = tempDirectoryProvider ?? _defaultTempDir,
       _systemTempDirectoryProvider =
           systemTempDirectoryProvider ?? _defaultSystemTempDir,
       _logsDirectoryProvider = logsDirectoryProvider ?? _defaultLogsDir,
       _clock = clock ?? DateTime.now;

  final DatabaseHelper database;
  final StorageHygieneService _hygiene;
  final Future<Directory?> Function() _tempDirectoryProvider;
  final Directory? Function() _systemTempDirectoryProvider;
  final Directory? Function() _logsDirectoryProvider;
  final DateTime Function() _clock;
  final int autoCompactThresholdBytes;
  final Duration idleTrimCooldown;

  DateTime? _lastIdleTrimAt;

  /// Bounds Flutter's global decoded-image cache so long-lived desktop tray
  /// sessions and mobile devices never accumulate 100 MiB of stale bitmaps.
  static void configureImageCacheBudget({
    int maxImages = 80,
    int maxBytes = 36 * 1024 * 1024,
  }) {
    final cache = PaintingBinding.instance.imageCache;
    if (cache.maximumSize > maxImages) {
      cache.maximumSize = maxImages;
    }
    if (cache.maximumSizeBytes > maxBytes) {
      cache.maximumSizeBytes = maxBytes;
    }
  }

  static Future<Directory?> _defaultTempDir() async {
    try {
      return await getTemporaryDirectory();
    } catch (_) {
      return null;
    }
  }

  static Directory? _defaultSystemTempDir() {
    try {
      return Directory.systemTemp;
    } catch (_) {
      return null;
    }
  }

  static Directory? _defaultLogsDir() {
    try {
      if (Platform.isWindows) {
        final exe = Platform.resolvedExecutable;
        if (exe.isNotEmpty) {
          final portableLogs = Directory(
            p.join(p.dirname(exe), 'portable_data', 'logs'),
          );
          if (portableLogs.existsSync()) return portableLogs;
        }
        final base =
            Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'] ??
            Platform.environment['USERPROFILE'];
        if (base != null && base.isNotEmpty) {
          return Directory(p.join(base, 'DontForget', 'logs'));
        }
      } else if (Platform.isLinux || Platform.isMacOS) {
        final home = Platform.environment['HOME'];
        if (home != null && home.isNotEmpty) {
          return Directory(p.join(home, '.dontforget', 'logs'));
        }
      }
    } catch (_) {}
    return null;
  }

  /// Sweeps abandoned temporary files and expired rotated crash logs, then
  /// conservatively compacts SQLite freelist pages if >= [autoCompactThresholdBytes].
  Future<StartupMaintenanceSummary> runStartupMaintenance(
    DataGeneration generation, {
    required bool Function() isActive,
  }) async {
    if (!isActive() || !database.isCurrent(generation)) {
      return const StartupMaintenanceSummary();
    }
    final dbDir = await database.storageDirectory(generation);
    if (!isActive() || !database.isCurrent(generation)) {
      return const StartupMaintenanceSummary();
    }
    final tempDir = await _tempDirectoryProvider();
    final systemTempDir = _systemTempDirectoryProvider();
    final logsDir = _logsDirectoryProvider();
    if (!isActive() || !database.isCurrent(generation)) {
      return const StartupMaintenanceSummary();
    }
    final hygiene = await _hygiene.sweep(
      tempDirectory: tempDir,
      extraTempDirectories: [if (systemTempDir != null) systemTempDir],
      databaseDirectory: dbDir,
      logsDirectory: logsDir,
      isCurrent: () => isActive() && database.isCurrent(generation),
    );

    DatabaseCompactionResult? compaction;
    if (isActive() && database.isCurrent(generation)) {
      try {
        compaction = await database.compactDatabase(
          generation,
          minReclaimableBytes: autoCompactThresholdBytes,
        );
      } catch (_) {
        // Compaction is strictly best-effort and never disrupts startup.
      }
    }
    return StartupMaintenanceSummary(hygiene: hygiene, compaction: compaction);
  }

  /// Trims decoded image cache and releases unused SQLite in-RAM page cache
  /// when the app enters background/tray or receives an OS memory-pressure hint.
  Future<bool> trimIdleMemory(
    DataGeneration? generation, {
    bool urgent = false,
  }) async {
    final now = _clock();
    if (!urgent &&
        _lastIdleTrimAt != null &&
        now.difference(_lastIdleTrimAt!) < idleTrimCooldown) {
      return false;
    }
    _lastIdleTrimAt = now;

    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.clear();
      if (urgent) {
        cache.clearLiveImages();
      }
    } catch (_) {}

    if (generation != null && database.isCurrent(generation)) {
      try {
        await database.releaseIdleMemory(generation);
      } catch (_) {}
    }
    return true;
  }
}
