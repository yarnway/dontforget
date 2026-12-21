import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_permission_service.dart';
import '../services/notification_service.dart';
import '../services/system_notification_settings.dart';
import '../services/windows_toast.dart';
import 'providers.dart';

@immutable
class NotificationPermissionPolicyState {
  const NotificationPermissionPolicyState({
    this.loaded = false,
    this.busy = false,
    this.userEnabled = true,
    this.osSnapshot,
    this.windowsToastSetting = WindowsToastSetting.unknown,
    this.dismissedThisSession = false,
    this.deniedAfterAttempt = false,
    this.requestFailed = false,
  });

  final bool loaded;
  final bool busy;
  final bool userEnabled;
  final NotificationPermissionSnapshot? osSnapshot;
  final WindowsToastSetting windowsToastSetting;
  final bool dismissedThisSession;
  final bool deniedAfterAttempt;
  final bool requestFailed;

  bool? get windowsToastEnabled => windowsToastSetting.isEnabled;

  /// True when the operating system currently blocks or has not enabled
  /// notifications for DontForget.
  bool get isOsBlocked =>
      (osSnapshot?.canRequestNotifications == true &&
          osSnapshot?.authorization.status ==
              NotificationPermissionStatus.notEnabled) ||
      windowsToastSetting.isBlocked;

  bool get isOsGranted =>
      (osSnapshot?.authorization.status ==
              NotificationPermissionStatus.granted ||
          osSnapshot?.authorization.status ==
              NotificationPermissionStatus.provisional) ||
      windowsToastSetting == WindowsToastSetting.enabled;

  /// True on Android when core notifications are allowed but exact alarms are
  /// disabled, which can delay scheduled reminders under Doze mode.
  bool get isExactAlarmBlocked =>
      !isOsBlocked &&
      osSnapshot?.supportsExactAlarms == true &&
      osSnapshot?.exactAlarms == NotificationPermissionStatus.notEnabled;

  /// True on Apple platforms when notifications are granted only quietly
  /// (provisional) or have banners/sounds disabled.
  bool get isPresentationDegraded =>
      !isOsBlocked &&
      osSnapshot?.canRequestNotifications == true &&
      (osSnapshot?.authorization.status ==
              NotificationPermissionStatus.provisional ||
          osSnapshot?.authorization.alertsEnabled == false ||
          osSnapshot?.authorization.soundsEnabled == false);

  /// True when core notifications work, yet delivery reliability/visibility can
  /// be improved (exact alarms on Android or alert/sound presentation on Apple).
  bool get needsDeliveryOptimization =>
      loaded &&
      userEnabled &&
      (isExactAlarmBlocked || isPresentationDegraded);

  /// Whether the app currently needs the user to allow core system
  /// notifications. Turning notifications off in the app suppresses prompts.
  bool get needsPrompt => loaded && userEnabled && isOsBlocked;

  bool get shouldShowInUseBanner => needsPrompt && !dismissedThisSession;

  /// Subtle AppBar recovery affordance when the user dismissed the main banner
  /// for now while core notifications remain blocked.
  bool get shouldShowQuietIndicator => needsPrompt && dismissedThisSession;

  /// True when step-by-step manual authorization instructions should be shown
  /// (after an accidental refusal / failed prompt, or on Windows where system
  /// toast notifications are toggled in Windows Settings).
  bool get showManualGuide =>
      isOsBlocked &&
      (deniedAfterAttempt || requestFailed || windowsToastSetting.isBlocked);

  /// Whether the current platform can meaningfully show a second OS permission
  /// dialog after an initial refusal (Android 13+ allows two prompts; iOS and
  /// macOS never show the system prompt a second time).
  bool get canRetryOsDialog =>
      osSnapshot?.platform == TargetPlatform.android &&
      osSnapshot?.canRequestNotifications == true;

