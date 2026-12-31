import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/workspace_plan_strings.dart';
import 'package:dont_forget/models/ordinary_series.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/services/recovery/runtime_gate.dart';
import 'package:dont_forget/ui/screens/task_detail_screen.dart';
import 'package:dont_forget/ui/widgets/planning_panel.dart';
import 'package:dont_forget/ui/widgets/recurring_series_glance_sheet.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

({Reminder owner, List<Reminder> occurrences}) _buildStudySeries(DateTime now) {
  final template = Reminder(
    id: 'plan-cpa-glance',
    taskTitle: 'CPA战略与管理（周末上午精学）',
    quadrantLevel: 2,
    eventTime: DateTime(now.year, now.month, now.day + 2, 9, 0),
    triggerTime: DateTime(now.year, now.month, now.day + 2, 8, 45),
    isRecurring: true,
    recurrenceRule: 'weekly',
    recurrenceDescription: '每周六、日 09:00',
    detailsJson: TaskDetails(
      project: '税务师与CPA备考',
      tags: const ['CPA', '战略与管理'],
      checklist: const [
        ChecklistItem('s1', '精读目标章节讲义'),
        ChecklistItem('s2', '完成配套简答题'),
      ],
      repeat: RepeatWindow(
        weekdays: const [DateTime.saturday, DateTime.sunday],
        start: DateTime(now.year, now.month, now.day + 1),
      ),
    ).encode(),
  );
  return OrdinarySeries.schedule(template, now);
}

Future<ProviderContainer> _createWarmContainer(
  WidgetTester tester,
  DatabaseHelper helper,
) async {
  final container = ProviderContainer(
    overrides: [
      databaseHelperProvider.overrideWithValue(helper),
      runtimeRecoveryGateProvider.overrideWithValue(RuntimeRecoveryGate()),
    ],
  );
  await tester.runAsync(() async {
    await helper.database;
    await container.read(settingsProvider.notifier).ready;
    await container.read(remindersProvider.notifier).ready;
  });
  return container;
}

void main() {
  sqfliteFfiInit();

  test('series glance localization keys match across en, zh, and ja', () {
    final enKeys = workspacePlanStrings['en']!.keys.toSet();
    expect(workspacePlanStrings['zh']!.keys.toSet(), enKeys);
    expect(workspacePlanStrings['ja']!.keys.toSet(), enKeys);
    for (final lang in ['en', 'zh', 'ja']) {
      final l10n = AppLocalizations(Locale(lang));
      for (final key in const [
        'seriesBadgeTooltip',
        'seriesGlanceTitle',
        'seriesUpcomingTotal',
        'seriesMoreBeyondPreview',
        'seriesTapSessionHint',
      ]) {
        expect(l10n.get(key), isNotEmpty);
        expect(l10n.get(key), isNot(key));
      }
    }
  });

  testWidgets(
    'tapping +N upcoming badge on folded card opens glance dialog and jumps to PlanningPanel',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('v1841_glance_');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      final now = DateTime.now();
      final series = _buildStudySeries(now);
      final reminders = [series.owner, ...series.occurrences];
      final container = await _createWarmContainer(tester, helper);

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
                reminders: reminders,
                activeView: 'future',
                onPlayMedia: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable recurring-series folding.
      await tester.tap(
        find.byKey(const ValueKey('workspace-toggle-collapse-series')),
      );
      await tester.pumpAndSettle();
      await drainWorkspaceDrafts(tester, container);
      await tester.pumpAndSettle();

      final badgeKey = ValueKey(
        'task-series-badge-${series.occurrences.first.id}',
      );
      expect(find.byKey(badgeKey), findsOneWidget);

      // Tap +N upcoming badge -> opens RecurringSeriesGlanceDialog.
      await tester.tap(find.byKey(badgeKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('recurring-series-glance-dialog')),
        findsOneWidget,
      );
      expect(
        find.text('待完成共 ${series.occurrences.length} 场'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('series-glance-item-0')), findsOneWidget);
      if (series.occurrences.length > 8) {
        final moreFinder = find.text(
          '另有 ${series.occurrences.length - 8} 场更远日程已排期',
        );
        await tester.scrollUntilVisible(
          moreFinder,
          120,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('recurring-series-glance-dialog')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(moreFinder, findsOneWidget);
      }

      // Tap "管理周期计划" -> pushes PlanningPanel.
      await tester.tap(find.byKey(const ValueKey('series-glance-manage-plan')));
      await tester.pumpAndSettle();
      expect(find.byType(PlanningPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 11));
    },
  );

  testWidgets(
    'tapping a session in RecurringSeriesGlanceSheet opens TaskDetailScreen and fits 375x667 @ 2.0x',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('v1841_glance_narrow_');
      final helper = DatabaseHelper.forTesting(dir.path, databaseFactoryFfi);
      final now = DateTime.now();
      final series = _buildStudySeries(now);
      final container = await _createWarmContainer(tester, helper);

      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.runAsync(helper.close);
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.binding.setSurfaceSize(const Size(375, 667));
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
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const ValueKey('open-glance-btn'),
                    onPressed: () => showRecurringSeriesGlanceSheet(
                      context: context,
                      planId: series.owner.id,
                      occurrences: series.occurrences,
                      onPlayMedia: (_) {},
                    ),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('open-glance-btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('recurring-series-glance-dialog')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      final firstItem = find.byKey(const ValueKey('series-glance-item-0'));
      await tester.scrollUntilVisible(
        firstItem,
        160,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('recurring-series-glance-dialog')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(firstItem);
      await tester.pumpAndSettle();
      await tester.tap(firstItem);
      await tester.pumpAndSettle();
      expect(find.byType(TaskDetailScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(seconds: 11));
    },
  );
}
