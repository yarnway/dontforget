import 'dart:convert';
import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/workspace_plan_strings.dart';
import 'package:dont_forget/models/ordinary_series.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/ai/llm_task_parser.dart';
import 'package:dont_forget/services/recovery/runtime_gate.dart';
import 'package:dont_forget/services/task_workspace_projection.dart';
import 'package:dont_forget/ui/widgets/capture_preview_dialog.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

List<Reminder> _buildStudySeriesFixture(DateTime now) {
  final seriesA = Reminder(
    id: 'plan-cpa',
    taskTitle: 'CPA战略与管理（周末上午精学）',
    quadrantLevel: 2,
    eventTime: DateTime(now.year, now.month, now.day + 3, 9, 0),
    triggerTime: DateTime(now.year, now.month, now.day + 3, 8, 45),
    isRecurring: true,
    recurrenceRule: 'weekly',
    recurrenceDescription: '每周六、日 09:00',
    detailsJson: TaskDetails(
      project: '税务师与CPA备考',
      tags: const ['CPA', '战略与管理'],
      repeat: RepeatWindow(
        weekdays: const [DateTime.saturday, DateTime.sunday],
        start: DateTime(now.year, now.month, now.day + 1),
      ),
    ).encode(),
  );
  final expandedA = OrdinarySeries.schedule(seriesA, now);

  final seriesB = Reminder(
    id: 'plan-tax',
    taskTitle: '税法一（周二五晚税种精学）',
    quadrantLevel: 2,
    eventTime: DateTime(now.year, now.month, now.day + 4, 19, 0),
    triggerTime: DateTime(now.year, now.month, now.day + 4, 18, 45),
    isRecurring: true,
    recurrenceRule: 'weekly',
    recurrenceDescription: '每周二、五 19:00',
    detailsJson: TaskDetails(
      project: '税务师与CPA备考',
      tags: const ['税务师', '税法一'],
      repeat: RepeatWindow(
        weekdays: const [DateTime.tuesday, DateTime.friday],
        start: DateTime(now.year, now.month, now.day + 1),
      ),
    ).encode(),
  );
  final expandedB = OrdinarySeries.schedule(seriesB, now);

  final milestone = Reminder(
    id: 'milestone-1',
    taskTitle: '阶段里程碑：四科基础阶段验收',
    quadrantLevel: 2,
    eventTime: DateTime(now.year, now.month, now.day + 40, 14, 0),
    triggerTime: DateTime(now.year, now.month, now.day + 40, 13, 45),
    detailsJson: const TaskDetails(project: '税务师与CPA备考').encode(),
  );

  final personalTask = Reminder(
    id: 'personal-1',
    taskTitle: '年度体检预约',
    quadrantLevel: 3,
    eventTime: DateTime(now.year, now.month, now.day + 5, 10, 0),
    triggerTime: DateTime(now.year, now.month, now.day + 5, 9, 30),
    detailsJson: const TaskDetails(project: '个人健康').encode(),
  );

  return [
    expandedA.owner,
    ...expandedA.occurrences,
    expandedB.owner,
    ...expandedB.occurrences,
    milestone,
    personalTask,
  ];
}

