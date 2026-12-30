import 'dart:io';

import 'package:path/path.dart' as p;

import 'backup_cache_service.dart';

/// Summary of stale ephemeral artifacts reclaimed by [StorageHygieneService].
class StorageHygieneReport {
  const StorageHygieneReport({
    this.removedFiles = 0,
    this.removedDirectories = 0,
    this.reclaimedBytes = 0,
  });

  final int removedFiles;
  final int removedDirectories;
  final int reclaimedBytes;

  bool get isEmpty => removedFiles == 0 && removedDirectories == 0;
}

/// Conservatively sweeps abandoned temporary scratch artifacts left behind by
/// crashed recordings, interrupted mirror builds, backup inspections, and stale
/// export caches.
///
/// Strictly NEVER touches user media (`Documents/media`), the primary database,
/// `dont_forget_v3.mirror.db`, `ha_snapshot.json`, notification journals,
/// `recovery-*`, `schema-upgrade-*`, `pre-migration-*`, or any active export
/// directory registered in [BackupCacheService.activeDirectories].
class StorageHygieneService {
  StorageHygieneService({
    DateTime Function()? clock,
    this.orphanedTempRetention = const Duration(hours: 24),
    this.staleExportCacheRetention = const Duration(days: 7),
    this.staleLogRetention = const Duration(days: 14),
    Set<String>? activeBackupDirectories,
  }) : _clock = clock ?? DateTime.now,
       _activeBackupDirectories =
           activeBackupDirectories ?? BackupCacheService.activeDirectories;

  final DateTime Function() _clock;
  final Duration orphanedTempRetention;
  final Duration staleExportCacheRetention;
  final Duration staleLogRetention;
  final Set<String> _activeBackupDirectories;

  static final RegExp _ephemeralAudioPattern = RegExp(
    r'^(audio|snap)_[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\.(wav|m4a|aac)$',
  );
  static final RegExp _abandonedDbTempFilePattern = RegExp(
    r'^(\.dontforget-write-probe-\d+\.tmp|(?:device-[a-z-]+|notification-(?:epoch|journal))\.json\.[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\.tmp)$',
  );
  static const Set<String> _allowedMirrorTempFiles = {
    'mirror.db',
    'mirror.db-journal',
    'snapshot.json',
  };
  static const Set<String> _allowedExportCacheFiles = {
    'backup.partial',
    'backup.dfbackup',
  };

  /// Reclaims expired temporary artifacts under [tempDirectory] (and any
  /// distinct [extraTempDirectories] such as [Directory.systemTemp]), abandoned
  /// `backup-*` staging folders under [databaseDirectory], and expired rotated
  /// crash logs (`error_log.txt.prev`) under [logsDirectory].
  Future<StorageHygieneReport> sweep({
    Directory? tempDirectory,
    Iterable<Directory> extraTempDirectories = const [],
    Directory? databaseDirectory,
    Directory? logsDirectory,
    bool Function()? isCurrent,
  }) async {
    final now = _clock();
    final tempCutoff = now.subtract(orphanedTempRetention);
    final exportCutoff = now.subtract(staleExportCacheRetention);
    final logCutoff = now.subtract(staleLogRetention);
    var removedFiles = 0;
    var removedDirs = 0;
    var reclaimedBytes = 0;

    bool active() => isCurrent == null || isCurrent();

    if (databaseDirectory != null && active()) {
      final dbResult = await _sweepAbandonedMirrorTempDirs(
        databaseDirectory,
        cutoff: tempCutoff,
        isCurrent: active,
      );
      removedFiles += dbResult.removedFiles;
      removedDirs += dbResult.removedDirectories;
      reclaimedBytes += dbResult.reclaimedBytes;
    }

    final seenTempDirs = <String>{};
    final tempDirs = <Directory>[
      if (tempDirectory != null) tempDirectory,
      ...extraTempDirectories,
    ];
    for (final dir in tempDirs) {
      if (!active()) break;
      final normalized = p.normalize(dir.path);
      final key = Platform.isWindows ? normalized.toLowerCase() : normalized;
      if (!seenTempDirs.add(key)) continue;
      final tempResult = await _sweepTempDirectory(
        dir,
        tempCutoff: tempCutoff,
        exportCutoff: exportCutoff,
        isCurrent: active,
      );
      removedFiles += tempResult.removedFiles;
      removedDirs += tempResult.removedDirectories;
      reclaimedBytes += tempResult.reclaimedBytes;
    }

    if (logsDirectory != null && active()) {
      final logResult = await _sweepExpiredRotatedLogs(
        logsDirectory,
        cutoff: logCutoff,
        isCurrent: active,
      );
      removedFiles += logResult.removedFiles;
      removedDirs += logResult.removedDirectories;
      reclaimedBytes += logResult.reclaimedBytes;
    }

    return StorageHygieneReport(
      removedFiles: removedFiles,
      removedDirectories: removedDirs,
      reclaimedBytes: reclaimedBytes,
    );
  }

