import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/services/dynamic_urgency_service.dart';
import 'package:dont_forget/services/lan_sync/lan_sync_merge.dart';
import 'package:dont_forget/services/recovery/backup_inspector.dart';
import 'package:dont_forget/services/storage_hygiene_service.dart';
import 'package:dont_forget/services/task_workspace_projection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Model & service hot-path optimizations', () {
    test('Reminder.samePersistedState matches mapEquals(toJson()) and preserves cached details', () {
      final now = DateTime(2026, 6, 1, 9, 30);
      final base = Reminder(
        id: 'rem-1',
        taskTitle: 'Morning review',
        taskSummary: 'Check metrics',
        quadrantLevel: 2,
        triggerTime: now,
        eventTime: now.add(const Duration(minutes: 15)),
        linkedTaskIds: const ['a', 'b'],
        detailsJson: const TaskDetails(
          project: 'Core',
          tags: ['perf'],
        ).encode(),
      );
      final cachedBefore = base.details;
      final renamed = base.copyWith(taskTitle: 'Morning review updated');
      expect(identical(renamed.details, cachedBefore), isTrue);

      final clone = Reminder.fromJson(base.toJson());
      expect(base.samePersistedState(clone), isTrue);
      expect(mapEquals(base.toJson(), clone.toJson()), isTrue);

      expect(base.samePersistedState(renamed), isFalse);
      final utcTrigger = base.copyWith(triggerTime: now.toUtc());
      expect(
        base.samePersistedState(utcTrigger),
        mapEquals(base.toJson(), utcTrigger.toJson()),
      );
    });

    test('TaskDetails.decode preserves concrete generic types for empty lists', () {
      final decoded = TaskDetails.decode(
        const TaskDetails(project: 'EmptyLists').encode(),
      );
      final attachments = decoded.attachmentIds.toList()..add('media-1');
      final tags = decoded.tags.toList()..add('tag-1');
      final checklist = decoded.checklist.toList()
        ..add(const ChecklistItem('c1', 'item'));
      final history = decoded.history.toList()
        ..add(TaskEvent('created', DateTime.utc(2026, 6, 1)));
      expect(attachments, ['media-1']);
      expect(tags, ['tag-1']);
      expect(checklist.single.id, 'c1');
      expect(history.single.action, 'created');
    });

    test('DynamicUrgencyService.evaluatePromotions returns identical list on no-op', () {
      final tasks = [
        Reminder(
          id: 'q1',
          taskTitle: 'Already Q1',
          quadrantLevel: 1,
          createdAt: DateTime.now().subtract(const Duration(days: 5)),
        ),
        Reminder(
          id: 'q2-fresh',
          taskTitle: 'Fresh Q2',
          quadrantLevel: 2,
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      ];
      final result = const DynamicUrgencyService().evaluatePromotions(tasks);
      expect(identical(result, tasks), isTrue);
    });

    test('LanSyncMergeEngine medication completion writes dose_taken_at into details.data', () async {
      final dir = await Directory.systemTemp.createTemp('df-lan-med-test-');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      try {
        final gen = helper.captureGeneration();
        final scheduled = DateTime(2026, 6, 1, 8, 0);
        final completedAt = DateTime(2026, 6, 1, 8, 5);
        final local = Reminder(
          id: 'med-1',
          taskTitle: 'Take Vitamin D',
          quadrantLevel: 1,
          triggerTime: scheduled,
          eventTime: scheduled,
          isCompleted: false,
          detailsJson: const TaskDetails(
            kind: 'medication',
            planId: 'plan-1',
            data: {'medicine': 'Vitamin D'},
          ).encode(),
        );
        final peer = local.copyWith(
          isCompleted: true,
          detailsJson: local.details
              .record('taken', completedAt, scheduled: scheduled)
              .patch({
                'completed_at': completedAt.toIso8601String(),
                'dose_outcome': 'taken',
                'data': {
                  ...local.details.data,
                  'dose_taken_at': completedAt.toIso8601String(),
                },
              })
              .encode(),
        );
        await helper.writeTransaction(gen, (txn) async {
          await txn.insert('Reminders', local.toJson());
          await LanSyncMergeEngine.merge(txn, [peer]);
        });
        final rows = await helper.read(gen, (db) => db.query('Reminders'));
        expect(rows, hasLength(1));
        final saved = Reminder.fromJson(rows.single);
        expect(saved.isCompleted, isTrue);
        expect(saved.details.doseOutcome, 'taken');
        expect(
          saved.details.data['dose_taken_at'],
          completedAt.toIso8601String(),
        );
      } finally {
        try {
          await helper.close(createBackup: false);
        } catch (_) {}
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    });
  });

  group('TaskWorkspaceProjection', () {
    test('projects today, future, missed, all, completed, and board consistently', () {
      final now = DateTime(2026, 6, 1, 10, 0);
      final urgentToday = Reminder(
        id: 't-urgent',
        taskTitle: 'Urgent today',
        quadrantLevel: 1,
        triggerTime: DateTime(2026, 6, 1, 12, 0),
      );
      final overdue = Reminder(
        id: 't-overdue',
        taskTitle: 'Overdue',
        quadrantLevel: 2,
        triggerTime: DateTime(2026, 6, 1, 8, 0),
      );
      final tomorrow = Reminder(
        id: 't-tomorrow',
        taskTitle: 'Tomorrow',
        quadrantLevel: 2,
        triggerTime: DateTime(2026, 6, 2, 9, 0),
      );
      final nextMonth = Reminder(
        id: 't-later',
        taskTitle: 'Later',
        quadrantLevel: 3,
        triggerTime: DateTime(2026, 7, 1, 9, 0),
      );
      final completed = Reminder(
        id: 't-done',
        taskTitle: 'Done',
        quadrantLevel: 2,
        isCompleted: true,
        detailsJson: TaskDetails(completedAt: DateTime(2026, 6, 1, 9, 0)).encode(),
      );
      final all = [nextMonth, tomorrow, overdue, urgentToday, completed];

      final todayProj = TaskWorkspaceProjection.build(
        reminders: all,
        view: 'today',
        showCompleted: false,
        now: now,
      );
      expect(todayProj.todayCount, 2);
      expect(todayProj.futureCount, 2);
      expect(todayProj.completedCount, 1);
      expect(todayProj.activeAllCount, 4);
      expect(todayProj.completed, isEmpty);
      expect(todayProj.rowIndexByTaskId.keys, {'t-urgent', 't-overdue'});

      final futureProj = TaskWorkspaceProjection.build(
        reminders: all,
        view: 'future',
        showCompleted: false,
        now: now,
      );
      expect(
        futureProj.rows.whereType<Reminder>().map((r) => r.id).toList(),
        ['t-tomorrow', 't-later'],
      );

      final missedProj = TaskWorkspaceProjection.build(
        reminders: all,
        view: 'missed',
        showCompleted: false,
        now: now,
      );
      expect(
        missedProj.rows.whereType<Reminder>().map((r) => r.id).toList(),
        ['t-overdue'],
      );

      final boardProj = TaskWorkspaceProjection.build(
        reminders: all,
        view: 'board',
        showCompleted: false,
        now: now,
      );
      expect(boardProj.rows, isEmpty);
      expect(boardProj.activeAllCount, 4);

      final completedProj = TaskWorkspaceProjection.build(
        reminders: all,
        view: 'completed',
        showCompleted: false,
        now: now,
      );
      expect(completedProj.completed.map((r) => r.id).toList(), ['t-done']);
    });
  });

  group('Database compaction & BackupInspector compatibility', () {
    test('compactDatabase reclaims freelist pages and keeps schema 17 valid', () async {
      final dir = await Directory.systemTemp.createTemp('df-compact-test-');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      try {
        final gen = helper.captureGeneration();
        final bigPayload = 'x' * 8192;
        await helper.writeTransaction(gen, (txn) async {
          for (var i = 0; i < 60; i++) {
            await txn.insert(
              'Reminders',
              Reminder(
                id: 'bulk-$i',
                taskTitle: 'Task $i',
                taskSummary: bigPayload,
                quadrantLevel: 2,
              ).toJson(),
            );
          }
        });
        await helper.writeTransaction(gen, (txn) async {
          await txn.delete('Reminders', where: 'id LIKE ?', whereArgs: ['bulk-%']);
          await txn.insert(
            'Reminders',
            Reminder(
              id: 'keep-1',
              taskTitle: 'Survivor',
              quadrantLevel: 1,
            ).toJson(),
          );
        });

        final before = await helper.inspectStorageStats(gen);
        expect(before.freelistCount, greaterThan(0));
        expect(before.reclaimableBytes, greaterThan(64 * 1024));

        final result = await helper.compactDatabase(gen);
        expect(result.compacted, isTrue);
        expect(result.after.freelistCount, 0);
        expect(result.after.databaseBytes, lessThan(result.before.databaseBytes));
        expect(result.reclaimedBytes, greaterThan(0));

        // Second pass is a no-op when freelist is already empty.
        final second = await helper.compactDatabase(gen);
        expect(second.compacted, isFalse);

        // Verify schema version, journal mode, and surviving business data.
        final versionRows = await helper.read(
          gen,
          (db) => db.rawQuery('PRAGMA user_version'),
        );
        expect(versionRows.single.values.single, DatabaseHelper.schemaVersion);
        final rows = await helper.read(gen, (db) => db.query('Reminders'));
        expect(rows, hasLength(1));
        expect(rows.single['id'], 'keep-1');

        await helper.close(createBackup: false);
        final dbPath = p.join(dir.path, 'dont_forget_v3.db');
        final inspected = await BackupInspector(
          databaseFactoryFfi,
        ).inspect(File(dbPath));
        expect(inspected.version, DatabaseHelper.schemaVersion);
        expect(inspected.counts['reminders'], 1);
      } finally {
        try {
          await helper.close(createBackup: false);
        } catch (_) {}
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    });
  });

  group('StorageHygieneService', () {
    test('sweeps expired ephemeral artifacts while strictly preserving protected files', () async {
      final root = await Directory.systemTemp.createTemp('df-hygiene-test-');
      final dbDir = await Directory(p.join(root.path, 'db')).create();
      final tempDir = await Directory(p.join(root.path, 'tmp')).create();
      try {
        final now = DateTime(2026, 6, 10, 12, 0);
        final oldTime = now.subtract(const Duration(days: 2));
        final veryOldTime = now.subtract(const Duration(days: 10));
        final freshTime = now.subtract(const Duration(hours: 2));

        Future<File> writeTimed(String path, String content, DateTime mtime) async {
          final file = File(path);
          await file.parent.create(recursive: true);
          await file.writeAsString(content);
          await file.setLastModified(mtime);
          return file;
        }

        // Expired targets that SHOULD be cleaned
        final oldAudio = await writeTimed(
          p.join(tempDir.path, 'audio_12345678-1234-1234-1234-1234567890ab.wav'),
          'stale audio bytes',
          oldTime,
        );
        final oldSnap = await writeTimed(
          p.join(tempDir.path, 'snap_12345678-1234-1234-1234-1234567890cd.wav'),
          'stale snap bytes',
          oldTime,
        );
        final oldInspectDir = Directory(p.join(tempDir.path, 'dontforget-inspect-abc'));
        await writeTimed(p.join(oldInspectDir.path, 'copy.db'), 'abc', oldTime);
        final oldMirrorTempDir = Directory(p.join(dbDir.path, 'backup-stale1'));
        await writeTimed(p.join(oldMirrorTempDir.path, 'mirror.db'), 'mirror', oldTime);
        final staleExportDir = Directory(
          p.join(tempDir.path, 'dontforget-backup-cache', 'ns1', 'export-old'),
        );
        await writeTimed(
          p.join(staleExportDir.path, 'backup.dfbackup'),
          'old export',
          veryOldTime,
        );

        // Protected files & directories that MUST NEVER be deleted
        final freshAudio = await writeTimed(
          p.join(tempDir.path, 'audio_aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa.m4a'),
          'fresh audio',
          freshTime,
        );
        final unrelatedFile = await writeTimed(
          p.join(tempDir.path, 'user_notes.wav'),
          'user file',
          veryOldTime,
        );
        final activeExportDir = Directory(
          p.join(tempDir.path, 'dontforget-backup-cache', 'ns1', 'export-active'),
        );
        await writeTimed(
          p.join(activeExportDir.path, 'backup.dfbackup'),
          'active export',
          veryOldTime,
        );
        final recoveryDir = Directory(p.join(dbDir.path, 'recovery-123'));
        await writeTimed(p.join(recoveryDir.path, 'rollback.db'), 'keep', veryOldTime);
        final upgradeDir = Directory(p.join(dbDir.path, 'schema-upgrade-v16-to-v17-xyz'));
        await writeTimed(p.join(upgradeDir.path, 'snapshot.json'), '{}', veryOldTime);
        final mirrorFile = await writeTimed(
          p.join(dbDir.path, 'dont_forget_v3.mirror.db'),
          'mirror',
          veryOldTime,
        );
        final snapshotFile = await writeTimed(
          p.join(dbDir.path, 'ha_snapshot.json'),
          '{}',
          veryOldTime,
        );
        final unknownBackupDir = Directory(p.join(dbDir.path, 'backup-unknown'));
        await writeTimed(
          p.join(unknownBackupDir.path, 'unexpected.txt'),
          'do not touch',
          veryOldTime,
        );

        final service = StorageHygieneService(
          clock: () => now,
          activeBackupDirectories: {activeExportDir.path},
        );
        final report = await service.sweep(
          tempDirectory: tempDir,
          databaseDirectory: dbDir,
        );

        expect(report.removedFiles, 5);
        expect(report.removedDirectories, 3);
        expect(report.reclaimedBytes, greaterThan(0));

        // Verify expired artifacts removed
        expect(await oldAudio.exists(), isFalse);
        expect(await oldSnap.exists(), isFalse);
        expect(await oldInspectDir.exists(), isFalse);
        expect(await oldMirrorTempDir.exists(), isFalse);
        expect(await staleExportDir.exists(), isFalse);

        // Verify protected artifacts untouched
        expect(await freshAudio.exists(), isTrue);
        expect(await unrelatedFile.exists(), isTrue);
        expect(await activeExportDir.exists(), isTrue);
        expect(await recoveryDir.exists(), isTrue);
        expect(await upgradeDir.exists(), isTrue);
        expect(await mirrorFile.exists(), isTrue);
        expect(await snapshotFile.exists(), isTrue);
        expect(await unknownBackupDir.exists(), isTrue);
      } finally {
        if (await root.exists()) {
          await root.delete(recursive: true);
        }
      }
    });
  });
}