  NotificationPermissionPolicyState copyWith({
    bool? loaded,
    bool? busy,
    bool? userEnabled,
    NotificationPermissionSnapshot? osSnapshot,
    bool clearOsSnapshot = false,
    WindowsToastSetting? windowsToastSetting,
    bool? dismissedThisSession,
    bool? deniedAfterAttempt,
    bool? requestFailed,
  }) {
    return NotificationPermissionPolicyState(
      loaded: loaded ?? this.loaded,
      busy: busy ?? this.busy,
      userEnabled: userEnabled ?? this.userEnabled,
      osSnapshot: clearOsSnapshot ? null : (osSnapshot ?? this.osSnapshot),
      windowsToastSetting: windowsToastSetting ?? this.windowsToastSetting,
      dismissedThisSession: dismissedThisSession ?? this.dismissedThisSession,
      deniedAfterAttempt: deniedAfterAttempt ?? this.deniedAfterAttempt,
      requestFailed: requestFailed ?? this.requestFailed,
    );
  }
}

class NotificationPermissionEnableResult {
  const NotificationPermissionEnableResult({
    required this.granted,
    required this.osBlocked,
    required this.openedSystemSettings,
    required this.requestFailed,
  });

  final bool granted;
  final bool osBlocked;
  final bool openedSystemSettings;
  final bool requestFailed;
}

