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

part 'home_screen_chrome.dart';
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
          appBar: _buildHomeAppBar(
            context: context,
            l10n: l10n,
            toolbarInset: toolbarInset,
            reminders: reminders,
            spacedService: spacedService,
            suppressedCount: suppressedCount,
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
                      _buildNoticeBannerColumn(context, reminders),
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
                          tool: _buildActiveToolWidget(digest),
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
