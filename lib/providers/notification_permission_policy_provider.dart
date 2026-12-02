import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notification_permission_service.dart';
import '../services/notification_service.dart';
import '../services/system_notification_settings.dart';
import 'providers.dart';

@immutable
class NotificationPermissionPolicyState {
  const NotificationPermissionPolicyState({
    this.loaded = false,
    this.busy = false,
    this.osSnapshot,
    this.windowsToastEnabled,
    this.dismissedThisSession = false,
    this.deniedAfterAttempt = false,
    this.requestFailed = false,
  });

  final bool loaded;
  final bool busy;
  final NotificationPermissionSnapshot? osSnapshot;
  final bool? windowsToastEnabled;
  final bool dismissedThisSession;
  final bool deniedAfterAttempt;
  final bool requestFailed;

  /// True when the operating system currently blocks or has not enabled
  /// notifications for DontForget.
  bool get isOsBlocked =>
      (osSnapshot?.canRequestNotifications == true &&
          osSnapshot?.authorization.status ==
              NotificationPermissionStatus.notEnabled) ||
      windowsToastEnabled == false;

  bool get isOsGranted =>
      (osSnapshot?.authorization.status ==
              NotificationPermissionStatus.granted ||
          osSnapshot?.authorization.status ==
              NotificationPermissionStatus.provisional) ||
      windowsToastEnabled == true;

  /// Whether the app currently needs the user to allow system notifications.
  /// Notifications are required by default, so this is only true when OS
  /// permission is actually off / not yet enabled.
  bool get needsPrompt => loaded && isOsBlocked;

  bool get shouldShowInUseBanner => needsPrompt && !dismissedThisSession;

  /// True when step-by-step manual authorization instructions should be shown
  /// (after an accidental refusal / failed prompt, or on Windows where system
  /// toast notifications are toggled in Windows Settings).
  bool get showManualGuide =>
      isOsBlocked &&
      (deniedAfterAttempt || requestFailed || windowsToastEnabled == false);

  NotificationPermissionPolicyState copyWith({
    bool? loaded,
    bool? busy,
    NotificationPermissionSnapshot? osSnapshot,
    bool clearOsSnapshot = false,
    bool? windowsToastEnabled,
    bool clearWindowsToast = false,
    bool? dismissedThisSession,
    bool? deniedAfterAttempt,
    bool? requestFailed,
  }) {
    return NotificationPermissionPolicyState(
      loaded: loaded ?? this.loaded,
      busy: busy ?? this.busy,
      osSnapshot: clearOsSnapshot ? null : (osSnapshot ?? this.osSnapshot),
      windowsToastEnabled: clearWindowsToast
          ? null
          : (windowsToastEnabled ?? this.windowsToastEnabled),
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
  }) : super(const NotificationPermissionPolicyState()) {
    ready = _load();
  }

  final NotificationService _notifications;
  final NotificationPermissionService _permissionService;
  final SystemNotificationSettings _systemSettings;
  final Future<void> Function()? _onRetryReminders;

  late final Future<void> ready;

  Future<void> _load() async {
    // System notifications are always enabled by default; ensure delivery scope
    // is never left restricted.
    await _ensureAlwaysScopeBestEffort();
    if (!mounted) return;
    await refreshOsStatus();
    if (!mounted) return;
    if (!state.loaded) {
      state = state.copyWith(loaded: true);
    }
  }

  Future<void> _ensureAlwaysScopeBestEffort() async {
    try {
      if (_notifications.deliveryScope != NotificationDeliveryScope.always) {
        await _notifications.setDeliveryScope(NotificationDeliveryScope.always);
      }
    } catch (_) {
      // Maintenance pauses or uninitialized test doubles must not crash startup.
    }
  }

  Future<void> refreshOsStatus() async {
    final wasBlocked = state.isOsBlocked;
    try {
      final snapshot = await _permissionService.refresh();
      final winToast = await _systemSettings.readWindowsToastEnabled();
      if (!mounted) return;
      final next = state.copyWith(
        loaded: true,
        osSnapshot: snapshot,
        windowsToastEnabled: winToast,
        clearWindowsToast: winToast == null,
      );
      final stillBlocked = next.isOsBlocked;
      state = next.copyWith(
        deniedAfterAttempt: stillBlocked && state.deniedAfterAttempt,
        requestFailed: stillBlocked && state.requestFailed,
        dismissedThisSession: stillBlocked && state.dismissedThisSession,
      );
      if (wasBlocked &&
          !stillBlocked &&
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
  ///   user accidentally taps Deny (or OS already suppresses prompts), marks
  ///   [NotificationPermissionPolicyState.deniedAfterAttempt] so step-by-step
  ///   recovery guidance + direct OS settings jump are shown immediately.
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

    state = state.copyWith(
      busy: true,
      loaded: true,
      dismissedThisSession: false,
    );

    await _ensureAlwaysScopeBestEffort();

    NotificationPermissionSnapshot? snapshot = state.osSnapshot;
    bool? winToast = state.windowsToastEnabled;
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
      winToast = await _systemSettings.readWindowsToastEnabled();
    } catch (_) {}

    final isWindowsSettingsOnly =
        _systemSettings.platform == TargetPlatform.windows &&
        snapshot?.canRequestNotifications != true;
    final osStillBlocked =
        (snapshot?.canRequestNotifications == true &&
            snapshot?.authorization.status ==
                NotificationPermissionStatus.notEnabled) ||
        winToast == false;

    if (osStillBlocked &&
        (openSettingsIfStillBlocked || isWindowsSettingsOnly) &&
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
        winToast == true;

    if (mounted) {
      state = state.copyWith(
        loaded: true,
        busy: false,
        osSnapshot: snapshot,
        windowsToastEnabled: winToast,
        clearWindowsToast: winToast == null,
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
      return NotificationPermissionPolicyNotifier(
        notifications: notifications,
        permissionService: permissions,
        systemSettings: systemSettings,
        onRetryReminders: usesNative
            ? () async {
                await ref
                    .read(remindersProvider.notifier)
                    .retryNotificationDelivery();
              }
            : null,
      );
    });
