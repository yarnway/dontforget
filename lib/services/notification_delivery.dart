part of 'notification_service.dart';

/// Native scheduling, bounded window reconciliation, in-process timers,
/// cancellation, immediate firing, and Windows toast delivery for
/// [NotificationService].
mixin _NotificationDelivery on _NotificationServiceBase, _NotificationPolicy {
  Future<void> scheduleReminder(Reminder reminder) {
    if (_maintenance) {
      return Future.error(
        StateError('Notifications are paused for maintenance.'),
      );
    }
    return _track(() => _scheduleReminder(reminder));
  }

  /// Interactive persistence already succeeded. Let the caller report a native
  /// failure separately instead of treating the saved task as a failed write.
  @override
  Future<void> scheduleReminderStrict(Reminder reminder) {
    if (_maintenance) {
      return Future.error(
        StateError('Notifications are paused for maintenance.'),
      );
    }
    return _track(() => _scheduleReminder(reminder, strict: true));
  }

  @override
  Future<void> _scheduleReminder(
    Reminder reminder, {
    bool strict = false,
  }) async {
    if (usesNativeNotifications && nativePendingLimit != null) {
      return _scheduleWithinWindow(reminder, strict: strict);
    }
    // Invalidate older schedules immediately, before cancellation or permission
    // requests yield. Native mutations for one task must also finish in order.
    final revision = ++_nextRevision;
    _revisions[reminder.id] = revision;
    _scheduledReminders.remove(reminder.id);
    if (reminder.canNotify && reminder.noticeAcknowledgedAt == null) {
      _scheduledReminders[reminder.id] = reminder;
    }
    _activeTimers.remove(reminder.id)?.cancel();
    await _cancelNative(reminder.id, strict: strict);

    if (_revisions[reminder.id] != revision ||
        reminder.triggerTime == null ||
        !reminder.canNotify ||
        reminder.noticeAcknowledgedAt != null) {
      return;
    }

    // Initialize lazily when a reminder is actually requested. Concurrent
    // schedules share one permission/initialization request.
    await init();
    if (_revisions[reminder.id] != revision) return;
    if (!_initialized && (strict || _strictFailures)) {
      throw StateError('Native notification initialization failed.');
    }
    final epoch = await _readDatasetEpoch();
    if (_revisions[reminder.id] != revision) return;
    _datasetEpoch = epoch;

    final now = _now();
    final difference = reminder.triggerTime!.difference(now);

    // If already overdue
    if (difference.isNegative) {
      if (_maintenance) return;
      _scheduledReminders.remove(reminder.id);
      // If it passed within the last 30 seconds, fire it immediately
      if (difference.inSeconds > -30) {
        unawaited(
          fireReminderNow(reminder).catchError((Object e) {
            debugPrint('Immediate reminder delivery failed: $e');
          }),
        );
      }
      return;
    }

    // In-process timer for all platforms (vital on Windows)
    if (!_maintenance) _armTimer(reminder, revision);

    // Native mobile/Darwin scheduling if supported and allowed by device scope
    if (usesNativeNotifications &&
        _allowsBackgroundNativeScheduling &&
        !isSuppressed(reminder)) {
      try {
        await _submitNativeReminder(reminder, revision, epoch);
      } catch (e) {
        if (strict || _strictFailures) rethrow;
        debugPrint('Mobile zonedSchedule error: $e');
      }
    }
  }

  Future<void> _submitNativeReminder(
    Reminder reminder,
    int revision,
    String epoch,
  ) async {
    String channelId;
    String channelName;
    String channelDescription;
    Priority priority;
    Importance importance;
    bool enableVibration = false;
    bool playSound = false;
    // Independent dated occurrences can be skipped without legacy recurrence.
    final hasSkipAction = reminder.canSkipOccurrence;

    if (reminder.quadrantLevel == 1) {
      channelId = 'q1_channel';
      channelName = 'Urgent & Important';
      channelDescription = 'High priority alerts with sound and vibration';
      priority = Priority.high;
      importance = Importance.max;
      enableVibration = true;
      playSound = true;
    } else if (reminder.quadrantLevel == 2) {
      channelId = 'q2_channel';
      channelName = 'Important';
      channelDescription = 'Standard priority alerts';
      priority = Priority.defaultPriority;
      importance = Importance.defaultImportance;
      enableVibration = true;
      playSound = true;
    } else {
      channelId = 'q34_channel';
      channelName = 'General Reminders';
      channelDescription = 'Low priority silent alerts';
      priority = Priority.low;
      importance = Importance.low;
      enableVibration = false;
      playSound = false;
    }

    final androidPlatformChannelSpecifics = AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: importance,
      priority: priority,
      enableVibration: enableVibration,
      playSound: playSound,
      fullScreenIntent: reminder.quadrantLevel == 1,
      actions: NotificationActionPresentation.android(
        hasSkipAction,
        _notificationLanguage,
      ),
    );

    final platformChannelSpecifics = NotificationDetails(
      android: androidPlatformChannelSpecifics,
      iOS: DarwinNotificationDetails(
        categoryIdentifier: NotificationActionPresentation.category(
          'ios',
          hasSkipAction,
          _categoryLanguage,
        ),
        presentSound: playSound,
        presentAlert: true,
        presentBadge: true,
        interruptionLevel: reminder.quadrantLevel == 1
            ? InterruptionLevel.timeSensitive
            : InterruptionLevel.active,
      ),
      macOS: DarwinNotificationDetails(
        categoryIdentifier: NotificationActionPresentation.category(
          'macos',
          hasSkipAction,
          _categoryLanguage,
        ),
        presentSound: playSound,
        presentAlert: true,
        presentBadge: true,
      ),
    );

    await _enqueueNative(reminder.id, () async {
      if (_revisions[reminder.id] != revision || isSuppressed(reminder)) {
        return;
      }
      await _journalNative(reminder.id, (nativeId) {
        final payload = NotificationPayload.forReminder(
          reminder,
          datasetEpoch: epoch,
        ).encode();
        final mac = macScheduler;
        if (mac != null) {
          return mac.schedule(
            nativeId: nativeId,
            title: reminder.taskTitle,
            body: reminder.notificationSummary ?? 'You have a scheduled task',
            trigger: reminder.triggerTime!,
            playSound: playSound,
            payload: payload,
            categoryIdentifier: NotificationActionPresentation.category(
              'macos',
              hasSkipAction,
              _categoryLanguage,
            ),
          );
        }
        return flutterLocalNotificationsPlugin.zonedSchedule(
          nativeId,
          reminder.taskTitle,
          reminder.notificationSummary ?? 'You have a scheduled task',
          tz.TZDateTime.from(reminder.triggerTime!, tz.UTC),
          platformChannelSpecifics,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: payload,
        );
      }, schedule: reminder);
    });
  }

  Future<void> _scheduleWithinWindow(
    Reminder reminder, {
    required bool strict,
  }) async {
    _windowMutation++;
    final revision = ++_nextRevision;
    _revisions[reminder.id] = revision;
    _activeTimers.remove(reminder.id)?.cancel();
    _scheduledReminders.remove(reminder.id);
    if (reminder.canNotify &&
        reminder.noticeAcknowledgedAt == null &&
        reminder.triggerTime!.isAfter(_now())) {
      _scheduledReminders[reminder.id] = reminder;
    }
    await init();
    if (!_initialized) {
      if (strict || _strictFailures) {
        throw StateError('Native notification initialization failed.');
      }
      return;
    }
    if (_revisions[reminder.id] == revision &&
        identical(_scheduledReminders[reminder.id], reminder) &&
        !_maintenance) {
      _armTimer(reminder, revision);
    }
    await _reconcileNativeWindow(strict: strict);
  }

  bool get _isPausedForMaintenance => _maintenance && !_strictFailures;

  String _nativeSignature(Reminder task) => jsonEncode([
    _categoryLanguage,
    task.isRecurring,
    task.canSkipOccurrence,
    task.triggerTime!.toUtc().microsecondsSinceEpoch,
    task.noticeRevision,
    task.taskTitle,
    task.notificationSummary,
    task.quadrantLevel,
  ]);

  /// Serializes capacity changes across different task IDs. A failed cancel
  /// keeps its slot reserved, so a replacement cannot overflow the window.
  @override
  Future<void> _reconcileNativeWindow({required bool strict}) {
    final operation = _windowTail.then((_) async {
      try {
        if (_isPausedForMaintenance) return;
        final epoch = await _readDatasetEpoch();
        if (_isPausedForMaintenance) return;
        if (_nativeWindowEpoch == epoch &&
            _windowMutation == _windowReconciled) {
          return;
        }
        final version = _windowMutation;
        if (_nativeWindowEpoch != epoch) {
          _nativeWindow.clear();
          final database = _database;
          if (database != null) {
            final snapshot = await database.withNotificationJournal(
              (j) => j.read(),
            );
            if (_isPausedForMaintenance) return;
            if (snapshot?.epoch == epoch) {
              for (final entry in snapshot!.entries.values) {
                if (entry.needsCancellation) {
                  _nativeWindow[entry.reminderId] = (
                    trigger: entry.triggerUtcMicros == null
                        ? null
                        : DateTime.fromMicrosecondsSinceEpoch(
                            entry.triggerUtcMicros!,
                            isUtc: true,
                          ),
                    signature: null,
                  );
                }
              }
            }
          }
          _nativeWindowEpoch = epoch;
        }
        final now = _now();
        final selected = _allowsBackgroundNativeScheduling
            ? NotificationWindow.select(
                _scheduledReminders.values,
                now,
                limit: nativePendingLimit,
                isSuppressed: isSuppressed,
              )
            : const <Reminder>[];
        final desired = {for (final task in selected) task.id: task};
        // Cache signatures within this reconciliation pass so each task is
        // serialized once rather than twice across comparison & slot updates.
        final signatures = <String, String>{};
        String signatureOf(Reminder task) =>
            signatures[task.id] ??= _nativeSignature(task);

        if (_nativeWindow.isNotEmpty) {
          for (final id in _nativeWindow.keys.toList()) {
            if (_isPausedForMaintenance) return;
            final previous = _nativeWindow[id];
            if (previous == null) continue;
            final task = desired[id];
            // Past banners remain available unless the task was explicitly edited
            // or cancelled; freeing a delivered slot must not erase that banner.
            if (previous.trigger?.isAfter(now) == false && task == null) {
              _nativeWindow.remove(id);
              continue;
            }
            if (task == null || previous.signature != signatureOf(task)) {
              await _cancelNative(id, strict: true);
              if (_isPausedForMaintenance) return;
              _nativeWindow.remove(id);
            }
          }
        }
        for (final task in selected) {
          if (_isPausedForMaintenance) return;
          if (_nativeWindow.containsKey(task.id) ||
              !identical(_scheduledReminders[task.id], task) ||
              isSuppressed(task)) {
            continue;
          }
          final revision = _revisions[task.id];
          if (revision == null) continue;
          // Reserve before submitting: an uncertain native failure may have
          // created a request, so the next pass must cancel it before retrying.
          _nativeWindow[task.id] = (trigger: task.triggerTime, signature: null);
          await _submitNativeReminder(task, revision, epoch);
          if (_isPausedForMaintenance) return;
          if (identical(_scheduledReminders[task.id], task) &&
              _revisions[task.id] == revision) {
            _nativeWindow[task.id] = (
              trigger: task.triggerTime,
              signature: signatureOf(task),
            );
          }
        }
        if (!_isPausedForMaintenance) {
          _windowReconciled = version;
        }
      } catch (error) {
        if (strict || _strictFailures) rethrow;
        debugPrint('Notification window reconciliation failed: $error');
      }
    });
    _windowTail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  @override
  void _armTimer(Reminder reminder, int revision) {
    final remaining = reminder.triggerTime!.difference(_now());
    _activeTimers[reminder.id] = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () {
        if (!_maintenance && _revisions[reminder.id] == revision) {
          _scheduledReminders.remove(reminder.id);
          unawaited(
            fireReminderNow(reminder).catchError((Object e) {
              debugPrint('Scheduled reminder delivery failed: $e');
            }),
          );
        }
      },
    );
  }

  Future<void> cancelReminder(String id) {
    if (_maintenance) {
      return Future.error(
        StateError('Notifications are paused for maintenance.'),
      );
    }
    return _track(() => _cancelReminder(id));
  }

  Future<void> cancelReminderStrict(String id) {
    if (_maintenance) {
      return Future.error(
        StateError('Notifications are paused for maintenance.'),
      );
    }
    return _track(() => _cancelReminder(id, strict: true));
  }

  Future<void> _cancelReminder(String id, {bool strict = false}) async {
    _windowMutation++;
    _revisions.remove(id);
    _scheduledReminders.remove(id);
    _activeTimers.remove(id)?.cancel();
    try {
      // Ignoring an error at the compatibility API must not release capacity
      // that an uncertain native cancellation may still occupy.
      await _cancelNative(id, strict: strict || nativePendingLimit != null);
    } catch (_) {
      if (strict || _strictFailures) rethrow;
      return;
    }
    _nativeWindow.remove(id);
    if (usesNativeNotifications && nativePendingLimit != null) {
      await _reconcileNativeWindow(strict: strict);
    }
  }

  Future<void> _enqueueNative(String id, Future<void> Function() action) async {
    final previous = _nativeOperations[id] ?? Future<void>.value();
    final next = previous.then((_) => action());
    // Keep the queue usable after a plugin failure; the caller still receives
    // that failure through `next`.
    final settled = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    _nativeOperations[id] = settled;
    try {
      await next;
    } finally {
      if (identical(_nativeOperations[id], settled)) {
        final _ = _nativeOperations.remove(id);
      }
    }
  }

  @override
  Future<void> _cancelNative(String id, {bool strict = false}) async {
    if (usesNativeNotifications) {
      try {
        await _enqueueNative(
          id,
          () => _journalNative(id, flutterLocalNotificationsPlugin.cancel),
        );
      } catch (_) {
        if (strict || _strictFailures) rethrow;
      }
    }
  }

  Future<void> fireReminderNow(Reminder reminder) {
    if (_maintenance) return Future<void>.value();
    return _track(() => _fireReminderNow(reminder));
  }

  Future<void> _fireReminderNow(Reminder reminder) async {
    if (!reminder.isVisible ||
        reminder.details.paused ||
        reminder.isCompleted ||
        reminder.noticeAcknowledgedAt != null) {
      return;
    }
    _activeTimers.remove(reminder.id)?.cancel();
    _scheduledReminders.remove(reminder.id);
    _windowMutation++;

    // 高压场景专注模式：拦截并静音所有“紧急不重要 (Q3)”和“不重要不紧急 (Q4)”的通知
    if (isImmersiveModeActive &&
        (reminder.quadrantLevel == 3 || reminder.quadrantLevel == 4)) {
      ContextTriggerService().recordSuppressed(reminder);
      debugPrint(
        '[沉浸模式拦截] 已静音跳过低优先级提醒: [Q${reminder.quadrantLevel}] ${reminder.taskTitle}',
      );
      if (usesNativeNotifications && nativePendingLimit != null) {
        await _reconcileNativeWindow(strict: false);
      }
      return;
    }

    // 情境感知模式拦截：办公与深度专注情境下静音拦截次要通知并入队待生成事后摘要
    if (ContextTriggerService().shouldInterceptNotification(reminder)) {
      debugPrint(
        '[情境感知拦截] 处于办公/专注情境，拦截并记录次要提醒: [Q${reminder.quadrantLevel}] ${reminder.taskTitle}',
      );
      if (usesNativeNotifications && nativePendingLimit != null) {
        await _reconcileNativeWindow(strict: false);
      }
      return;
    }

    // Notify UI / Stream listeners synchronously before awaiting window
    // reconciliation so heartbeat ticks cannot re-fire the same occurrence.
    _reminderDueController.add(reminder);
    if (usesNativeNotifications && nativePendingLimit != null) {
      await _reconcileNativeWindow(strict: false);
      if (_isPausedForMaintenance) return;
    }

    // Native notifications own the sound policy. Do not add another app sound
    // or steal keyboard focus when an occurrence arrives.
    final canShowWindowsToast =
        _deliveryScope == NotificationDeliveryScope.always ||
        (_deliveryScope == NotificationDeliveryScope.whileUsing &&
            _isAppActive);
    if (canShowWindowsToast &&
        ((!_isTesting && Platform.isWindows) ||
            (_isTesting && windowsToastHandler != null))) {
      // The desktop build has no scheduled OS channel, so the due occurrence is
      // shown from the running app. The body is only sent when it adds context
      // beyond the title; otherwise the single-line template is used.
      final launchUri = Uri(
        scheme: 'dontforget',
        host: 'task',
        pathSegments: [reminder.id],
      ).toString();
      String? completeUri;
      String? snoozeUri;
      if (reminder.canNotify && reminder.noticeAcknowledgedAt == null) {
        final payload = NotificationPayload.forReminder(
          reminder,
          datasetEpoch: await _readDatasetEpoch(),
        ).encode();
        String actionUri(String action, {String? minutes}) => Uri(
          scheme: 'dontforget',
          host: 'action',
          pathSegments: [action],
          queryParameters: {
            'id': reminder.id,
            'payload': payload,
            if (minutes != null) 'minutes': minutes,
          },
        ).toString();
        completeUri = actionUri('complete');
        snoozeUri = actionUri('snooze', minutes: '15');
      }
      final completeTitle = NotificationActionPresentation.title(
        'complete',
        _notificationLanguage,
      );
      final snoozeTitle = NotificationActionPresentation.title(
        'snooze_15',
        _notificationLanguage,
      );
      if (windowsToastHandler != null) {
        await windowsToastHandler!(
          reminder.taskTitle,
          reminder.notificationSummary ?? '',
          playSound: reminder.quadrantLevel <= 2,
          launchUri: launchUri,
          completeActionTitle: completeTitle,
          completeActionUri: completeUri,
          snoozeActionTitle: snoozeTitle,
          snoozeActionUri: snoozeUri,
        );
      } else {
        await showWindowsToast(
          reminder.taskTitle,
          reminder.notificationSummary ?? '',
          playSound: reminder.quadrantLevel <= 2,
          launchUri: launchUri,
          completeActionTitle: completeTitle,
          completeActionUri: completeUri,
          snoozeActionTitle: snoozeTitle,
          snoozeActionUri: snoozeUri,
        );
      }
    }
  }

  Future<void> showWindowsToast(
    String title,
    String body, {
    bool playSound = true,
    String? launchUri,
    String? completeActionTitle,
    String? completeActionUri,
    String? snoozeActionTitle,
    String? snoozeActionUri,
  }) async {
    await WindowsToast.show(
      title: title,
      body: body,
      playSound: playSound,
      launchUri: launchUri,
      completeActionTitle: completeActionTitle,
      completeActionUri: completeActionUri,
      snoozeActionTitle: snoozeActionTitle,
      snoozeActionUri: snoozeActionUri,
    );
  }
}
