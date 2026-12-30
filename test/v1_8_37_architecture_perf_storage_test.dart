import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/services/storage_hygiene_service.dart';
import 'package:dont_forget/services/storage_maintenance_coordinator.dart';
import 'package:dont_forget/ui/widgets/task_workspace_bulk_postpone.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('v1.8.37 Architecture, performance & storage optimizations', () {
    test('Reminder.copyWith preserves cached subTasksView when subTasks unchanged', () {
      final original = Reminder(
        id: 'sub-1',
        taskTitle: 'Prepare architecture review',
        quadrantLevel: 2,
        subTasks: '["Audit DB","Split widgets","Measure RAM"]',
      );
      final cachedBefore = original.subTasksView;
      expect(cachedBefore, ['Audit DB', 'Split widgets', 'Measure RAM']);

      final pinned = original.copyWith(isPinned: true);
      expect(identical(pinned.subTasksView, cachedBefore), isTrue);

      final edited = original.copyWith(subTasks: '["Updated step"]');
      expect(identical(edited.subTasksView, cachedBefore), isFalse);
      expect(edited.subTasksView, ['Updated step']);
    });

    test('StorageHygieneService sweeps expired error_log.txt.prev & share/export staging while keeping active log', () async {
      final root = await Directory.systemTemp.createTemp('df-hygiene-130-');
      try {
        final tempDir = Directory(p.join(root.path, 'temp'))..createSync();
        final logsDir = Directory(p.join(root.path, 'logs'))..createSync();

        final activeLog = File(p.join(logsDir.path, 'error_log.txt'))
          ..writeAsStringSync('active log entry');
        final expiredPrevLog = File(p.join(logsDir.path, 'error_log.txt.prev'))
          ..writeAsStringSync('x' * 4096);
        final shareTemp = Directory(p.join(tempDir.path, 'dontforget-share-abc'))
          ..createSync();
        final shareFile = File(p.join(shareTemp.path, 'shared.bin'))
          ..writeAsBytesSync(List.filled(2048, 7));

        final now = DateTime(2030, 8, 1, 12, 0);
        final oldTime = now.subtract(const Duration(days: 20));
        await activeLog.setLastModified(oldTime);
        await expiredPrevLog.setLastModified(oldTime);
        await shareFile.setLastModified(oldTime);

        final service = StorageHygieneService(clock: () => now);
        final report = await service.sweep(
          tempDirectory: tempDir,
          logsDirectory: logsDir,
        );

        expect(activeLog.existsSync(), isTrue);
        expect(expiredPrevLog.existsSync(), isFalse);
        expect(shareTemp.existsSync(), isFalse);
        expect(report.removedFiles, 2);
        expect(report.removedDirectories, 1);
        expect(report.reclaimedBytes, 4096 + 2048);
      } finally {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      }
    });

    test('DatabaseHelper.releaseIdleMemory & StorageMaintenanceCoordinator trim memory and auto-compact freelist', () async {
      final dir = await Directory.systemTemp.createTemp('df-maint-130-');
      final tempDir = await Directory.systemTemp.createTemp('df-temp-130-');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      try {
        final gen = helper.captureGeneration();
        // Before DB handle opens, releaseIdleMemory is a clean no-op.
        expect(await helper.releaseIdleMemory(gen), isFalse);

        // Insert & delete enough rows to accumulate > 128 KiB of SQLite freelist pages.
        final payload = 'z' * 8192;
        await helper.writeTransaction(gen, (txn) async {
          for (var i = 0; i < 40; i++) {
            await txn.insert(
              'Reminders',
              Reminder(
                id: 'r-$i',
                taskTitle: 'Bulk item $i',
                taskSummary: payload,
                quadrantLevel: 3,
              ).toJson(),
            );
          }
        });
        await helper.writeTransaction(gen, (txn) async {
          await txn.delete('Reminders');
        });

        final beforeStats = await helper.inspectStorageStats(gen);
        expect(beforeStats.reclaimableBytes, greaterThanOrEqualTo(128 * 1024));

        var clockNow = DateTime(2030, 8, 1, 12, 0);
        final coordinator = StorageMaintenanceCoordinator(
          database: helper,
          tempDirectoryProvider: () async => tempDir,
          logsDirectoryProvider: () => null,
          clock: () => clockNow,
          autoCompactThresholdBytes: 128 * 1024,
        );

        final summary = await coordinator.runStartupMaintenance(
          gen,
          isActive: () => true,
        );
        expect(summary.compaction, isNotNull);
        expect(summary.compaction!.compacted, isTrue);
        expect(summary.compaction!.after.freelistCount, 0);
        expect(summary.compaction!.reclaimedBytes, greaterThan(0));

        // Verify schema 17 and rollback DELETE journal remain intact after VACUUM & shrink_memory.
        expect(await helper.releaseIdleMemory(gen), isTrue);
        final rawDb = await helper.database;
        final v = await rawDb.rawQuery('PRAGMA user_version');
        final j = await rawDb.rawQuery('PRAGMA journal_mode');
        final c = await rawDb.rawQuery('PRAGMA integrity_check');
        expect(v.single.values.single, DatabaseHelper.schemaVersion);
        expect(j.single.values.single.toString().toLowerCase(), 'delete');
        expect(c.single.values.single, 'ok');

        // Verify idle memory trim throttling & urgent bypass.
        StorageMaintenanceCoordinator.configureImageCacheBudget();
        expect(PaintingBinding.instance.imageCache.maximumSize, lessThanOrEqualTo(80));
        expect(
          PaintingBinding.instance.imageCache.maximumSizeBytes,
          lessThanOrEqualTo(36 * 1024 * 1024),
        );
        expect(await coordinator.trimIdleMemory(gen), isTrue);
        // Immediate non-urgent trim is throttled by cooldown.
        expect(await coordinator.trimIdleMemory(gen), isFalse);
        // Urgent memory pressure bypasses cooldown immediately.
        expect(await coordinator.trimIdleMemory(gen, urgent: true), isTrue);
        // After cooldown elapses, normal trim executes again.
        clockNow = clockNow.add(const Duration(seconds: 31));
        expect(await coordinator.trimIdleMemory(gen), isTrue);
      } finally {
        try {
          await helper.close(createBackup: false);
        } catch (_) {}
        if (await dir.exists()) await dir.delete(recursive: true);
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    });

    test('DatabaseHelper.close skips redundant mirror rewrite when createMirrorBackup already captured current write sequence', () async {
      final dir = await Directory.systemTemp.createTemp('df-mirror-dedup-130-');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      try {
        final gen = helper.captureGeneration();
        await helper.writeTransaction(gen, (txn) async {
          await txn.insert(
            'Reminders',
            Reminder(id: 'm1', taskTitle: 'Mirror check', quadrantLevel: 1).toJson(),
          );
        });
        await helper.createMirrorBackup();
        final snapshotFile = File(p.join(dir.path, 'ha_snapshot.json'));
        expect(await snapshotFile.exists(), isTrue);
        final snapshotBeforeClose = await snapshotFile.readAsString();

        // Wait briefly so a rewrite would produce a different UTC timestamp string.
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await helper.close(createBackup: true);

        final snapshotAfterClose = await snapshotFile.readAsString();
        expect(snapshotAfterClose, snapshotBeforeClose);
      } finally {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });

    test('WorkspaceBulkPostpone filters eligible overdue ordinary reminders accurately', () {
      final now = DateTime(2030, 8, 1, 12, 0);
      final overdue = Reminder(
        id: 'o1',
        taskTitle: 'Overdue task',
        quadrantLevel: 1,
        triggerTime: now.subtract(const Duration(hours: 2)),
      );
      final future = Reminder(
        id: 'f1',
        taskTitle: 'Future task',
        quadrantLevel: 2,
        triggerTime: now.add(const Duration(hours: 2)),
      );
      final done = Reminder(
        id: 'd1',
        taskTitle: 'Done task',
        quadrantLevel: 1,
        isCompleted: true,
        triggerTime: now.subtract(const Duration(hours: 3)),
      );
      expect(
        WorkspaceBulkPostpone.eligibleInList([overdue, future, done], now)
            .map((r) => r.id)
            .toList(),
        ['o1'],
      );
      expect(
        WorkspaceBulkPostpone.resolvePreset('in30m', now),
        now.add(const Duration(minutes: 30)),
      );
    });
  });
}
