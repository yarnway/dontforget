import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/home_controller.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/context_trigger_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:dont_forget/services/task_workspace_projection.dart';
import 'package:dont_forget/ui/screens/home_screen.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/command_palette_dialog.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/input_bottom_bar.dart';
import 'package:dont_forget/ui/widgets/task_card.dart';
import 'package:dont_forget/ui/widgets/task_search_panel.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

class _StubNotifications implements NotificationService {
  @override
  Stream<Reminder> get onReminderDue => const Stream.empty();

  @override
  Future<void> reconcileNotificationPolicy() async {}

  @override
  Future<void> scheduleReminder(Reminder task) async {}

  @override
  Future<void> cancelReminder(String id) async {}

  @override
  Future<void> scheduleReminderStrict(Reminder task) async {}

  @override
  Future<void> cancelReminderStrict(String id) async {}

  @override
  bool isSuppressed(Reminder task) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('QuickReminderParser v1.8.33 smart capture', () {
    final baseNow = DateTime(2030, 5, 10, 8, 0);

    test('parses 大后天 and N天后 / in N days with explicit clock', () {
      expect(
        QuickReminderParser.parse('大后天 10点 开会', now: baseNow),
        DateTime(2030, 5, 13, 10, 0),
      );
      expect(
        QuickReminderParser.parse('大后天下午3点半 复查', now: baseNow),
        DateTime(2030, 5, 13, 15, 30),
      );
      expect(
        QuickReminderParser.parse('3天后 10:00 提交材料', now: baseNow),
        DateTime(2030, 5, 13, 10, 0),
      );
      expect(
        QuickReminderParser.parse('两天后下午3点 体检', now: baseNow),
        DateTime(2030, 5, 12, 15, 0),
      );
      expect(
        QuickReminderParser.parse('in 4 days 14:30 dentist', now: baseNow),
        DateTime(2030, 5, 14, 14, 30),
      );
      expect(
        QuickReminderParser.parse('5 days later 09:15 report', now: baseNow),
        DateTime(2030, 5, 15, 9, 15),
      );
    });

    test('rejects relative days without explicit clock, out of bounds, or ambiguous', () {
      expect(QuickReminderParser.parse('3天后开会', now: baseNow), isNull);
      expect(QuickReminderParser.parse('0天后 10:00', now: baseNow), isNull);
      expect(QuickReminderParser.parse('400天后 10:00', now: baseNow), isNull);
      expect(QuickReminderParser.parse('大概3天后 10:00', now: baseNow), isNull);
      expect(QuickReminderParser.parse('in 3 days checkup', now: baseNow), isNull);
    });

    test('extractChecklist parses heading + 2+ bullets and ignores plain prose', () {
      final extracted = QuickReminderParser.extractChecklist(
        '出差打包清单：\n- 护照\n- 充电器\n- 护照\n* 转换插头\n[ ] 耳机\n1. 雨伞',
      );
      expect(extracted, isNotNull);
      expect(extracted!.title, '出差打包清单');
      expect(extracted.items, ['护照', '充电器', '转换插头', '耳机', '雨伞']);

      expect(QuickReminderParser.extractChecklist('单行备忘 - 不是清单'), isNull);
      expect(QuickReminderParser.extractChecklist('标题\n- 仅一项'), isNull);
      expect(
        QuickReminderParser.extractChecklist('- 没有标题行\n- 第二项\n- 第三项'),
        isNull,
      );
      expect(
        QuickReminderParser.extractChecklist('标题\n- 第一项\n普通段落说明'),
        isNull,
      );
    });
  });