  /// Reclaims rotated `error_log.txt.prev` archives older than [cutoff] while
  /// always preserving the active `error_log.txt` for diagnostics.
  Future<StorageHygieneReport> _sweepExpiredRotatedLogs(
    Directory logsDirectory, {
    required DateTime cutoff,
    required bool Function() isCurrent,
  }) async {
    if (await FileSystemEntity.type(logsDirectory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const StorageHygieneReport();
    }
    if (!isCurrent()) return const StorageHygieneReport();
    final prev = File(p.join(logsDirectory.path, 'error_log.txt.prev'));
    try {
      if (await FileSystemEntity.type(prev.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return const StorageHygieneReport();
      }
      final stat = await prev.stat();
      if (stat.type == FileSystemEntityType.file &&
          stat.modified.isBefore(cutoff) &&
          isCurrent()) {
        await prev.delete();
        return StorageHygieneReport(
          removedFiles: 1,
          reclaimedBytes: stat.size,
        );
      }
    } catch (_) {}
    return const StorageHygieneReport();
  }

  Future<StorageHygieneReport> _sweepAbandonedMirrorTempDirs(
    Directory databaseDirectory, {
    required DateTime cutoff,
    required bool Function() isCurrent,
  }) async {
    if (await FileSystemEntity.type(
          databaseDirectory.path,
          followLinks: false,
        ) !=
        FileSystemEntityType.directory) {
      return const StorageHygieneReport();
    }
    var removedFiles = 0;
    var removedDirs = 0;
    var reclaimedBytes = 0;
    try {
      await for (final entity in databaseDirectory.list(followLinks: false)) {
        if (!isCurrent()) break;
        final name = p.basename(entity.path);
        if (entity is File && _abandonedDbTempFilePattern.hasMatch(name)) {
          try {
            final stat = await entity.stat();
            if (stat.type == FileSystemEntityType.file &&
                stat.modified.isBefore(cutoff)) {
              await entity.delete();
              removedFiles++;
              reclaimedBytes += stat.size;
            }
          } catch (_) {}
          continue;
        }
        if (entity is! Directory) continue;
        // Only temp directories created by DatabaseHelper._backupDatabase().
        // Never touch recovery-*, schema-upgrade-*, or pre-migration-* folders.
        if (!name.startsWith('backup-')) continue;
        final res = await _removeWhitelistedTempDir(
          entity,
          cutoff: cutoff,
          allowedFileNames: _allowedMirrorTempFiles,
          maxFiles: 4,
          isCurrent: isCurrent,
        );
        removedFiles += res.removedFiles;
        removedDirs += res.removedDirectories;
        reclaimedBytes += res.reclaimedBytes;
      }
    } catch (_) {
      // Directory listing failure must never affect normal app flow.
    }
    return StorageHygieneReport(
      removedFiles: removedFiles,
      removedDirectories: removedDirs,
      reclaimedBytes: reclaimedBytes,
    );
  }

  Future<StorageHygieneReport> _sweepTempDirectory(
    Directory tempDirectory, {
    required DateTime tempCutoff,
    required DateTime exportCutoff,
    required bool Function() isCurrent,
  }) async {
    if (await FileSystemEntity.type(tempDirectory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const StorageHygieneReport();
    }
    var removedFiles = 0;
    var removedDirs = 0;
    var reclaimedBytes = 0;
    try {
      await for (final entity in tempDirectory.list(followLinks: false)) {
        if (!isCurrent()) break;
        final name = p.basename(entity.path);
        if (entity is File && _ephemeralAudioPattern.hasMatch(name)) {
          try {
            final stat = await entity.stat();
            if (stat.type == FileSystemEntityType.file &&
                stat.modified.isBefore(tempCutoff)) {
              await entity.delete();
              removedFiles++;
              reclaimedBytes += stat.size;
            }
          } catch (_) {}
          continue;
        }
        if (entity is Directory &&
            (name.startsWith('dontforget-inspect-') ||
                name.startsWith('dontforget-backup-inspection-') ||
                name.startsWith('dontforget-reference-read-') ||
                name.startsWith('dontforget-share-') ||
                name.startsWith('dontforget-export-') ||
                name.startsWith('dontforget-calendar-export-') ||
                name.startsWith('dontforget-template-export-'))) {
          final res = await _removeExpiredTempTree(
            entity,
            cutoff: tempCutoff,
            isCurrent: isCurrent,
          );
          removedFiles += res.removedFiles;
          removedDirs += res.removedDirectories;
          reclaimedBytes += res.reclaimedBytes;
          continue;
        }
        if (entity is Directory && name == 'dontforget-backup-cache') {
          final res = await _sweepBackupCacheRoot(
            entity,
            cutoff: exportCutoff,
            isCurrent: isCurrent,
          );
          removedFiles += res.removedFiles;
          removedDirs += res.removedDirectories;
          reclaimedBytes += res.reclaimedBytes;
        }
      }
    } catch (_) {}
    return StorageHygieneReport(
      removedFiles: removedFiles,
      removedDirectories: removedDirs,
      reclaimedBytes: reclaimedBytes,
    );
  }

  Future<StorageHygieneReport> _sweepBackupCacheRoot(
    Directory cacheRoot, {
    required DateTime cutoff,
    required bool Function() isCurrent,
  }) async {
    var removedFiles = 0;
    var removedDirs = 0;
    var reclaimedBytes = 0;
    try {
      await for (final namespace in cacheRoot.list(followLinks: false)) {
        if (!isCurrent()) break;
        if (namespace is! Directory) continue;
        await for (final entry in namespace.list(followLinks: false)) {
          if (!isCurrent()) break;
          if (entry is! Directory) continue;
          if (!p.basename(entry.path).startsWith('export-')) continue;
          if (_activeBackupDirectories.any((d) => p.equals(d, entry.path))) {
            continue;
          }
          final res = await _removeWhitelistedTempDir(
            entry,
            cutoff: cutoff,
            allowedFileNames: _allowedExportCacheFiles,
            maxFiles: 2,
            isCurrent: isCurrent,
          );
          removedFiles += res.removedFiles;
          removedDirs += res.removedDirectories;
          reclaimedBytes += res.reclaimedBytes;
        }
      }
    } catch (_) {}
    return StorageHygieneReport(
      removedFiles: removedFiles,
      removedDirectories: removedDirs,
      reclaimedBytes: reclaimedBytes,
    );
  }

  Future<StorageHygieneReport> _removeWhitelistedTempDir(
    Directory directory, {
    required DateTime cutoff,
    required Set<String> allowedFileNames,
    required int maxFiles,
    required bool Function() isCurrent,
  }) async {
    try {
      final dirStat = await directory.stat();
      if (dirStat.type != FileSystemEntityType.directory) {
        return const StorageHygieneReport();
      }
      final children = await directory.list(followLinks: false).toList();
      if (children.length > maxFiles) return const StorageHygieneReport();
      DateTime? latestFileModified;
      final filesToDelete = <(File file, int bytes)>[];
      for (final child in children) {
        if (child is! File) return const StorageHygieneReport();
        if (!allowedFileNames.contains(p.basename(child.path))) {
          return const StorageHygieneReport();
        }
        final stat = await child.stat();
        if (stat.type != FileSystemEntityType.file) {
          return const StorageHygieneReport();
        }
        if (latestFileModified == null ||
            stat.modified.isAfter(latestFileModified)) {
          latestFileModified = stat.modified;
        }
        filesToDelete.add((child, stat.size));
      }
      final effectiveModified = latestFileModified ?? dirStat.modified;
      if (!effectiveModified.isBefore(cutoff) || !isCurrent()) {
        return const StorageHygieneReport();
      }
      var removedFiles = 0;
      var reclaimedBytes = 0;
      for (final (file, bytes) in filesToDelete) {
        await file.delete();
        removedFiles++;
        reclaimedBytes += bytes;
      }
      await directory.delete();
      return StorageHygieneReport(
        removedFiles: removedFiles,
        removedDirectories: 1,
        reclaimedBytes: reclaimedBytes,
      );
    } catch (_) {
      return const StorageHygieneReport();
    }
  }

  Future<StorageHygieneReport> _removeExpiredTempTree(
    Directory directory, {
    required DateTime cutoff,
    required bool Function() isCurrent,
  }) async {
    try {
      final dirStat = await directory.stat();
      if (dirStat.type != FileSystemEntityType.directory) {
        return const StorageHygieneReport();
      }
      DateTime? latestFileModified;
      var totalFiles = 0;
      var totalBytes = 0;
      await for (final entity in directory.list(
        recursive: true,
        followLinks: false,
      )) {
        if (!isCurrent()) return const StorageHygieneReport();
        final stat = await entity.stat();
        if (stat.type == FileSystemEntityType.link) {
          return const StorageHygieneReport();
        }
        if (stat.type == FileSystemEntityType.file) {
          if (latestFileModified == null ||
              stat.modified.isAfter(latestFileModified)) {
            latestFileModified = stat.modified;
          }
          totalFiles++;
          totalBytes += stat.size;
        }
      }
      final effectiveModified = latestFileModified ?? dirStat.modified;
      if (!effectiveModified.isBefore(cutoff) || !isCurrent()) {
        return const StorageHygieneReport();
      }
      await directory.delete(recursive: true);
      return StorageHygieneReport(
        removedFiles: totalFiles,
        removedDirectories: 1,
        reclaimedBytes: totalBytes,
      );
    } catch (_) {
      return const StorageHygieneReport();
    }
  }
}
