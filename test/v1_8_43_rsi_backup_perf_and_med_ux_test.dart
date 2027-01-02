import 'dart:convert';
import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/workspace_plan_strings.dart';
import 'package:dont_forget/models/medication_plan.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/streaming_backup_service.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/medication_plan_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/offline_management_harness.dart';
import 'support/real_io.dart';
import 'support/workspace_drafts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('v1.8.43 localization keys stay aligned across en, zh, and ja', () {
    final enKeys = workspacePlanStrings['en']!.keys.toSet();
    expect(workspacePlanStrings['zh']!.keys.toSet(), enKeys);
    expect(workspacePlanStrings['ja']!.keys.toSet(), enKeys);
    for (final lang in const ['en', 'zh', 'ja']) {
      final l10n = AppLocalizations(Locale(lang));
      for (final key in const ['previousDay', 'nextDay', 'jumpToToday']) {
        expect(l10n.get(key), isNotEmpty);
        expect(l10n.get(key), isNot(key));
      }
    }
  });

  test(
    'StreamingBackupService.redactedSnapshot scrubs credentials without mutating caller input',
    () {
      final originalSettingsRow = <String, dynamic>{
        'id': 'default',
        'api_key': 'sk-secret-main',
        'speech_config_json': jsonEncode({
          'enabled': true,
          'api_key': 'sk-secret-speech',
        }),
        'ai_profiles_json': jsonEncode([
          {'id': 'p1', 'api_key': 'sk-secret-profile', 'model': 'm1'},
        ]),
        'workspace_drafts_json': jsonEncode({'homeView': 'future'}),
      };
      final input = <String, dynamic>{
        'version': DatabaseHelper.schemaVersion,
        'settings': [originalSettingsRow],
        'reminders': [
          {'id': 'r1', 'task_title': 'Keep intact'},
        ],
        'media_records': const [],
      };

      final redacted = StreamingBackupService.redactedSnapshot(input);
      expect(jsonEncode(redacted), isNot(contains('sk-secret-')));
      expect((redacted['settings'] as List).single['api_key'], isEmpty);
      expect(originalSettingsRow['api_key'], 'sk-secret-main');
      expect((redacted['reminders'] as List).single['task_title'], 'Keep intact');
    },
  );

  test(
    'StreamingBackupService single-pass isolate export (140 rows) round-trips DFBK2 cleanly',
    () async {
      final dir = Directory.systemTemp.createTempSync('v1843_backup_iso_');
      final cacheDir = Directory('${dir.path}/cache')..createSync();
      final dbDir = Directory('${dir.path}/db')..createSync();
      final helper = DatabaseHelper.forTesting(dbDir.path, databaseFactoryFfi);
      try {
        final db = await helper.database;
        final batch = db.batch();
        for (var i = 0; i < 140; i++) {
          batch.insert('Reminders', {
            'id': 'task-$i',
            'task_title': 'RSI 备考演练 #$i',
            'quadrant_level': 2,
            'is_completed': 0,
            'created_at': DateTime(2027, 1, 2, 10, 0).add(Duration(minutes: i)).toIso8601String(),
          });
        }
        await batch.commit(noResult: true);

        const service = StreamingBackupService();
        final gen = helper.captureGeneration();
        final exported = await service.createFile(helper, gen, cacheDir);
        expect(exported.encrypted, isFalse);
        expect(exported.file.existsSync(), isTrue);

        final preview = await service.inspect(exported.file);
        expect(preview.encrypted, isFalse);
        expect(preview.mediaCount, 0);
        expect(preview.missingMedia, isEmpty);

        // Verify prepareRestore yields valid JSON snapshot with all 140 rows
        final restoreRoot = Directory('${dir.path}/restore_media')..createSync();
        final snapshotFile = await service.prepareRestore(
          exported.file,
          restoreRoot,
          expectedDigest: preview.digest,
          isCurrent: () => true,
        );
        final decoded =
            jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
        expect((decoded['reminders'] as List).length, 140);

        final encrypted = await service.createFile(
          helper,
          gen,
          cacheDir,
          password: 'strong-passphrase-2027',
        );
        expect(encrypted.encrypted, isTrue);
        final encPreview = await service.inspect(
          encrypted.file,
          password: 'strong-passphrase-2027',
        );
        expect(encPreview.encrypted, isTrue);
        expect(encPreview.payloadBytes, preview.payloadBytes);
      } finally {
        await helper.close(createBackup: false);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    },
  );

  testWidgets(
    'MedicationPlanPanel daily day stepper navigates prev/next/today cleanly at 375x667 @ 2.0x',
    (tester) async {
      final h = OfflineManagementHarness();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 9, 0);
      final yesterday = today.subtract(const Duration(days: 1));
      final tomorrow = today.add(const Duration(days: 1));
      const planId = 'med-plan-stepper';

      await tester.runAsync(() async {
        await h.create();
        await h.container.read(mediaRecordsProvider.notifier).ready;
        await h.seed(
          Reminder(
            id: planId,
            taskTitle: '降压方案',
            quadrantLevel: 2,
            detailsJson: TaskDetails(
              kind: 'medicationPlan',
              data: MedicationPlan(id: planId, title: '降压方案').toJson(),
            ).encode(),
          ),
        );
        await h.seed(
          Reminder(
            id: 'dose-prev',
            taskTitle: '昨日晨间服药',
            quadrantLevel: 2,
            eventTime: yesterday,
            triggerTime: yesterday,
            detailsJson: const TaskDetails(
              kind: 'medication',
              planId: planId,
            ).encode(),
          ),
        );
        await h.seed(
          Reminder(
            id: 'dose-today',
            taskTitle: '今日晨间服药',
            quadrantLevel: 2,
            eventTime: today,
            triggerTime: today,
            detailsJson: const TaskDetails(
              kind: 'medication',
              planId: planId,
            ).encode(),
          ),
        );
        await h.seed(
          Reminder(
            id: 'dose-next',
            taskTitle: '明日晨间服药',
            quadrantLevel: 2,
            eventTime: tomorrow,
            triggerTime: tomorrow,
            detailsJson: const TaskDetails(
              kind: 'medication',
              planId: planId,
            ).encode(),
          ),
        );
      });

      addTearDown(() async {
        await drainWorkspaceDrafts(tester, h.container);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(h.dispose);
      });

      await tester.binding.setSurfaceSize(const Size(375, 667));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: h.container,
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: InlineFeedback(child: child!),
            ),
            home: const Scaffold(
              body: MedicationPlanPanel(initialPlanId: planId),
            ),
          ),
        ),
      );
      Future<void> settlePanel() async {
        await pumpUntilRealIo(
          tester,
          () =>
              find.byType(ListView).evaluate().isNotEmpty &&
              find.byType(LinearProgressIndicator).evaluate().isEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
          reason: 'MedicationPlanPanel must finish loading before testing',
        );
        await tester.pumpAndSettle();
      }

      await settlePanel();

      final prevBtn = find.byKey(const ValueKey('medication-day-prev'));
      final nextBtn = find.byKey(const ValueKey('medication-day-next'));
      final todayBtn = find.byKey(const ValueKey('medication-day-today'));

      await tester.scrollUntilVisible(
        prevBtn,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settlePanel();

      // Initially on today: Jump-to-Today button is hidden, today's dose visible
      expect(todayBtn, findsNothing);
      expect(find.textContaining('今日晨间服药'), findsOneWidget);

      // Tap previous day -> yesterday's dose visible and Jump-to-Today appears
      await tester.tap(prevBtn);
      await settlePanel();
      expect(find.textContaining('昨日晨间服药'), findsOneWidget);
      expect(find.textContaining('今日晨间服药'), findsNothing);
      expect(todayBtn, findsOneWidget);

      // Tap next day twice -> tomorrow's dose visible
      await tester.tap(nextBtn);
      await settlePanel();
      await tester.tap(nextBtn);
      await settlePanel();
      expect(find.textContaining('明日晨间服药'), findsOneWidget);
      expect(todayBtn, findsOneWidget);

      // Tap Jump-to-Today -> returns to today immediately
      await tester.ensureVisible(todayBtn);
      await tester.tap(todayBtn);
      await settlePanel();
      expect(find.textContaining('今日晨间服药'), findsOneWidget);
      expect(todayBtn, findsNothing);

      // Verify debounced draft edit persists cleanly on drain
      final titleField = find.byKey(const ValueKey('$planId:1:plan:title'));
      await tester.scrollUntilVisible(
        titleField,
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(titleField, '更新后的降压方案');
      await drainWorkspaceDrafts(tester, h.container);
      expect(
        (h.container.read(workspaceDraftsProvider)['medicationDraft']
            as Map)['title'],
        '更新后的降压方案',
      );
      expect(tester.takeException(), isNull);
    },
  );
}
