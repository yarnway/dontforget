import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database_helper.dart';
import '../services/notification_permission_service.dart';
import '../services/notification_service.dart';
import '../services/system_notification_settings.dart';
import 'providers.dart';

/// User-selected notification authorization scope on the current device.
enum NotificationAccessChoice {
  /// Not yet configured on this device (or reset after a session-only grant).
  unset,

  /// Always allow notifications (including scheduled OS / background / tray alerts).
  always,

  /// Allow notifications only while the app is open and in active use.
  whileUsing,

  /// Allow notifications for this app session only; prompt again on next launch.
  allowOnce,
}

@immutable
class NotificationPermissionPolicyState {
  const NotificationPermissionPolicyState({
    this.loaded = false,
    this.busy = false,
    this.choice = NotificationAccessChoice.unset,
    this.osSnapshot,
    this.windowsToastEnabled,
    this.dismissedThisSession = false,
    this.osSettingsRequired = false,
  });

  final bool loaded;
  final bool busy;
  final NotificationAccessChoice choice;
  final NotificationPermissionSnapshot? osSnapshot;
  final bool? windowsToastEnabled;
  final bool dismissedThisSession;
  final bool osSettingsRequired;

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

  /// Whether the user still needs to configure notification permissions on this
  /// device (either no choice yet, or always/once was chosen while OS blocks it).
  bool get needsPrompt {
    if (!loaded) return false;
    if (choice == NotificationAccessChoice.unset) return true;
    if ((choice == NotificationAccessChoice.always ||
            choice == NotificationAccessChoice.allowOnce) &&
        isOsBlocked) {
      return true;
    }
    return false;
  }

  bool get shouldShowInUseBanner => needsPrompt && !dismissedThisSession;

  NotificationPermissionPolicyState copyWith({
    bool? loaded,
    bool? busy,
    NotificationAccessChoice? choice,
    NotificationPermissionSnapshot? osSnapshot,
    bool clearOsSnapshot = false,
    bool? windowsToastEnabled,
    bool clearWindowsToast = false,
    bool? dismissedThisSession,
    bool? osSettingsRequired,
  }) {
    return NotificationPermissionPolicyState(
      loaded: loaded ?? this.loaded,
      busy: busy ?? this.busy,
      choice: choice ?? this.choice,
      osSnapshot: clearOsSnapshot ? null : (osSnapshot ?? this.osSnapshot),
      windowsToastEnabled: clearWindowsToast
          ? null
          : (windowsToastEnabled ?? this.windowsToastEnabled),
      dismissedThisSession: dismissedThisSession ?? this.dismissedThisSession,
      osSettingsRequired: osSettingsRequired ?? this.osSettingsRequired,
    );
  }
}

class NotificationPermissionApplyResult {
  const NotificationPermissionApplyResult({
    required this.choice,
    required this.osBlocked,
    required this.openedSystemSettings,
    required this.requestFailed,
  });

  final NotificationAccessChoice choice;
  final bool osBlocked;
  final bool openedSystemSettings;
  final bool requestFailed;
}

