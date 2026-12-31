import 'dart:convert';
import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/storage_hygiene_service.dart';
import 'package:dont_forget/services/storage_maintenance_coordinator.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test(
    'StorageHygieneService sweeps backup-inspection, calendar/template exports, notification atomic temps, and deduplicates extraTempDirectories',
    () async {
      final root = await Directory.systemTemp.createTemp('v1838_hygiene_');
      addTearDown(() => root.delete(recursive: true));

      final appTemp = Directory(p.join(root.path, 'app_temp'))..createSync();
      final sysTemp = Directory(p.join(root.path, 'sys_temp'))..createSync();
      final dbDir = Directory(p.join(root.path, 'db'))..createSync();

      final now = DateTime(2026, 12, 30, 23, 0);
      final staleTime = now.subtract(const Duration(days: 2));

      final calDir = Directory(
        p.join(appTemp.path, 'dontforget-calendar-export-old'),
      )..createSync();
      final calFile = File(p.join(calDir.path, 'calendar.json'))
        ..writeAsStringSync('{"days":[]}');
      calFile.setLastModifiedSync(staleTime);

      final tplDir = Directory(
        p.join(appTemp.path, 'dontforget-template-export-old'),
      )..createSync();
      final tplFile = File(p.join(tplDir.path, 'templates.json'))
        ..writeAsStringSync('[]');
      tplFile.setLastModifiedSync(staleTime);

      final inspectDir = Directory(
        p.join(sysTemp.path, 'dontforget-backup-inspection-old'),
      )..createSync();
      final inspectFile = File(p.join(inspectDir.path, 'snapshot.json'))
        ..writeAsStringSync('{"version":17}');
      inspectFile.setLastModifiedSync(staleTime);

      final staleEpochTmp = File(
        p.join(
          dbDir.path,
          'notification-epoch.json.12345678-1234-4234-8234-123456789abc.tmp',
        ),
      )..writeAsStringSync('{}');
      staleEpochTmp.setLastModifiedSync(staleTime);

      final staleJournalTmp = File(
        p.join(
          dbDir.path,
          'notification-journal.json.12345678-1234-4234-8234-123456789def.tmp',
        ),
      )..writeAsStringSync('{}');
      staleJournalTmp.setLastModifiedSync(staleTime);

      final liveEpoch = File(p.join(dbDir.path, 'notification-epoch.json'))
        ..writeAsStringSync('{"epoch":"live"}');
      liveEpoch.setLastModifiedSync(staleTime);

      final hygiene = StorageHygieneService(clock: () => now);
      final report = await hygiene.sweep(
        tempDirectory: appTemp,
        // Include duplicate appTemp to verify deduplication alongside distinct sysTemp.
        extraTempDirectories: [appTemp, sysTemp],
        databaseDirectory: dbDir,
      );

      expect(calDir.existsSync(), isFalse);
      expect(tplDir.existsSync(), isFalse);
      expect(inspectDir.existsSync(), isFalse);
      expect(staleEpochTmp.existsSync(), isFalse);
      expect(staleJournalTmp.existsSync(), isFalse);
      expect(liveEpoch.existsSync(), isTrue);
      expect(report.removedDirectories, 3);
      expect(report.removedFiles, 5);
      expect(report.reclaimedBytes, greaterThan(0));
    },
  );

  test(
    'StorageMaintenanceCoordinator sweeps distinct systemTempDirectoryProvider on startup',
    () async {
      final root = await Directory.systemTemp.createTemp('v1838_coord_');
      addTearDown(() => root.delete(recursive: true));

      final dbDir = Directory(p.join(root.path, 'db'))..createSync();
      final appTemp = Directory(p.join(root.path, 'app_temp'))..createSync();
      final sysTemp = Directory(p.join(root.path, 'sys_temp'))..createSync();

      final now = DateTime(2026, 12, 30, 23, 0);
      final stale = Directory(
        p.join(sysTemp.path, 'dontforget-backup-inspection-stale'),
      )..createSync();
      final f = File(p.join(stale.path, 'snapshot.json'))
        ..writeAsStringSync('{"version":17}');
      f.setLastModifiedSync(now.subtract(const Duration(days: 3)));

      final helper = DatabaseHelper.forTesting(dbDir.path, databaseFactoryFfi);
      addTearDown(() => helper.close());

      final coordinator = StorageMaintenanceCoordinator(
        database: helper,
        tempDirectoryProvider: () async => appTemp,
        systemTempDirectoryProvider: () => sysTemp,
        logsDirectoryProvider: () => null,
        clock: () => now,
      );
      final gen = helper.captureGeneration();
      final summary = await coordinator.runStartupMaintenance(
        gen,
        isActive: () => true,
      );
      expect(stale.existsSync(), isFalse);
      expect(summary.hygiene.removedDirectories, 1);
    },
  );

  test(
    'DatabaseHelper isolate-backed mirror backup preserves >=64 rows, schema 17, and DELETE journal',
    () async {
      final dir = await Directory.systemTemp.createTemp('v1838_mirror_iso_');
      addTearDown(() => dir.delete(recursive: true));

      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      addTearDown(() => helper.close());

      final gen = helper.captureGeneration();
      await helper.writeTransaction(gen, (txn) async {
        for (var i = 0; i < 72; i++) {
          await txn.insert(
            'Reminders',
            Reminder(
              id: 'bulk-$i',
              taskTitle: 'Task #$i',
              quadrantLevel: (i % 4) + 1,
            ).toJson(),
          );
        }
      });

      await helper.createMirrorBackup();

      final snapshotFile = File(p.join(dir.path, 'ha_snapshot.json'));
      final mirrorFile = File(p.join(dir.path, 'dont_forget_v3.mirror.db'));
      expect(snapshotFile.existsSync(), isTrue);
      expect(mirrorFile.existsSync(), isTrue);

      final decoded =
          jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
      expect(decoded['version'], DatabaseHelper.schemaVersion);
      expect((decoded['reminders'] as List).length, 72);

      final db = await helper.database;
      final journal = await db.rawQuery('PRAGMA journal_mode');
      expect(journal.single.values.single.toString().toLowerCase(), 'delete');
      final uv = await db.rawQuery('PRAGMA user_version');
      expect(uv.single.values.single, 17);
    },
  );

  test(
    'RemindersNotifier.deleteReminder auto-compacts SQLite freelist >=64 KiB without breaking schema 17',
    () async {
      final dir = await Directory.systemTemp.createTemp('v1838_del_compact_');
      addTearDown(() => dir.delete(recursive: true));

      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      addTearDown(() => helper.close());

      final notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
        database: helper,
      );
      final notifier = RemindersNotifier(
        helper,
        notifications: notifications,
        runLoadEffects: false,
      );
      await notifier.ready;
      addTearDown(notifier.dispose);

      // Insert a heavy payload (~120 KiB) so deleting it leaves >64 KiB freelist.
      final heavy = Reminder(
        id: 'heavy-note-1',
        taskTitle: 'Large vocabulary note',
        taskSummary: List.filled(120 * 1024, 'x').join(),
        quadrantLevel: 2,
      );
      await notifier.addReminder(heavy);

      final gen = helper.captureGeneration();
      final beforeDelete = await helper.inspectStorageStats(gen);
      expect(beforeDelete.databaseBytes, greaterThan(100 * 1024));

      final deleteResult = await notifier.deleteReminder('heavy-note-1');
      expect(deleteResult.disposition, ReminderActionDisposition.applied);

      final afterDelete = await helper.inspectStorageStats(gen);
      expect(afterDelete.freelistCount, 0);
      expect(afterDelete.databaseBytes, lessThan(beforeDelete.databaseBytes));
    },
  );

  for (final batch in [false, true]) {
    test(
      'large database keeps reusable free pages after ${batch ? 'batch clear' : 'single delete'}',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'v1838_large_delete_',
        );
        addTearDown(() => dir.delete(recursive: true));
        final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
        addTearDown(() => helper.close());
        final gen = helper.captureGeneration();
        final payload = List.filled(128 * 1024, 'x').join();
        await helper.writeTransaction(gen, (txn) async {
          for (var i = 0; i < 64; i++) {
            await txn.insert(
              'Reminders',
              Reminder(
                id: 'live-$i',
                taskTitle: 'Live $i',
                taskSummary: payload,
                quadrantLevel: 2,
              ).toJson(),
            );
          }
          await txn.insert(
            'Reminders',
            Reminder(
              id: 'deleted',
              taskTitle: 'Delete this',
              taskSummary: payload,
              quadrantLevel: 2,
              isCompleted: batch,
            ).toJson(),
          );
        });
        final notifier = RemindersNotifier(
          helper,
          notifications: NotificationService.forTesting(
            FlutterLocalNotificationsPlugin(),
            usesNativeNotifications: false,
            database: helper,
          ),
          runLoadEffects: false,
        );
        addTearDown(notifier.dispose);
        await notifier.ready;
        final before = await helper.inspectStorageStats(gen);
        expect(before.databaseBytes, greaterThan(8 * 1024 * 1024));
        if (batch) {
          expect((await notifier.clearCompletedReminders()).changed, 1);
        } else {
          expect(
            (await notifier.deleteReminder('deleted')).disposition,
            ReminderActionDisposition.applied,
          );
        }
        final after = await helper.inspectStorageStats(gen);
        expect(after.reclaimableBytes, greaterThanOrEqualTo(64 * 1024));
        expect(after.databaseBytes, before.databaseBytes);
        await notifier.addReminder(
          Reminder(id: 'next', taskTitle: 'Next edit', quadrantLevel: 2),
        );
        final compacted = await helper.compactDatabase(gen);
        expect(compacted.compacted, isTrue);
        expect(compacted.after.freelistCount, 0);
        final db = await helper.database;
        expect(
          await db.query('Reminders', where: 'id = ?', whereArgs: ['deleted']),
          isEmpty,
        );
        expect((await db.query('Reminders')).length, 65);
        expect(
          (await db.rawQuery('PRAGMA integrity_check')).single.values.single,
          'ok',
        );
        expect(
          (await db.rawQuery('PRAGMA user_version')).single.values.single,
          17,
        );
      },
    );
  }

  test(
    'Reminder.bitmaskAt evaluates overdue and stagnation against a single reference clock',
    () {
      final created = DateTime(2026, 12, 28, 10, 0);
      final trigger = DateTime(2026, 12, 29, 12, 0);
      final r = Reminder(
        id: 'r-bitmask',
        taskTitle: 'Check bitmask',
        quadrantLevel: 2,
        createdAt: created,
        triggerTime: trigger,
      );

      final before = r.bitmaskAt(DateTime(2026, 12, 29, 9, 0));
      expect(before & TaskBitmask.quadrant2, isNonZero);
      expect(before & TaskBitmask.overdue, 0);
      expect(before & TaskBitmask.stagnant, 0);

      final after = r.bitmaskAt(DateTime(2026, 12, 29, 13, 0));
      expect(after & TaskBitmask.overdue, isNonZero);
      expect(after & TaskBitmask.stagnant, isNonZero);
    },
  );

  test(
    'Modularized NotificationService policy and delivery mixins preserve focus, language, and Windows toast delivery',
    () async {
      final delivered = <String>[];
      final now = DateTime(2026, 12, 30, 23, 0);
      final service = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
        now: () => now,
        windowsToastHandler: (
          title,
          body, {
          bool playSound = true,
          String? launchUri,
          String? completeActionTitle,
          String? completeActionUri,
          String? snoozeActionTitle,
          String? snoozeActionUri,
        }) async {
          delivered.add('$title|$completeActionTitle|$playSound');
        },
      );
      service.seedInitialLanguage('zh');
      await service.setNotificationLanguage('zh');
      expect(service.deliveryScope, NotificationDeliveryScope.always);

      final q3 = Reminder(
        id: 'q3-item',
        taskTitle: 'Low priority',
        quadrantLevel: 3,
        triggerTime: now.add(const Duration(minutes: 5)),
      );
      await service.applyFocusMode(true);
      expect(service.isSuppressed(q3), isTrue);

      final q1 = Reminder(
        id: 'q1-item',
        taskTitle: 'Urgent call',
        quadrantLevel: 1,
        triggerTime: now,
      );
      await service.fireReminderNow(q1);
      expect(delivered, hasLength(1));
      expect(delivered.single, contains('Urgent call'));
      expect(delivered.single, endsWith('|true'));
    },
  );
}
