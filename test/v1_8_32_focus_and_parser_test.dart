import 'dart:async' show unawaited;
import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/providers/home_controller.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/context_trigger_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/quick_reminder_parser.dart';
import 'package:dont_forget/ui/screens/home_screen.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/quadrant_view.dart';
import 'package:flutter/material.dart';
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
    directory = await Directory.systemTemp.createTemp('v1832-focus-');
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

  FocusScopeNode findWorkspaceScope() {
    FocusScopeNode? result;
    void walk(FocusNode node) {
      if (node is FocusScopeNode && node.debugLabel == 'workspace-shortcuts') {
        result = node;
        return;
      }
      for (final child in node.children) {
        if (result == null) walk(child);
      }
    }

    walk(FocusManager.instance.rootScope);
    expect(result, isNotNull);
    return result!;
  }

  group('Desktop shortcut focus recovery on neutral workspace interactions', () {
    testWidgets(
      'tapping neutral AppBar whitespace restores _shortcutFocus and enables Ctrl+F, Esc, 1-4, and N',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(() => drainWorkspaceDrafts(tester, container));

        await tester.pumpWidget(wrapHome());
        await tester.pumpAndSettle();

        final shortcutScope = findWorkspaceScope();
        expect(shortcutScope.hasFocus, isTrue);

        // Simulate window activation where primaryFocus sits at rootScope outside _shortcutFocus.
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        expect(shortcutScope.hasFocus, isFalse);

        // Click non-focusable neutral AppBar whitespace between title and trailing actions.
        final appBarBox = tester.getRect(find.byType(AppBar));
        await tester.tapAt(Offset(appBarBox.center.dx, appBarBox.center.dy));
        await tester.pump();
        await tester.pump();

        expect(shortcutScope.hasFocus, isTrue);

        // Ctrl+F opens search field; Esc closes search and returns focus to workspace.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('task-search-field')), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('task-search-field')), findsNothing);
        expect(shortcutScope.hasFocus, isTrue);

        // Single-key '4' opens the 4-quadrant board; '3' switches back.
        await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
        await tester.pumpAndSettle();
        expect(find.byType(QuadrantView), findsNWidgets(4));

        await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
        await tester.pumpAndSettle();
        expect(find.byType(QuadrantView), findsNothing);

        // Single-key 'N' focuses the composer EditableText without leaking 'n'.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
        await tester.pumpAndSettle();
        final composerEditable = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const ValueKey('composer-frame')),
            matching: find.byType(EditableText),
          ),
        );
        expect(composerEditable.focusNode.hasFocus, isTrue);
        expect(composerEditable.controller.text, isEmpty);
      },
    );

    testWidgets(
      'tapping composer EditableText keeps text focus and is not stolen by _shortcutFocus',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(() => drainWorkspaceDrafts(tester, container));

        await tester.pumpWidget(wrapHome());
        await tester.pumpAndSettle();

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        final editableFinder = find.descendant(
          of: find.byKey(const ValueKey('composer-frame')),
          matching: find.byType(EditableText),
        );
        await tester.tap(editableFinder);
        await tester.pump();
        await tester.pump();

        final editable = tester.widget<EditableText>(editableFinder);
        expect(editable.focusNode.hasFocus, isTrue);
        expect(FocusManager.instance.primaryFocus, equals(editable.focusNode));
      },
    );

    testWidgets(
      'modal dialog open does not lose or steal focus back to _shortcutFocus on tap',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(() => drainWorkspaceDrafts(tester, container));

        await tester.pumpWidget(wrapHome());
        await tester.pumpAndSettle();

        final shortcutScope = findWorkspaceScope();
        final homeContext = tester.element(find.byType(HomeScreen));
        unawaited(
          showDialog<void>(
            context: homeContext,
            builder: (ctx) => const AlertDialog(
              title: Text('Dialog Probe'),
              content: Text('Neutral content'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Dialog Probe'), findsOneWidget);

        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        await tester.tap(find.text('Neutral content'));
        await tester.pump();
        await tester.pump();

        expect(shortcutScope.hasFocus, isFalse);

        Navigator.of(homeContext).pop();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'AppLifecycleState.resumed restores _shortcutFocus when primaryFocus is rootScope',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(() => drainWorkspaceDrafts(tester, container));

        await tester.pumpWidget(wrapHome());
        await tester.pumpAndSettle();

        final shortcutScope = findWorkspaceScope();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();
        expect(shortcutScope.hasFocus, isFalse);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        await tester.pump();

        expect(shortcutScope.hasFocus, isTrue);
      },
    );
  });

  group('Ambiguous spoken clock strings guard', () {
    test('does not schedule reminders for ambiguous clock-plus-relative phrases', () async {
      final now = DateTime(2026, 12, 22, 10, 0);
      expect(
        QuickReminderParser.parse('明天09点30分钟后开会', now: now),
        isNull,
      );
      expect(
        QuickReminderParser.parse('明日09時30分後会議', now: now),
        isNull,
      );

      final home = container.read(homeControllerProvider.notifier);
      for (final (idx, text) in const [
        '明天09点30分钟后开会',
        '明日09時30分後会議',
      ].indexed) {
        final ok = await home.processText(text, captureId: 'amb-$idx');
        expect(ok, isTrue);
        final rows = container.read(remindersProvider);
        final saved = rows.firstWhere((r) => r.id == 'amb-$idx');
        expect(saved.triggerTime, isNull);
        expect(saved.eventTime, isNull);
      }
    });
  });
}
