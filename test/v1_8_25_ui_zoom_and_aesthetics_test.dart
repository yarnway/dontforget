import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/providers/ui_scale_provider.dart';
import 'package:dont_forget/providers/workspace_drafts_provider.dart';
import 'package:dont_forget/services/context_trigger_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/security/credential_store.dart';
import 'package:dont_forget/ui/screens/home_screen.dart';
import 'package:dont_forget/ui/screens/preferences_screen.dart';
import 'package:dont_forget/ui/theme/app_theme.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/input_bottom_bar.dart';
import 'package:dont_forget/ui/widgets/task_board.dart';
import 'package:dont_forget/ui/widgets/task_workspace_overview.dart';
import 'package:dont_forget/ui/widgets/workspace_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/real_io.dart';
import 'support/workspace_drafts.dart';

class _NoWifiContext extends ContextTriggerService {
  _NoWifiContext() : super.forTesting();
  @override
  Future<String?> detectCurrentWifiSsid() async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('v1.8.25+109 UI aesthetics, usability & zoom adaptability', () {
    late Directory tempDir;
    late DatabaseHelper database;
    late ProviderContainer container;
    late NotificationService notifications;
    final channels = <MethodChannel>[];

    setUp(() async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      channels.addAll(const [
        MethodChannel('xyz.luan/audioplayers.global'),
        MethodChannel('xyz.luan/audioplayers.global/events'),
        MethodChannel('xyz.luan/audioplayers'),
        MethodChannel('com.llfbandit.record/messages'),
        MethodChannel('tray_manager'),
        MethodChannel('com.yarnway.dontforget/global_capture'),
      ]);
      for (final channel in channels) {
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'create') {
            final id = (call.arguments as Map)['playerId'];
            final events = MethodChannel('xyz.luan/audioplayers/events/$id');
            channels.add(events);
            messenger.setMockMethodCallHandler(events, (_) async => null);
          }
          return null;
        });
      }
      tempDir = await Directory.systemTemp.createTemp('df-ui-zoom-109-');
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
      await container.read(uiScaleProvider.notifier).ready;
    });

    tearDown(() async {
      container.dispose();
      await notifications.pauseForMaintenance();
      await database.close(createBackup: false);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
      for (final channel in channels) {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      }
      channels.clear();
    });

    Widget buildShell(
      Widget home, {
      TargetPlatform platform = TargetPlatform.android,
      Brightness brightness = Brightness.light,
      double? baseTextScale,
    }) {
      return UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            final uiScale = ref.watch(uiScaleProvider);
            final theme =
                (brightness == Brightness.dark ? AppTheme.dark : AppTheme.light)
                    .copyWith(platform: platform);
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('zh'),
              supportedLocales: const [
                Locale('zh'),
                Locale('en'),
                Locale('ja'),
              ],
              localizationsDelegates: const [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: theme,
              builder: (context, child) {
                final media = MediaQuery.of(context);
                final effectiveBase =
                    baseTextScale ?? (media.textScaler.scale(14.0) / 14.0);
                return MediaQuery(
                  data: media.copyWith(
                    textScaler: TextScaler.linear(
                      (effectiveBase * uiScale).clamp(0.75, 2.40),
                    ),
                  ),
                  child: InlineFeedback(child: child!),
                );
              },
              home: home,
            );
          },
        ),
      );
    }

    test('UiScaleNotifier clamps, steps across presets, and persists locally', () async {
      final notifier = container.read(uiScaleProvider.notifier);
      expect(container.read(uiScaleProvider), 1.0);

      await notifier.step(1);
      expect(container.read(uiScaleProvider), closeTo(1.10, 0.001));

      await notifier.step(1);
      expect(container.read(uiScaleProvider), closeTo(1.25, 0.001));

      await notifier.setScale(9.0);
      expect(container.read(uiScaleProvider), closeTo(1.50, 0.001));

      await notifier.setScale(0.2);
      expect(container.read(uiScaleProvider), closeTo(0.80, 0.001));

      final savedOnDisk = await database.withDeviceWindowPreferences(
        (store) => store.readUiScale(),
      );
      expect(savedOnDisk, closeTo(0.80, 0.001));

      await notifier.reset();
      expect(container.read(uiScaleProvider), 1.0);
      final resetOnDisk = await database.withDeviceWindowPreferences(
        (store) => store.readUiScale(),
      );
      expect(resetOnDisk, closeTo(1.0, 0.001));
    });

    testWidgets(
      'mobile filter chips fit on one single row on Pixel 8 Pro portrait and composer removes nested inner box',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(448, 997);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final now = DateTime.now();
        final items = [
          Reminder(
            id: 't-overdue',
            taskTitle: '错过的事项',
            quadrantLevel: 1,
            triggerTime: now.subtract(const Duration(hours: 2)),
            eventTime: now.subtract(const Duration(hours: 3)),
          ),
          Reminder(
            id: 't-future',
            taskTitle: '明天汇报',
            quadrantLevel: 2,
            triggerTime: now.add(const Duration(days: 1)),
          ),
          Reminder(
            id: 't-memo',
            taskTitle: '设计走查清单',
            quadrantLevel: 4,
          ),
        ];

        await tester.pumpWidget(
          buildShell(
            Scaffold(
              body: WorkspaceFrame(
                child: Column(
                  children: [
                    Expanded(
                      child: TaskWorkspaceOverview(
                        reminders: items,
                        missedReminders: [items.first],
                        activeView: 'all',
                        onPlayMedia: (_) {},
                      ),
                    ),
                    const InputBottomBar(),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 5 filter pills sit on one single row at 448dp portrait width.
        final tops = [
          for (final key in ['today', 'future', 'all', 'board', 'missed'])
            tester.getRect(find.byKey(ValueKey('workspace-view-$key'))).top,
        ];
        for (final top in tops) {
          expect(top, closeTo(tops.first, 0.5));
        }

        // Seamless floating capsule: inner text frame has transparent fill & no nested border.
        final innerTextContainer = tester.widget<Container>(
          find.byKey(const ValueKey('composer-text-frame')),
        );
        final innerDeco = innerTextContainer.decoration! as BoxDecoration;
        expect(innerDeco.color, Colors.transparent);
        expect(innerDeco.border, isNull);

        // Overdue card deduplicates 'deadlinePassed' when overdue badge is already shown.
        final l10n = AppLocalizations(const Locale('zh'));
        final overduePrefix = l10n.get('overdueBy').split('{duration}').first;
        expect(find.textContaining(overduePrefix), findsOneWidget);
        expect(find.text(l10n.get('deadlinePassed')), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'compact QuadrantView hugs short task lists without stretching an empty box, and landscape TaskBoard uses 1-row equal-width pills',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(448, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final items = [
          Reminder(id: 'q1-only', taskTitle: '唯一紧急事项', quadrantLevel: 1),
        ];

        await tester.pumpWidget(
          buildShell(
            Scaffold(
              body: TaskBoard(reminders: items, onPlayMedia: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final surfaceRect = tester.getRect(
          find.byKey(const ValueKey('quadrant-surface-1')),
        );
        // Single task row card hugs its content (< 160dp) instead of stretching ~700dp to bottom.
        expect(surfaceRect.height, lessThan(160));

        // Rotate to short phone landscape (997x300 -> board height < 320, width >= 600).
        tester.view.physicalSize = const Size(997, 300);
        await tester.pumpAndSettle();

        final cat1 = tester.getRect(find.byKey(const ValueKey('category-1')));
        final cat4 = tester.getRect(find.byKey(const ValueKey('category-4')));
        expect(cat1.top, closeTo(cat4.top, 0.5));
        expect(cat4.right, closeTo(997 - 12, 0.5));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'Preferences UI zoom controls and HomeScreen AppBar zoom reset badge adapt layout cleanly and meet accessibility guidelines',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(1280, 900);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(buildShell(const PreferencesScreen()));
          await pumpUntilRealIo(
            tester,
            () =>
                find.byType(PreferencesScreen).evaluate().isNotEmpty &&
                find.byType(LinearProgressIndicator).evaluate().isEmpty,
            reason: 'PreferencesScreen should finish loading settings',
          );

          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          final zoomSection = find.byKey(
            const ValueKey('preferences-ui-scale-section'),
          );
          final zoomTitle = find.descendant(
            of: zoomSection,
            matching: find.text('界面缩放'),
          );
          final zoomIn = find.byKey(const ValueKey('preferences-ui-scale-in'));
          Future<void> expandZoom() async {
            if (zoomIn.evaluate().isEmpty) {
              await tester.scrollUntilVisible(zoomSection, 250);
              await tester.tap(zoomTitle);
              await tester.pumpAndSettle();
            }
            expect(zoomIn, findsOneWidget);
          }

          expect(zoomIn, findsNothing);
          await expandZoom();
          // Mobile platform (Android/iOS) must NOT show any subtitle/desktop shortcut hint under UI scale!
          expect(
            find.byKey(const ValueKey('preferences-ui-scale-desktop-hint')),
            findsNothing,
          );
          expect(find.byKey(const ValueKey('preferences-save')), findsNothing);

          // Desktop platform (Windows) retains the concise shortcut hint ('支持 Ctrl + 滚轮 或 Ctrl + +/-/0').
          await tester.pumpWidget(
            buildShell(
              const PreferencesScreen(),
              platform: TargetPlatform.windows,
            ),
          );
          await tester.pump(const Duration(milliseconds: 250));
          await expandZoom();
          expect(
            find.byKey(const ValueKey('preferences-ui-scale-desktop-hint')),
            findsOneWidget,
          );

          // Switch back to mobile shell for the tap + HomeScreen checks.
          await tester.pumpWidget(buildShell(const PreferencesScreen()));
          await tester.pump(const Duration(milliseconds: 250));
          await expandZoom();
          expect(
            find.byKey(const ValueKey('preferences-ui-scale-desktop-hint')),
            findsNothing,
          );

          await tester.ensureVisible(zoomIn);
          await tester.tap(zoomIn);
          await tester.pump(const Duration(milliseconds: 100));
          expect(container.read(uiScaleProvider), closeTo(1.10, 0.001));
          // UI scale is device-local and must not dirty business AppPreferences.
          expect(find.byKey(const ValueKey('preferences-save')), findsNothing);
          expect(
            find.byKey(const ValueKey('preferences-ui-scale-reset')),
            findsOneWidget,
          );
          await tester.ensureVisible(zoomTitle);
          await tester.tap(zoomTitle);
          await tester.pumpAndSettle();
          expect(zoomIn, findsNothing);

          // Switch to HomeScreen: AppBar shows 110% reset pill and resets on tap.
          await tester.runAsync(() async {
            final notifier = container.read(remindersProvider.notifier);
            await notifier.addReminder(
              Reminder(id: 'z-1', taskTitle: '缩放列数验证A', quadrantLevel: 2),
            );
            await notifier.addReminder(
              Reminder(id: 'z-2', taskTitle: '缩放列数验证B', quadrantLevel: 3),
            );
          });

          await tester.pumpWidget(buildShell(const HomeScreen()));
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            find.byKey(const ValueKey('appbar-zoom-reset')),
            findsOneWidget,
          );

          // At 1280x900 and 140% zoom, task grid gracefully steps from 2 columns to 1 spacious column.
          await tester.tap(find.byKey(const ValueKey('workspace-view-all')));
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.getRect(find.byKey(const ValueKey('task-surface-z-1'))).top,
            closeTo(
              tester
                  .getRect(find.byKey(const ValueKey('task-surface-z-2')))
                  .top,
              0.5,
            ),
          );

          await container.read(uiScaleProvider.notifier).setScale(1.40);
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.getRect(find.byKey(const ValueKey('task-surface-z-2'))).top,
            greaterThan(
              tester
                      .getRect(find.byKey(const ValueKey('task-surface-z-1')))
                      .bottom -
                  1,
            ),
          );

          // Tap AppBar zoom pill to reset back to 100% and 2 columns!
          await tester.tap(find.byKey(const ValueKey('appbar-zoom-reset')));
          await tester.pump(const Duration(milliseconds: 100));
          expect(container.read(uiScaleProvider), 1.0);
          expect(find.byKey(const ValueKey('appbar-zoom-reset')), findsNothing);
          expect(
            tester.getRect(find.byKey(const ValueKey('task-surface-z-1'))).top,
            closeTo(
              tester
                  .getRect(find.byKey(const ValueKey('task-surface-z-2')))
                  .top,
              0.5,
            ),
          );
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
          await drainWorkspaceDrafts(tester, container);
        }
      },
    );
  });
}
