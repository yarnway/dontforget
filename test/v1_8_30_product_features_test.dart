import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/home_controller.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/notification_permission_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/security/credential_store.dart';
import 'package:dont_forget/ui/formatters/local_date_time.dart';
import 'package:dont_forget/ui/widgets/input_bottom_bar.dart';
import 'package:dont_forget/ui/widgets/notification_permission_panel.dart';
import 'package:dont_forget/ui/widgets/task_card.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

class _GrantedBackend implements NotificationPermissionBackend {
  @override
  TargetPlatform get platform => TargetPlatform.android;

  @override
  Future<NotificationAuthorization> readAuthorization() async =>
      const NotificationAuthorization(NotificationPermissionStatus.granted);

  @override
  Future<NotificationPermissionStatus> readExactAlarms() async =>
      NotificationPermissionStatus.granted;

  @override
  Future<void> requestNotifications() async {}

  @override
  Future<void> requestExactAlarms() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('QuickReminderParser v1.8.30 helpers', () {
    test(
      'extractTags parses unique CJK and Latin inline tags up to maxTags',
      () {
        final tags = QuickReminderParser.extractTags(
          '提交季度报告 #工作 #Q4 #工作 https://example.com#section #123 #设计-评审 #a #b #c',
        );
        expect(tags, ['工作', 'Q4', '设计-评审', 'a', 'b']);
      },
    );

    test(
      'extractTags trims outer punctuation and ignores empty/numeric hashes',
      () {
        expect(QuickReminderParser.extractTags('# #999 #-foo- _bar #'), [
          'foo',
        ]);
        expect(QuickReminderParser.extractTags('普通待办没有标签'), isEmpty);
      },
    );

    test('nextMondayMorning returns upcoming Monday 09:00', () {
      expect(
        QuickReminderParser.nextMondayMorning(DateTime(2026, 12, 23, 14)),
        DateTime(2026, 12, 28, 9),
      );
      expect(
        QuickReminderParser.nextMondayMorning(DateTime(2026, 12, 21, 8)),
        DateTime(2026, 12, 28, 9),
      );
      expect(
        QuickReminderParser.nextMondayMorning(DateTime(2026, 12, 27, 22)),
        DateTime(2026, 12, 28, 9),
      );
    });
  });

  group('formatReminderOverdueDuration', () {
    test('formats sub-minute, minutes, hours, and days across zh/en/ja', () {
      final now = DateTime(2026, 12, 21, 15, 0);
      final zh = AppLocalizations(const Locale('zh'));
      final en = AppLocalizations(const Locale('en'));
      final ja = AppLocalizations(const Locale('ja'));

      expect(
        formatReminderOverdueDuration(
          zh,
          now.subtract(const Duration(seconds: 30)),
          now,
        ),
        zh.get('overdue'),
      );
      expect(
        formatReminderOverdueDuration(
          zh,
          now.subtract(const Duration(hours: 2, minutes: 15)),
          now,
        ),
        '逾期 2小时 15分钟',
      );
      expect(
        formatReminderOverdueDuration(
          en,
          now.subtract(const Duration(minutes: 42)),
          now,
        ),
        'Overdue 42m',
      );
      expect(
        formatReminderOverdueDuration(
          ja,
          now.subtract(const Duration(days: 1, hours: 3)),
          now,
        ),
        '超過 1日 3時間',
      );
    });
  });

