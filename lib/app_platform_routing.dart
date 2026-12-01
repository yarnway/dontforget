part of 'app.dart';

/// Platform entry-point routing: notifications, deep-link protocols, iOS Live
/// Activities, shared-text handoff inbox, and macOS menu bar commands.
extension _MyAppPlatformRouting on _MyAppState {
  void _receiveNotificationPayload(String payload) {
    if (!mounted) return;
    try {
      _notificationRoutes.receive(payload);
    } catch (error) {
      // A temporarily unavailable navigator keeps the click queued for the
      // next readiness signal. It must never turn a click into a data write.
      debugPrint('Notification route deferred: $error');
    }
    _scheduleNotificationRoutes();
  }

  Future<void> _initializeSharedTexts() async {
    final epoch = ++_shareEpoch;
    final dataset = _notifications.datasetEpoch;
    if (dataset == null) return;
    final available = await _platformShares.initialize(
      datasetEpoch: dataset,
      onPending: _scheduleSharedTexts,
    );
    if (!mounted || epoch != _shareEpoch || !_nativeCommandsReady) return;
    _sharesAvailable = available;
    _scheduleSharedTexts();
  }

  void _scheduleSharedTexts() {
    if (!_sharesAvailable ||
        !_nativeCommandsReady ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    if (_shareDrain != null) {
      _shareAgain = true;
      return;
    }
    if (_shareFramePending) return;
    _shareFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shareFramePending = false;
      if (mounted && _sharesAvailable && _nativeCommandsReady) {
        unawaited(_drainSharedTexts());
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _drainSharedTexts() async {
    if (_shareDrain != null) {
      _shareAgain = true;
      return;
    }
    final owner = Object();
    _shareDrain = owner;
    _shareAgain = false;
    final epoch = _shareEpoch;
    bool current() => mounted && epoch == _shareEpoch && _nativeCommandsReady;
    try {
      final pending = await _platformShares.pending();
      if (!current() || pending.isEmpty) return;
      final inbox = ref.read(sharedTextInboxProvider);
      for (final item in pending) {
        if (!current()) return;
        final accepted = await inbox.accept(item);
        if (!current()) return;
        if (!accepted) {
          _sharedFeedback('full');
          break;
        }
        await _platformShares.acknowledge(item.id);
      }
      if (current() &&
          SharedTextInbox.count(ref.read(workspaceDraftsProvider)) > 0) {
        _openSharedInbox();
      }
    } catch (_) {
      if (current()) _sharedFeedback('failed');
    } finally {
      if (identical(owner, _shareDrain)) {
        _shareDrain = null;
        if (_shareAgain) _scheduleSharedTexts();
      }
    }
  }

  void _sharedFeedback(String key) {
    final context = _navigatorKey.currentContext;
    if (context == null || !mounted) return;
    context.findAncestorStateOfType<InlineFeedbackState>()?.showSnackBar(
      SnackBar(
        content: Text(
          sharedTextLabel(ref.read(settingsProvider).language, key),
        ),
      ),
    );
  }

  bool _openSharedInbox() {
    if (!_nativeCommandsReady) return false;
    if (_sharedInboxRoute != null) {
      _sharedInboxWanted = false;
      return true;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator == null) {
      _sharedInboxWanted = true;
      return false;
    }
    final route = MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/shared-drafts'),
      builder: (_) => const SharedTextInboxScreen(),
    );
    _sharedInboxRoute = route;
    _sharedInboxWanted = false;
    unawaited(
      navigator.push<void>(route).whenComplete(() {
        if (identical(_sharedInboxRoute, route)) _sharedInboxRoute = null;
      }),
    );
    return true;
  }

  Future<void> _syncNotificationLanguage() async {
    final settings = ref.read(settingsProvider.notifier);
    try {
      await settings.ready;
      if (!mounted ||
          !_nativeCommandsReady ||
          !identical(settings, ref.read(settingsProvider.notifier))) {
        return;
      }
      await _notifications.setNotificationLanguage(
        ref.read(settingsProvider).language,
      );
      if (_isDesktop) unawaited(_updateTrayMenu());
    } catch (_) {
      // Existing journal/repair readback reports any failed native reschedule.
    }
  }

  Future<NotificationActionOutcome> _applyNotificationAction(
    Reminder reminder,
    NotificationActionRequest request,
  ) async {
    if (!_nativeCommandsReady) return NotificationActionOutcome.rejected;
    final gate = ref.read(runtimeRecoveryGateProvider);
    final token = gate.capture();
    gate.check(token);
    final result = await ref
        .read(remindersProvider.notifier)
        .performNotificationAction(
          reminder,
          payload: request.payload,
          actionId: request.actionId,
          occurredAt: request.occurredAt,
        );
    if (!result.accepted) return NotificationActionOutcome.rejected;
    return result.nativeSyncFailed
        ? NotificationActionOutcome.repair
        : NotificationActionOutcome.applied;
  }

  void _notificationActionFeedback(
    NotificationActionOutcome outcome, {
    String? completedTitle,
  }) {
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    final feedback = context.findAncestorStateOfType<InlineFeedbackState>();
    final l10n = AppLocalizations.of(context);
    feedback?.showSnackBar(
      SnackBar(
        content: Text(
          outcome == NotificationActionOutcome.repair
              ? l10n.get('notificationActionRepair')
              : completedTitle == null
              ? l10n.get('notificationActionApplied')
              : l10n.taskCompletionMessage(completedTitle),
        ),
      ),
      tone: outcome == NotificationActionOutcome.repair
          ? FeedbackTone.warning
          : FeedbackTone.success,
      dismissAfter:
          completedTitle == null || outcome == NotificationActionOutcome.repair
          ? null
          : const Duration(seconds: 5),
    );
  }

  void _drainNotificationActions() {
    if (!_nativeCommandsReady) return;
    unawaited(
      _notificationActions.setReady(true).catchError((Object _) {
        if (!mounted) return;
        final feedbackContext = _navigatorKey.currentContext;
        if (feedbackContext == null || !feedbackContext.mounted) return;
        feedbackContext
            .findAncestorStateOfType<InlineFeedbackState>()
            ?.showSnackBar(
              SnackBar(
                content: Text(
                  AppLocalizations.of(
                    feedbackContext,
                  ).get('notificationActionFailed'),
                ),
              ),
            );
      }),
    );
  }

  void _receiveLivePayload(String encoded) {
    final payload = NotificationPayload.tryParse(encoded);
    if (!mounted || payload == null || payload.identity == _openLiveIdentity) {
      return;
    }
    _pendingLivePayload = encoded;
    _scheduleLiveRoute();
  }

  void _scheduleLiveRoute() {
    if (!_supportsLiveActivities ||
        _liveFramePending ||
        _pendingLivePayload == null ||
        !_routeDataReady) {
      return;
    }
    _liveFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _liveFramePending = false;
      if (!mounted) return;
      final snapshot = _notificationSnapshot();
      final navigator = _navigatorKey.currentState;
      if (snapshot == null || navigator == null) return;
      final payload = NotificationPayload.tryParse(_pendingLivePayload);
      _pendingLivePayload = null;
      if (payload == null || _openLiveIdentity != null) return;
      final target = snapshot.reminders
          .where(
            (task) => payload.matches(
              task,
              currentDatasetEpoch: snapshot.datasetEpoch,
            ),
          )
          .firstOrNull;
      if (target == null) return;
      _openLiveIdentity = payload.identity;
      final navigationEpoch = _navigationEpoch;
      unawaited(
        navigator
            .push<void>(
              MaterialPageRoute<void>(
                settings: RouteSettings(name: '/live-reminder/${target.id}'),
                builder: (_) => _nativeTaskDetail(target, navigationEpoch),
              ),
            )
            .whenComplete(() {
              if (_openLiveIdentity == payload.identity) {
                _openLiveIdentity = null;
              }
            }),
      );
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _syncLiveReminder() {
    if (!_supportsLiveActivities || !_nativeCommandsReady) return;
    final epoch = _notifications.datasetEpoch;
    if (epoch == null) return;
    unawaited(
      ref
          .read(liveReminderServiceProvider)
          .synchronize(
            ref.read(remindersProvider),
            epoch,
            ref.read(settingsProvider).language,
          )
          .catchError((Object _) {}),
    );
    _scheduleLiveRoute();
  }

  Future<_MacInputToken?> _beginNativeInput() async {
    if (!_nativeCommandsReady) return null;
    final token = (
      data: _database.captureGeneration(),
      runtime: ref.read(runtimeRecoveryGateProvider).capture(),
    );
    await Future.wait([
      ref.read(settingsProvider.notifier).ready,
      ref.read(remindersProvider.notifier).ready,
      ref.read(mediaRecordsProvider.notifier).ready,
    ]);
    return _isNativeInputCurrent(token) ? token : null;
  }

  bool _isNativeInputCurrent(_MacInputToken token) =>
      _nativeCommandsReady &&
      _database.isCurrent(token.data) &&
      ref.read(runtimeRecoveryGateProvider).isCurrent(token.runtime);

  bool _openNativeSettings() {
    final navigator = _navigatorKey.currentState;
    if (!_nativeCommandsReady ||
        navigator == null ||
        _nativeSettingsRoute != null) {
      return false;
    }
    final route = MaterialPageRoute<void>(
      builder: (_) => const PreferencesScreen(),
    );
    _nativeSettingsRoute = route;
    unawaited(
      navigator.push(route).whenComplete(() {
        if (identical(_nativeSettingsRoute, route)) _nativeSettingsRoute = null;
      }),
    );
    return true;
  }

  void _syncMacMenu() {
    final menu = _macMenu;
    if (menu == null || !mounted) return;
    final l10n = AppLocalizations(Locale(ref.read(settingsProvider).language));
    unawaited(
      menu.configure({
        for (final key in [
          'quickEntry',
          'quickEntryTitle',
          'quickEntryHint',
          'quickEntryContent',
          'moreTools',
          'settings',
          'send',
          'cancel',
          'saveChanges',
        ])
          key: l10n.get(key),
      }, enabled: _nativeCommandsReady),
    );
  }

  NotificationRouteSnapshot? _notificationSnapshot() {
    if (!mounted ||
        !_routeDataReady ||
        _recovery.state.phase != RecoveryPhase.idle ||
        _notifications.isPausedForMaintenance) {
      return null;
    }
    if (ref.read(runtimeRecoveryGateProvider).paused) return null;
    final generation = _routeDataGeneration;
    final epoch = _notifications.datasetEpoch;
    if (generation == null ||
        epoch == null ||
        !_database.isCurrent(generation) ||
        !identical(_routeReminders, ref.read(remindersProvider.notifier))) {
      return null;
    }
    return NotificationRouteSnapshot(
      datasetEpoch: epoch,
      reminders: ref.read(remindersProvider),
    );
  }

  void _scheduleNotificationRoutes() {
    if (!mounted || !_routeDataReady || _routeFramePending) return;
    _routeFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeFramePending = false;
      if (!mounted ||
          !_routeDataReady ||
          _recovery.state.phase != RecoveryPhase.idle ||
          _navigatorKey.currentState == null) {
        return;
      }
      try {
        _notificationRoutes.setReady(true);
        _drainNotificationActions();
        StartupTrace.mark('routes_ready_frame');
      } catch (error) {
        debugPrint('Notification navigation unavailable: $error');
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  bool _openNotificationReminder(
    Reminder reminder, {
    bool fromProtocol = false,
  }) {
    final navigator = _navigatorKey.currentState;
    if (!mounted ||
        navigator == null ||
        _recovery.state.phase != RecoveryPhase.idle) {
      return false;
    }
    if (fromProtocol && _openProtocolTaskId == reminder.id) return true;
    final navigationEpoch = _navigationEpoch;
    if (fromProtocol) _openProtocolTaskId = reminder.id;
    unawaited(
      navigator
          .push<void>(
            MaterialPageRoute<void>(
              settings: RouteSettings(name: '/notification/${reminder.id}'),
              builder: (_) => _nativeTaskDetail(reminder, navigationEpoch),
            ),
          )
          .whenComplete(() {
            if (fromProtocol &&
                navigationEpoch == _navigationEpoch &&
                _openProtocolTaskId == reminder.id) {
              _openProtocolTaskId = null;
            }
          }),
    );
    if (_isDesktop) unawaited(_showNotificationWindow());
    return true;
  }

  Widget _nativeTaskDetail(Reminder task, int navigationEpoch) =>
      TaskDetailScreen(
        task: task,
        onPlayMedia: task.recordId == null
            ? null
            : () {
                if (!mounted ||
                    navigationEpoch != _navigationEpoch ||
                    !_nativeCommandsReady) {
                  return;
                }
                ref
                    .read(workspaceToolsCommandProvider)
                    .playMedia
                    ?.call(task.recordId!);
              },
      );

  void _receiveProtocolRoute(ProtocolRoute route) {
    if (!mounted ||
        _recovery.state.phase != RecoveryPhase.idle ||
        ref.read(runtimeRecoveryGateProvider).paused) {
      return;
    }
    _pendingProtocolRoute = route;
    if (_routeDataReady) {
      _scheduleProtocolRoute();
    }
  }

  void _scheduleProtocolRoute() {
    if (!_supportsProtocol ||
        !_routeDataReady ||
        _protocolFramePending ||
        _pendingProtocolRoute == null) {
      return;
    }
    _protocolFramePending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _protocolFramePending = false;
      if (!mounted || !_routeDataReady || !_nativeCommandsReady) {
        return;
      }
      final route = _pendingProtocolRoute;
      _pendingProtocolRoute = null;
      if (route == null) return;
      _dispatchProtocolRoute(route);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _dispatchProtocolRoute(ProtocolRoute route) {
    if (!_nativeCommandsReady) return;
    final snapshot = _notificationSnapshot();
    if (snapshot == null) return;
    final target = snapshot.reminders
        .where((r) => r.id == route.taskId && r.isVisible)
        .firstOrNull;
    if (target == null) {
      if (_isDesktop) unawaited(_showNotificationWindow());
      return;
    }

    switch (route.action) {
      case ProtocolAction.viewTask:
        _openNotificationReminder(target, fromProtocol: true);
      case ProtocolAction.completeTask || ProtocolAction.snoozeTask:
        unawaited(_applyProtocolAction(route, target));
        if (_isDesktop) unawaited(_showNotificationWindow());
    }
  }

  Future<void> _applyProtocolAction(
    ProtocolRoute route,
    Reminder target,
  ) async {
    if (!_nativeCommandsReady) return;
    final notifier = ref.read(remindersProvider.notifier);
    try {
      final payload = route.payload;
      final ReminderActionResult result;
      if (payload != null) {
        result = await notifier.performNotificationAction(
          target,
          payload: payload,
          actionId: route.action == ProtocolAction.completeTask
              ? 'complete'
              : route.snoozeMinutes == 60
              ? 'snooze_60'
              : 'snooze_15',
          occurredAt: DateTime.now(),
        );
      } else {
        // Keep existing Windows links compatible; Android never mutates from
        // an ID-only URL, including a directly injected initial route.
        if (_supportsAndroidProtocol) return;
        result = route.action == ProtocolAction.completeTask
            ? await notifier.completeOccurrence(target)
            : await notifier.snoozeOccurrence(
                target,
                duration: Duration(minutes: route.snoozeMinutes ?? 15),
              );
      }
      if (result.accepted) {
        final saved = result.reminder;
        _notificationActionFeedback(
          result.nativeSyncFailed
              ? NotificationActionOutcome.repair
              : NotificationActionOutcome.applied,
          completedTitle:
              route.action == ProtocolAction.completeTask &&
                  saved?.isCompleted == true
              ? saved!.taskTitle
              : null,
        );
      }
    } catch (_) {
      if (!mounted) return;
      final feedbackContext = _navigatorKey.currentContext;
      if (feedbackContext == null || !feedbackContext.mounted) return;
      feedbackContext
          .findAncestorStateOfType<InlineFeedbackState>()
          ?.showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(
                  feedbackContext,
                ).get('notificationActionFailed'),
              ),
            ),
          );
    }
  }
}
