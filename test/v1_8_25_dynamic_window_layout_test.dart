import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/models/task_details.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/context_trigger_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/ui/screens/home_screen.dart';
import 'package:dont_forget/ui/screens/preferences_screen.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/quadrant_view.dart';
import 'package:dont_forget/ui/widgets/task_board.dart';
import 'package:dont_forget/ui/widgets/workspace_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/workspace_drafts.dart';

class _NoWifiContext extends ContextTriggerService {
  _NoWifiContext() : super.forTesting();
  @override
  Future<String?> detectCurrentWifiSsid() async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late DatabaseHelper database;
  late ProviderContainer container;
  late NotificationService notifications;
  final channels = <MethodChannel>[];

  setUp(() async {
    sqfliteFfiInit();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    channels.addAll(const [
      MethodChannel('xyz.luan/audioplayers.global'),
      MethodChannel('xyz.luan/audioplayers.global/events'),
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('com.llfbandit.record/messages'),
      MethodChannel('tray_manager'),
      MethodChannel('dont_forget/global_capture'),
    ]);
    for (final channel in channels) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          final id = (call.arguments as Map)['playerId'];
          final events = MethodChannel('xyz.luan/audioplayers/events/$id');
          channels.add(events);
          messenger.setMockMethodCallHandler(events, (_) async => null);
        }
        if (channel.name == 'dont_forget/global_capture') {
          return <String, Object?>{'enabled': false, 'registered': false};
        }
        return null;
      });
    }
    directory = await Directory.systemTemp.createTemp('dynamic-layout-');
    database = DatabaseHelper.forTesting(directory.path, databaseFactoryFfi);
    notifications = NotificationService.forTesting(
      FlutterLocalNotificationsPlugin(),
      usesNativeNotifications: false,
    );
    container = ProviderContainer(
      overrides: [
        databaseHelperProvider.overrideWithValue(database),
        notificationServiceProvider.overrideWithValue(notifications),
        contextTriggerServiceProvider.overrideWithValue(_NoWifiContext()),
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
    await directory.delete(recursive: true);
    for (final channel in channels) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
    channels.clear();
  });

  Widget wrapHome() => UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh')],
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (_, child) => InlineFeedback(child: child!),
      home: const HomeScreen(),
    ),
  );

  testWidgets(
    'window maximize and restore dynamically reflow task cards between 1, 2, and 3 columns while preserving draft and search state',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1000, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => drainWorkspaceDrafts(tester, container));

      final now = DateTime.now();
      await tester.runAsync(() async {
        final notifier = container.read(remindersProvider.notifier);
        for (var i = 0; i < 6; i++) {
          await notifier.addReminder(
            Reminder(
              id: 't$i',
              taskTitle: '动态布局验证任务 $i',
              taskSummary: '备注详情 $i',
              quadrantLevel: 2,
              triggerTime: now.add(Duration(hours: i + 1)),
            ),
          );
        }
        for (var i = 0; i < 3; i++) {
          await notifier.addReminder(
            Reminder(
              id: 'done-$i',
              taskTitle: '已完成验证任务 $i',
              quadrantLevel: 2,
              isCompleted: true,
              detailsJson: TaskDetails(
                kind: 'task',
                completedAt: now.subtract(Duration(minutes: i + 1)),
              ).encode(),
            ),
          );
        }
      });

      await tester.pumpWidget(wrapHome());
      await tester.pump(const Duration(milliseconds: 120));

      // Switch to 'all' view and type a composer draft before resizing.
      await tester.tap(find.byKey(const ValueKey('workspace-view-all')));
      await tester.pump(const Duration(milliseconds: 100));
      final composerField = find.descendant(
        of: find.byKey(const ValueKey('composer-frame')),
        matching: find.byType(TextField),
      );
      await tester.enterText(composerField, '窗口缩放保留草稿');
      await tester.pump();

      Rect cardRect(String id) =>
          tester.getRect(find.byKey(ValueKey('task-surface-$id')));

      // 1. Restored window (1000x700): 1 column (t0 and t1 stacked vertically).
      final r0Restored = cardRect('t0');
      final r1Restored = cardRect('t1');
      expect(r0Restored.left, closeTo(r1Restored.left, 0.5));
      expect(r1Restored.top, greaterThan(r0Restored.top + 40));

      // 2. Maximized on 1536x816 Windows laptop: 2 balanced columns!
      tester.view.physicalSize = const Size(1536, 816);
      await tester.pump(const Duration(milliseconds: 100));
      final r0Max1536 = cardRect('t0');
      final r1Max1536 = cardRect('t1');
      final r2Max1536 = cardRect('t2');
      expect(r0Max1536.top, closeTo(r1Max1536.top, 0.5));
      expect(r1Max1536.left, greaterThan(r0Max1536.right));
      expect(r0Max1536.width, closeTo(r1Max1536.width, 0.5));
      expect(r2Max1536.top, greaterThan(r0Max1536.bottom - 1));
      expect(r2Max1536.left, closeTo(r0Max1536.left, 0.5));

      // 3. Maximized on 1920x1080 / 2560x1440 large monitor: 3 balanced columns!
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.pump(const Duration(milliseconds: 100));
      final r0Max1920 = cardRect('t0');
      final r1Max1920 = cardRect('t1');
      final r2Max1920 = cardRect('t2');
      expect(r0Max1920.top, closeTo(r1Max1920.top, 0.5));
      expect(r1Max1920.top, closeTo(r2Max1920.top, 0.5));
      expect(r1Max1920.left, greaterThan(r0Max1920.right));
      expect(r2Max1920.left, greaterThan(r1Max1920.right));

      // 4. Restore back to 1000x700: immediately collapses back to 1 column!
      tester.view.physicalSize = const Size(1000, 700);
      await tester.pump(const Duration(milliseconds: 100));
      final r0AfterRestore = cardRect('t0');
      final r1AfterRestore = cardRect('t1');
      expect(r0AfterRestore.left, closeTo(r1AfterRestore.left, 0.5));
      expect(r1AfterRestore.top, greaterThan(r0AfterRestore.top + 40));
      expect(
        tester.widget<TextField>(composerField).controller!.text,
        '窗口缩放保留草稿',
      );

      // 5. Pixel 8 Pro portrait (411x915) <-> landscape (915x411) rotation:
      // Portrait = 1 column, Landscape = 2 columns!
      tester.view.physicalSize = const Size(411, 915);
      await tester.pump(const Duration(milliseconds: 100));
      expect(cardRect('t0').left, closeTo(cardRect('t1').left, 0.5));

      tester.view.physicalSize = const Size(915, 411);
      await tester.pump(const Duration(milliseconds: 100));
      expect(cardRect('t0').top, closeTo(cardRect('t1').top, 0.5));
      expect(cardRect('t1').left, greaterThan(cardRect('t0').right));

      // 6. Search panel also reflows dynamically between 1 and 3 columns.
      tester.view.physicalSize = const Size(1920, 1080);
      await tester.pump(const Duration(milliseconds: 100));
      final l10n = AppLocalizations(const Locale('zh'));
      await tester.tap(find.byTooltip(l10n.get('searchHint')));
      await tester.pump();
      final searchField = find.byKey(const ValueKey('task-search-field'));
      await tester.enterText(searchField, '动态布局');
      await tester.pump(const Duration(milliseconds: 200));
      expect(cardRect('t0').top, closeTo(cardRect('t1').top, 0.5));
      expect(cardRect('t1').top, closeTo(cardRect('t2').top, 0.5));

      tester.view.physicalSize = const Size(1000, 700);
      await tester.pump(const Duration(milliseconds: 100));
      expect(cardRect('t0').left, closeTo(cardRect('t1').left, 0.5));
      expect(cardRect('t1').top, greaterThan(cardRect('t0').top + 40));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'category board eliminates multi-layer card nesting and switches cleanly between compact, 2x2, and 4-column ultra-wide Kanban',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1440, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final items = [
        Reminder(id: 'q1-a', taskTitle: '第一象限任务A', quadrantLevel: 1),
        Reminder(id: 'q1-b', taskTitle: '第一象限任务B', quadrantLevel: 1),
        Reminder(id: 'q2-a', taskTitle: '第二象限任务A', quadrantLevel: 2),
        Reminder(id: 'q3-a', taskTitle: '第三象限任务A', quadrantLevel: 3),
        Reminder(id: 'q4-a', taskTitle: '第四象限任务A', quadrantLevel: 4),
      ];

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh')],
            theme: AppTheme.light,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (_, child) => InlineFeedback(child: child!),
            home: Scaffold(
              body: WorkspaceFrame(
                child: TaskBoard(reminders: items, onPlayMedia: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify single-surface quadrant container + flat borderless/shadowless rows inside!
      final quadrantSurface = tester.renderObject<RenderDecoratedBox>(
        find.byKey(const ValueKey('quadrant-surface-1')),
      );
      final qDeco = quadrantSurface.decoration as BoxDecoration;
      expect(qDeco.color, AppTheme.light.colorScheme.surfaceContainerLow);

      final rowDecoA =
          tester
                  .widget<Container>(
                    find.byKey(const ValueKey('task-surface-q1-a')),
                  )
                  .decoration!
              as BoxDecoration;
      final rowDecoB =
          tester
                  .widget<Container>(
                    find.byKey(const ValueKey('task-surface-q1-b')),
                  )
                  .decoration!
              as BoxDecoration;
      expect(rowDecoA.color, Colors.transparent);
      expect(rowDecoA.boxShadow, isNull);
      // First row has only a bottom hairline divider, not a 4-sided nested box border.
      expect(rowDecoA.border, isA<Border>());
      expect((rowDecoA.border! as Border).top, BorderSide.none);
      expect((rowDecoA.border! as Border).left, BorderSide.none);
      expect((rowDecoA.border! as Border).right, BorderSide.none);
      expect((rowDecoA.border! as Border).bottom.width, closeTo(0.8, 0.01));
      // Last row has no border at all.
      expect(rowDecoB.border, isNull);
      expect(rowDecoB.boxShadow, isNull);

      // Standard desktop (1440x900 -> frame 1340x900): 2x2 matrix.
      Rect qRect(int n) => tester.getRect(find.byKey(ValueKey('quadrant-$n')));
      expect(qRect(1).top, closeTo(qRect(2).top, 0.5));
      expect(qRect(3).top, greaterThan(qRect(1).bottom));

      // Ultra-wide monitor (2560x1080 -> frame 2180x1080): 4-column side-by-side Kanban!
      tester.view.physicalSize = const Size(2560, 1080);
      await tester.pumpAndSettle();
      expect(qRect(1).top, closeTo(qRect(2).top, 0.5));
      expect(qRect(2).top, closeTo(qRect(3).top, 0.5));
      expect(qRect(3).top, closeTo(qRect(4).top, 0.5));
      expect(qRect(2).left, greaterThan(qRect(1).right));
      expect(qRect(3).left, greaterThan(qRect(2).right));
      expect(qRect(4).left, greaterThan(qRect(3).right));

      // Restore to compact mobile (411x915): single-category compact board, still flat rows.
      tester.view.physicalSize = const Size(411, 915);
      await tester.pumpAndSettle();
      expect(find.byType(QuadrantView), findsOneWidget);
      expect(find.byKey(const ValueKey('compact-task-board')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'PreferencesScreen scales feature grid across 1, 2, and 3 columns on window maximize and restore',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh')],
            theme: AppTheme.light,
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (_, child) => InlineFeedback(child: child!),
            home: const PreferencesScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      Rect tile(String id) => tester.getRect(find.byKey(ValueKey(id)));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('preferences-notifications')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();

      // 500px: 1 column
      expect(
        tile('preferences-ai').left,
        closeTo(tile('preferences-notifications').left, 0.5),
      );

      // 1000px (restored desktop): 2 columns
      tester.view.physicalSize = const Size(1000, 900);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tile('preferences-ai').top,
        closeTo(tile('preferences-notifications').top, 0.5),
      );
      expect(
        tile('preferences-protection').top,
        greaterThan(tile('preferences-ai').bottom),
      );

      // 1536px (maximized laptop) & 1920px: 3 symmetrical columns (2 rows x 3 cols)!
      tester.view.physicalSize = const Size(1536, 900);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tile('preferences-ai').top,
        closeTo(tile('preferences-notifications').top, 0.5),
      );
      expect(
        tile('preferences-notifications').top,
        closeTo(tile('preferences-protection').top, 0.5),
      );
      expect(
        tile('preferences-protection').left,
        greaterThan(tile('preferences-notifications').right),
      );

      // Restore to 1000px: back to 2 columns!
      tester.view.physicalSize = const Size(1000, 900);
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tile('preferences-protection').top,
        greaterThan(tile('preferences-ai').bottom),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