  group('TaskSearchIndex v1.8.33 operators, facets, and query helpers', () {
    final now = DateTime(2030, 5, 10, 9, 0);
    final tasks = [
      Reminder(
        id: 't1',
        taskTitle: '周报汇总',
        quadrantLevel: 1,
        isPinned: true,
        triggerTime: DateTime(2030, 5, 10, 18, 0),
        recordId: 'media-1',
        detailsJson: const TaskDetails(
          project: '研发',
          tags: ['周报', '核心'],
          checklist: [ChecklistItem('c1', '收集进度')],
        ).encode(),
      ),
      Reminder(
        id: 't2',
        taskTitle: '每日晨会',
        quadrantLevel: 2,
        isRecurring: true,
        recurrenceRule: 'daily',
        triggerTime: DateTime(2030, 5, 11, 9, 0),
        detailsJson: const TaskDetails(project: '研发', tags: ['例会']).encode(),
      ),
      Reminder(
        id: 't3',
        taskTitle: '灵感备忘',
        quadrantLevel: 4,
        detailsJson: const TaskDetails(tags: ['想法']).encode(),
      ),
    ];

    test('supports structured operators and combines with keywords/@/#/!', () {
      final index = TaskSearchIndex(tasks);
      expect(index.search('is:pinned', now: now).map((r) => r.id), ['t1']);
      expect(index.search('is:recurring', now: now).map((r) => r.id), ['t2']);
      expect(index.search('has:media', now: now).map((r) => r.id), ['t1']);
      expect(index.search('has:checklist', now: now).map((r) => r.id), ['t1']);
      expect(index.search('has:due', now: now).map((r) => r.id), ['t1', 't2']);
      expect(index.search('no:due', now: now).map((r) => r.id), ['t3']);
      expect(
        index.search('@研发 is:recurring', now: now).map((r) => r.id),
        ['t2'],
      );
      expect(
        index.search('!1 is:pinned #周报', now: now).map((r) => r.id),
        ['t1'],
      );
      // Structured operators should not create bogus extra-field hints.
      final hit = index.hitFor('t1', TaskSearchIndex.termsFor('is:pinned has:media'));
      expect(hit?.extraFields, isEmpty);
    });

    test('lazily caches facets and toggles tokens cleanly', () {
      final index = TaskSearchIndex(tasks);
      final facets = index.facets;
      expect(identical(facets, index.facets), isTrue);
      expect(facets.priority1Count, 1);
      expect(facets.pinnedCount, 1);
      expect(facets.mediaCount, 1);
      expect(facets.checklistCount, 1);
      expect(facets.recurringCount, 1);
      expect(facets.projects.map((p) => p.label), ['研发']);
      expect(facets.tags.length, 4);

      expect(TaskSearchIndex.termsFor('a A  b b'), ['a', 'b']);
      expect(TaskSearchIndex.toggleQueryToken('', 'is:pinned'), 'is:pinned');
      expect(
        TaskSearchIndex.toggleQueryToken('周报 is:pinned', 'IS:PINNED'),
        '周报',
      );
      expect(
        TaskSearchIndex.toggleQueryToken('周报', '@研发'),
        '周报 @研发',
      );
    });
  });

  group('Widget & controller integration for v1.8.33', () {
    late Directory directory;
    late DatabaseHelper database;
    late ProviderContainer container;

    setUp(() async {
      sqfliteFfiInit();
      directory = await Directory.systemTemp.createTemp(
        'dontforget-v1833-test-',
      );
      database = DatabaseHelper.forTesting(directory.path, databaseFactoryFfi);
      container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(database),
          notificationServiceProvider.overrideWithValue(_StubNotifications()),
        ],
      );
      await container.read(settingsProvider.notifier).ready;
      await container.read(workspaceDraftsProvider.notifier).ready;
      await container.read(remindersProvider.notifier).ready;
    });

    tearDown(() async {
      container.dispose();
      await database.close();
      await directory.delete(recursive: true);
    });

