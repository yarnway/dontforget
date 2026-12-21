import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/data/database_location_migrator.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/main.dart' show classifyStorageBootstrapError;
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/models/task_statistics.dart';
import 'package:dont_forget/providers/home_controller.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/notification_epoch_store.dart';
import 'package:dont_forget/services/notification_journal.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/services/recovery/database_recovery.dart';
import 'package:dont_forget/services/security/credential_store.dart';
import 'package:dont_forget/services/storage_directory_lease.dart';
import 'package:dont_forget/services/task_search_index.dart';
import 'package:dont_forget/ui/screens/dashboard_screen.dart';
import 'package:dont_forget/ui/screens/storage_unavailable_screen.dart';
import 'package:dont_forget/ui/screens/task_detail_screen.dart';
import 'package:dont_forget/ui/widgets/input_bottom_bar.dart';
import 'package:dont_forget/ui/widgets/task_card.dart';
import 'package:dont_forget/ui/widgets/task_metadata_editor.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('QuickReminderParser v1.8.31 inline @project and !1..4 priority', () {
    test('extractProject parses inline @project and ignores emails/numeric tokens', () {
      expect(
        QuickReminderParser.extractProject('联系 user@example.com 确认 @客户端发布 #版本'),
        '客户端发布',
      );
      expect(
        QuickReminderParser.extractProject('@Roadmap_2026 准备评审材料'),
        'Roadmap_2026',
      );
      expect(
        QuickReminderParser.extractProject('发送邮件给 test@domain.cn 或 @12345'),
        isNull,
      );
    });

    test('extractPriority parses ASCII !1..4 and full-width ！1..4 standalone tokens', () {
      expect(QuickReminderParser.extractPriority('修复启动崩溃 !1 #紧急'), 1);
      expect(QuickReminderParser.extractPriority('整理季度文档 ！2'), 2);
      expect(QuickReminderParser.extractPriority('！4 归档旧截图'), 4);
      expect(QuickReminderParser.extractPriority('版本 v1!1 或 !5 或 !0 或 !12'), isNull);
    });
  });

  group('TaskSearchIndex @project and !1..4 search operators', () {
    test('filters by @project prefix, !1..4 quadrant, and combined #tag queries', () {
      final items = [
        Reminder(
          id: 's1',
          taskTitle: '修复 Windows 10 启动',
          quadrantLevel: 1,
          detailsJson: const TaskDetails(
            project: '桌面端兼容',
            tags: ['Windows', '发布'],
          ).encode(),
        ),
        Reminder(
          id: 's2',
          taskTitle: '补充邮件说明 support@桌面端兼容.com',
          quadrantLevel: 3,
          detailsJson: const TaskDetails(
            project: '客服运营',
            tags: ['文档'],
          ).encode(),
        ),
      ];
      final index = TaskSearchIndex(items);
      final byProject = index.search('@桌面端');
      expect(byProject.map((e) => e.id), ['s1']);

      final byPriority = index.search('!1');
      expect(byPriority.map((e) => e.id), ['s1']);

      final byFullWidthPriority = index.search('！3');
      expect(byFullWidthPriority.map((e) => e.id), ['s2']);

      final combined = index.search('@桌面端 #windows !1');
      expect(combined.map((e) => e.id), ['s1']);
    });
  });

  group('TaskStatistics v1.8.31 execution pulse & top facets', () {
    test('aggregates overdue, dueToday, unscheduled, topTags, and topProjects in one pass', () {
      final now = DateTime(2026, 12, 21, 14, 0);
      final stats = TaskStatistics.from(
        [
          Reminder(
            id: 'a',
            taskTitle: '逾期任务',
            quadrantLevel: 1,
            triggerTime: now.subtract(const Duration(hours: 2)),
            detailsJson: const TaskDetails(
              project: 'Core',
              tags: ['Bug', 'Win10'],
            ).encode(),
          ),
          Reminder(
            id: 'b',
            taskTitle: '今日任务',
            quadrantLevel: 2,
            triggerTime: DateTime(2026, 12, 21, 19, 30),
            detailsJson: const TaskDetails(
              project: 'core',
              tags: ['bug'],
            ).encode(),
          ),
          Reminder(
            id: 'c',
            taskTitle: '待排期备忘',
            quadrantLevel: 3,
            detailsJson: const TaskDetails(
              project: 'UX',
              tags: ['Polish'],
            ).encode(),
          ),
          Reminder(
            id: 'd',
            taskTitle: '已完成事项',
            quadrantLevel: 1,
            isCompleted: true,
            triggerTime: now.subtract(const Duration(days: 1)),
            detailsJson: const TaskDetails(project: 'Core').encode(),
          ),
        ],
        now: now,
      );

      expect(stats.total, 4);
      expect(stats.completed, 1);
      expect(stats.overdue, 1);
      expect(stats.dueToday, 1);
      expect(stats.unscheduledPending, 1);
      expect(stats.topProjects.first, (label: 'Core', count: 3));
      expect(stats.topTags.first, (label: 'Bug', count: 2));
    });
  });

  group('Windows 10 startup resilience & diagnostic classification', () {
    test('classifyStorageBootstrapError emits sanitized non-PII diagnostic codes', () {
      expect(
        classifyStorageBootstrapError(
          const DatabaseAccessException(
            DatabaseAccessError.ownedByAnotherProcess,
          ),
        ),
        'OWNED_BY_ANOTHER_PROCESS',
      );
      expect(
        classifyStorageBootstrapError(const DatabaseRecoveryRequiredException()),
        'RECOVERY_REQUIRED',
      );
      expect(
        classifyStorageBootstrapError(
          const DatabaseRecoveryException(rolledBack: false),
        ),
        'RECOVERY_RESTARTREQUIRED',
      );
      expect(
        classifyStorageBootstrapError(
          const DatabaseLocationMigrationException(),
        ),
        'LOCATION_MIGRATION_BLOCKED',
      );
      expect(
        classifyStorageBootstrapError(
          const FileSystemException(
            r'Cannot open C:\Users\SecretName\dont_forget_v3.db',
            r'C:\Users\SecretName\dont_forget_v3.db',
            OSError('Access denied', 5),
          ),
        ),
        'FILESYSTEM_OS_5',
      );
      expect(
        classifyStorageBootstrapError(
          ArgumentError("Couldn't resolve native function 'sqlite3_prepare_v3'"),
        ),
        'SQLITE_FFI_LOAD_ERROR',
      );
      expect(
        classifyStorageBootstrapError(const FormatException('bad secret json')),
        'STORAGE_FORMAT_ERROR',
      );
      expect(
        classifyStorageBootstrapError(StateError('incomplete schema')),
        'SCHEMA_STATE_ERROR',
      );
    });

    test('StorageDirectoryLease normalizes Windows verbatim prefixes and drive casing safely', () async {
      if (Platform.isWindows) {
        expect(
          StorageDirectoryLease.normalizeResolvedPath(
            r'\\?\UNC\fileserver\profiles\alice\AppData\Roaming\databases',
          ),
          r'\\fileserver\profiles\alice\AppData\Roaming\databases',
        );
        expect(
          StorageDirectoryLease.normalizeResolvedPath(
            r'\\?\C:\Users\alice\AppData\Roaming\databases',
          ),
          r'C:\Users\alice\AppData\Roaming\databases',
        );
        final longTail = 'a' * 255;
        final longVerbatim = '\\\\?\\C:\\$longTail';
        expect(
          StorageDirectoryLease.normalizeResolvedPath(longVerbatim),
          longVerbatim,
        );
      }

      final temp = await Directory.systemTemp.createTemp('df-win-lease-');
      try {
        final canonical = await StorageDirectoryLease.resolveCanonicalDirectoryPath(
          temp,
        );
        String variantPath = canonical;
        if (Platform.isWindows &&
            canonical.length > 2 &&
            canonical[1] == ':') {
          final toggledDrive = canonical[0] == canonical[0].toUpperCase()
              ? canonical[0].toLowerCase()
              : canonical[0].toUpperCase();
          variantPath = '$toggledDrive${canonical.substring(1)}';
        }
        final lease = await StorageDirectoryLease.acquire(
          Directory(variantPath),
        );
        try {
          if (Platform.isWindows && variantPath != canonical) {
            // Same-isolate duplicate acquisition with opposite drive-letter case must fail.
            await expectLater(
              StorageDirectoryLease.acquire(Directory(canonical)),
              throwsA(isA<FileSystemException>()),
            );
          }
          final journal = await NotificationJournal.openOwned(
            lease,
            migrateLegacy: false,
          );
          expect(await journal.read(), isNull);
          await journal.close();

          final epochStore = NotificationEpochStore(Directory(variantPath));
          final epoch = await epochStore.readOrCreate();
          expect(epoch, isNotEmpty);
        } finally {
          await lease.close();
        }
      } finally {
        if (await temp.exists()) {
          await temp.delete(recursive: true);
        }
      }
    });

    testWidgets(
      'StorageUnavailableScreen shows diagnostic code and triggers portable folder switch',
      (tester) async {
        var switched = false;
        await tester.pumpWidget(
          StorageUnavailableScreen(
            busy: false,
            diagnosticCode: 'LOCATION_MIGRATION_BLOCKED',
            onExit: () {},
            onUsePortableDirectory: () async {
              switched = true;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('storage-diagnostic-code')),
          findsOneWidget,
        );
        expect(
          find.textContaining('LOCATION_MIGRATION_BLOCKED'),
          findsOneWidget,
        );
        final portableBtn = find.byKey(
          const ValueKey('storage-use-portable-button'),
        );
        expect(portableBtn, findsOneWidget);
        await tester.tap(portableBtn);
        await tester.pumpAndSettle();
        expect(switched, isTrue);
      },
    );
  });

  group('v1.8.31 UI & Controller integration tests', () {
    late Directory tempDir;
    late DatabaseHelper database;
    late NotificationService notifications;
    late ProviderContainer container;
    late WorkspaceToolsCommand toolsCommand;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('df-v1831-');
      database = DatabaseHelper.forTesting(
        tempDir.path,
        databaseFactoryFfi,
        credentialStore: MemoryCredentialStore(),
      );
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
      toolsCommand = WorkspaceToolsCommand();
      container = ProviderContainer(
        overrides: [
          databaseHelperProvider.overrideWithValue(database),
          notificationServiceProvider.overrideWithValue(notifications),
          workspaceToolsCommandProvider.overrideWithValue(toolsCommand),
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

    test('HomeController.processText persists @project, #tags, and !1..4 priority', () async {
      final saved = await container
          .read(homeControllerProvider.notifier)
          .processText('完成兼容验收 @Windows端 #发布 #回归 !1', memoOnly: true);
      expect(saved, isTrue);
      final task = container.read(remindersProvider).single;
      expect(task.quadrantLevel, 1);
      expect(task.details.project, 'Windows端');
      expect(task.details.tags, ['发布', '回归']);
      expect(task.sourceText, '完成兼容验收 @Windows端 #发布 #回归 !1');
    });

    testWidgets(
      'InputBottomBar keeps live preview visible on mobile portrait while keyboard is open',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          wrap(
            const InputBottomBar(),
            mediaQuery: const MediaQueryData(
              size: Size(390, 844),
              viewInsets: EdgeInsets.only(bottom: 300),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), '发布新版 @客户端 #冲刺 !1');
        await tester.pumpAndSettle();

        final previewFinder = find.byKey(const ValueKey('composer-save-hint'));
        expect(previewFinder, findsOneWidget);
        expect(
          find.descendant(
            of: previewFinder,
            matching: find.textContaining('@客户端'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: previewFinder,
            matching: find.textContaining('#冲刺'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await drainWorkspaceDrafts(tester, container);
      },
    );

    testWidgets(
      'TaskCard and read-only TaskDetailScreen support @project & #tag drill-down with 0 DB mutations',
      (tester) async {
        String? tappedProject;
        String? tappedTag;
        final task = Reminder(
          id: 'r1',
          taskTitle: '兼容性回归测试',
          quadrantLevel: 2,
          detailsJson: const TaskDetails(
            project: '桌面专项',
            tags: ['Win10'],
          ).encode(),
        );
        await tester.runAsync(
          () => container.read(remindersProvider.notifier).addReminder(task),
        );

        await tester.pumpWidget(
          wrap(
            TaskCard(
              task: task,
              onPlayMedia: () {},
              onProjectTap: (project) => tappedProject = project,
              onTagTap: (tag) => tappedTag = tag,
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('桌面专项'));
        await tester.pump();
        expect(tappedProject, '桌面专项');

        await tester.tap(find.text('Win10'));
        await tester.pump();
        expect(tappedTag, 'Win10');

        // Push read-only TaskDetailScreen and verify drill-down pops & queries search without mutating DB.
        String? routedQuery;
        toolsCommand.searchWithQuery = (query, {filterName}) {
          routedQuery = query;
          return true;
        };
        final beforeSnapshot = container.read(remindersProvider).single.toJson();

        await tester.pumpWidget(
          UncontrolledProviderScope(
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
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: FilledButton(
                    onPressed: () {
                      Navigator.of(ctx).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TaskDetailScreen(task: task),
                        ),
                      );
                    },
                    child: const Text('OpenReader'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('OpenReader'));
        await tester.pumpAndSettle();

        // Reader contract: zero TextField and zero Checkbox widgets.
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(Checkbox), findsNothing);

        await tester.tap(find.text('桌面专项'));
        await tester.pumpAndSettle();
        expect(routedQuery, '@桌面专项');
        expect(
          container.read(remindersProvider).single.toJson(),
          beforeSnapshot,
        );
      },
    );

    testWidgets(
      'TaskMetadataEditor renders one-tap suggestedProjects and suggestedTags chips',
      (tester) async {
        var current = const TaskDetails();
        await tester.pumpWidget(
          StatefulBuilder(
            builder: (ctx, setState) => wrap(
              SingleChildScrollView(
                child: TaskMetadataEditor(
                  details: current,
                  suggestedProjects: const ['平台工程', '用户体验'],
                  suggestedTags: const ['高频', '发布'],
                  onValidityChanged: (_) {},
                  onChanged: (next) => setState(() => current = next),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('suggest-project-平台工程')));
        await tester.pumpAndSettle();
        expect(current.project, '平台工程');

        await tester.tap(find.byKey(const ValueKey('suggest-tag-高频')));
        await tester.pumpAndSettle();
        expect(current.tags, ['高频']);
      },
    );

    testWidgets(
      'Bulk postpone works across urgent, pinned, and missed views with 30m & custom options at 320px 2.0x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 760);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now();
        final missedTasks = [
          Reminder(
            id: 'm1',
            taskTitle: '错过的事项一',
            quadrantLevel: 1,
            triggerTime: now.subtract(const Duration(hours: 2)),
          ),
          Reminder(
            id: 'm2',
            taskTitle: '错过的事项二',
            quadrantLevel: 2,
            triggerTime: now.subtract(const Duration(hours: 1)),
          ),
        ];

        await tester.pumpWidget(
          wrap(
            TaskWorkspaceOverview(
              reminders: missedTasks,
              activeView: 'missed',
              onPlayMedia: (_) {},
            ),
            mediaQuery: const MediaQueryData(
              size: Size(320, 760),
              textScaler: TextScaler.linear(2.0),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final missedBtn = find.byKey(const ValueKey('missed-bulk-postpone'));
        expect(missedBtn, findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(missedBtn);
        await tester.pumpAndSettle();
        expect(find.text('30分钟后'), findsOneWidget);
        expect(find.text('自选时间'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'DashboardScreen displays execution pulse and drills down on project/tag chip tap',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(960, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now();
        await tester.runAsync(
          () => container.read(remindersProvider.notifier).addReminder(
            Reminder(
              id: 'd1',
              taskTitle: '看板洞察任务',
              quadrantLevel: 1,
              triggerTime: now.subtract(const Duration(minutes: 40)),
              detailsJson: const TaskDetails(
                project: '增长引擎',
                tags: ['核心指标'],
              ).encode(),
            ),
          ),
        );

        String? drilledQuery;
        var closed = false;
        toolsCommand.searchWithQuery = (query, {filterName}) {
          drilledQuery = query;
          return true;
        };

        await tester.pumpWidget(
          wrap(
            DashboardScreen(
              embedded: true,
              onClose: () => closed = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('dashboard-execution-pulse')),
          findsOneWidget,
        );
        final projectChip = find.textContaining('@增长引擎');
        expect(projectChip, findsOneWidget);
        expect(find.textContaining('#核心指标'), findsOneWidget);

        await tester.ensureVisible(projectChip);
        await tester.pumpAndSettle();
        await tester.tap(projectChip);
        await tester.pumpAndSettle();
        // Embedded dashboard switches tool tab via searchWithQuery without closing the drawer.
        expect(closed, isFalse);
        expect(drilledQuery, '@增长引擎');
      },
    );
  });
}
