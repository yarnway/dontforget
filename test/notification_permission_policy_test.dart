import 'dart:io';

import 'package:dont_forget/data/database_helper.dart';
import 'package:dont_forget/l10n/app_localizations.dart';
import 'package:dont_forget/models/reminder.dart';
import 'package:dont_forget/providers/providers.dart';
import 'package:dont_forget/services/device_window_preferences_store.dart';
import 'package:dont_forget/services/notification_permission_service.dart';
import 'package:dont_forget/services/notification_service.dart';
import 'package:dont_forget/services/storage_directory_lease.dart';
import 'package:dont_forget/services/system_notification_settings.dart';
import 'package:dont_forget/services/windows_toast.dart';
import 'package:dont_forget/ui/widgets/inline_feedback.dart';
import 'package:dont_forget/ui/widgets/notification_permission_panel.dart';
import 'package:dont_forget/ui/widgets/notification_permission_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePermissionBackend implements NotificationPermissionBackend {
  _FakePermissionBackend({
    required this.platform,
    required this.status,
    this.statusAfterRequest,
    this.throwOnRequest = false,
  });

  @override
  final TargetPlatform? platform;

  NotificationPermissionStatus status;
  NotificationPermissionStatus? statusAfterRequest;
  bool throwOnRequest;
  int requestCalls = 0;
  int readCalls = 0;

  @override
  Future<NotificationAuthorization> readAuthorization() async {
    readCalls++;
    return NotificationAuthorization(status);
  }

  @override
  Future<NotificationPermissionStatus> readExactAlarms() async =>
      platform == TargetPlatform.android
      ? NotificationPermissionStatus.granted
      : NotificationPermissionStatus.unsupported;

  @override
  Future<void> requestNotifications() async {
    requestCalls++;
    if (throwOnRequest) {
      throw StateError('prompt failed');
    }
    if (statusAfterRequest != null) {
      status = statusAfterRequest!;
    }
  }

  @override
  Future<void> requestExactAlarms() async {}
}