class NotificationPermissionPolicyNotifier
    extends StateNotifier<NotificationPermissionPolicyState> {
  NotificationPermissionPolicyNotifier({
    required this._notifications,
    required this._permissionService,
    required this._systemSettings,
    this._onRetryReminders,
    this._readEnabled,
    this._writeEnabled,
  }) : super(const NotificationPermissionPolicyState()) {
    ready = _load();
  }

  final NotificationService _notifications;
  final NotificationPermissionService _permissionService;
  final SystemNotificationSettings _systemSettings;
  final Future<void> Function()? _onRetryReminders;
  final bool Function()? _readEnabled;
  final bool Function(bool enabled)? _writeEnabled;

  late final Future<void> ready;

  Future<void> _load() async {
    bool enabled = true;
    try {
      enabled = _readEnabled?.call() ?? true;
    } catch (_) {
      enabled = true;
    }
    if (!mounted) return;
    state = state.copyWith(userEnabled: enabled);
    await _applyScopeBestEffort(
      enabled ? NotificationDeliveryScope.always : NotificationDeliveryScope.off,
    );
    if (!mounted) return;
    await refreshOsStatus();
    if (!mounted) return;
    if (!state.loaded) {
      state = state.copyWith(loaded: true);
    }
  }

  Future<void> _applyScopeBestEffort(NotificationDeliveryScope scope) async {
    try {
      if (_notifications.deliveryScope != scope) {
        await _notifications.setDeliveryScope(scope);
      }
    } catch (_) {
      // Maintenance pauses or uninitialized test doubles must not crash startup.
    }
  }

  Future<void> _ensureAlwaysScopeBestEffort() =>
      _applyScopeBestEffort(NotificationDeliveryScope.always);

  /// One-tap master switch to enable or disable system notifications.
  /// Turning on automatically requests OS permission when needed; turning off
  /// pauses desktop toasts and cancels pending native scheduled reminders.
  Future<NotificationPermissionEnableResult> setEnabled(bool enabled) async {
    if (!enabled) {
      if (state.busy) {
        return NotificationPermissionEnableResult(
          granted: false,
          osBlocked: state.isOsBlocked,
          openedSystemSettings: false,
          requestFailed: false,
        );
      }
      state = state.copyWith(busy: true, loaded: true);
      try {
        _writeEnabled?.call(false);
      } catch (_) {}
      await _applyScopeBestEffort(NotificationDeliveryScope.off);
      if (mounted) {
        state = state.copyWith(
          busy: false,
          loaded: true,
          userEnabled: false,
          dismissedThisSession: false,
          deniedAfterAttempt: false,
          requestFailed: false,
        );
      }
      return const NotificationPermissionEnableResult(
        granted: false,
        osBlocked: false,
        openedSystemSettings: false,
        requestFailed: false,
      );
    }
    try {
      _writeEnabled?.call(true);
    } catch (_) {}
    if (mounted) {
      state = state.copyWith(userEnabled: true);
    }
    return enableNotifications();
  }

  Future<void> refreshOsStatus() async {
    final wasBlocked = state.isOsBlocked;
    final wasExactBlocked = state.isExactAlarmBlocked;
    try {
      final snapshot = await _permissionService.refresh();
      final winSetting = await _systemSettings.readWindowsToastSetting();
      if (!mounted) return;
      final next = state.copyWith(
        loaded: true,
        osSnapshot: snapshot,
        windowsToastSetting: winSetting,
      );
      final stillBlocked = next.isOsBlocked;
      final stillExactBlocked = next.isExactAlarmBlocked;
      state = next.copyWith(
        deniedAfterAttempt: stillBlocked && state.deniedAfterAttempt,
        requestFailed: stillBlocked && state.requestFailed,
        dismissedThisSession: stillBlocked && state.dismissedThisSession,
      );
      final recovered =
          state.userEnabled &&
          ((wasBlocked && !stillBlocked) ||
              (wasExactBlocked && !stillExactBlocked && !stillBlocked));
      if (recovered &&
          snapshot.canRequestNotifications &&
          _onRetryReminders != null) {
        try {
          await _onRetryReminders();
        } catch (_) {}
      }
    } catch (_) {
      if (mounted && !state.loaded) {
        state = state.copyWith(loaded: true);
      }
    }
  }

  void dismissForSession() {
    if (!mounted) return;
    state = state.copyWith(dismissedThisSession: true);
  }

  void revealPromptIfNeeded() {
    if (!mounted || !state.needsPrompt) return;
    if (state.dismissedThisSession) {
      state = state.copyWith(dismissedThisSession: false);
    }
  }

  Future<bool> openSystemSettings() async {
    return _systemSettings.openSystemNotificationSettings();
  }

  /// One-click permission enablement:
  /// - Android / iOS / macOS: triggers the native OS permission prompt; if the
  ///   user accidentally taps Deny on the first try, immediately surfaces
  ///   platform-specific step-by-step recovery guidance + a direct settings
  ///   button. If they retry again after an earlier denial (e.g. Android
  ///   permanent "Don't ask again" or Apple single-prompt limit) and OS still
  ///   blocks notifications, automatically opens OS notification settings so the
  ///   button never feels unresponsive.
  /// - Windows: probes WinRT Toast setting and directly opens
  ///   `ms-settings:notifications` when disabled.
  Future<NotificationPermissionEnableResult> enableNotifications({
    bool openSettingsIfStillBlocked = false,
  }) async {
    if (state.busy) {
      return NotificationPermissionEnableResult(
        granted: state.isOsGranted,
        osBlocked: state.isOsBlocked,
        openedSystemSettings: false,
        requestFailed: false,
      );
    }

    final wasAlreadyDenied = state.deniedAfterAttempt;
    state = state.copyWith(
      busy: true,
      loaded: true,
      userEnabled: true,
      dismissedThisSession: false,
    );

    try {
      _writeEnabled?.call(true);
    } catch (_) {}
    await _ensureAlwaysScopeBestEffort();

    NotificationPermissionSnapshot? snapshot = state.osSnapshot;
    WindowsToastSetting winSetting = state.windowsToastSetting;
    var requestFailed = false;
    var openedSettings = false;

    try {
      final current = await _permissionService.refresh();
      snapshot = current;
      if (current.canRequestNotifications &&
          current.authorization.status !=
              NotificationPermissionStatus.granted) {
        final requested = await _permissionService.requestNotifications();
        snapshot = requested;
        requestFailed = requested.requestFailed;
      }
    } catch (_) {
      requestFailed = true;
    }

    try {
      winSetting = await _systemSettings.readWindowsToastSetting();
    } catch (_) {}

    final isWindowsSettingsOnly =
        _systemSettings.platform == TargetPlatform.windows &&
        snapshot?.canRequestNotifications != true;
    final osStillBlocked =
        (snapshot?.canRequestNotifications == true &&
            snapshot?.authorization.status ==
                NotificationPermissionStatus.notEnabled) ||
        winSetting.isBlocked;

    final shouldAutoOpenSettings =
        openSettingsIfStillBlocked ||
        isWindowsSettingsOnly ||
        wasAlreadyDenied;

    if (osStillBlocked &&
        shouldAutoOpenSettings &&
        _systemSettings.canOpenSystemSettings) {
      openedSettings = await _systemSettings.openSystemNotificationSettings();
    }

    if (!osStillBlocked &&
        snapshot?.canRequestNotifications == true &&
        _onRetryReminders != null) {
      try {
        await _onRetryReminders();
      } catch (_) {}
    }

    final granted =
        (snapshot?.authorization.status ==
                NotificationPermissionStatus.granted ||
            snapshot?.authorization.status ==
                NotificationPermissionStatus.provisional) ||
        winSetting == WindowsToastSetting.enabled;

    if (mounted) {
      state = state.copyWith(
        loaded: true,
        busy: false,
        osSnapshot: snapshot,
        windowsToastSetting: winSetting,
        deniedAfterAttempt: osStillBlocked,
        requestFailed: requestFailed && osStillBlocked,
        dismissedThisSession: false,
      );
    }

    return NotificationPermissionEnableResult(
      granted: granted,
      osBlocked: osStillBlocked,
      openedSystemSettings: openedSettings,
      requestFailed: requestFailed,
    );
  }

  /// One-tap exact alarm request on Android 12+ so timed reminders are not
  /// delayed by Doze mode.
  Future<bool> enableExactAlarms() async {
    if (state.busy) return !state.isExactAlarmBlocked;
    state = state.copyWith(busy: true);
    NotificationPermissionSnapshot? snapshot = state.osSnapshot;
    try {
      snapshot = await _permissionService.requestExactAlarms();
    } catch (_) {}
    final granted = snapshot?.exactAlarms == NotificationPermissionStatus.granted;
    if (granted &&
        snapshot?.canRequestNotifications == true &&
        _onRetryReminders != null) {
      try {
        await _onRetryReminders();
      } catch (_) {}
    }
    if (mounted) {
      state = state.copyWith(
        loaded: true,
        busy: false,
        osSnapshot: snapshot,
      );
    }
    return granted;
  }
}

