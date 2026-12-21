part of 'home_screen.dart';

/// Foreground due-reminder polling, notice snapshot caching, occurrence action
/// dispatching, and profile/Wi-Fi context trigger evaluation.
extension _HomeScreenNotices on _HomeScreenState {
  static String _profileLocalizationKey(ContextProfile profile) =>
      switch (profile) {
        ContextProfile.general => 'profileGeneral',
        ContextProfile.office => 'profileOffice',
        ContextProfile.deepWork => 'profileDeepWork',
        ContextProfile.home => 'profileHome',
        ContextProfile.commute => 'profileCommute',
      };

  void _checkDueReminders() {
    if (!mounted || !_runtimeActive) return;
    final database = ref.read(databaseHelperProvider);
    final DataGeneration generation;
    try {
      generation = database.captureGeneration();
    } on DatabaseAccessException {
      return;
    }
    final reminders = ref.read(remindersProvider);
    final now = DateTime.now();

    final cutoff = now.subtract(const Duration(minutes: 15));
    final activePromptKeys = _promptedReminderIds.isEmpty ? null : <String>{};
    for (final r in reminders) {
      if (r.canNotify &&
          r.triggerTime != null &&
          r.noticeAcknowledgedAt == null) {
        // Reminders already overdue before app launch are aggregated into "missed reminders"
        // without firing noisy individual toasts on startup.
        if (r.triggerTime!.isBefore(_launchTime)) {
          continue;
        }
        // If due and within the last 15 minutes and not yet prompted
        if (r.triggerTime!.isBefore(now) && r.triggerTime!.isAfter(cutoff)) {
          final key = reminderOccurrenceKey(r);
          activePromptKeys?.add(key);
          if (!_promptedReminderIds.contains(key)) {
            _promptedReminderIds.add(key);
            unawaited(
              database
                  .runOperation(generation, () async {
                    await ref
                        .read(notificationServiceProvider)
                        .fireReminderNow(r);
                  })
                  .catchError((Object _) {}),
            );
          }
        }
      }
    }
    if (activePromptKeys != null) {
      _promptedReminderIds.retainAll(activePromptKeys);
    }

    // 情境感知触发器检测：先检查当前场景模式触发器，再按需嗅探未暂停且本轮未触发的 Wi-Fi 触发器
    _evaluateProfileContextTriggers(reminders);
    if (_contextTriggers.hasPendingWifiTrigger(reminders)) {
      final wifiToastTemplate = AppLocalizations.of(
        context,
      ).get('contextWifiConnectedToast');
      _contextTriggers
          .detectCurrentWifiSsid()
          .then((ssid) {
            if (ssid != null &&
                mounted &&
                _runtimeActive &&
                database.isCurrent(generation)) {
              // Re-read current reminders after async SSID probe so completed
              // or deleted tasks never trigger a stale toast.
              final latestReminders = ref.read(remindersProvider);
              final matched = _contextTriggers.evaluateContextTriggers(
                latestReminders,
                ssid: ssid,
              );
              final title = wifiToastTemplate.replaceAll('{ssid}', ssid);
              for (final m in matched) {
                final prompt = ContextTriggerRule.tryParse(
                  m.contextTrigger,
                )?.prompt?.trim();
                final body = (prompt != null && prompt.isNotEmpty)
                    ? '${m.taskTitle} — $prompt'
                    : m.taskTitle;
                if (mounted && _runtimeActive) {
                  InlineFeedback.of(context).showSnackBar(
                    SnackBar(content: Text('$title: $body')),
                    tone: FeedbackTone.info,
                    dismissAfter: const Duration(seconds: 5),
                  );
                }
                unawaited(
                  database
                      .runOperation(generation, () async {
                        await ref
                            .read(notificationServiceProvider)
                            .showWindowsToast(title, body);
                      })
                      .catchError((Object _) {}),
                );
              }
            }
          })
          .catchError((Object _) {});
    }

    // 动态跃迁周期扫描：仅当存在满足 24h 阈值的 Q2 事项时才发起写入扫描
    if (_HomeScreenState._needsDynamicUrgencyPromotion(reminders, now)) {
      ref
          .read(remindersProvider.notifier)
          .scanAndApplyDynamicUrgency()
          .then((result) {
            if (mounted && _runtimeActive && result.nativeSyncFailures > 0) {
              InlineFeedback.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(
                      context,
                    ).get('reminderNativeSyncFailed'),
                  ),
                ),
              );
            }
          })
          .catchError((Object _) {
            // The next heartbeat can retry. Failed persistence must not become an
            // unhandled asynchronous error or interrupt foreground due notices.
          });
    }
  }

  void _queueDueReminder(Reminder reminder) {
    if (!mounted || !_runtimeActive) return;
    final key = reminderOccurrenceKey(reminder);
    final current = ref.read(remindersByIdProvider)[reminder.id];
    if (current == null ||
        current.isCompleted ||
        current.noticeAcknowledgedAt != null ||
        reminderOccurrenceKey(current) != key) {
      return;
    }
    _promptedReminderIds.add(key);
    if (_dueNoticeKeys.add(key)) {
      _dueNoticesVersion++;
      _noticeClock.value = DateTime.now();
    }
  }

  List<Reminder> _visibleNotices(List<Reminder> reminders, DateTime now) {
    final activeKeys = _dueNoticeKeys.isEmpty ? null : <String>{};
    final visible = <Reminder>[];
    for (final r in reminders) {
      if (!r.canNotify ||
          r.triggerTime == null ||
          _notifications.isSuppressed(r)) {
        continue;
      }
      final key = reminderOccurrenceKey(r);
      final upcoming = r.triggerTime!.isAfter(now);
      if (r.noticeAcknowledgedAt != null ||
          (upcoming && r.upcomingDismissedAt != null)) {
        continue;
      }
      activeKeys?.add(key);
      final show = upcoming
          ? r.triggerTime!.difference(now) <= const Duration(minutes: 5)
          : _dueNoticeKeys.contains(key) ||
                now.difference(r.triggerTime!) <= const Duration(minutes: 15);
      if (show) visible.add(r);
    }
    if (activeKeys != null) {
      _dueNoticeKeys.retainAll(activeKeys);
    }
    visible.sort((a, b) => a.triggerTime!.compareTo(b.triggerTime!));
    return visible;
  }

  ({List<Reminder> visible, List<Reminder> missed, DateTime now})
  _noticeSnapshot(List<Reminder> reminders, DateTime tick) {
    final previous = _cachedNoticeSnapshot;
    if (identical(_cachedNoticeReminders, reminders) &&
        _cachedNoticeTick == tick &&
        _cachedNoticeDueVersion == _dueNoticesVersion &&
        previous != null) {
      return previous;
    }
    final now = DateTime.now();
    final computedVisible = _visibleNotices(reminders, now);
    final computedMissed = selectMissedReminders(
      reminders,
      now,
      visibleNoticeOccurrences: computedVisible.map(reminderOccurrenceKey),
    );
    // Preserve previous List instances when membership is unchanged so
    // downstream identical() caches in TaskWorkspaceOverview stay warm.
    final visible =
        previous != null && listEquals(previous.visible, computedVisible)
        ? previous.visible
        : computedVisible;
    final missed =
        previous != null && listEquals(previous.missed, computedMissed)
        ? previous.missed
        : computedMissed;
    _cachedNoticeReminders = reminders;
    _cachedNoticeTick = tick;
    _cachedNoticeDueVersion = _dueNoticesVersion;
    return _cachedNoticeSnapshot = (visible: visible, missed: missed, now: now);
  }

  void _openMissedFilter() {
    _updateState(() => _workspaceView = 'missed');
  }

  void _switchWorkspaceView(String view) {
    _updateState(() => _workspaceView = view);
    unawaited(
      ref
          .read(workspaceDraftsProvider.notifier)
          .put('homeView', view)
          .catchError((Object _) {}),
    );
  }

  Widget _buildWorkspaceOverview(List<Reminder> reminders) {
    List<Reminder>? previousMissed;
    TaskWorkspaceOverview? overview;
    return ValueListenableBuilder<DateTime>(
      valueListenable: _noticeClock,
      builder: (context, tick, _) {
        final missed = _noticeSnapshot(reminders, tick).missed;
        // Keep the board intact on idle heartbeats; rebuild only when this
        // clock actually changes missed-list membership. Task edits rebuild
        // Home and create a fresh builder with the current task data.
        if (overview == null || !listEquals(previousMissed, missed)) {
          previousMissed = missed;
          overview = TaskWorkspaceOverview(
            reminders: reminders,
            missedReminders: missed,
            activeView: _workspaceView,
            onViewChanged: (view) => _workspaceView = view,
            onPlayMedia: _playMedia,
            onOpenLearning: () => _selectTool(_WorkspaceTool.learning),
            onTagTap: (tag) => _openSearchWithQuery('#$tag'),
            onProjectTap: (proj) => _openSearchWithQuery('@$proj'),
          );
        }
        return overview!;
      },
    );
  }

  Future<void> _acknowledgeAllMissed(List<Reminder> missed) async {
    if (missed.isEmpty || !_runtimeActive || _acknowledgingMissed.value) return;
    _acknowledgingMissed.value = true;
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    try {
      final results = await ref
          .read(remindersProvider.notifier)
          .acknowledgeOccurrences(missed, now: now);
      if (mounted && _runtimeActive) {
        if (_workspaceView == 'missed') {
          _updateState(() => _workspaceView = 'today');
        }
        if (results.any((r) => r.nativeSyncFailed)) {
          InlineFeedback.of(context).showSnackBar(
            SnackBar(
              content: Text(l10n.get('reminderNativeSyncFailed')),
              action: notificationRepairAction(context),
            ),
            tone: FeedbackTone.warning,
          );
        }
      }
    } catch (_) {
      if (mounted && _runtimeActive) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      _acknowledgingMissed.value = false;
    }
  }

  Future<void> _dismissNotice(Reminder reminder, {bool? upcoming}) async {
    final now = DateTime.now();
    final isUpcoming = upcoming ?? (reminder.triggerTime?.isAfter(now) ?? false);
    await _performNoticeAction(
      reminder,
      () => ref
          .read(remindersProvider.notifier)
          .acknowledgeOccurrence(
            reminder,
            phase: isUpcoming
                ? ReminderNoticePhase.upcoming
                : ReminderNoticePhase.due,
            now: now,
          ),
      kind: _NoticeActionKind.dismiss,
    );
  }

  Future<void> _actOnNotice(Reminder reminder, {required bool snooze}) async {
    await _performNoticeAction(
      reminder,
      () => snooze
          ? ref.read(remindersProvider.notifier).snoozeOccurrence(reminder)
          : ref.read(remindersProvider.notifier).completeOccurrence(reminder),
      kind: snooze ? _NoticeActionKind.snooze : _NoticeActionKind.complete,
    );
  }

  Future<void> _performNoticeAction(
    Reminder reminder,
    Future<ReminderActionResult> Function() action, {
    required _NoticeActionKind kind,
  }) async {
    if (!_runtimeActive || _noticeOperations.value.contains(reminder.id)) return;
    _noticeOperations.value = {..._noticeOperations.value, reminder.id};
    final l10n = AppLocalizations.of(context);
    try {
      final result = await action();
      if (!mounted || !_runtimeActive) return;
      if (result.disposition == ReminderActionDisposition.stale) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderOccurrenceChanged'))),
          tone: FeedbackTone.warning,
        );
        return;
      }
      if (_dueNoticeKeys.remove(reminderOccurrenceKey(reminder))) {
        _dueNoticesVersion++;
        _noticeClock.value = DateTime.now();
      }
      String? message;
      FeedbackTone tone = FeedbackTone.info;
      SnackBarAction? snackAction;
      final saved = result.reminder;
      if (result.nativeSyncFailed) {
        message = l10n.get('reminderNativeSyncFailed');
        tone = FeedbackTone.warning;
        snackAction = notificationRepairAction(context);
      } else {
        switch (kind) {
          case _NoticeActionKind.dismiss:
          case _NoticeActionKind.complete:
            break;
          case _NoticeActionKind.snooze:
            message =
                '${l10n.get('reminderDelayedTo')} ${saved?.triggerTime == null ? '' : formatLocalDateTime(saved!.triggerTime!)}';
            tone = FeedbackTone.success;
          case _NoticeActionKind.skip:
            message =
                saved != null && !saved.isCompleted && saved.triggerTime != null
                ? '${planningText(context, 'skipped')} · ${formatLocalDateTime(saved.triggerTime!)}'
                : planningText(context, 'skipped');
            tone = FeedbackTone.info;
        }
      }
      if (message != null) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(message), action: snackAction),
          tone: tone,
          dismissAfter:
              tone == FeedbackTone.warning || tone == FeedbackTone.error
              ? null
              : const Duration(seconds: 5),
        );
      }
    } catch (_) {
      if (mounted && _runtimeActive) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      final updated = Set<String>.of(_noticeOperations.value)
        ..remove(reminder.id);
      _noticeOperations.value = updated;
    }
  }

  Future<void> _clearAllNotices() async {
    if (!_runtimeActive || _noticeOperations.value.isNotEmpty) return;
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final visible = _visibleNotices(ref.read(remindersProvider), now);
    if (visible.isEmpty) {
      ref.read(homeControllerProvider.notifier).clearError();
      if (_contextDigest.isNotEmpty) {
        _updateState(() => _contextDigest = []);
      }
      InlineFeedback.of(context).hideCurrentSnackBar();
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(l10n.get('noticesCleared'))),
        tone: FeedbackTone.success,
        dismissAfter: const Duration(seconds: 5),
      );
      return;
    }
    final ids = visible.map((r) => r.id).toSet();
    _noticeOperations.value = {..._noticeOperations.value, ...ids};
    try {
      final results = await ref
          .read(remindersProvider.notifier)
          .acknowledgeOccurrences(visible, now: now);
      if (!mounted || !_runtimeActive) return;
      ref.read(homeControllerProvider.notifier).clearError();
      for (final reminder in visible) {
        _dueNoticeKeys.remove(reminderOccurrenceKey(reminder));
      }
      _dueNoticesVersion++;
      _noticeClock.value = DateTime.now();
      if (_contextDigest.isNotEmpty) {
        _updateState(() => _contextDigest = []);
      }
      final nativeFailed = results.any((r) => r.nativeSyncFailed);
      final stale = results.any(
        (r) => r.disposition == ReminderActionDisposition.stale,
      );
      final message = nativeFailed
          ? 'reminderNativeSyncFailed'
          : stale
          ? 'reminderOccurrenceChanged'
          : 'noticesCleared';
      InlineFeedback.of(context).hideCurrentSnackBar();
      InlineFeedback.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.get(message)),
          action: nativeFailed ? notificationRepairAction(context) : null,
        ),
        tone: nativeFailed || stale
            ? FeedbackTone.warning
            : FeedbackTone.success,
        dismissAfter: nativeFailed || stale ? null : const Duration(seconds: 5),
      );
    } catch (_) {
      if (mounted && _runtimeActive) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      final updated = Set<String>.of(_noticeOperations.value)..removeAll(ids);
      _noticeOperations.value = updated;
    }
  }

  void _evaluateProfileContextTriggers([List<Reminder>? source]) {
    if (!mounted || !_runtimeActive) return;
    final List<Reminder> reminders = source ?? ref.read(remindersProvider);
    if (!_contextTriggers.hasPendingProfileTrigger(reminders)) return;
    final database = ref.read(databaseHelperProvider);
    final DataGeneration generation;
    try {
      generation = database.captureGeneration();
    } on DatabaseAccessException {
      return;
    }
    final matched = _contextTriggers.evaluateContextTriggers(reminders);
    if (matched.isEmpty || !mounted || !_runtimeActive) return;
    final l10n = AppLocalizations.of(context);
    final profileLabel = l10n.get(
      _profileLocalizationKey(_contextTriggers.currentProfile),
    );
    final title = '${l10n.get('contextTriggerTitle')} · $profileLabel';
    for (final m in matched) {
      final prompt = ContextTriggerRule.tryParse(
        m.contextTrigger,
      )?.prompt?.trim();
      final body = (prompt != null && prompt.isNotEmpty)
          ? '${m.taskTitle} — $prompt'
          : m.taskTitle;
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text('$title: $body')),
        tone: FeedbackTone.info,
        dismissAfter: const Duration(seconds: 5),
      );
      unawaited(
        database
            .runOperation(generation, () async {
              await ref
                  .read(notificationServiceProvider)
                  .showWindowsToast(title, body);
            })
            .catchError((Object _) {}),
      );
    }
  }
}
