import '../widgets/reminder_notice_panel.dart';
import '../../data/database_helper.dart';
import '../widgets/inline_feedback.dart';
import '../widgets/editable_text_menu.dart';
import '../widgets/ime_composition_guard.dart';
import '../widgets/workspace_media_presenter.dart';
import '../formatters/local_date_time.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:audioplayers/audioplayers.dart';
import '../../models/reminder.dart';
import '../../providers/providers.dart';
import '../../providers/task_search_provider.dart';
import '../../providers/ui_scale_provider.dart';
import '../../providers/global_capture_provider.dart';
import '../../providers/home_controller.dart';
import '../../l10n/preferences_strings.dart';
import '../../l10n/shortcuts_strings.dart';
import '../../l10n/notification_permission_prompt_strings.dart';
import '../theme/app_theme.dart';
import '../../services/notification_service.dart';
import '../../services/notification_permission_service.dart';
import '../../services/notification_retry_coordinator.dart';
import '../../services/time_zone_change_coordinator.dart';
import '../../services/startup_trace.dart';
import '../../services/local_media_store.dart';
import '../../services/recovery/runtime_gate.dart';
import '../../services/shared_text_inbox.dart';
import 'preferences_screen.dart';
import 'dashboard_screen.dart';
import 'shared_text_inbox_screen.dart';
import '../../l10n/shared_text_strings.dart';
import '../widgets/task_search_panel.dart';
import '../widgets/input_bottom_bar.dart';
import '../widgets/command_palette_dialog.dart';
import '../widgets/keyboard_shortcuts_dialog.dart';
import '../widgets/spaced_repetition_sheet.dart';
import '../widgets/focus_mode_sheet.dart';
import '../widgets/context_digest_sheet.dart';
import '../widgets/missed_reminders_bar.dart';
import '../widgets/notification_permission_prompt.dart';
import '../widgets/task_workspace_overview.dart';
import '../widgets/completed_tasks_toolbar.dart';
import '../widgets/learning_queue_panel.dart';
import '../widgets/planning_panel.dart';
import '../../l10n/planning_strings.dart';
import 'notification_repair_screen.dart';
import '../../providers/workspace_drafts_provider.dart';
import '../widgets/data_export_sheet.dart';
import '../widgets/workspace_frame.dart';
import '../widgets/workspace_tool_panel.dart';
import '../widgets/agent_goal_panel.dart';
import '../widgets/study_plan_panel.dart';
import '../../services/context_trigger_service.dart';
import '../../services/platform_shortcuts.dart';
import '../../services/spaced_repetition_service.dart';
import '../../services/task_search_index.dart';
import 'knowledge_graph_screen.dart';
import 'task_detail_screen.dart';
import '../../l10n/app_localizations.dart';

part 'home_screen_notices.dart';
part 'home_screen_tools.dart';

enum _NoticeActionKind { dismiss, snooze, complete, skip }

enum _WorkspaceTool {
  focus,
  export,
  review,
  digest,
  graph,
  dashboard,
  agent,
  study,
  learning,
  planning,
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  AudioPlayer? _audioPlayer;
  final _mediaStore = LocalMediaStore();

  late final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken? _birth;
  late final NotificationService _notifications;
  late final ContextTriggerService _contextTriggers;
  WorkspaceDrafts? _workspaceDrafts;
  Future<void> _playbackOperations = Future<void>.value();
  String? _playingRecordId;
  StreamSubscription<void>? _playerCompleteSubscription;
  VoidCallback? _dismissPlaybackFeedback;

  bool get _runtimeActive => mounted && _runtime.isCurrent(_birth);
  void _updateState(VoidCallback fn) => setState(fn);