class _FakeNotificationsPlugin implements FlutterLocalNotificationsPlugin {
  final List<int> scheduledIds = [];
  final List<int> cancelledIds = [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    switch (invocation.memberName) {
      case #initialize:
        return Future<bool>.value(true);
      case #getNotificationAppLaunchDetails:
        return Future<NotificationAppLaunchDetails?>.value(null);
      case #zonedSchedule:
        scheduledIds.add(invocation.positionalArguments[0] as int);
        return Future<void>.value();
      case #cancel:
        cancelledIds.add(invocation.positionalArguments[0] as int);
        return Future<void>.value();
      case #cancelAll:
        return Future<void>.value();
      case #pendingNotificationRequests:
        return Future<List<PendingNotificationRequest>>.value(const []);
      default:
        return super.noSuchMethod(invocation);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('DeviceWindowPreferencesStore notification policy', () {
    late Directory dir;
    StorageDirectoryLease? lease;
    late DeviceWindowPreferencesStore store;

    setUp(() async {
      final raw = await Directory.systemTemp.createTemp(
        'df-notif-policy-store-',
      );
      dir = Directory(await raw.resolveSymbolicLinks());
      final acquired = await StorageDirectoryLease.acquire(dir);
      lease = acquired;
      store = DeviceWindowPreferencesStore(acquired);
    });

    tearDown(() async {
      await lease?.close();
      lease = null;
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    });

    test('round-trips always, whileUsing, and null reset', () async {
      expect(await store.readNotificationPolicy(), isNull);

      await store.writeNotificationPolicy('always');
      expect(await store.readNotificationPolicy(), 'always');

      await store.writeNotificationPolicy('whileUsing');
      expect(await store.readNotificationPolicy(), 'whileUsing');

      await store.writeNotificationPolicy(null);
      expect(await store.readNotificationPolicy(), isNull);
    });

    test('rejects invalid modes and preserves newer format versions', () async {
      await expectLater(
        () => store.writeNotificationPolicy('allowOnce'),
        throwsArgumentError,
      );

      final file = File(
        p.join(dir.path, DeviceWindowPreferencesStore.notificationPolicyFileName),
      );
      await file.writeAsString('{"version":2,"mode":"always"}');
      await expectLater(
        store.readNotificationPolicy,
        throwsUnsupportedError,
      );
      await expectLater(
        () => store.writeNotificationPolicy('always'),
        throwsUnsupportedError,
      );
      expect(await file.readAsString(), '{"version":2,"mode":"always"}');
    });

    test('recovers from malformed local JSON on next user write', () async {
      final file = File(
        p.join(dir.path, DeviceWindowPreferencesStore.notificationPolicyFileName),
      );
      await file.writeAsString('{broken-json');
      await store.writeNotificationPolicy('whileUsing');
      expect(await store.readNotificationPolicy(), 'whileUsing');
    });
  });

  group('WindowsToast setting probe & SystemNotificationSettings', () {
    test('querySettingScript probes WinRT ToastNotifier.Setting', () {
      final script = WindowsToast.querySettingScript();
      expect(script, contains('ToastNotificationManager'));
      expect(script, contains('CreateToastNotifier'));
      expect(script, contains('Setting'));
    });

    test('queryNotificationSetting parses Enabled vs Disabled outputs', () async {
      expect(
        await WindowsToast.queryNotificationSetting(
          runner: (_) async => ProcessResult(1, 0, 'Enabled\r\n', ''),
        ),
        isTrue,
      );
      expect(
        await WindowsToast.queryNotificationSetting(
          runner: (_) async =>
              ProcessResult(1, 0, 'DisabledForApplication\r\n', ''),
        ),
        isFalse,
      );
      expect(
        await WindowsToast.queryNotificationSetting(
          runner: (_) async => ProcessResult(1, 1, '', 'error'),
        ),
        isNull,
      );
    });

    test('opens platform-specific OS notification settings cleanly', () async {
      final openedUris = <Uri>[];
      var androidCalls = 0;

      final android = SystemNotificationSettings(
        platform: TargetPlatform.android,
        openAndroidSettings: () async {
          androidCalls++;
          return true;
        },
      );
      expect(android.canOpenSystemSettings, isTrue);
      expect(await android.openSystemNotificationSettings(), isTrue);
      expect(androidCalls, 1);

      final ios = SystemNotificationSettings(
        platform: TargetPlatform.iOS,
        launchUri: (uri) async {
          openedUris.add(uri);
          return true;
        },
      );
      expect(await ios.openSystemNotificationSettings(), isTrue);
      expect(openedUris.last.toString(), 'app-settings:');

      final mac = SystemNotificationSettings(
        platform: TargetPlatform.macOS,
        launchUri: (uri) async {
          openedUris.add(uri);
          return true;
        },
      );
      expect(await mac.openSystemNotificationSettings(), isTrue);
      expect(
        openedUris.last.toString(),
        contains('com.apple.Notifications-Settings.extension'),
      );

      final win = SystemNotificationSettings(
        platform: TargetPlatform.windows,
        launchUri: (uri) async {
          openedUris.add(uri);
          return true;
        },
        queryWindowsToast: () async => false,
      );
      expect(await win.openSystemNotificationSettings(), isTrue);
      expect(openedUris.last.toString(), 'ms-settings:notifications');
      expect(await win.readWindowsToastEnabled(), isFalse);

      const linux = SystemNotificationSettings(platform: TargetPlatform.linux);
      expect(linux.canOpenSystemSettings, isFalse);
      expect(await linux.openSystemNotificationSettings(), isFalse);
    });
  });

  group('NotificationService delivery scope', () {
    test(
      'whileUsing cancels background native schedules while keeping in-app due stream active',
      () async {
        final plugin = _FakeNotificationsPlugin();
        final service = NotificationService.forTesting(
          plugin,
          usesNativeNotifications: true,
        );
        await service.init();
        addTearDown(service.pauseForMaintenance);

        final dueEvents = <String>[];
        final sub = service.onReminderDue.listen((r) => dueEvents.add(r.id));
        addTearDown(sub.cancel);

        final futureTask = Reminder(
          id: 'scope-future',
          taskTitle: 'Scheduled meeting',
          triggerTime: DateTime.now().add(const Duration(minutes: 30)),
          quadrantLevel: 1,
        );

        // Always mode schedules natively.
        await service.scheduleReminder(futureTask);
        expect(plugin.scheduledIds, isNotEmpty);
        final scheduledBefore = plugin.scheduledIds.length;

        // Switching to whileUsing suppresses native scheduling and cancels existing.
        await service.setDeliveryScope(NotificationDeliveryScope.whileUsing);
        expect(service.deliveryScope, NotificationDeliveryScope.whileUsing);
        expect(plugin.cancelledIds, isNotEmpty);

        // Scheduling another future reminder in whileUsing skips native plugin.
        final secondTask = Reminder(
          id: 'scope-second',
          taskTitle: 'Foreground only task',
          triggerTime: DateTime.now().add(const Duration(minutes: 45)),
          quadrantLevel: 2,
        );
        await service.scheduleReminder(secondTask);
        expect(plugin.scheduledIds.length, scheduledBefore);

        // In-app due alerts still fire while active.
        service.setAppActive(true);
        final soonTask = Reminder(
          id: 'scope-soon',
          taskTitle: 'Immediate in-app reminder',
          triggerTime: DateTime.now().add(const Duration(milliseconds: 60)),
          quadrantLevel: 1,
        );
        await service.scheduleReminder(soonTask);
        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(dueEvents, contains('scope-soon'));

        // Switching back to always re-enables native scheduling.
        await service.setDeliveryScope(NotificationDeliveryScope.always);
        expect(service.deliveryScope, NotificationDeliveryScope.always);
      },
    );
  });

  group('NotificationPermissionPolicyNotifier 3-choice behavior', () {
    late Directory tempDir;
    late DatabaseHelper db;
    late NotificationService notifications;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('df-policy-notifier-');
      db = DatabaseHelper.forTesting(tempDir.path, databaseFactoryFfi);
      await db.database; // Ensure ownership acquired.
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
    });

    tearDown(() async {
      await notifications.pauseForMaintenance();
      await db.close(createBackup: false);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      'always persists, requests OS permission, and retries reminders on grant',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        var retries = 0;
        var openedSettings = 0;

        final notifier = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: SystemNotificationSettings(
            platform: TargetPlatform.android,
            openAndroidSettings: () async {
              openedSettings++;
              return true;
            },
          ),
          onRetryReminders: () async => retries++,
        );
        await notifier.ready;
        expect(notifier.state.needsPrompt, isTrue);

        final result = await notifier.selectChoice(
          NotificationAccessChoice.always,
        );
        expect(result.osBlocked, isFalse);
        expect(backend.requestCalls, 1);
        expect(retries, 1);
        expect(openedSettings, 0);
        expect(notifier.state.choice, NotificationAccessChoice.always);
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifications.deliveryScope, NotificationDeliveryScope.always);

        // Reload in a fresh notifier -> choice persists!
        final reloaded = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
        );
        await reloaded.ready;
        expect(reloaded.state.choice, NotificationAccessChoice.always);
        expect(reloaded.state.needsPrompt, isFalse);
      },
    );

    test(
      'always opens OS settings when system still blocks notifications',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.notEnabled,
        );
        var openedSettings = 0;

        final notifier = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: SystemNotificationSettings(
            platform: TargetPlatform.android,
            openAndroidSettings: () async {
              openedSettings++;
              return true;
            },
          ),
        );
        await notifier.ready;

        final result = await notifier.selectChoice(
          NotificationAccessChoice.always,
        );
        expect(result.osBlocked, isTrue);
        expect(result.openedSystemSettings, isTrue);
        expect(openedSettings, 1);
        expect(notifier.state.osSettingsRequired, isTrue);
        expect(notifier.state.needsPrompt, isTrue);
      },
    );

    test(
      'whileUsing persists and switches deliveryScope without OS prompt',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
        );
        await notifier.ready;

        final result = await notifier.selectChoice(
          NotificationAccessChoice.whileUsing,
        );
        expect(result.osBlocked, isFalse);
        expect(backend.requestCalls, 0);
        expect(
          notifications.deliveryScope,
          NotificationDeliveryScope.whileUsing,
        );
        expect(notifier.state.needsPrompt, isFalse);

        final reloaded = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
        );
        await reloaded.ready;
        expect(reloaded.state.choice, NotificationAccessChoice.whileUsing);
        expect(reloaded.state.needsPrompt, isFalse);
      },
    );

    test(
      'allowOnce grants this session only and asks again on next launch',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.iOS,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.iOS,
          ),
        );
        await notifier.ready;

        final result = await notifier.selectChoice(
          NotificationAccessChoice.allowOnce,
        );
        expect(result.osBlocked, isFalse);
        expect(backend.requestCalls, 1);
        expect(notifier.state.choice, NotificationAccessChoice.allowOnce);
        expect(notifier.state.needsPrompt, isFalse);

        // Next launch sees unset and prompts again.
        final nextLaunch = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.iOS,
          ),
        );
        await nextLaunch.ready;
        expect(nextLaunch.state.choice, NotificationAccessChoice.unset);
        expect(nextLaunch.state.needsPrompt, isTrue);
      },
    );

    test(
      'Windows toast disabled triggers ms-settings:notifications on always',
      () async {
        final openedUris = <Uri>[];
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.windows,
          status: NotificationPermissionStatus.unsupported,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          dbHelper: db,
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: SystemNotificationSettings(
            platform: TargetPlatform.windows,
            queryWindowsToast: () async => false,
            launchUri: (uri) async {
              openedUris.add(uri);
              return true;
            },
          ),
        );
        await notifier.ready;
        expect(notifier.state.isOsBlocked, isTrue);

        final result = await notifier.selectChoice(
          NotificationAccessChoice.always,
        );
        expect(result.osBlocked, isTrue);
        expect(result.openedSystemSettings, isTrue);
        expect(openedUris.single.toString(), 'ms-settings:notifications');
      },
    );

    test('dismissForSession and revealPromptIfNeeded toggle banner visibility', () async {
      final backend = _FakePermissionBackend(
        platform: TargetPlatform.android,
        status: NotificationPermissionStatus.notEnabled,
        throwOnRequest: true,
      );
      final notifier = NotificationPermissionPolicyNotifier(
        dbHelper: db,
        notifications: notifications,
        permissionService: NotificationPermissionService(backend: backend),
        systemSettings: const SystemNotificationSettings(
          platform: TargetPlatform.android,
        ),
      );
      await notifier.ready;
      final failed = await notifier.selectChoice(
        NotificationAccessChoice.always,
        openSettingsIfBlocked: false,
      );
      expect(failed.requestFailed, isTrue);
      expect(failed.osBlocked, isTrue);

      notifier.dismissForSession();
      expect(notifier.state.shouldShowInUseBanner, isFalse);

      notifier.revealPromptIfNeeded();
      expect(notifier.state.shouldShowInUseBanner, isTrue);
    });
  });

  group('NotificationPermissionPromptBanner & Panel UI', () {
    late Directory tempDir;
    late DatabaseHelper db;
    late NotificationService notifications;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('df-policy-widget-');
      db = DatabaseHelper.forTesting(tempDir.path, databaseFactoryFfi);
      await db.database;
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
    });

    tearDown(() async {
      await notifications.pauseForMaintenance();
      await db.close(createBackup: false);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets(
      'renders all 3 choices cleanly at 320px width and 2.0x text scale across zh/en/ja',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final expectations = <(String, String, String, String)>[
          ('zh', '始终允许', '使用时允许', '本次允许'),
          ('en', 'Always allow', 'Allow while using', 'Allow this time'),
          ('ja', '常に許可', '使用中のみ許可', '今回のみ許可'),
        ];

        for (final (lang, alwaysText, whileText, onceText) in expectations) {
          final backend = _FakePermissionBackend(
            platform: TargetPlatform.android,
            status: NotificationPermissionStatus.notEnabled,
          );
          final container = ProviderContainer(
            overrides: [
              databaseHelperProvider.overrideWithValue(db),
              notificationServiceProvider.overrideWithValue(notifications),
              notificationPermissionServiceProvider.overrideWithValue(
                NotificationPermissionService(backend: backend),
              ),
              systemNotificationSettingsProvider.overrideWithValue(
                const SystemNotificationSettings(
                  platform: TargetPlatform.android,
                ),
              ),
            ],
          );
          await container
              .read(notificationPermissionPolicyProvider.notifier)
              .ready;

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: Locale(lang),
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
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: InlineFeedback(child: child!),
                ),
                home: const Scaffold(
                  body: SingleChildScrollView(
                    child: NotificationPermissionPromptBanner(),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(alwaysText), findsOneWidget);
          expect(find.text(whileText), findsOneWidget);
          expect(find.text(onceText), findsOneWidget);
          expect(
            find.byKey(const ValueKey('notification-choice-open-settings')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          container.dispose();
        }
      },
    );

    testWidgets(
      'tapping Always allow requests permission and dismisses banner when granted',
      (tester) async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        final container = ProviderContainer(
          overrides: [
            databaseHelperProvider.overrideWithValue(db),
            notificationServiceProvider.overrideWithValue(notifications),
            notificationPermissionServiceProvider.overrideWithValue(
              NotificationPermissionService(backend: backend),
            ),
            systemNotificationSettingsProvider.overrideWithValue(
              const SystemNotificationSettings(
                platform: TargetPlatform.android,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(notificationPermissionPolicyProvider.notifier)
            .ready;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('zh'),
              supportedLocales: [Locale('zh')],
              localizationsDelegates: [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Scaffold(body: NotificationPermissionPromptBanner()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('notification-permission-prompt')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('notification-choice-always')),
        );
        await tester.pumpAndSettle();

        expect(backend.requestCalls, 1);
        expect(
          find.byKey(const ValueKey('notification-permission-prompt')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'NotificationPermissionPanel displays 3-choice mode selector and system settings trigger',
      (tester) async {
        final selected = <NotificationAccessChoice>[];
        var openedSettings = 0;

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: const [Locale('zh')],
            localizationsDelegates: const [
              AppLocalizationsDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: SingleChildScrollView(
                child: NotificationPermissionPanel(
                  service: NotificationPermissionService(
                    backend: _FakePermissionBackend(
                      platform: TargetPlatform.windows,
                      status: NotificationPermissionStatus.unsupported,
                    ),
                  ),
                  accessChoice: NotificationAccessChoice.whileUsing,
                  windowsToastEnabled: false,
                  onSelectAccessChoice: (choice) async => selected.add(choice),
                  onOpenSystemSettings: () async {
                    openedSettings++;
                    return true;
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('notification-access-mode-status')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notification-windows-toast-status')),
          findsOneWidget,
        );
        expect(find.textContaining('已在系统设置中关闭'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('notification-panel-choice-once')),
        );
        await tester.pumpAndSettle();
        expect(selected, [NotificationAccessChoice.allowOnce]);

        await tester.tap(
          find.byKey(const ValueKey('notification-panel-open-settings')),
        );
        await tester.pumpAndSettle();
        expect(openedSettings, 1);
      },
    );
  });
}