bool _usesNativeNotificationsSafe(NotificationService notifications) {
  try {
    return notifications.usesNativeNotifications;
  } catch (_) {
    return false;
  }
}

FlutterLocalNotificationsPlugin? _notificationPluginSafe(
  NotificationService notifications,
) {
  try {
    return notifications.flutterLocalNotificationsPlugin;
  } catch (_) {
    return null;
  }
}

final notificationPermissionServiceProvider =
    Provider<NotificationPermissionService>((ref) {
      final notifications = ref.watch(notificationServiceProvider);
      final usesNative = _usesNativeNotificationsSafe(notifications);
      return NotificationPermissionService(
        backend: PluginNotificationPermissionBackend(
          plugin: _notificationPluginSafe(notifications),
          platform: usesNative
              ? null
              : (Platform.isWindows
                    ? TargetPlatform.windows
                    : TargetPlatform.linux),
        ),
      );
    });

final systemNotificationSettingsProvider = Provider<SystemNotificationSettings>(
  (ref) => const SystemNotificationSettings(),
);

final notificationPermissionPolicyProvider =
    StateNotifierProvider<
      NotificationPermissionPolicyNotifier,
      NotificationPermissionPolicyState
    >((ref) {
      final notifications = ref.watch(notificationServiceProvider);
      final permissions = ref.watch(notificationPermissionServiceProvider);
      final systemSettings = ref.watch(systemNotificationSettingsProvider);
      final usesNative = _usesNativeNotificationsSafe(notifications);
      final database = ref.read(databaseHelperProvider);
      return NotificationPermissionPolicyNotifier(
        notifications: notifications,
        permissionService: permissions,
        systemSettings: systemSettings,
        readEnabled: () => database.tryReadNotificationPolicySync()?.mode != 'off',
        writeEnabled: (enabled) =>
            database.tryWriteNotificationPolicySync(enabled ? 'always' : 'off'),
        onRetryReminders: usesNative
            ? () async {
                await ref
                    .read(remindersProvider.notifier)
                    .retryNotificationDelivery();
              }
            : null,
      );
    });