void main() {
  sqfliteFfiInit();

  group('workspacePlanStrings localization parity', () {
    test('en, zh, and ja contain identical non-empty keys', () {
      final enKeys = workspacePlanStrings['en']!.keys.toSet();
      final zhKeys = workspacePlanStrings['zh']!.keys.toSet();
      final jaKeys = workspacePlanStrings['ja']!.keys.toSet();
      expect(zhKeys, enKeys);
      expect(jaKeys, enKeys);
      for (final lang in ['en', 'zh', 'ja']) {
        final l10n = AppLocalizations(Locale(lang));
        for (final key in enKeys) {
          final value = l10n.get(key);
          expect(value, isNotEmpty);
          expect(value, isNot(key));
        }
      }
    });
  });

  group('TaskWorkspaceProjection series folding & project filtering', () {
    final now = DateTime(2026, 12, 31, 14, 0);

    test('computes collapsible counts, folds repeated occurrences cleanly, and keeps global tab counts accurate', () {
      final items = _buildStudySeriesFixture(now);
      final expanded = TaskWorkspaceProjection.build(
        reminders: items,
        view: 'future',
        showCompleted: false,
        now: now,
      );
      final expandedReminders = expanded.rows.whereType<Reminder>().toList();
      expect(expanded.futureCount, expandedReminders.length);
      expect(expanded.collapsibleOccurrenceCount, greaterThan(10));
      expect(expanded.collapsedMoreByTaskId, isEmpty);
      expect(
        expanded.availableProjects.map((e) => e.name).toList(),
        ['税务师与CPA备考', '个人健康'],
      );

      final folded = TaskWorkspaceProjection.build(
        reminders: items,
        view: 'future',
        showCompleted: false,
        now: now,
        collapseRecurringSeries: true,
      );
      final foldedReminders = folded.rows.whereType<Reminder>().toList();
      // Global tab badge count remains full DB future count.
      expect(folded.futureCount, expanded.futureCount);
      // Only 1 occurrence per recurring series + 1 milestone + 1 personal = 4 cards!
      expect(foldedReminders.length, 4);
      expect(
        foldedReminders.map((r) => r.taskTitle).toSet(),
        containsAll([
          'CPA战略与管理（周末上午精学）',
          '税法一（周二五晚税种精学）',
          '阶段里程碑：四科基础阶段验收',
          '年度体检预约',
        ]),
      );
      // Every folded series reports its exact remaining count.
      final cpaCard = foldedReminders.firstWhere(
        (r) => r.details.planId == 'plan-cpa',
      );
      final taxCard = foldedReminders.firstWhere(
        (r) => r.details.planId == 'plan-tax',
      );
      expect(folded.collapsedMoreByTaskId[cpaCard.id], greaterThan(5));
      expect(folded.collapsedMoreByTaskId[taxCard.id], greaterThan(5));
      expect(
        (folded.collapsedMoreByTaskId[cpaCard.id] ?? 0) +
            (folded.collapsedMoreByTaskId[taxCard.id] ?? 0),
        expanded.collapsibleOccurrenceCount,
      );
    });

    test('filters by selectedProject and gracefully ignores stale project names', () {
      final items = _buildStudySeriesFixture(now);
      final studyOnly = TaskWorkspaceProjection.build(
        reminders: items,
        view: 'future',
        showCompleted: false,
        now: now,
        collapseRecurringSeries: true,
        selectedProject: '税务师与CPA备考',
      );
      final studyReminders = studyOnly.rows.whereType<Reminder>().toList();
      expect(studyOnly.activeProject, '税务师与CPA备考');
      expect(studyReminders.length, 3);
      expect(studyReminders.every((r) => r.details.project == '税务师与CPA备考'), isTrue);

      final staleProject = TaskWorkspaceProjection.build(
        reminders: items,
        view: 'future',
        showCompleted: false,
        now: now,
        selectedProject: '已删除项目',
      );
      expect(staleProject.activeProject, isNull);
      expect(
        staleProject.rows.whereType<Reminder>().length,
        staleProject.futureCount,
      );
    });
  });

  testWidgets(
    'TaskWorkspaceOverview toggles series folding, renders +N upcoming badge, and filters by @project without overflow',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('v1840_overview_');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      final now = DateTime.now();
      final items = _buildStudySeriesFixture(now);

      final container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(helper),
          runtimeRecoveryGateProvider.overrideWithValue(RuntimeRecoveryGate()),
        ],
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.runAsync(helper.close);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.binding.setSurfaceSize(const Size(1200, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
            home: Scaffold(
              body: TaskWorkspaceOverview(
                reminders: items,
                activeView: 'future',
                onPlayMedia: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Series filter bar & project chips appear in future view.
      final collapseBtn = find.byKey(
        const ValueKey('workspace-toggle-collapse-series'),
      );
      expect(collapseBtn, findsOneWidget);
      expect(
        find.byKey(const ValueKey('workspace-project-filter-税务师与CPA备考')),
        findsOneWidget,
      );

      // Tap to fold recurring occurrences -> +N 场后续 badges appear and draft persists.
      await tester.tap(collapseBtn);
      await tester.pumpAndSettle();
      await drainWorkspaceDrafts(tester, container);
      await tester.pumpAndSettle();
      expect(find.textContaining('场后续'), findsWidgets);
      expect(
        container.read(workspaceDraftsProvider)['collapseRecurringSeries'],
        isTrue,
      );

      // Tap project filter chip -> isolates study project (hides personal task).
      await tester.tap(
        find.byKey(const ValueKey('workspace-project-filter-税务师与CPA备考')),
      );
      await tester.pumpAndSettle();
      expect(find.text('年度体检预约'), findsNothing);
      expect(find.text('阶段里程碑：四科基础阶段验收'), findsOneWidget);

      // Tap all projects -> personal task returns.
      await tester.tap(
        find.byKey(const ValueKey('workspace-project-filter-all')),
      );
      await tester.pumpAndSettle();
      expect(find.text('年度体检预约'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CapturePreviewDialog batch lead-time preset updates all selected future tasks and fits narrow 2.0x text scale',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('v1840_batch_lead_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      final futureBase = DateTime.now().add(const Duration(days: 5));
      final ev1 = DateTime(futureBase.year, futureBase.month, futureBase.day, 19, 0);
      final ev2 = DateTime(futureBase.year, futureBase.month, futureBase.day + 1, 9, 0);
      String fmt(DateTime d) =>
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

      final aiItems = LlmTaskParser.parseExtractionContent(
        jsonEncode({
          'tasks': [
            {
              'title': '税法一晚间精学',
              'event_time': fmt(ev1),
              'lead_time_minutes': 15,
              'time': fmt(ev1.subtract(const Duration(minutes: 15))),
              'quadrant': 2,
            },
            {
              'title': 'CPA战略周末精学',
              'event_time': fmt(ev2),
              'lead_time_minutes': 15,
              'time': fmt(ev2.subtract(const Duration(minutes: 15))),
              'quadrant': 2,
            },
          ],
        }),
        strict: true,
      );

      final rawCapture = Reminder(
        id: 'raw-batch-1',
        taskTitle: '备考计划原文',
        sourceText: '测试批量提前提醒',
        quadrantLevel: 2,
        captureProposalJson: jsonEncode(aiItems.map((e) => e.toJson()).toList()),
      );

      await tester.binding.setSurfaceSize(const Size(375, 667));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseHelperProvider.overrideWithValue(helper),
            runtimeRecoveryGateProvider.overrideWithValue(RuntimeRecoveryGate()),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Scaffold(body: CapturePreviewDialog(task: rawCapture)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final lead30 = find.byKey(const ValueKey('capture-batch-lead-30'));
      await tester.ensureVisible(lead30);
      await tester.tap(lead30);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('capture-batch-lead-notice')),
        findsOneWidget,
      );
      expect(find.text('已批量更新 2 项的提醒提前量'), findsOneWidget);
      // Both tasks shifted to 30m early: 18:30 and 08:30!
      expect(find.textContaining('18:30'), findsOneWidget);
      expect(find.textContaining('08:30'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