    Future<void> mountHost(
      WidgetTester tester,
      Widget body, {
      String language = 'zh',
      double textScale = 1.0,
      Size size = const Size(900, 800),
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(() => drainWorkspaceDrafts(tester, container));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: InlineFeedback(child: child!),
            ),
            home: Scaffold(body: body),
          ),
        ),
      );
      await tester.pump();
    }

    test('HomeController.processText creates inline checklist while preserving sourceText', () async {
      const note = '周末露营准备：\n- 帐篷\n- 防潮垫\n- 手电筒 @户外 #旅行 !1';
      final ok = await container
          .read(homeControllerProvider.notifier)
          .processText(note);
      expect(ok, isTrue);
      final saved = container.read(remindersProvider).single;
      expect(saved.taskTitle, '周末露营准备');
      expect(saved.quadrantLevel, 1);
      expect(saved.details.project, '户外');
      expect(saved.details.tags, ['旅行']);
      expect(
        saved.details.checklist.map((c) => c.label).toList(),
        ['帐篷', '防潮垫', '手电筒 @户外 #旅行 !1'],
      );
      expect(saved.details.checklist.every((c) => !c.done), isTrue);
      expect(saved.sourceText, note);
    });

    testWidgets('TaskCard prunes completed/offline menu items and duplicates tasks cleanly', (
      tester,
    ) async {
      final activeTask = Reminder(
        id: 'active-1',
        taskTitle: '出差清单',
        taskSummary: '带好证件',
        quadrantLevel: 1,
        isPinned: true,
        triggerTime: DateTime(2030, 6, 1, 9, 0),
        detailsJson: const TaskDetails(
          project: '商务',
          tags: ['出差'],
          checklist: [
            ChecklistItem('item-a', '身份证', done: true),
            ChecklistItem('item-b', '充电器', done: false),
          ],
        ).encode(),
      );
      final completedTask = Reminder(
        id: 'done-1',
        taskTitle: '已完成归档事项',
        quadrantLevel: 2,
        isCompleted: true,
        detailsJson: TaskDetails(completedAt: DateTime.now()).encode(),
      );
      await tester.runAsync(() async {
        await container.read(remindersProvider.notifier).addReminder(activeTask);
        await container
            .read(remindersProvider.notifier)
            .addReminder(completedTask);
      });

      await mountHost(
        tester,
        ListView(
          children: [
            TaskCard(task: activeTask, onPlayMedia: () {}),
            TaskCard(task: completedTask, onPlayMedia: () {}),
          ],
        ),
      );

      final zh = AppLocalizations(const Locale('zh'));

      // 1. Active task menu shows duplicate, move_category, and breakdownHabits.
      await tester.tap(find.byKey(const ValueKey('actions-active-1')));
      await tester.pumpAndSettle();
      expect(find.text(zh.get('duplicateTask')), findsOneWidget);
      expect(find.text(zh.get('moveCategory')), findsOneWidget);
      expect(find.text(zh.get('breakdownHabits')), findsOneWidget);

      // Execute duplicate!
      await tester.tap(find.text(zh.get('duplicateTask')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 20 && container.read(remindersProvider).length < 3; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump();
      }

      final all = container.read(remindersProvider);
      expect(all.length, 3);
      final clone = all.firstWhere(
        (r) => r.id != 'active-1' && r.id != 'done-1',
      );
      expect(clone.taskTitle, '出差清单');
      expect(clone.quadrantLevel, 1);
      expect(clone.isPinned, isFalse);
      expect(clone.isCompleted, isFalse);
      expect(clone.triggerTime, isNull);
      expect(clone.details.project, '商务');
      expect(clone.details.tags, ['出差']);
      expect(clone.details.checklist.length, 2);
      expect(clone.details.checklist.every((c) => !c.done), isTrue);
      expect(clone.details.checklist.first.id, isNot('item-a'));

      // 2. Completed task menu prunes move_category, breakdownHabits, and convertCard, keeps duplicate.
      await tester.tap(find.byKey(const ValueKey('actions-done-1')));
      await tester.pumpAndSettle();
      expect(find.text(zh.get('moveCategory')), findsNothing);
      expect(find.text(zh.get('breakdownHabits')), findsNothing);
      expect(find.text(zh.get('convertCard')), findsNothing);
      expect(find.text(zh.get('duplicateTask')), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('CommandPaletteDialog groups sections and searches live tasks', (
      tester,
    ) async {
      final launched = <String>[];
      await mountHost(
        tester,
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => CommandPaletteDialog.show(
              context,
              [
                CommandPaletteAction(
                  id: 'a1',
                  title: '专注模式',
                  subtitle: '屏蔽干扰',
                  icon: Icons.shield_outlined,
                  section: '常用工作流',
                  onExecute: () => launched.add('focus'),
                ),
                CommandPaletteAction(
                  id: 'a2',
                  title: '应用设置',
                  subtitle: '配置选项',
                  icon: Icons.settings_outlined,
                  section: '整理与设置',
                  onExecute: () => launched.add('settings'),
                ),
              ],
              searchTasks: (query) {
                if (!'提交季度汇报'.contains(query)) return const [];
                return [
                  CommandPaletteAction(
                    id: 'task:q1',
                    title: '提交季度汇报',
                    subtitle: '@研发',
                    icon: Icons.flag_outlined,
                    section: '匹配事项',
                    onExecute: () => launched.add('task:q1'),
                  ),
                ];
              },
            ),
            child: const Text('Open Palette'),
          ),
        ),
      );

      await tester.tap(find.text('Open Palette'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('command-section-常用工作流')), findsOneWidget);
      expect(find.byKey(const ValueKey('command-section-整理与设置')), findsOneWidget);

      // Arrow down skips section header and selects second command.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.enterText(find.byType(TextField), '季度');
      await tester.pump();
      expect(find.byKey(const ValueKey('command-section-匹配事项')), findsOneWidget);
      expect(find.text('提交季度汇报'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(launched, ['task:q1']);
    });

    testWidgets('TaskSearchPanel shows quick facets, toggles tokens, and opens highlighted task', (
      tester,
    ) async {
      final pinnedTask = Reminder(
        id: 'pin-1',
        taskTitle: '核心发布检查',
        quadrantLevel: 1,
        isPinned: true,
        detailsJson: const TaskDetails(project: '发布', tags: ['关键']).encode(),
      );
      final plainTask = Reminder(
        id: 'plain-1',
        taskTitle: '随手记一条',
        quadrantLevel: 4,
      );
      await tester.runAsync(() async {
        await container.read(remindersProvider.notifier).addReminder(pinnedTask);
        await container.read(remindersProvider.notifier).addReminder(plainTask);
      });

      final keyboard = TaskSearchKeyboardController();
      addTearDown(keyboard.dispose);
      var currentQuery = '';
      await mountHost(
        tester,
        StatefulBuilder(
          builder: (context, setState) => TaskSearchPanel(
            query: currentQuery,
            onClearQuery: () => setState(() => currentQuery = ''),
            onSelectQuery: (next) => setState(() => currentQuery = next),
            onPlayMedia: (_) {},
            keyboardController: keyboard,
          ),
        ),
        size: const Size(375, 760),
      );

      expect(find.byKey(const ValueKey('search-quick-facets')), findsOneWidget);
      expect(find.byKey(const ValueKey('search-facet-is:pinned')), findsOneWidget);
      expect(find.byKey(const ValueKey('search-facet-@发布')), findsOneWidget);
      expect(find.byKey(const ValueKey('search-facet-#关键')), findsOneWidget);
      // No media tasks exist -> has:media chip stays hidden.
      expect(find.byKey(const ValueKey('search-facet-has:media')), findsNothing);

      // Tap is:pinned facet to filter down to 1 result.
      await tester.tap(find.byKey(const ValueKey('search-facet-is:pinned')));
      await tester.pumpAndSettle();
      expect(currentQuery, 'is:pinned');
      expect(find.text('核心发布检查'), findsOneWidget);
      expect(find.text('随手记一条'), findsNothing);

      // Keyboard highlight + open navigates to TaskDetailScreen.
      expect(keyboard.move(1), isTrue);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('search-highlighted-pin-1')),
        findsOneWidget,
      );
      expect(keyboard.openHighlighted(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('task-detail-reader')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('TaskWorkspaceOverview renders Today progress strip when tasks completed today', (
      tester,
    ) async {
      final now = DateTime.now();
      final pendingToday = Reminder(
        id: 'td-1',
        taskTitle: '下午评审',
        quadrantLevel: 2,
        triggerTime: DateTime(now.year, now.month, now.day, 23, 30),
      );
      final doneToday = Reminder(
        id: 'td-2',
        taskTitle: '晨间打卡',
        quadrantLevel: 2,
        isCompleted: true,
        detailsJson: TaskDetails(completedAt: now).encode(),
      );
      final list = [pendingToday, doneToday];
      final proj = TaskWorkspaceProjection.build(
        reminders: list,
        view: 'today',
        showCompleted: false,
        now: now,
      );
      expect(proj.todayCount, 1);
      expect(proj.todayCompletedCount, 1);

      await mountHost(
        tester,
        TaskWorkspaceOverview(
          reminders: list,
          activeView: 'today',
          onPlayMedia: (_) {},
        ),
        size: const Size(320, 640),
        textScale: 2.0,
      );

      expect(find.byKey(const ValueKey('today-progress-strip')), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('InputBottomBar previews detected recurrence and inline checklist count', (
      tester,
    ) async {
      await mountHost(
        tester,
        const Column(
          children: [Spacer(), InputBottomBar()],
        ),
        size: const Size(1200, 800),
      );

      await tester.enterText(find.byType(TextField), '每天早上8点 吃维生素');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('每天'),
        findsWidgets,
      );

      await tester.enterText(
        find.byType(TextField),
        '买菜清单：\n- 牛奶\n- 鸡蛋\n- 酸奶',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('清单 · 3 项'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('HomeScreen hides idle context profile icon in AppBar and reveals it when active', (
      tester,
    ) async {
      await mountHost(tester, const HomeScreen(), size: const Size(375, 760));
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('home-context-profile-button')),
        findsNothing,
      );

      await tester.runAsync(
        () => container
            .read(contextProfileProvider.notifier)
            .setProfile(ContextProfile.deepWork),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('home-context-profile-button')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
