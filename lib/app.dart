import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'data/database_helper.dart';
import 'l10n/app_localizations.dart';
import 'l10n/framework_localizations.dart';
import 'l10n/shared_text_strings.dart';
import 'models/notification_payload.dart';
import 'models/reminder.dart';
import 'providers/global_capture_provider.dart';
import 'providers/home_controller.dart';
import 'providers/providers.dart';
import 'providers/recovery_coordinator.dart';
import 'providers/shared_text_provider.dart';
import 'providers/ui_scale_provider.dart';
import 'providers/workspace_drafts_provider.dart';
import 'services/android_protocol_service.dart';
import 'services/desktop_shutdown.dart';
import 'services/desktop_window_service.dart';
import 'services/global_capture_shortcut.dart';
import 'services/live_reminder_service.dart';
import 'services/mac_menu_commands.dart';
import 'services/notification_route_service.dart';
import 'services/notification_service.dart';
import 'services/pending_notification_actions.dart';
import 'services/platform_share_service.dart';
import 'services/recovery/runtime_gate.dart';
import 'services/shared_text_inbox.dart';
import 'services/startup_trace.dart';
import 'services/storage_maintenance_coordinator.dart';
import 'services/windows_protocol_service.dart';
import 'ui/screens/home_screen.dart';
import 'ui/screens/preferences_screen.dart';
import 'ui/screens/recovery_outcome_screen.dart';
import 'ui/screens/shared_text_inbox_screen.dart';
import 'ui/screens/task_detail_screen.dart';
import 'ui/theme/app_theme.dart';
import 'ui/widgets/editor_keyboard_actions.dart';
import 'ui/widgets/focused_text_commands.dart';
import 'ui/widgets/inline_feedback.dart';
import 'ui/widgets/unsaved_editor_scope.dart';

part 'app_desktop_lifecycle.dart';
part 'app_platform_routing.dart';

