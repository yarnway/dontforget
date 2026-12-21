import 'dart:io';

import 'package:dont_forget/l10n/app_localizations.dart';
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

class _FakePermissionBackend implements NotificationPermissionBackend {
  _FakePermissionBackend({
    required this.platform,
    required this.status,
    this.statusAfterRequest,
    this.exactAlarmStatus,
    this.exactAlarmAfterRequest,
    this.alertsEnabled,
    this.soundsEnabled,
    this.throwOnRequest = false,
  });

  @override
  final TargetPlatform? platform;

  NotificationPermissionStatus status;
  NotificationPermissionStatus? statusAfterRequest;
  NotificationPermissionStatus? exactAlarmStatus;
  NotificationPermissionStatus? exactAlarmAfterRequest;
  bool? alertsEnabled;
  bool? soundsEnabled;
  bool throwOnRequest;
  int requestCalls = 0;
  int exactAlarmRequestCalls = 0;
  int readCalls = 0;

  @override
  Future<NotificationAuthorization> readAuthorization() async {
    readCalls++;
    return NotificationAuthorization(
      status,
      alertsEnabled: alertsEnabled,
      soundsEnabled: soundsEnabled,
    );
  }

  @override
  Future<NotificationPermissionStatus> readExactAlarms() async =>
      exactAlarmStatus ??
      (platform == TargetPlatform.android
          ? NotificationPermissionStatus.granted
          : NotificationPermissionStatus.unsupported);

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
  Future<void> requestExactAlarms() async {
    exactAlarmRequestCalls++;
    if (exactAlarmAfterRequest != null) {
      exactAlarmStatus = exactAlarmAfterRequest!;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceWindowPreferencesStore notification policy backward compatibility', () {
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

    test('round-trips and safely validates legacy device policy sidecars', () async {
      expect(await store.readNotificationPolicy(), isNull);
      await store.writeNotificationPolicy('always');
      expect(await store.readNotificationPolicy(), 'always');
      await store.writeNotificationPolicy('off');
      expect(await store.readNotificationPolicy(), 'off');
      await store.writeNotificationPolicy(null);
      expect(await store.readNotificationPolicy(), isNull);

      final file = File(
        p.join(dir.path, DeviceWindowPreferencesStore.notificationPolicyFileName),
      );
      await file.writeAsString('{"version":2,"mode":"always"}');
      await expectLater(store.readNotificationPolicy, throwsUnsupportedError);
    });
  });