class NotificationPermissionPolicyNotifier
    extends StateNotifier<NotificationPermissionPolicyState> {
  NotificationPermissionPolicyNotifier({
    required this._dbHelper,
    required this._notifications,
    required this._permissionService,
    required this._systemSettings,
    this._onRetryReminders,
  }) : super(const NotificationPermissionPolicyState()) {
    ready = _load();
  }

  final DatabaseHelper _dbHelper;
  final NotificationService _notifications;
  final NotificationPermissionService _permissionService;
  final SystemNotificationSettings _systemSettings;
  final Future<void> Function()? _onRetryReminders;

  late final Future<void> ready;
  int _writeRevision = 0;

  static NotificationAccessChoice _parseStoredMode(String? raw) => switch (raw) {
    'always' => NotificationAccessChoice.always,
    'whileUsing' => NotificationAccessChoice.whileUsing,
    _ => NotificationAccessChoice.unset,
  };

  static String? _serializeMode(NotificationAccessChoice choice) =>
      switch (choice) {
        NotificationAccessChoice.always => 'always',
        NotificationAccessChoice.whileUsing => 'whileUsing',
        NotificationAccessChoice.allowOnce ||
        NotificationAccessChoice.unset => null,
      };

  static NotificationDeliveryScope _deliveryScopeFor(
    NotificationAccessChoice choice,
  ) => choice == NotificationAccessChoice.whileUsing
      ? NotificationDeliveryScope.whileUsing
      : NotificationDeliveryScope.always;

  Future<void> _load() async {
    var choice = NotificationAccessChoice.unset;
    final syncSaved = _dbHelper.tryReadNotificationPolicySync();
    if (syncSaved != null) {
      choice = _parseStoredMode(syncSaved.mode);
    } else {
      try {
        final raw = await _dbHelper.withDeviceWindowPreferences(
          (store) => store.readNotificationPolicy(),
        );
        choice = _parseStoredMode(raw);
      } catch (_) {
        choice = NotificationAccessChoice.unset;
      }
    }
    if (!mounted) return;
    if (_writeRevision == 0) {
      await _applyDeliveryScopeBestEffort(_deliveryScopeFor(choice));
      if (!mounted) return;
      state = state.copyWith(loaded: true, choice: choice);
    } else {
      state = state.copyWith(loaded: true);
    }
    await refreshOsStatus();
  }

  Future<void> _applyDeliveryScopeBestEffort(
    NotificationDeliveryScope scope,
  ) async {
    try {
      await _notifications.setDeliveryScope(scope);
    } catch (_) {
      // Maintenance pauses or uninitialized test plugins must not crash startup.
    }
  }

  Future<void> refreshOsStatus() async {
    try {
      final snapshot = await _permissionService.refresh();
      final winToast = await _systemSettings.readWindowsToastEnabled();
      if (!mounted) return;
      final next = state.copyWith(
        osSnapshot: snapshot,
        windowsToastEnabled: winToast,
        clearWindowsToast: winToast == null,
      );
      state = next.copyWith(
        osSettingsRequired: next.isOsBlocked && state.osSettingsRequired,
      );
    } catch (_) {}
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
    final opened = await _systemSettings.openSystemNotificationSettings();
    return opened;
  }

  Future<NotificationPermissionApplyResult> selectChoice(
    NotificationAccessChoice choice, {
    bool openSettingsIfBlocked = true,
  }) async {
    if (state.busy) {
      return NotificationPermissionApplyResult(
        choice: state.choice,
        osBlocked: state.isOsBlocked,
        openedSystemSettings: false,
        requestFailed: false,
      );
    }
    final rev = ++_writeRevision;
    state = state.copyWith(
      busy: true,
      choice: choice,
      loaded: true,
      dismissedThisSession: false,
    );

    // 1. Persist durable device preference (`allowOnce` intentionally writes
    //    `null` so the next launch asks again).
    final serialized = _serializeMode(choice);
    if (!_dbHelper.tryWriteNotificationPolicySync(serialized)) {
      try {
        await _dbHelper.withDeviceWindowPreferences((store) async {
          if (rev == _writeRevision) {
            await store.writeNotificationPolicy(serialized);
          }
        });
      } catch (_) {
        // Keep the in-memory selection usable even if the local sidecar cannot write.
      }
    }

    // 2. Apply runtime delivery scope (foreground-only vs background/tray).
    await _applyDeliveryScopeBestEffort(_deliveryScopeFor(choice));

    // 3. Configure / verify OS notification permission when requesting delivery.
    NotificationPermissionSnapshot? snapshot = state.osSnapshot;
    bool? winToast = state.windowsToastEnabled;
    var requestFailed = false;
    var openedSettings = false;

    if (choice == NotificationAccessChoice.always ||
        choice == NotificationAccessChoice.allowOnce) {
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

      final osStillBlocked =
          (snapshot?.canRequestNotifications == true &&
              snapshot?.authorization.status ==
                  NotificationPermissionStatus.notEnabled) ||
          winToast == false;

      if (osStillBlocked &&
          openSettingsIfBlocked &&
          _systemSettings.canOpenSystemSettings) {
        openedSettings = await _systemSettings.openSystemNotificationSettings();
      }

      if (!osStillBlocked &&
          (snapshot?.canRequestNotifications == true) &&
          _onRetryReminders != null) {
        try {
          await _onRetryReminders();
        } catch (_) {}
      }

      if (mounted) {
        state = state.copyWith(
          busy: false,
          choice: choice,
          osSnapshot: snapshot,
          windowsToastEnabled: winToast,
          clearWindowsToast: winToast == null,
          osSettingsRequired: osStillBlocked,
          dismissedThisSession: false,
        );
      }

      return NotificationPermissionApplyResult(
        choice: choice,
        osBlocked: osStillBlocked,
        openedSystemSettings: openedSettings,
        requestFailed: requestFailed,
      );
    }

    if (mounted) {
      state = state.copyWith(
        busy: false,
        choice: choice,
        osSettingsRequired: false,
        dismissedThisSession: false,
      );
    }

    return NotificationPermissionApplyResult(
      choice: choice,
      osBlocked: false,
      openedSystemSettings: false,
      requestFailed: false,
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
      final db = ref.watch(databaseHelperProvider);
      final notifications = ref.watch(notificationServiceProvider);
      final permissions = ref.watch(notificationPermissionServiceProvider);
      final systemSettings = ref.watch(systemNotificationSettingsProvider);
      final usesNative = _usesNativeNotificationsSafe(notifications);
      return NotificationPermissionPolicyNotifier(
        dbHelper: db,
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