  group('Widget & integration tests', () {
    late Directory tempDir;
    late DatabaseHelper database;
    late NotificationService notifications;
    late ProviderContainer container;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('df-v1830-');
      database = DatabaseHelper.forTesting(
        tempDir.path,
        databaseFactoryFfi,
        credentialStore: MemoryCredentialStore(),
      );
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
      container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(database),
          notificationServiceProvider.overrideWithValue(notifications),
          remindersProvider.overrideWith(
            (ref) => RemindersNotifier(
              database,
              notifications: notifications,
              runLoadEffects: false,
            ),
          ),
        ],
      );
      await container.read(settingsProvider.notifier).ready;
      await container.read(workspaceDraftsProvider.notifier).ready;
      await container.read(mediaRecordsProvider.notifier).ready;
      await container.read(remindersProvider.notifier).ready;
    });

    tearDown(() async {
      container.dispose();
      await notifications.pauseForMaintenance();
      await database.close(createBackup: false);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Widget wrap(Widget child, {MediaQueryData? mediaQuery}) {
      Widget body = Scaffold(body: child);
      if (mediaQuery != null) {
        body = MediaQuery(data: mediaQuery, child: body);
      }
      return UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: const [Locale('zh'), Locale('en'), Locale('ja')],
          localizationsDelegates: const [
            AppLocalizationsDelegate(),
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: body,
        ),
      );
    }

    test('HomeController.processText persists inline #tags in TaskDetails', () async {
      final saved = await container
          .read(homeControllerProvider.notifier)
          .processText('整理周报 #工作 #复盘', memoOnly: true);
      expect(saved, isTrue);
      final items = container.read(remindersProvider);
      expect(items, hasLength(1));
      expect(items.single.details.tags, ['工作', '复盘']);
      expect(items.single.sourceText, '整理周报 #工作 #复盘');
    });

    testWidgets(
      'clickable #tag badge invokes onTagTap and overdue/dueSoon show relative durations',
      (tester) async {
        final now = DateTime(2026, 12, 21, 15, 0);
        String? tappedTag;
        final overdueTask = Reminder(
          id: 't1',
          taskTitle: '整理复盘',
          quadrantLevel: 1,
          triggerTime: now.subtract(const Duration(hours: 2, minutes: 10)),
          detailsJson: const TaskDetails(tags: ['工作', 'Q4']).encode(),
        );
        final soonTask = Reminder(
          id: 't2',
          taskTitle: '开会准备',
          quadrantLevel: 2,
          triggerTime: now.add(const Duration(minutes: 25)),
        );

        await tester.pumpWidget(
          wrap(
            Column(
              children: [
                TaskCard(
                  task: overdueTask,
                  referenceNow: now,
                  onPlayMedia: () {},
                  onTagTap: (tag) => tappedTag = tag,
                ),
                TaskCard(
                  task: soonTask,
                  referenceNow: now,
                  onPlayMedia: () {},
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('逾期 2小时 10分钟'), findsOneWidget);
        expect(find.text('25分钟'), findsOneWidget);

        await tester.tap(find.text('工作'));
        await tester.pump();
        expect(tappedTag, '工作');
      },
    );

    testWidgets('InputBottomBar shows live #tag preview when typing tags', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 700);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(wrap(const InputBottomBar()));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '买咖啡 #生活 #周末');
      await tester.pumpAndSettle();

      expect(find.textContaining('#生活'), findsWidgets);
      expect(find.textContaining('#周末'), findsWidgets);
      expect(tester.takeException(), isNull);
      await drainWorkspaceDrafts(tester, container);
    });

    testWidgets('master toggle Semantics isolates Switch node', (tester) async {
      await tester.pumpWidget(
        wrap(
          NotificationPermissionPanel(
            service: NotificationPermissionService(backend: _GrantedBackend()),
            userEnabled: true,
            onToggleEnabled: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      final semanticsFinder = find.ancestor(
        of: find.byKey(const ValueKey('notification-master-toggle')),
        matching: find.byType(Semantics),
      );
      final semanticsWidget = tester.widget<Semantics>(semanticsFinder.first);
      expect(semanticsWidget.container, isTrue);
    });

    testWidgets(
      'bulk postpone button appears for 2+ eligible overdue tasks without overflow at 320px 2.0x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 720);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now();
        final tasks = [
          Reminder(
            id: 'o1',
            taskTitle: '逾期任务一',
            quadrantLevel: 2,
            triggerTime: now.subtract(const Duration(hours: 3)),
          ),
          Reminder(
            id: 'o2',
            taskTitle: '逾期任务二',
            quadrantLevel: 2,
            triggerTime: now.subtract(const Duration(hours: 1)),
          ),
        ];

        await tester.pumpWidget(
          wrap(
            TaskWorkspaceOverview(
              reminders: tasks,
              activeView: 'today',
              onPlayMedia: (_) {},
            ),
            mediaQuery: const MediaQueryData(
              size: Size(320, 720),
              textScaler: TextScaler.linear(2.0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('overdue-bulk-postpone')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