  group('WindowsToast setting probe & SystemNotificationSettings', () {
    test('querySettingScript probes WinRT ToastNotifier.Setting', () {
      final script = WindowsToast.querySettingScript();
      expect(script, contains('ToastNotificationManager'));
      expect(script, contains('CreateToastNotifier'));
      expect(script, contains('Setting'));
    });

    test('queryDetailedNotificationSetting parses all WinRT setting reasons', () async {
      expect(
        await WindowsToast.queryDetailedNotificationSetting(
          runner: (_) async => ProcessResult(1, 0, 'Enabled\r\n', ''),
        ),
        WindowsToastSetting.enabled,
      );
      expect(
        await WindowsToast.queryDetailedNotificationSetting(
          runner: (_) async =>
              ProcessResult(1, 0, 'DisabledForApplication\r\n', ''),
        ),
        WindowsToastSetting.disabledForApplication,
      );
      expect(
        await WindowsToast.queryDetailedNotificationSetting(
          runner: (_) async => ProcessResult(1, 0, 'DisabledForUser\r\n', ''),
        ),
        WindowsToastSetting.disabledForUser,
      );
      expect(
        await WindowsToast.queryDetailedNotificationSetting(
          runner: (_) async =>
              ProcessResult(1, 0, 'DisabledByGroupPolicy\r\n', ''),
        ),
        WindowsToastSetting.disabledByGroupPolicy,
      );
      expect(
        await WindowsToast.queryDetailedNotificationSetting(
          runner: (_) async =>
              ProcessResult(1, 0, 'DisabledByManifest\r\n', ''),
        ),
        WindowsToastSetting.disabledByManifest,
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

  group('NotificationPermissionPolicyNotifier default-on one-click flow', () {
    late NotificationService notifications;

    setUp(() {
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
    });

    tearDown(() async {
      await notifications.pauseForMaintenance();
    });

    test(
      'already granted OS permission requires no prompt and stays in always scope',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.granted,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
        );
        await notifier.ready;
        expect(notifier.state.isOsGranted, isTrue);
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.shouldShowInUseBanner, isFalse);
        expect(notifications.deliveryScope, NotificationDeliveryScope.always);
      },
    );

    test(
      'one-click allow grants permission, retries reminders, and dismisses prompt',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        var retries = 0;

        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
          onRetryReminders: () async => retries++,
        );
        await notifier.ready;
        expect(notifier.state.needsPrompt, isTrue);
        expect(notifier.state.showManualGuide, isFalse);

        final result = await notifier.enableNotifications();
        expect(result.granted, isTrue);
        expect(result.osBlocked, isFalse);
        expect(backend.requestCalls, 1);
        expect(retries, 1);
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.deniedAfterAttempt, isFalse);
      },
    );

    test(
      'accidental denial enables manual recovery guide, opens settings on demand, and auto-recovers on resume',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.notEnabled,
        );
        var openedSettings = 0;
        var retries = 0;

        final notifier = NotificationPermissionPolicyNotifier(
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
        expect(notifier.state.showManualGuide, isFalse);

        // User taps one-click allow and accidentally taps Deny in OS dialog.
        final denied = await notifier.enableNotifications();
        expect(denied.granted, isFalse);
        expect(denied.osBlocked, isTrue);
        expect(denied.openedSystemSettings, isFalse);
        expect(notifier.state.deniedAfterAttempt, isTrue);
        expect(notifier.state.showManualGuide, isTrue);

        // Retrying after a prior denial automatically opens OS settings so
        // permanently-suppressed OS prompts never feel like a dead button.
        final secondDenied = await notifier.enableNotifications();
        expect(secondDenied.osBlocked, isTrue);
        expect(secondDenied.openedSystemSettings, isTrue);
        expect(openedSettings, 1);

        // User enables notifications in Android Settings and returns to app.
        backend.status = NotificationPermissionStatus.granted;
        await notifier.refreshOsStatus();
        expect(notifier.state.isOsBlocked, isFalse);
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.deniedAfterAttempt, isFalse);
        expect(retries, 1);
      },
    );

    test(
      'dismissing banner activates quiet AppBar indicator and reveal clears it',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
        );
        await notifier.ready;
        expect(notifier.state.shouldShowInUseBanner, isTrue);
        expect(notifier.state.shouldShowQuietIndicator, isFalse);

        notifier.dismissForSession();
        expect(notifier.state.shouldShowInUseBanner, isFalse);
        expect(notifier.state.shouldShowQuietIndicator, isTrue);

        notifier.revealPromptIfNeeded();
        expect(notifier.state.shouldShowInUseBanner, isTrue);
        expect(notifier.state.shouldShowQuietIndicator, isFalse);
      },
    );

    test(
      'exact alarm optimization prompts only in editor tips and retries reminders when granted',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.granted,
          exactAlarmStatus: NotificationPermissionStatus.notEnabled,
          exactAlarmAfterRequest: NotificationPermissionStatus.granted,
        );
        var retries = 0;
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
          onRetryReminders: () async => retries++,
        );
        await notifier.ready;
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.isExactAlarmBlocked, isTrue);
        expect(notifier.state.needsDeliveryOptimization, isTrue);

        expect(await notifier.enableExactAlarms(), isTrue);
        expect(backend.exactAlarmRequestCalls, 1);
        expect(retries, 1);
        expect(notifier.state.isExactAlarmBlocked, isFalse);

        // Apple degraded presentation (banners or sounds disabled) triggers optimization tip.
        final appleBackend = _FakePermissionBackend(
          platform: TargetPlatform.iOS,
          status: NotificationPermissionStatus.granted,
          alertsEnabled: false,
          soundsEnabled: true,
        );
        final appleNotifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(
            backend: appleBackend,
          ),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.iOS,
          ),
        );
        await appleNotifier.ready;
        expect(appleNotifier.state.isOsBlocked, isFalse);
        expect(appleNotifier.state.isPresentationDegraded, isTrue);
        expect(appleNotifier.state.needsDeliveryOptimization, isTrue);
      },
    );

    test(
      'request failure surfaces manual recovery guide without crashing',
      () async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.iOS,
          status: NotificationPermissionStatus.notEnabled,
          throwOnRequest: true,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.iOS,
          ),
        );
        await notifier.ready;

        final result = await notifier.enableNotifications();
        expect(result.requestFailed, isTrue);
        expect(result.osBlocked, isTrue);
        expect(notifier.state.showManualGuide, isTrue);

        notifier.dismissForSession();
        expect(notifier.state.shouldShowInUseBanner, isFalse);

        notifier.revealPromptIfNeeded();
        expect(notifier.state.shouldShowInUseBanner, isTrue);
      },
    );

    test(
      'Windows toast disabled shows guide immediately and one-click opens ms-settings:notifications',
      () async {
        final openedUris = <Uri>[];
        var winEnabled = false;
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.windows,
          status: NotificationPermissionStatus.unsupported,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: SystemNotificationSettings(
            platform: TargetPlatform.windows,
            queryWindowsToast: () async => winEnabled,
            launchUri: (uri) async {
              openedUris.add(uri);
              return true;
            },
          ),
        );
        await notifier.ready;
        expect(notifier.state.needsPrompt, isTrue);
        expect(notifier.state.showManualGuide, isTrue);

        final result = await notifier.enableNotifications();
        expect(result.openedSystemSettings, isTrue);
        expect(openedUris.single.toString(), 'ms-settings:notifications');

        // User enables Windows notifications and returns to app.
        winEnabled = true;
        await notifier.refreshOsStatus();
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.isOsGranted, isTrue);
      },
    );
  });

  group('NotificationPermissionPromptBanner & Panel UI', () {
    late NotificationService notifications;

    setUp(() {
      notifications = NotificationService.forTesting(
        FlutterLocalNotificationsPlugin(),
        usesNativeNotifications: false,
      );
    });

    tearDown(() async {
      await notifications.pauseForMaintenance();
    });

    testWidgets(
      'renders one-tap allow (without 3-choice buttons) and switches to platform denial guide on accidental deny across zh/en/ja at 320px 2.0x',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 720);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final cases = <(String, String, String, String)>[
          ('zh', '允许通知', '打开系统通知设置', '设置 → 应用'),
          ('en', 'Allow notifications', 'Open notification settings', 'Settings → Apps'),
          ('ja', '通知を許可', '通知設定を開く', '設定 → アプリ'),
        ];

        for (final (lang, enableLabel, settingsLabel, guideSnippet) in cases) {
          final backend = _FakePermissionBackend(
            platform: TargetPlatform.android,
            status: NotificationPermissionStatus.notEnabled,
            statusAfterRequest: NotificationPermissionStatus.notEnabled,
          );
          var openedSettings = 0;
          final container = ProviderContainer(
            overrides: [
              notificationServiceProvider.overrideWithValue(notifications),
              notificationPermissionServiceProvider.overrideWithValue(
                NotificationPermissionService(backend: backend),
              ),
              systemNotificationSettingsProvider.overrideWithValue(
                SystemNotificationSettings(
                  platform: TargetPlatform.android,
                  openAndroidSettings: () async {
                    openedSettings++;
                    return true;
                  },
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
                key: ValueKey('notif-app-$lang'),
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

          // Confirm 3-choice buttons are gone and single one-tap CTA is shown.
          expect(find.text('始终允许'), findsNothing);
          expect(find.text('使用时允许'), findsNothing);
          expect(find.text('本次允许'), findsNothing);
          expect(find.text(enableLabel), findsOneWidget);
          expect(
            find.byKey(const ValueKey('notification-platform-steps')),
            findsNothing,
          );

          // Tap one-tap allow -> simulated accidental Deny -> recovery guide appears!
          await tester.tap(find.byKey(const ValueKey('notification-enable-now')));
          await tester.pumpAndSettle();

          expect(backend.requestCalls, 1);
          expect(
            find.byKey(const ValueKey('notification-platform-steps')),
            findsOneWidget,
          );
          expect(find.textContaining(guideSnippet), findsOneWidget);
          expect(find.text(settingsLabel), findsOneWidget);

          // Tap "Open system notification settings".
          final openSettingsBtn = find.byKey(
            const ValueKey('notification-open-settings'),
          );
          await tester.ensureVisible(openSettingsBtn);
          await tester.pumpAndSettle();
          await tester.tap(openSettingsBtn);
          await tester.pumpAndSettle();
          expect(openedSettings, 1);
          expect(tester.takeException(), isNull);

          container.dispose();
        }
      },
    );

    testWidgets(
      'tapping one-tap allow dismisses banner immediately when granted',
      (tester) async {
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.iOS,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        final container = ProviderContainer(
          overrides: [
            notificationServiceProvider.overrideWithValue(notifications),
            notificationPermissionServiceProvider.overrideWithValue(
              NotificationPermissionService(backend: backend),
            ),
            systemNotificationSettingsProvider.overrideWithValue(
              const SystemNotificationSettings(platform: TargetPlatform.iOS),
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
        await tester.tap(find.byKey(const ValueKey('notification-enable-now')));
        await tester.pumpAndSettle();

        expect(backend.requestCalls, 1);
        expect(
          find.byKey(const ValueKey('notification-permission-prompt')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'NotificationPermissionPanel shows granular Windows status without unsupported contradiction',
      (tester) async {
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
                  windowsToastSetting:
                      WindowsToastSetting.disabledForApplication,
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

        expect(find.text('此平台暂不支持'), findsNothing);
        expect(find.text('已关闭'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('notification-windows-toast-status')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('notification-panel-denial-guide')),
          findsOneWidget,
        );
        expect(find.textContaining('单独关闭 DontForget 的通知'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('notification-panel-open-settings')),
        );
        await tester.pumpAndSettle();
        expect(openedSettings, 1);
      },
    );

    testWidgets(
      'iOS denial guide offers Check again instead of dead Ask again button and editor banner shows exact alarm tip',
      (tester) async {
        final iosBackend = _FakePermissionBackend(
          platform: TargetPlatform.iOS,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.notEnabled,
        );
        final iosContainer = ProviderContainer(
          overrides: [
            notificationServiceProvider.overrideWithValue(notifications),
            notificationPermissionServiceProvider.overrideWithValue(
              NotificationPermissionService(backend: iosBackend),
            ),
            systemNotificationSettingsProvider.overrideWithValue(
              const SystemNotificationSettings(platform: TargetPlatform.iOS),
            ),
          ],
        );
        addTearDown(iosContainer.dispose);
        await iosContainer
            .read(notificationPermissionPolicyProvider.notifier)
            .ready;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: iosContainer,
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

        await tester.tap(find.byKey(const ValueKey('notification-enable-now')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('notification-open-settings')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notification-recheck')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notification-enable-now')),
          findsNothing,
        );

        // Editor delivery tip for Android exact alarm disabled.
        final androidBackend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.granted,
          exactAlarmStatus: NotificationPermissionStatus.notEnabled,
          exactAlarmAfterRequest: NotificationPermissionStatus.granted,
        );
        final androidContainer = ProviderContainer(
          overrides: [
            notificationServiceProvider.overrideWithValue(notifications),
            notificationPermissionServiceProvider.overrideWithValue(
              NotificationPermissionService(backend: androidBackend),
            ),
            systemNotificationSettingsProvider.overrideWithValue(
              const SystemNotificationSettings(
                platform: TargetPlatform.android,
              ),
            ),
          ],
        );
        addTearDown(androidContainer.dispose);
        await androidContainer
            .read(notificationPermissionPolicyProvider.notifier)
            .ready;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: androidContainer,
            child: const MaterialApp(
              key: ValueKey('exact-alarm-app'),
              locale: Locale('zh'),
              supportedLocales: [Locale('zh')],
              localizationsDelegates: [
                AppLocalizationsDelegate(),
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: Scaffold(
                body: NotificationPermissionPromptBanner(
                  compact: true,
                  dismissible: false,
                  showDeliveryTips: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('notification-optimization-prompt')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('notification-enable-exact-alarm')),
        );
        await tester.pumpAndSettle();
        expect(androidBackend.exactAlarmRequestCalls, 1);
        expect(
          find.byKey(const ValueKey('notification-optimization-prompt')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'master toggle turns notifications off quietly and requests OS permission when turned back on',
      (tester) async {
        bool? persisted;
        final backend = _FakePermissionBackend(
          platform: TargetPlatform.android,
          status: NotificationPermissionStatus.notEnabled,
          statusAfterRequest: NotificationPermissionStatus.granted,
        );
        final notifier = NotificationPermissionPolicyNotifier(
          notifications: notifications,
          permissionService: NotificationPermissionService(backend: backend),
          systemSettings: const SystemNotificationSettings(
            platform: TargetPlatform.android,
          ),
          readEnabled: () => persisted ?? true,
          writeEnabled: (enabled) {
            persisted = enabled;
            return true;
          },
        );
        await notifier.ready;
        expect(notifier.state.userEnabled, isTrue);
        expect(notifier.state.needsPrompt, isTrue);
        expect(notifications.deliveryScope, NotificationDeliveryScope.always);

        // Turn notifications OFF: suppresses prompts & switches delivery scope to off.
        await notifier.setEnabled(false);
        expect(persisted, isFalse);
        expect(notifier.state.userEnabled, isFalse);
        expect(notifier.state.needsPrompt, isFalse);
        expect(notifier.state.shouldShowInUseBanner, isFalse);
        expect(notifier.state.shouldShowQuietIndicator, isFalse);
        expect(notifications.deliveryScope, NotificationDeliveryScope.off);

        // Turn notifications ON: restores always scope & requests OS permission.
        final enabledResult = await notifier.setEnabled(true);
        expect(persisted, isTrue);
        expect(notifier.state.userEnabled, isTrue);
        expect(backend.requestCalls, 1);
        expect(enabledResult.granted, isTrue);
        expect(notifications.deliveryScope, NotificationDeliveryScope.always);
        expect(notifier.state.needsPrompt, isFalse);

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
              body: NotificationPermissionPanel(
                userEnabled: false,
                onToggleEnabled: notifier.setEnabled,
                onReadScheduleStatus: () async => throw StateError('hidden'),
                service: NotificationPermissionService(backend: backend),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('notification-master-toggle')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notification-muted-hint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('notification-advanced-details')),
          findsNothing,
        );
      },
    );
  });
}
