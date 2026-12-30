part of 'notification_service.dart';

/// Delivery scope, focus-mode suppression, and notification locale registration
/// for [NotificationService].
mixin _NotificationPolicy on _NotificationServiceBase {
  /// 沉浸备战专注模式开关（开启后底层静音拦截 Q3 和 Q4 通知）
  bool get isImmersiveModeActive => _isImmersiveModeActive;
  set isImmersiveModeActive(bool value) {
    if (_isImmersiveModeActive == value) return;
    _isImmersiveModeActive = value;
    unawaited(reconcileNotificationPolicy());
  }

  NotificationDeliveryScope get deliveryScope => _deliveryScope;
  bool get isAppActive => _isAppActive;

  void setAppActive(bool active) {
    _isAppActive = active;
  }

  bool get _allowsBackgroundNativeScheduling =>
      _deliveryScope == NotificationDeliveryScope.always;

  Future<({int attempted, int failed})> setDeliveryScope(
    NotificationDeliveryScope scope,
  ) async {
    if (_deliveryScope == scope) return (attempted: 0, failed: 0);
    _deliveryScope = scope;
    if (_maintenance || !usesNativeNotifications) {
      return (attempted: 0, failed: 0);
    }
    var attempted = 0, failed = 0;
    await _track(() async {
      final tasks = _scheduledReminders.values
          .where((r) => r.triggerTime?.isAfter(_now()) ?? false)
          .toList();
      if (nativePendingLimit != null) {
        if (_maintenance) return;
        attempted = tasks.length;
        _windowMutation++;
        try {
          await init();
          if (!_initialized) {
            throw StateError('Native notification initialization failed.');
          }
          await _reconcileNativeWindow(strict: true);
        } catch (_) {
          failed = attempted;
        }
        return;
      }
      for (
        var offset = 0;
        offset < tasks.length;
        offset += NotificationService.reconciliationBatchSize
      ) {
        if (_maintenance) break;
        await Future.wait(
          tasks
              .skip(offset)
              .take(NotificationService.reconciliationBatchSize)
              .map((task) async {
                if (!identical(_scheduledReminders[task.id], task)) return;
                attempted++;
                try {
                  if (_allowsBackgroundNativeScheduling) {
                    await _scheduleReminder(task, strict: true);
                  } else {
                    await _cancelNative(task.id, strict: true);
                  }
                } catch (_) {
                  failed++;
                }
              }),
        );
      }
    });
    return (attempted: attempted, failed: failed);
  }

  bool isSuppressed(Reminder reminder) {
    final profile = ContextTriggerService().currentProfile;
    return reminder.quadrantLevel >= 3 &&
        (isImmersiveModeActive ||
            profile == ContextProfile.office ||
            profile == ContextProfile.deepWork);
  }

  /// Reconcile future native requests when the session's focus policy changes.
  /// Timers remain active so suppressed due tasks can be recorded by the app.
  Future<void> reconcileNotificationPolicy() async {
    if (_maintenance) return;
    await _reconcileFocusPolicy();
  }

  /// Session policy changes immediately. Native application is awaited and its
  /// failures remain visible to the caller and the durable retry journal.
  Future<({int attempted, int failed})> applyFocusMode(bool enabled) {
    if (_maintenance) throw StateError('Notifications are paused.');
    _isImmersiveModeActive = enabled;
    return _reconcileFocusPolicy();
  }

  Future<({int attempted, int failed})> _reconcileFocusPolicy() async {
    var attempted = 0, failed = 0;
    await _track(() async {
      final tasks = _scheduledReminders.values
          .where((r) => r.quadrantLevel >= 3 && r.triggerTime!.isAfter(_now()))
          .toList();
      if (tasks.isEmpty) return;
      // Desktop toast delivery evaluates focus suppression dynamically at fire
      // time, so toggling focus needs no timer cancel/re-arm pass.
      if (!usesNativeNotifications) {
        return;
      }
      if (nativePendingLimit != null) {
        if (_maintenance) return;
        attempted = tasks.length;
        _windowMutation++;
        try {
          await init();
          if (!_initialized) {
            throw StateError('Native notification initialization failed.');
          }
          await _reconcileNativeWindow(strict: true);
        } catch (_) {
          failed = attempted;
        }
        return;
      }
      for (
        var offset = 0;
        offset < tasks.length;
        offset += NotificationService.reconciliationBatchSize
      ) {
        if (_maintenance) break;
        await Future.wait(
          tasks
              .skip(offset)
              .take(NotificationService.reconciliationBatchSize)
              .map((task) async {
                // An edit/delete while an earlier batch waits must not resurrect it.
                if (!identical(_scheduledReminders[task.id], task)) return;
                attempted++;
                try {
                  await _scheduleReminder(task, strict: true);
                } catch (_) {
                  failed++;
                }
              }),
        );
      }
    });
    return (attempted: attempted, failed: failed);
  }

  String get _categoryLanguage =>
      _registeredNotificationLanguage ?? _notificationLanguage;

  /// Seeds the initial notification language before first [init] so cold start
  /// initializes native categories once in the user's persisted locale.
  void seedInitialLanguage(String language) {
    if (_initialized || _initialization != null) return;
    if (const {'zh', 'en', 'ja'}.contains(language)) {
      _notificationLanguage = language;
    }
  }

  /// Re-register Darwin labels and pass saved occurrences through the existing
  /// scheduling/journal path so pending requests use the new interface language.
  Future<void> setNotificationLanguage(String language) {
    final normalized = const {'zh', 'en', 'ja'}.contains(language)
        ? language
        : 'en';
    final operation = _languageTail.then(
      (_) => _track(() async {
        if (_maintenance) return;
        if (_notificationLanguage == normalized &&
            !_languageNeedsReconcile &&
            _registeredNotificationLanguage == normalized) {
          return;
        }
        _notificationLanguage = normalized;
        _languageNeedsReconcile = true;
        await init();
        if (_maintenance) return;
        if (!_initialized) {
          throw StateError('Notification initialization failed.');
        }
        // Desktop toast delivery reads `_notificationLanguage` dynamically when
        // firing, so changing language needs no timer cancel/re-arm pass.
        if (!usesNativeNotifications) {
          _registeredNotificationLanguage = normalized;
          _languageNeedsReconcile = false;
          return;
        }
        // Another caller may have started initialization with the old language.
        // Its completion is a barrier, not proof that our categories registered.
        if (_registeredNotificationLanguage != normalized) {
          await _initialize(rethrowFailures: true);
        }
        _windowMutation++;
        if (nativePendingLimit != null) {
          await _reconcileNativeWindow(strict: true);
        } else {
          final tasks = _scheduledReminders.values.toList();
          for (final task in tasks) {
            if (_maintenance) return;
            if (identical(_scheduledReminders[task.id], task)) {
              await scheduleReminderStrict(task);
            }
          }
        }
        _languageNeedsReconcile = false;
      }),
    );
    _languageTail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }
}
