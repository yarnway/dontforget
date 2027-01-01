import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/l10n/workspace_plan_strings.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/settings.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/input_bottom_bar.dart';
import 'package:dont_forget/ui/widgets/planning_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/offline_management_harness.dart';
import 'support/workspace_drafts.dart';

class _TestSettingsNotifier extends SettingsNotifier {
  _TestSettingsNotifier(super.dbHelper);
  void setForTest(AppSettings next) => state = next;
}

Widget _wrapApp({
  required ProviderContainer container,
  required Widget child,
  TargetPlatform platform = TargetPlatform.windows,
  Locale locale = const Locale('zh'),
  TextScaler textScaler = TextScaler.noScaling,
}) => UncontrolledProviderScope(
  container: container,
  child: MaterialApp(
    locale: locale,
    theme: ThemeData(platform: platform, useMaterial3: true),
    localizationsDelegates: const [
      AppLocalizationsDelegate(),
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
    builder: (context, widget) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: InlineFeedback(child: widget!),
    ),
    home: Scaffold(body: child),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('v1.8.42 localization keys stay aligned across en, zh, and ja', () {
    final enKeys = workspacePlanStrings['en']!.keys.toSet();
    expect(workspacePlanStrings['zh']!.keys.toSet(), enKeys);
    expect(workspacePlanStrings['ja']!.keys.toSet(), enKeys);
    for (final lang in const ['en', 'zh', 'ja']) {
      final l10n = AppLocalizations(Locale(lang));
      for (final key in const [
        'weekdayPresetWorkdays',
        'weekdayPresetWeekend',
        'weekdayPresetEveryDay',
        'composerAiPlanHint',
        'clearFilter',
      ]) {
        expect(l10n.get(key), isNotEmpty);
        expect(l10n.get(key), isNot(key));
      }
    }
  });

  testWidgets(
    'TaskManagementEditor weekly weekday presets update chips cleanly at 375x667 @ 2.0x',
    (tester) async {
      final h = OfflineManagementHarness();
      await tester.runAsync(h.create);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(h.dispose);
      });

      await tester.binding.setSurfaceSize(const Size(375, 667));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final baseTask = Reminder(
        id: 'weekly-editor-seed',
        taskTitle: '税法一晚间复习',
        quadrantLevel: 2,
        triggerTime: DateTime.now().add(const Duration(days: 2)),
        isRecurring: true,
        recurrenceRule: 'weekly',
        detailsJson: const TaskDetails(
          project: '税务师备考',
          repeat: RepeatWindow(weekdays: [DateTime.monday]),
        ).encode(),
      );

      await tester.pumpWidget(
        _wrapApp(
          container: h.container,
          textScaler: const TextScaler.linear(2.0),
          child: TaskManagementEditor(task: baseTask),
        ),
      );
      await tester.pumpAndSettle();

      final workdaysFinder = find.byKey(
        const ValueKey('weekday-preset-workdays'),
      );
      final weekendFinder = find.byKey(
        const ValueKey('weekday-preset-weekend'),
      );
      final everydayFinder = find.byKey(
        const ValueKey('weekday-preset-everyday'),
      );

      await tester.ensureVisible(workdaysFinder);
      await tester.tap(workdaysFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<ChoiceChip>(workdaysFinder).selected, isTrue);
      expect(tester.widget<ChoiceChip>(weekendFinder).selected, isFalse);
      expect(
        tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .where((c) => c.selected)
            .length,
        5,
      );

      await tester.ensureVisible(weekendFinder);
      await tester.tap(weekendFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<ChoiceChip>(workdaysFinder).selected, isFalse);
      expect(tester.widget<ChoiceChip>(weekendFinder).selected, isTrue);
      expect(
        tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .where((c) => c.selected)
            .length,
        2,
      );

      await tester.ensureVisible(everydayFinder);
      await tester.tap(everydayFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<ChoiceChip>(everydayFinder).selected, isTrue);
      expect(
        tester
            .widgetList<FilterChip>(find.byType(FilterChip))
            .where((c) => c.selected)
            .length,
        7,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('TaskManagementPanel filter bar clears query in one tap', (
    tester,
  ) async {
    final h = OfflineManagementHarness();
    await tester.runAsync(() async {
      await h.create();
      await h.seed(
        Reminder(
          id: 'plan-a',
          taskTitle: '税法一基础精学',
          quadrantLevel: 2,
          createdAt: DateTime(2027, 1, 1, 9, 0),
        ),
      );
      await h.seed(
        Reminder(
          id: 'plan-b',
          taskTitle: 'CPA战略真题演练',
          quadrantLevel: 2,
          createdAt: DateTime(2027, 1, 1, 10, 0),
        ),
      );
    });
    addTearDown(() async {
      await drainWorkspaceDrafts(tester, h.container);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(h.dispose);
    });

    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapApp(container: h.container, child: const TaskManagementPanel()),
    );
    await tester.pumpAndSettle();

    expect(find.text('税法一基础精学'), findsOneWidget);
    expect(find.text('CPA战略真题演练'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('task-management-query-clear')),
      findsNothing,
    );

    await tester.enterText(find.byType(TextField).first, 'CPA');
    await tester.pumpAndSettle();

    expect(find.text('税法一基础精学'), findsNothing);
    expect(find.text('CPA战略真题演练'), findsOneWidget);
    final clearButton = find.byKey(
      const ValueKey('task-management-query-clear'),
    );
    expect(clearButton, findsOneWidget);

    await tester.tap(clearButton);
    await tester.pumpAndSettle();

    expect(find.text('税法一基础精学'), findsOneWidget);
    expect(find.text('CPA战略真题演练'), findsOneWidget);
    expect(clearButton, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'InputBottomBar shows AI plan badge for study prompts only when AI is configured (desktop & mobile)',
    (tester) async {
      final h = OfflineManagementHarness();
      final aiSettings = AppSettings(
        id: 'default',
        apiKey: 'sk-test-1234',
        baseUrl: 'https://example.invalid/v1',
        modelName: 'test-model',
        language: 'zh',
      );
      final localSettings = AppSettings(
        id: 'default',
        apiKey: '',
        baseUrl: 'https://example.invalid/v1',
        modelName: 'test-model',
        language: 'zh',
      );
      late _TestSettingsNotifier fakeSettings;
      late ProviderContainer container;
      await tester.runAsync(() async {
        await h.create();
        fakeSettings = _TestSettingsNotifier(h.database);
        await fakeSettings.ready;
        fakeSettings.setForTest(aiSettings);
        container = ProviderContainer(
          overrides: [
            databaseHelperProvider.overrideWithValue(h.database),
            notificationServiceProvider.overrideWithValue(h.notifications),
            settingsProvider.overrideWith((_) => fakeSettings),
            remindersProvider.overrideWith(
              (_) => RemindersNotifier(
                h.database,
                notifications: h.notifications,
                runLoadEffects: false,
              ),
            ),
          ],
        );
        await container.read(remindersProvider.notifier).ready;
        await container.read(workspaceDraftsProvider.notifier).ready;
      });

      addTearDown(() async {
        await drainWorkspaceDrafts(tester, container);
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.runAsync(h.dispose);
      });

      // 1) Desktop (Windows) toolbar pill
      await tester.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapApp(
          container: container,
          platform: TargetPlatform.windows,
          child: const Align(
            alignment: Alignment.bottomCenter,
            child: InputBottomBar(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '明天上午9点 提交周报');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer-ai-plan-hint')), findsNothing);

      for (final text in [
        '明晚19点提醒我下载复习计划表',
        'Remind me tomorrow at 7 pm to print the study plan',
        '明日の19時に学習計画を印刷するようリマインドして',
        '明晚19点提醒我把学习计划发给同事',
      ]) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('composer-ai-plan-hint')),
          findsNothing,
          reason: text,
        );
      }

      await tester.enterText(
        find.byType(TextField),
        '帮我做一个税务师与CPA学习计划表，周一到周五晚上7点开始',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('composer-ai-plan-hint')),
        findsOneWidget,
      );
      expect(find.text('AI 智能计划拆解'), findsOneWidget);

      // Local-only mode must hide the AI plan hint so users are never misled.
      fakeSettings.setForTest(localSettings);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer-ai-plan-hint')), findsNothing);

      // 2) Mobile (Android) compact save hint replaces "不设提醒时间"
      fakeSettings.setForTest(aiSettings);
      await tester.binding.setSurfaceSize(const Size(375, 667));
      await tester.pumpWidget(
        _wrapApp(
          container: container,
          platform: TargetPlatform.android,
          child: const Align(
            alignment: Alignment.bottomCenter,
            child: InputBottomBar(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '帮我制定CPA备考计划');
      await tester.pumpAndSettle();

      final mobileHint = find.byKey(const ValueKey('composer-save-hint'));
      expect(mobileHint, findsOneWidget);
      expect(
        find.descendant(
          of: mobileHint,
          matching: find.textContaining('AI 智能计划拆解'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: mobileHint,
          matching: find.textContaining('不设提醒时间'),
        ),
        findsNothing,
      );
      for (final text in [
        '明晚19点提醒我下载复习计划表',
        'Remind me tomorrow at 7 pm to print the study plan',
        '明日の19時に学習計画を印刷するようリマインドして',
        '明晚19点提醒我把学习计划发给同事',
      ]) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('composer-save-hint')),
            matching: find.textContaining(
              AppLocalizations(const Locale('zh')).get('composerAiPlanHint'),
            ),
          ),
          findsNothing,
          reason: text,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );
}