typedef _MacInputToken = ({DataGeneration data, RuntimeRecoveryToken runtime});

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key, this.initialProtocolRoute});

  final ProtocolRoute? initialProtocolRoute;

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp>
    with WindowListener, TrayListener, WidgetsBindingObserver {
  late final DatabaseHelper _database;
  late final StorageMaintenanceCoordinator _storageMaintenance;
  late final NotificationService _notifications;
  late final RecoveryCoordinator _recovery;
  late final RuntimeRecoveryGate _actionRuntimeGate;
  late final NotificationRouteService _notificationRoutes;
  late final NotificationActionRouteService _notificationActions;
  StreamSubscription<void>? _notificationActionSubscription;
  StreamSubscription<String>? _notificationSubscription;
  GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  DataGeneration? _routeDataGeneration;
  RemindersNotifier? _routeReminders;
  int _routeInitialization = 0;
  int _navigationEpoch = 0;
  RecoveryPhase _lastRecoveryPhase = RecoveryPhase.idle;
  bool _routeDataReady = false;
  bool _routeFramePending = false;
  MacMenuCommands<_MacInputToken>? _macMenu;
  Route<void>? _nativeSettingsRoute;
  ProtocolRoute? _pendingProtocolRoute;
  bool _protocolFramePending = false;
  final _androidProtocol = AndroidProtocolService();
  final _platformShares = PlatformShareService();
  bool _sharesAvailable = false,
      _shareFramePending = false,
      _shareAgain = false;
  int _shareEpoch = 0;
  Object? _shareDrain;
  Route<void>? _sharedInboxRoute;
  bool _sharedInboxWanted = false, _sharedInboxFramePending = false;
  late final bool Function() _openSharedCommand;
  late final SharedTextInboxCommand _sharedCommand;
  GlobalCaptureShortcut? _globalCapture;
  DesktopUpgradeExit? _upgradeExit;
  Future<void>? _desktopExit;
  String? _openProtocolTaskId;
  String? _pendingLivePayload;
  String? _openLiveIdentity;
  bool _liveFramePending = false;
  int _windowBoundsEpoch = 0;
  bool _storageHygieneStarted = false;

  bool get _supportsLiveActivities =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool get _supportsAndroidProtocol =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _supportsPlatformShares =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _supportsProtocol =>
      !kIsWeb && (Platform.isWindows || _supportsAndroidProtocol);

  bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  bool get _nativeCommandsReady =>
      mounted &&
      _routeDataReady &&
      _recovery.state.phase == RecoveryPhase.idle &&
      !ref.read(runtimeRecoveryGateProvider).paused;

  bool _hasModalDialogOpen() {
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return false;
    var modalOpen = false;
    navigator.popUntil((route) {
      modalOpen = route is PopupRoute;
      return true;
    });
    return modalOpen;
  }

  @override
  void initState() {
    super.initState();
    _database = ref.read(databaseHelperProvider);
    _storageMaintenance = StorageMaintenanceCoordinator(database: _database);
    StorageMaintenanceCoordinator.configureImageCacheBudget();
    _notifications = ref.read(notificationServiceProvider);
    _notifications.attachNotificationActionReceiver();
    unawaited(ref.read(uiScaleProvider.notifier).ensureLoaded());
    _recovery = ref.read(recoveryCoordinatorProvider);
    _actionRuntimeGate = ref.read(runtimeRecoveryGateProvider);
    _openSharedCommand = _openSharedInbox;
    _sharedCommand = ref.read(sharedTextInboxCommandProvider);
    _sharedCommand.open = _openSharedCommand;
    if (Platform.isWindows) {
      _globalCapture = ref.read(globalCaptureShortcutProvider);
      _upgradeExit = _createDesktopUpgradeExit();
    }
    _navigationEpoch = _recovery.navigationEpoch;
    _lastRecoveryPhase = _recovery.state.phase;
    if (Platform.isMacOS) {
      _macMenu = MacMenuCommands<_MacInputToken>(
        beginInput: _beginNativeInput,
        isCurrent: _isNativeInputCurrent,
        submitInput: (text) =>
            ref.read(homeControllerProvider.notifier).processText(text),
        openSettings: _openNativeSettings,
        openTools: () =>
            _nativeCommandsReady &&
            (ref.read(workspaceToolsCommandProvider).open?.call() ?? false),
        openSearch: () =>
            _nativeCommandsReady &&
            (ref.read(workspaceToolsCommandProvider).search?.call() ?? false),
        saveEditor: () =>
            _nativeCommandsReady && EditorKeyboardActions.saveFocusedEditor(),
        editText: (command, isCurrent) => FocusedTextCommands.run(
          command,
          isCurrent: () => isCurrent() && _nativeCommandsReady,
        ),
      )..start();
    }
    _notificationRoutes = NotificationRouteService(
      readSnapshot: _notificationSnapshot,
      openReminder: _openNotificationReminder,
    );
    _notificationActions = NotificationActionRouteService(
      readQueue: _notifications.pendingNotificationActions,
      readSnapshot: _notificationSnapshot,
      apply: _applyNotificationAction,
      onResult: (outcome, reminder, request) {
        if (!mounted || !_nativeCommandsReady) return;
        final saved = ref.read(remindersByIdProvider)[reminder.id];
        _notificationActionFeedback(
          outcome,
          completedTitle:
              request.actionId == 'complete' && saved?.isCompleted == true
              ? saved!.taskTitle
              : null,
        );
      },
    );
    _actionRuntimeGate.register(
      _notificationActions,
      () => _notificationActions.setReady(false),
    );
    _notificationActionSubscription = _notifications.onNotificationAction
        .listen((_) => _drainNotificationActions());
    _notificationSubscription = _notifications.onNotificationPayload.listen(
      _receiveNotificationPayload,
    );
    if (_supportsLiveActivities) {
      ChannelLiveReminderBackend.channel.setMethodCallHandler((call) async {
        if (call.method == 'openReminder' && call.arguments is String) {
          _receiveLivePayload(call.arguments as String);
        }
      });
      unawaited(
        ChannelLiveReminderBackend.channel
            .invokeMethod<String>('initialize')
            .then((payload) {
              if (payload != null && mounted) _receiveLivePayload(payload);
            })
            .catchError((Object _) {}),
      );
    }
    for (final payload in _notifications.takePendingNotificationPayloads()) {
      _receiveNotificationPayload(payload);
    }
    if (widget.initialProtocolRoute != null) {
      _pendingProtocolRoute = widget.initialProtocolRoute;
    }
    if (_supportsAndroidProtocol) {
      unawaited(_androidProtocol.initialize(onRoute: _receiveProtocolRoute));
    } else if (_supportsProtocol) {
      WindowsProtocolService.initialize(
        onRoute: _receiveProtocolRoute,
        onUpgradeExit: () async {
          await _upgradeExit?.request();
        },
        onSessionEnd: _closeStorageAndExit,
      );
    }
    _recovery.addListener(_onRecoveryChanged);
    _prepareNotificationRoutes();
    WidgetsBinding.instance.addObserver(this);
    if (_isDesktop) {
      windowManager.addListener(this);
      trayManager.addListener(this);
      _initTray();
    }
  }

  void _onRecoveryChanged() {
    final phase = _recovery.state.phase;
    final enteringRecovery =
        _lastRecoveryPhase == RecoveryPhase.idle && phase != RecoveryPhase.idle;
    if (enteringRecovery) {
      _macMenu?.invalidate();
      _pendingProtocolRoute = null;
      _openProtocolTaskId = null;
      _androidProtocol.invalidatePendingInitialization();
      _shareEpoch++;
      _sharesAvailable = false;
      _shareDrain = null;
      _sharedInboxRoute = null;
      _sharedInboxWanted = false;
      if (_supportsPlatformShares) {
        unawaited(_platformShares.resetForRecovery().catchError((Object _) {}));
      }
      if (_supportsLiveActivities) {
        _pendingLivePayload = null;
        _openLiveIdentity = null;
        unawaited(
          ref
              .read(liveReminderServiceProvider)
              .stop()
              .catchError((Object _) {}),
        );
      }
    }
    _lastRecoveryPhase = phase;
    _routeInitialization++;
    _routeDataReady = false;
    _routeDataGeneration = null;
    _syncMacMenu();
    _routeReminders = null;
    _notificationRoutes.setReady(
      false,
      // Only discard clicks from before recovery. Notifications rebuilt with
      // the new epoch may be clicked while providers or navigation are loading;
      // keep them queued and reject any old epoch at the final readiness check.
      discardPending: enteringRecovery,
    );
    unawaited(_notificationActions.setReady(false));
    if (_navigationEpoch != _recovery.navigationEpoch) {
      _navigationEpoch = _recovery.navigationEpoch;
      // Reusing this GlobalKey would reparent the previous Navigator and retain
      // stale editors even though MaterialApp has a new recovery epoch key.
      _navigatorKey = GlobalKey<NavigatorState>();
    }
    if (phase == RecoveryPhase.idle) {
      _prepareNotificationRoutes();
    }
  }

  Future<void> _prepareNotificationRoutes() async {
    if (_recovery.state.phase != RecoveryPhase.idle) return;
    final initialization = ++_routeInitialization;
    final database = _database;
    try {
      final generation = database.captureGeneration();
      final bootstrapLang = database.peekBootstrapLanguage(generation);
      if (bootstrapLang != null) {
        _notifications.seedInitialLanguage(bootstrapLang);
      }
      final reminders = ref.read(remindersProvider.notifier);
      await Future.wait([reminders.ready, _notifications.init()]);
      if (!mounted ||
          initialization != _routeInitialization ||
          _recovery.state.phase != RecoveryPhase.idle ||
          !database.isCurrent(generation) ||
          !identical(reminders, ref.read(remindersProvider.notifier))) {
        return;
      }
      _routeDataGeneration = generation;
      _routeReminders = reminders;
      _routeDataReady = true;
      unawaited(_syncNotificationLanguage());
      _drainNotificationActions();
      _syncLiveReminder();
      _syncMacMenu();
      StartupTrace.mark('notifications_ready');
      _scheduleNotificationRoutes();
      if (_supportsPlatformShares) unawaited(_initializeSharedTexts());
      if (_globalCapture != null) {
        unawaited(_globalCapture!.start(_activateGlobalCapture));
      }
      if (_pendingProtocolRoute != null) {
        _scheduleProtocolRoute();
      }
      if (!_storageHygieneStarted) {
        _storageHygieneStarted = true;
        unawaited(_runStartupStorageHygiene(generation));
      }
    } catch (error) {
      // Recovery/read errors are handled by their owning screens. A route is
      // never allowed to bypass a failed load by treating an empty list as data.
      debugPrint('Notification routes unavailable: $error');
      StartupTrace.fail('notification_routes');
    }
  }

  Future<void> _runStartupStorageHygiene(DataGeneration generation) async {
    try {
      await _storageMaintenance.runStartupMaintenance(
        generation,
        isActive: () => mounted,
      );
    } catch (_) {
      // Background hygiene is strictly best-effort and never blocks startup.
    }
  }

  @override
  void didHaveMemoryPressure() {
    unawaited(
      _storageMaintenance.trimIdleMemory(_routeDataGeneration, urgent: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _notifications.setAppActive(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) {
      _scheduleSharedTexts();
      _syncLiveReminder();
      _drainNotificationActions();
      unawaited(_syncNotificationLanguage());
      unawaited(
        ref
            .read(notificationPermissionPolicyProvider.notifier)
            .refreshOsStatus(),
      );
      if (_pendingProtocolRoute != null) {
        _scheduleProtocolRoute();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_storageMaintenance.trimIdleMemory(_routeDataGeneration));
    }
  }

  @override
  void dispose() {
    unawaited(_globalCapture?.pause().catchError((Object _) {}));
    _shareEpoch++;
    _platformShares.dispose();
    if (identical(_sharedCommand.open, _openSharedCommand)) {
      _sharedCommand.open = null;
    }
    _macMenu?.dispose();
    if (_supportsLiveActivities) {
      ChannelLiveReminderBackend.channel.setMethodCallHandler(null);
    }
    if (_supportsAndroidProtocol) {
      _androidProtocol.dispose();
    } else if (_supportsProtocol) {
      WindowsProtocolService.dispose();
    }
    _routeInitialization++;
    _recovery.removeListener(_onRecoveryChanged);
    unawaited(_notificationSubscription?.cancel());
    unawaited(_notificationActionSubscription?.cancel());
    _actionRuntimeGate.unregister(_notificationActions);
    _notificationActions.dispose();
    _notifications.detachNotificationActionReceiver();
    _notificationRoutes.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (_isDesktop) {
      windowManager.removeListener(this);
      trayManager.removeListener(this);
      unawaited(DesktopWindowService.flush(_database));
    }
    super.dispose();
  }

  // --- WindowListener Methods ---
  @override
  void onWindowClose() async {
    if (!_isDesktop) return;
    if (_upgradeExit?.inProgress ?? false) return;
    if (ref.read(recoveryCoordinatorProvider).state.working) return;
    try {
      await DesktopWindowService.flush(_database);
      // Hide window instead of closing
      bool isPreventClose = await windowManager.isPreventClose();
      if (isPreventClose) {
        _notifications.setAppActive(false);
        await windowManager.hide();
        unawaited(_storageMaintenance.trimIdleMemory(_routeDataGeneration));
      }
    } catch (_) {}
  }

  @override
  void onWindowMoved() {
    if (!_isDesktop) return;
    _handleWindowBoundsChanged();
  }

  @override
  void onWindowResized() {
    if (!_isDesktop) return;
    _handleWindowBoundsChanged();
  }

  @override
  void onWindowMaximize() {
    if (!_isDesktop) return;
    _handleWindowMaximizeChanged(true);
  }

  @override
  void onWindowUnmaximize() {
    if (!_isDesktop) return;
    _handleWindowMaximizeChanged(false);
  }

  // --- TrayListener Methods ---
  @override
  void onTrayIconMouseDown() {
    if (!_isDesktop) return;
    try {
      // Bring to front on single click
      windowManager.show();
      windowManager.focus();
    } catch (_) {}
  }

  @override
  void onTrayIconRightMouseDown() {
    if (!_isDesktop) return;
    try {
      trayManager.popUpContextMenu();
    } catch (_) {}
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (!_isDesktop) return;
    try {
      if (menuItem.key == 'show_window') {
        windowManager.show();
        windowManager.focus();
      } else if (menuItem.key == 'exit_app') {
        if (_upgradeExit?.inProgress ?? false) return;
        if (ref.read(recoveryCoordinatorProvider).state.working) {
          windowManager.show();
          windowManager.focus();
          return;
        }
        try {
          trayManager.destroy();
        } catch (_) {}
        unawaited(_closeStorageAndExit());
      }
    } catch (_) {}
  }

  @override
  Future<bool> didPopRoute() async =>
      ref.read(recoveryCoordinatorProvider).state.phase != RecoveryPhase.idle;

  @override
  Widget build(BuildContext context) {
    ref.listen(
      workspaceDraftsProvider.select(SharedTextInbox.count),
      (_, _) => _scheduleSharedTexts(),
    );
    final uiScale = ref.watch(uiScaleProvider);
    final displaySettings = ref.watch(
      settingsProvider.select(
        (s) => (language: s.language, appearance: s.appearance),
      ),
    );
    ref.listen(settingsProvider.select((settings) => settings.language), (
      _,
      _,
    ) {
      unawaited(_syncNotificationLanguage());
      _syncMacMenu();
    });
    if (_supportsLiveActivities) {
      ref.listen(remindersProvider, (_, _) => _syncLiveReminder());
      ref.listen(
        settingsProvider.select((settings) => settings.language),
        (_, _) => _syncLiveReminder(),
      );
    }
    final recovery = ref.watch(recoveryCoordinatorProvider);
    final recoveryState = recovery.state;

    return MaterialApp(
      // Discard old editors, pending Undo, draft settings and navigation state
      // only after the data decision and provider reload have completed.
      key: ValueKey(recovery.navigationEpoch),
      navigatorKey: _navigatorKey,
      title: 'DontForget',
      debugShowCheckedModeBanner: false,
      locale: Locale(displaySettings.language),
      localizationsDelegates: const [
        AppLocalizationsDelegate(),
        AppMaterialLocalizationsDelegate(),
        AppWidgetsLocalizationsDelegate(),
        AppCupertinoLocalizationsDelegate(),
      ],
      supportedLocales: const [
        Locale('en', ''),
        Locale('zh', ''),
        Locale('ja', ''),
      ],
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: AppTheme.mode(displaySettings.appearance),
      builder: (context, child) {
        // MaterialApp can finish replacing its Navigator a frame after the
        // provider future becomes ready. Retry from this subtree's build so a
        // queued click is not stranded by an earlier null currentState check.
        _scheduleNotificationRoutes();
        _scheduleLiveRoute();
        if (_sharedInboxWanted && !_sharedInboxFramePending) {
          _sharedInboxFramePending = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _sharedInboxFramePending = false;
            if (mounted && _sharedInboxWanted) _openSharedInbox();
          });
        }
        Widget content = InlineFeedback(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                excluding: recoveryState.working,
                child: ExcludeFocus(
                  excluding: recoveryState.working,
                  child: IgnorePointer(
                    ignoring: recoveryState.working,
                    child: child!,
                  ),
                ),
              ),
              if (recoveryState.working)
                RecoveryOutcomeScreen(
                  phase: recoveryState.phase,
                  rollbackDirectory: null,
                  onContinue: () {},
                  onExit: () {},
                ),
            ],
          ),
        );
        if ((uiScale - 1.0).abs() >= 0.005) {
          final media = MediaQuery.of(context);
          final baseScale = media.textScaler.scale(14.0) / 14.0;
          content = MediaQuery(
            data: media.copyWith(
              textScaler: TextScaler.linear(
                (baseScale * uiScale).clamp(0.75, 2.40),
              ),
            ),
            child: content,
          );
        }
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _handlePointerSignal,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleZoomKeyEvent,
            child: content,
          ),
        );
      },
      home: recoveryState.terminal
          ? RecoveryOutcomeScreen(
              phase: recoveryState.phase,
              rollbackDirectory: recoveryState.rollbackDirectory,
              onContinue: recovery.acknowledge,
              onExit: () => exit(1),
            )
          : const HomeScreen(),
    );
  }
}