  Future<void> _serializePlayback(Future<void> Function() operation) {
    final result = _playbackOperations.then((_) => operation());
    _playbackOperations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _releasePlayback() async {
    final player = _audioPlayer;
    final completion = _playerCompleteSubscription;
    final dismissFeedback = _dismissPlaybackFeedback;
    _audioPlayer = null;
    _playerCompleteSubscription = null;
    _dismissPlaybackFeedback = null;
    _playingRecordId = null;
    dismissFeedback?.call();
    try {
      await completion?.cancel();
    } finally {
      await player?.dispose();
    }
  }

  Future<void> _quiesce() async {
    final command = ref.read(workspaceToolsCommandProvider);
    if (identical(command.open, _nativeToolsHandler)) command.open = null;
    if (identical(command.search, _nativeSearchHandler)) command.search = null;
    if (identical(command.searchWithQuery, _nativeSearchQueryHandler)) {
      command.searchWithQuery = null;
    }
    if (identical(command.playMedia, _nativeMediaHandler)) {
      command.playMedia = null;
    }
    _heartbeatTimer?.cancel();
    _searchDebounce?.cancel();
    _studyDraft.request?.cancel('Workspace paused for recovery');
    await Future.wait([
      if (_timeZoneChanges != null) _timeZoneChanges!.stop(),
      if (_notificationRetries != null) _notificationRetries!.stop(),
      if (_departureMaintenance != null) _departureMaintenance!.stop(),
      if (_dueSubscription != null) _dueSubscription!.cancel(),
      if (_catchUpDigestSubscription != null)
        _catchUpDigestSubscription!.cancel(),
      if (_suppressedSubscription != null) _suppressedSubscription!.cancel(),
      if (_profileSubscription != null) _profileSubscription!.cancel(),
      _serializePlayback(_releasePlayback),
    ]);
    _promptedReminderIds.clear();
    _dueNoticeKeys.clear();
    _dueNoticesVersion++;
    _cachedNoticeSnapshot = null;
    _noticeOperations.value = const {};
    _acknowledgingMissed.value = false;
    _contextDigest = [];
  }

  Timer? _heartbeatTimer;
  NotificationRetryCoordinator? _notificationRetries;
  NotificationRetryCoordinator? _departureMaintenance;
  TimeZoneChangeCoordinator? _timeZoneChanges;
  StreamSubscription<Reminder>? _dueSubscription;
  StreamSubscription<List<Reminder>>? _catchUpDigestSubscription;
  StreamSubscription<List<Reminder>>? _suppressedSubscription;
  StreamSubscription<ContextProfile>? _profileSubscription;
  final Set<String> _promptedReminderIds = {};
  final Set<String> _dueNoticeKeys = {};
  int _dueNoticesVersion = 0;
  final ValueNotifier<Set<String>> _noticeOperations = ValueNotifier(const {});
  final ValueNotifier<bool> _acknowledgingMissed = ValueNotifier(false);
  String? _workspaceView;
  late final DateTime _launchTime = DateTime.now();
  List<Reminder> _contextDigest = [];
  final _shortcutFocus = FocusScopeNode(
    debugLabel: 'workspace-shortcuts',
    skipTraversal: true,
  );
  bool _shortcutFocusCheckScheduled = false;
  WorkspaceToolsCommand? _toolsCommand;
  late final bool Function() _nativeToolsHandler = _openNativeTools;
  late final bool Function() _nativeSearchHandler = _openNativeSearch;
  late final bool Function(String, {String? filterName})
  _nativeSearchQueryHandler = _openSearchWithQuery;
  late final void Function(String) _nativeMediaHandler = _playMedia;
  bool _openNativeTools() => !_hasComposingText && _openCommandPalette();
  bool _openNativeSearch() => !_hasComposingText && _openSearch();

  bool get _hasComposingText {
    final context = FocusManager.instance.primaryFocus?.context;
    final editable = context?.widget is EditableText
        ? context!.widget as EditableText
        : context?.findAncestorWidgetOfExactType<EditableText>();
    final composing = editable?.controller.value.composing;
    return composing != null && composing.isValid && !composing.isCollapsed;
  }

  _WorkspaceTool? _activeTool;
  bool _exportBusy = false;
  bool _toolBusy = false;
  bool _agentBusy = false;
  bool _discardDialogOpen = false;
  final _agentGoal = TextEditingController();
  final _studyDraft = StudyPlanDraft();
  bool _restoringTools = false, _toolsEdited = false;

  Future<void> _restoreWorkspaceDrafts() async {
    try {
      final store = ref.read(workspaceDraftsProvider.notifier);
      if (!store.loaded) await store.ready;
      if (!_runtimeActive || _toolsEdited) return;
      _restoringTools = true;
      final drafts = ref.read(workspaceDraftsProvider);
      if (drafts['goal'] is String) _agentGoal.text = drafts['goal'] as String;
      if (drafts['study'] is Map) {
        _studyDraft.restore(
          drafts['study'] as Map,
          ref.read(databaseHelperProvider).captureGeneration(),
        );
      }
    } catch (_) {
      if (mounted && _runtimeActive) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).get('draftSaveFailed')),
          ),
        );
      }
    } finally {
      _restoringTools = false;
    }
  }

  void _persistAgentGoalDraft() => _persistWorkspaceDraftKey(
    'goal',
    _agentGoal.text.isEmpty ? null : _agentGoal.text,
  );

  void _persistStudyDraft() =>
      _persistWorkspaceDraftKey('study', _studyDraft.toJson());

  void _persistWorkspaceDraftKey(String key, Object? value) {
    if (_restoringTools || !_runtimeActive) return;
    _toolsEdited = true;
    final store = ref.read(workspaceDraftsProvider.notifier);
    unawaited(
      store
          .putDebounced(key, value)
          .then<void>(
            (_) {},
            onError: (Object _) {
              if (mounted && _runtimeActive) {
                InlineFeedback.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      AppLocalizations.of(context).get('draftSaveFailed'),
                    ),
                  ),
                );
              }
            },
          ),
    );
  }

  bool get _toolBlocked => _exportBusy || _toolBusy;

  bool _isSearchOpen = false;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'task-search');
  String _searchQuery = '';
  String? _pendingSearch;
  Timer? _searchDebounce;
  TaskSearchFilter? _requestedSearchFilter;
  int _searchFilterRevision = 0;
  final _noticeClock = ValueNotifier(DateTime.now());
  final _reviewQueue = ReviewQueueCache();
  String? _preferredReviewId;

  @override
  void initState() {
    super.initState();
    _runtime = ref.read(runtimeRecoveryGateProvider);
    _birth = _runtime.paused ? null : _runtime.capture();
    _notifications = ref.read(notificationServiceProvider);
    _contextTriggers = ref.read(contextTriggerServiceProvider);
    if (_birth == null) return;
    _workspaceDrafts = ref.read(workspaceDraftsProvider.notifier);
    _searchController.addListener(_onSearchEditingChanged);
    _agentGoal.addListener(_persistAgentGoalDraft);
    _studyDraft.addListener(_persistStudyDraft);
    _studyDraft.onDraftMutated = _persistStudyDraft;
    unawaited(_restoreWorkspaceDrafts());
    _toolsCommand = ref.read(workspaceToolsCommandProvider);
    _toolsCommand!.open = _nativeToolsHandler;
    _toolsCommand!.search = _nativeSearchHandler;
    _toolsCommand!.searchWithQuery = _nativeSearchQueryHandler;
    _toolsCommand!.playMedia = _nativeMediaHandler;
    _runtime.register(this, _quiesce);
    WidgetsBinding.instance.addObserver(this);

    // Listen to notification service broadcast stream
    _dueSubscription = _notifications.onReminderDue.listen((reminder) {
      _queueDueReminder(reminder);
    });

    // 聚合情境摘要为页面入口，由用户选择何时查看。
    _catchUpDigestSubscription = _contextTriggers.onCatchUpDigestReady.listen((
      digestList,
    ) {
      if (!mounted || !_runtimeActive || digestList.isEmpty) return;
      setState(
        () => _contextDigest = {
          for (final r in _contextDigest) r.id: r,
          for (final r in digestList) r.id: r,
        }.values.toList(),
      );
    });

    // 监听拦截队列更新以便即时刷新情境徽标
    _suppressedSubscription = _contextTriggers.onSuppressedUpdated.listen((_) {
      if (mounted && _runtimeActive) setState(() {});
    });

    // 监听情境环境切换以即时触发匹配的情境感知提醒
    _profileSubscription = _contextTriggers.onProfileChanged.listen((_) {
      if (mounted && _runtimeActive) {
        _evaluateProfileContextTriggers();
      }
    });

    // 启动时仅在存在未触发的 Wi-Fi 情境触发器时执行嗅探，避免空闲时拉起系统网络进程
    if (_contextTriggers.hasPendingWifiTrigger(ref.read(remindersProvider))) {
      unawaited(_contextTriggers.detectCurrentWifiSsid());
    }

    _departureMaintenance = NotificationRetryCoordinator(
      run: (isActive) async {
        bool active() => _runtimeActive && isActive();
        if (!active()) return;
        final notifier = ref.read(remindersProvider.notifier);
        await notifier.refreshOrdinarySchedules();
        if (!active()) return;
        final hasDepartures = ref
            .read(remindersProvider)
            .any((r) => r.details.kind == 'departure');
        if (!hasDepartures) return;
        await notifier.refreshDepartureSchedules();
        if (!active()) return;
        await notifier.refreshDepartureWeather(
          ref.read(departureWeatherProvider),
          isActive: active,
          isBackground: () =>
              WidgetsBinding.instance.lifecycleState != null &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed,
        );
      },
    )..setForeground(true);

    _notificationRetries = NotificationRetryCoordinator(
      run: (isActive) async {
        if (!_runtimeActive || !isActive()) return;
        // This is a read-only query: a late answer can be discarded safely.
        // Do not let a stuck platform read hold up runtime recovery draining.
        final permission = await NotificationPermissionService()
            .refresh()
            .timeout(const Duration(seconds: 5));
        if (!_runtimeActive ||
            !isActive() ||
            !permission.canRequestNotifications) {
          return;
        }
        final allowed =
            permission.authorization.status ==
                NotificationPermissionStatus.granted ||
            permission.authorization.status ==
                NotificationPermissionStatus.provisional;
        final exactAllowed =
            !permission.supportsExactAlarms ||
            permission.exactAlarms == NotificationPermissionStatus.granted;
        if (StartupTrace.retryEnabled) {
          StartupTrace.notificationEvent('foreground_retry_started', {
            'authorization': permission.authorization.status.name,
            'can_schedule': allowed && exactAllowed,
          });
        }
        final result = await ref
            .read(remindersProvider.notifier)
            .retryFailedNotificationDelivery(
              canSchedule: allowed && exactAllowed,
              isActive: () => _runtimeActive && isActive(),
            );
        if (StartupTrace.retryEnabled) {
          final snapshot = await ref
              .read(databaseHelperProvider)
              .withNotificationJournal((journal) => journal.read());
          StartupTrace.notificationEvent('foreground_retry_completed', {
            'attempted': result.attempted,
            'failed': result.failed,
            'entries_total': snapshot?.entries.length,
            'entries': snapshot?.entries.values
                .take(16)
                .map((e) => e.toJson())
                .toList(),
          });
        }
      },
    );
    _notificationRetries!.setForeground(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );

    _timeZoneChanges = TimeZoneChangeCoordinator(
      reload: () async {
        if (!_runtimeActive) throw StateError('Runtime is no longer active.');
        await ref.read(remindersProvider.notifier).refreshForTimeZoneChange();
        if (!_runtimeActive) return;
        final currentKeys = ref
            .read(remindersProvider)
            .map(reminderOccurrenceKey)
            .toSet();
        setState(() {
          _promptedReminderIds.retainAll(currentKeys);
          _dueNoticeKeys.retainAll(currentKeys);
          _dueNoticesVersion++;
          _contextDigest = [];
        });
        StartupTrace.notificationEvent('time_zone_reconciled', {});
      },
    );
    unawaited(_timeZoneChanges!.tick());

    // Refresh app-visible reminders and retry a bounded batch while foreground.
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      unawaited(_refreshClockAndReminders());
    });
  }

  @override
  void dispose() {
    if (identical(_toolsCommand?.open, _nativeToolsHandler)) {
      _toolsCommand?.open = null;
    }
    if (identical(_toolsCommand?.search, _nativeSearchHandler)) {
      _toolsCommand?.search = null;
    }
    if (identical(_toolsCommand?.searchWithQuery, _nativeSearchQueryHandler)) {
      _toolsCommand?.searchWithQuery = null;
    }
    if (identical(_toolsCommand?.playMedia, _nativeMediaHandler)) {
      _toolsCommand?.playMedia = null;
    }
    _runtime.unregister(this);
    _workspaceDrafts?.flushPending();
    WidgetsBinding.instance.removeObserver(this);
    _studyDraft.onDraftMutated = null;
    _agentGoal.dispose();
    _studyDraft.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _searchKeyboard.dispose();
    _searchDebounce?.cancel();
    _noticeClock.dispose();
    _noticeOperations.dispose();
    _acknowledgingMissed.dispose();
    _shortcutFocus.dispose();
    _heartbeatTimer?.cancel();
    unawaited(_timeZoneChanges?.stop());
    unawaited(_notificationRetries?.stop());
    unawaited(_departureMaintenance?.stop());
    _dueSubscription?.cancel();
    _catchUpDigestSubscription?.cancel();
    _suppressedSubscription?.cancel();
    _profileSubscription?.cancel();
    unawaited(_playerCompleteSubscription?.cancel());
    _playerCompleteSubscription = null;
    unawaited(_serializePlayback(_releasePlayback).catchError((Object _) {}));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _notificationRetries?.setForeground(state == AppLifecycleState.resumed);
    final backgroundAllowed = ref
        .read(remindersProvider)
        .any(
          (r) =>
              r.details.kind == 'departure' &&
              r.details.planId == null &&
              r.isVisible &&
              !r.details.paused &&
              r.details.data['weather_background'] == true &&
              r.details.data['weather_enabled'] == true,
        );
    _departureMaintenance?.setForeground(
      state == AppLifecycleState.resumed || backgroundAllowed,
    );
    if (state == AppLifecycleState.resumed && _runtimeActive) {
      // Desktop/mobile timers can pause while hidden or asleep. Reconcile from
      // current task state instead of waiting for another timer/broadcast.
      unawaited(_refreshClockAndReminders());
      _scheduleShortcutFocusIfUnfocused();
    }
  }

  void _scheduleShortcutFocusIfUnfocused() {
    if (!mounted ||
        !_runtimeActive ||
        _toolBlocked ||
        _shortcutFocusCheckScheduled) {
      return;
    }
    _shortcutFocusCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shortcutFocusCheckScheduled = false;
      if (!mounted ||
          !_runtimeActive ||
          _toolBlocked ||
          _shortcutFocus.hasFocus ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final primary = FocusManager.instance.primaryFocus;
      if (primary == null || _shortcutFocus.ancestors.contains(primary)) {
        _shortcutFocus.requestFocus();
      }
    });
  }

  Future<void> _refreshClockAndReminders() async {
    if (!_runtimeActive) return;
    await _timeZoneChanges?.tick();
    if (!_runtimeActive) return;
    _checkDueReminders();
    unawaited(_notificationRetries?.tick());
    unawaited(_departureMaintenance?.tick());
    _noticeClock.value = DateTime.now();
  }

  static bool _needsDynamicUrgencyPromotion(
    List<Reminder> reminders,
    DateTime now,
  ) {
    const threshold = Duration(hours: 24);
    for (final reminder in reminders) {
      if (reminder.quadrantLevel != 2 ||
          !reminder.canNotify ||
          reminder.spacedRepetitionLevel > 0 ||
          reminder.noticeAcknowledgedAt != null ||
          reminder.triggerTime == null) {
        continue;
      }
      final diff = reminder.triggerTime!.difference(now);
      if (diff.inSeconds > 0 && diff <= threshold) return true;
    }
    return false;
  }

  List<Reminder>? _cachedNoticeReminders;
  DateTime? _cachedNoticeTick;
  int _cachedNoticeDueVersion = -1;
  ({List<Reminder> visible, List<Reminder> missed, DateTime now})?
  _cachedNoticeSnapshot;
  bool _confirmClearCompletedOpen = false;
  bool _openingMediaPreview = false;
  bool _commandPaletteOpen = false;
  bool _shortcutsDialogOpen = false;
  final _searchKeyboard = TaskSearchKeyboardController();

  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(workspaceRemindersProvider);
    final l10n = AppLocalizations.of(context);
    final viewportWidth =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final toolbarInset =
        (viewportWidth - WorkspaceFrame.widthFor(viewportWidth)) / 2;
    final spacedService = ref.watch(spacedRepetitionServiceProvider);
    final pendingSharedCount = ref.watch(
      workspaceDraftsProvider.select(SharedTextInbox.count),
    );
    final digest = _contextTriggers.activeDigest(
      reminders,
      previous: _contextDigest,
    );
    final suppressedCount = digest.length;

    ref.listen<String?>(homeControllerProvider.select((s) => s.error), (
      previous,
      nextError,
    ) {
      if (_runtimeActive && nextError != null) {
        InlineFeedback.of(context).hideCurrentSnackBar();
        InlineFeedback.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
            action: nextError == l10n.get('reminderNativeSyncFailed')
                ? notificationRepairAction(context)
                : null,
            content: Text(
              nextError == l10n.get('reminderNativeSyncFailed')
                  ? l10n.get('reminderNativeSyncFailedCompact')
                  : nextError,
            ),
          ),
          tone: nextError == l10n.get('reminderNativeSyncFailed')
              ? FeedbackTone.warning
              : FeedbackTone.error,
        );
        ref.read(homeControllerProvider.notifier).clearError();
      }
    });

    ref.listen<List<Reminder>>(remindersProvider, (previous, next) {
      if (!_runtimeActive || previous == null || next.length <= previous.length) {
        return;
      }
      final prevIds = previous.map((r) => r.id).toSet();
      final addedTimed = next.any(
        (r) =>
            !prevIds.contains(r.id) && !r.isCompleted && r.triggerTime != null,
      );
      if (addedTimed) {
        ref
            .read(notificationPermissionPolicyProvider.notifier)
            .revealPromptIfNeeded();
      }
    });

    // Clicking outside the search field unfocuses it to the nearest scope.
    // Keep that scope inside the workspace so shortcuts still reach us.
    return FocusScope(
      node: _shortcutFocus,
      autofocus: true,
      onKeyEvent: (_, event) {
        _handleGlobalKeyEvent(event);
        return KeyEventResult.ignored;
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _scheduleShortcutFocusIfUnfocused(),
        child: PopScope(
          canPop: _activeTool == null && !_isSearchOpen,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_activeTool != null) {
              _closeWorkspaceTool();
            } else if (_isSearchOpen) {
              _closeSearch();
            }
          },
          child: Scaffold(
          extendBodyBehindAppBar: false,
          appBar: AppBar(
            toolbarHeight: MediaQuery.sizeOf(context).height < 520
                ? 46
                : kToolbarHeight,
            centerTitle: false,
            automaticallyImplyLeading: !_isSearchOpen,
            titleSpacing: _isSearchOpen ? 0 : 12 + toolbarInset,
            actionsPadding: _isSearchOpen || toolbarInset == 0
                ? null
                : EdgeInsetsDirectional.only(end: toolbarInset),
            title: _isSearchOpen
                ? _buildSearchBar(context, l10n)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Image(
                        image: ResizeImage(
                          AssetImage('assets/app_icon.png'),
                          width: 84,
                          height: 84,
                        ),
                        width: 28,
                        height: 28,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.get('appTitle'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final isProcessing = ref.watch(
                            homeControllerProvider.select(
                              (state) => state.isProcessingInBackground,
                            ),
                          );
                          if (!isProcessing) return const SizedBox.shrink();
                          final colors = Theme.of(context).colorScheme;
                          final reduceMotion = MediaQuery.disableAnimationsOf(
                            context,
                          );
                          return Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Semantics(
                              liveRegion: true,
                              label: l10n.get('statusBusy'),
                              excludeSemantics: true,
                              child: Container(
                                key: const ValueKey('home-analyzing-pill'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primaryContainer.withValues(
                                    alpha: 0.78,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (reduceMotion)
                                      Icon(
                                        Icons.circle,
                                        size: 7,
                                        color: colors.onPrimaryContainer,
                                      )
                                    else
                                      SizedBox(
                                        width: 11,
                                        height: 11,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 1.8,
                                          color: colors.onPrimaryContainer,
                                        ),
                                      ),
                                    const SizedBox(width: 6),
                                    Text(
                                      l10n.get('analyzingStatus'),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: colors.onPrimaryContainer,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
            elevation: 0,
            backgroundColor: Colors.transparent,
            actions: _isSearchOpen
                ? null
                : [
                    Consumer(
                      builder: (context, ref, _) {
                        final uiScale = ref.watch(uiScaleProvider);
                        if ((uiScale - 1.0).abs() < 0.01) {
                          return const SizedBox.shrink();
                        }
                        final colors = Theme.of(context).colorScheme;
                        final resetLabel = preferencesText(
                          l10n.locale.languageCode,
                          'uiScaleReset',
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: Tooltip(
                            message: resetLabel,
                            child: TextButton(
                              key: const ValueKey('appbar-zoom-reset'),
                              onPressed: () =>
                                  ref.read(uiScaleProvider.notifier).reset(),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 36),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                backgroundColor: colors.secondaryContainer
                                    .withValues(alpha: 0.72),
                                foregroundColor: colors.onSecondaryContainer,
                                shape: const StadiumBorder(),
                              ),
                              child: Semantics(
                                label:
                                    '$resetLabel (${(uiScale * 100).round()}%)',
                                excludeSemantics: true,
                                child: Text(
                                  '${(uiScale * 100).round()}%',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: AppTheme.tabularFigures,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.search_rounded),
                      tooltip: l10n.get('searchHint'),
                      onPressed: _openSearch,
                    ),
                    Consumer(
                      builder: (context, ref, _) {
                        final currentProfile = ref.watch(
                          contextProfileProvider,
                        );
                        final showProfileButton =
                            currentProfile != ContextProfile.general ||
                            suppressedCount > 0 ||
                            reminders.any(
                              (r) => (r.contextTrigger?.isNotEmpty ?? false),
                            );
                        if (!showProfileButton) return const SizedBox.shrink();
                        return PopupMenuButton<ContextProfile>(
                          key: const ValueKey('home-context-profile-button'),
                          icon: Icon(
                            _getContextProfileIcon(currentProfile),
                            size: 20,
                            color: currentProfile == ContextProfile.general
                                ? null
                                : Theme.of(context).colorScheme.primary,
                          ),
                          tooltip: l10n.get('contextProfileSwitch'),
                          splashRadius: 18,
                          onSelected: (profile) async {
                            if (!mounted || !_runtimeActive) return;
                            try {
                              await ref
                                  .read(contextProfileProvider.notifier)
                                  .setProfile(profile);
                            } catch (_) {
                              if (!mounted ||
                                  !_runtimeActive ||
                                  !context.mounted) {
                                return;
                              }
                              InlineFeedback.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    l10n.get('reminderUpdateFailed'),
                                  ),
                                ),
                              );
                            }
                          },
                          itemBuilder: (context) {
                            return [
                              for (final entry
                                  in <(ContextProfile, IconData, String)>[
                                    (
                                      ContextProfile.general,
                                      Icons.tune_rounded,
                                      'profileGeneral',
                                    ),
                                    (
                                      ContextProfile.office,
                                      Icons.apartment_rounded,
                                      'profileOffice',
                                    ),
                                    (
                                      ContextProfile.deepWork,
                                      Icons.psychology_rounded,
                                      'profileDeepWork',
                                    ),
                                    (
                                      ContextProfile.home,
                                      Icons.home_rounded,
                                      'profileHome',
                                    ),
                                    (
                                      ContextProfile.commute,
                                      Icons.directions_subway_rounded,
                                      'profileCommute',
                                    ),
                                  ])
                                CheckedPopupMenuItem<ContextProfile>(
                                  value: entry.$1,
                                  checked: currentProfile == entry.$1,
                                  child: Row(
                                    children: [
                                      Icon(entry.$2, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(l10n.get(entry.$3))),
                                    ],
                                  ),
                                ),
                            ];
                          },
                        );
                      },
                    ),
                    ValueListenableBuilder<DateTime>(
                      valueListenable: _noticeClock,
                      builder: (context, _, child) {
                        final count =
                            _reviewQueue
                                .read(
                                  reminders,
                                  spacedService,
                                  now: _noticeClock.value,
                                )
                                .due
                                .length +
                            suppressedCount;
                        return Badge(
                          isLabelVisible: count > 0,
                          label: Text('$count'),
                          child: child,
                        );
                      },
                      child: Consumer(
                        builder: (context, ref, _) {
                          final isImmersive = ref.watch(immersiveModeProvider);
                          return IconButton(
                            icon: Icon(
                              isImmersive
                                  ? Icons.shield_rounded
                                  : Icons.more_horiz_rounded,
                            ),
                            tooltip: isImmersive
                                ? '${l10n.get('moreTools')} / ${l10n.get('focusOn')}'
                                : l10n.get('moreTools'),
                            onPressed: _openCommandPalette,
                          );
                        },
                      ),
                    ),
                    Consumer(
                      builder: (context, ref, _) {
                        final showIndicator = ref.watch(
                          notificationPermissionPolicyProvider.select(
                            (s) => s.shouldShowQuietIndicator,
                          ),
                        );
                        if (!showIndicator) return const SizedBox.shrink();
                        return IconButton(
                          key: const ValueKey(
                            'home-notification-off-indicator',
                          ),
                          icon: Icon(
                            Icons.notifications_off_outlined,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          tooltip: notificationPromptText(
                            context,
                            'quietIndicatorTooltip',
                          ),
                          onPressed: () => ref
                              .read(
                                notificationPermissionPolicyProvider.notifier,
                              )
                              .revealPromptIfNeeded(),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.settings_outlined),
                      tooltip: l10n.get('settings'),
                      onPressed: _openSettings,
                    ),
                    const SizedBox(width: 4),
                  ],
          ),
          body: ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              bottom: false,
              child: Center(
                child: WorkspaceFrame(
                  key: const ValueKey('home-content-frame'),
                  child: Column(
                    children: [
                      ValueListenableBuilder<DateTime>(
                        valueListenable: _noticeClock,
                        builder: (context, tick, _) {
                          final snapshot = _noticeSnapshot(reminders, tick);
                          final visible = snapshot.visible;
                          final missed = snapshot.missed;
                          if (visible.isEmpty && missed.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ValueListenableBuilder<Set<String>>(
                                valueListenable: _noticeOperations,
                                builder: (context, busyIds, _) =>
                                    ReminderNoticePanel(
                                      reminders: visible,
                                      now: snapshot.now,
                                      busyIds: busyIds,
                                      onDismiss: _dismissNotice,
                                      onDismissPhase: (r, {required upcoming}) =>
                                          _dismissNotice(r, upcoming: upcoming),
                                      onOpen: (r) => Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => TaskDetailScreen(
                                            task: r,
                                            onPlayMedia: r.recordId == null
                                                ? null
                                                : () => _playMedia(r.recordId!),
                                          ),
                                        ),
                                      ),
                                      onSnooze: (r) =>
                                          _actOnNotice(r, snooze: true),
                                      onSnoozeUntil: (r, until) {
                                        final at = DateTime.now();
                                        if (!until.isAfter(at)) return;
                                        _performNoticeAction(
                                          r,
                                          () => ref
                                              .read(remindersProvider.notifier)
                                              .snoozeOccurrence(
                                                r,
                                                now: at,
                                                duration: until.difference(at),
                                              ),
                                          kind: _NoticeActionKind.snooze,
                                        );
                                      },
                                      onSkip: (r) => _performNoticeAction(
                                        r,
                                        () => ref
                                            .read(remindersProvider.notifier)
                                            .skipOccurrence(r),
                                        kind: _NoticeActionKind.skip,
                                      ),
                                      onComplete: (r) =>
                                          _actOnNotice(r, snooze: false),
                                      onReview: _toolBlocked
                                          ? null
                                          : _openNoticeReview,
                                    ),
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: _acknowledgingMissed,
                                builder: (context, ackBusy, _) =>
                                    MissedRemindersBar(
                                      reminders: missed,
                                      busy: ackBusy,
                                      onOpenMissed: _openMissedFilter,
                                      onAcknowledgeAll: () =>
                                          _acknowledgeAllMissed(missed),
                                    ),
                              ),
                            ],
                          );
                        },
                      ),
                      if (digest.isNotEmpty || pendingSharedCount > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                if (digest.isNotEmpty)
                                  TextButton.icon(
                                    onPressed: _openContextDigest,
                                    icon: const Icon(
                                      Icons.summarize_outlined,
                                      size: 18,
                                    ),
                                    label: Text(l10n.get('contextDigestTitle')),
                                  ),
                                if (pendingSharedCount > 0)
                                  TextButton.icon(
                                    key: const ValueKey(
                                      'pending-shared-drafts-bar',
                                    ),
                                    onPressed: () =>
                                        openSharedTextInbox(context, ref),
                                    icon: const Icon(
                                      Icons.inbox_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      l10n
                                          .get('pendingSharedDrafts')
                                          .replaceAll(
                                            '{count}',
                                            '$pendingSharedCount',
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (_activeTool == null &&
                          !_isSearchOpen &&
                          MediaQuery.viewInsetsOf(context).bottom == 0 &&
                          MediaQuery.sizeOf(context).height >= 520)
                        const NotificationPermissionPromptBanner(),
                      Expanded(
                        child: WorkspaceToolArea(
                          tool: switch (_activeTool) {
                            _WorkspaceTool.focus => FocusModeSheet(
                              key: const ValueKey('focus-tool'),
                              embedded: true,
                              onClose: _closeWorkspaceTool,
                            ),
                            _WorkspaceTool.export => DataExportSheet(
                              key: const ValueKey('export-tool'),
                              embedded: true,
                              onClose: _closeWorkspaceTool,
                              onBusyChanged: _setExportBusy,
                            ),
                            _WorkspaceTool.review => SpacedRepetitionSheet(
                              key: const ValueKey('review-tool'),
                              embedded: true,
                              initialReminderId: _preferredReviewId,
                              onClose: _closeWorkspaceTool,
                              onCreateStudyPlan: () =>
                                  _selectTool(_WorkspaceTool.study),
                              onBusyChanged: (value) =>
                                  setState(() => _toolBusy = value),
                            ),
                            _WorkspaceTool.digest => ContextDigestSheet(
                              key: const ValueKey('digest-tool'),
                              embedded: true,
                              onClose: _closeWorkspaceTool,
                              digestReminders: digest,
                            ),
                            _WorkspaceTool.graph => KnowledgeGraphScreen(
                              key: const ValueKey('graph-tool'),
                              embedded: true,
                              onClose: _closeWorkspaceTool,
                            ),
                            _WorkspaceTool.dashboard => DashboardScreen(
                              key: const ValueKey('dashboard-tool'),
                              embedded: true,
                              onClose: _closeWorkspaceTool,
                              onBusyChanged: (value) =>
                                  setState(() => _toolBusy = value),
                            ),
                            _WorkspaceTool.agent => AgentGoalPanel(
                              key: const ValueKey('agent-tool'),
                              controller: _agentGoal,
                              busy: _agentBusy,
                              onClose: _closeWorkspaceTool,
                              onSubmit: _submitAgentGoal,
                              onDiscard: _discardAgentDraft,
                            ),
                            _WorkspaceTool.study => StudyPlanPanel(
                              key: const ValueKey('study-tool'),
                              draft: _studyDraft,
                              onClose: _closeWorkspaceTool,
                              onReview: _openSpacedRepetitionSheet,
                              onBusyChanged: (value) =>
                                  setState(() => _toolBusy = value),
                            ),
                            _WorkspaceTool.learning => LearningQueuePanel(
                              onClose: _closeWorkspaceTool,
                            ),
                            _WorkspaceTool.planning => PlanningPanel(
                              onClose: _closeWorkspaceTool,
                            ),
                            null => null,
                          },
                          child: _isSearchOpen
                              ? TaskSearchPanel(
                                  query: _searchQuery,
                                  onClearQuery: _clearSearch,
                                  onPlayMedia: _playMedia,
                                  onSelectQuery: _setSearchQueryInPlace,
                                  requestedFilter: _requestedSearchFilter,
                                  filterRequestRevision: _searchFilterRevision,
                                  keyboardController: _searchKeyboard,
                                )
                              : _buildWorkspaceOverview(reminders),
                        ),
                      ),
                      const InputBottomBar(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}
