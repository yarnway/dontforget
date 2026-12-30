import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show DartPluginRegistrant, IsolateNameServer;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import '../models/reminder.dart';
import '../models/notification_payload.dart';
import '../data/database_helper.dart';
import 'context_trigger_service.dart';
import 'notification_journal.dart';
import 'macos_notification_scheduler.dart';
import 'startup_trace.dart';
import 'system_notification_reader.dart';
import 'notification_window.dart';
import 'pending_notification_actions.dart';
import 'notification_action_presentation.dart';
import 'windows_toast.dart';

part 'notification_policy.dart';
part 'notification_delivery.dart';

const _notificationActionPort = 'dontforget.notification_actions.v1';

/// Delivery scope chosen by the user for this device.
/// [always] schedules background/tray OS notifications in addition to in-app alerts.
/// [whileUsing] delivers notifications only while the app is open and active.
/// [off] disables OS notifications and desktop toasts until re-enabled.
enum NotificationDeliveryScope { always, whileUsing, off }

/// This callback runs without StorageBootstrap. It must only persist an intent;
/// it never constructs a database helper or touches business storage.
@pragma('vm:entry-point')
void notificationActionBackground(NotificationResponse response) async {
  DartPluginRegistrant.ensureInitialized();
  final payload = NotificationPayload.tryParse(response.payload);
  final action = response.actionId;
  if (payload == null ||
      action == null ||
      !NotificationActionRequest.isSupported(action)) {
    return;
  }
  try {
    final queue = await PendingNotificationActions.open();
    await queue.enqueue(
      NotificationActionRequest(
        payload: payload,
        actionId: action,
        occurredAt: DateTime.now(),
      ),
    );
    IsolateNameServer.lookupPortByName(_notificationActionPort)?.send(null);
  } catch (_) {
    // A failed file write is never permission to open user data here.
  }
}

abstract class _NotificationServiceBase {
  _NotificationServiceBase._internal(DatabaseHelper database)
    : _isTesting = false,
      flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin(),
      usesNativeNotifications = !Platform.isWindows && !Platform.isLinux,
      nativePendingLimit = NotificationWindow.platformLimit,
      macScheduler = Platform.isMacOS
          ? const MacOSNotificationScheduler()
          : null,
      _database = database,
      pendingActionStore = (() async => PendingNotificationActions.forDirectory(
        await database.notificationActionQueueDirectory,
      )),
      _readDatasetEpoch = database.readNotificationEpoch;

  _NotificationServiceBase._forTesting(
    this.flutterLocalNotificationsPlugin, {
    required this.usesNativeNotifications,
    DateTime Function()? now,
    Future<String> Function()? readDatasetEpoch,
    DatabaseHelper? database,
    this.macScheduler,
    this.nativePendingLimit,
    this.pendingActionStore,
    this.windowsToastHandler,
  }) : _isTesting = true,
       _now = now ?? DateTime.now,
       _database = database,
       _readDatasetEpoch =
           readDatasetEpoch ??
           database?.readNotificationEpoch ??
           _testDatasetEpoch;

  final bool _isTesting;
  Future<void> Function(
    String title,
    String body, {
    bool playSound,
    String? launchUri,
    String? completeActionTitle,
    String? completeActionUri,
    String? snoozeActionTitle,
    String? snoozeActionUri,
  })? windowsToastHandler;

  // Explicit settings-page readback only: no startup polling, scheduling,
  // journal writes, permission prompts or notification cancellation.
  Future<SystemNotificationSnapshot> readSystemNotifications() =>
      SystemNotificationReader(
        flutterLocalNotificationsPlugin,
        supported: usesNativeNotifications,
      ).read();
  final _nativeWaiters = Queue<Completer<void>>();
  int _activeNative = 0;

  Future<void> _runNative(Future<void> Function() action) async {
    if (_activeNative >= NotificationService.nativeConcurrency) {
      final waiter = Completer<void>();
      _nativeWaiters.addLast(waiter);
      await waiter.future;
    } else {
      _activeNative++;
    }
    try {
      await action();
    } finally {
      if (_nativeWaiters.isNotEmpty) {
        // Transfer the permit directly; a new arrival cannot steal it.
        _nativeWaiters.removeFirst().complete();
      } else {
        _activeNative--;
      }
    }
  }

  final DatabaseHelper? _database;
  Future<void>? _journalPreparation;
  String? _journalEpoch;

  Future<void> _prepareJournal() async {
    final database = _database;
    if (database == null || !usesNativeNotifications) return;
    if (!_initialized) throw StateError('Notification initialization failed.');
    final epoch = await _readDatasetEpoch();
    if (_journalEpoch == epoch) return;
    if (_journalPreparation != null) {
      await _journalPreparation;
      return _prepareJournal();
    }
    final operation = database.withNotificationJournal((journal) async {
      final snapshot = await journal.read();
      if (snapshot == null || snapshot.epoch != epoch) {
        // One-time migration from VM hashCode IDs, or a restored data set.
        // Mark completion only after cancellation returns. A crash repeats
        // cancellation safely before any new IDs can be submitted.
        await flutterLocalNotificationsPlugin.cancelAll();
        await journal.reset(epoch);
      }
      _journalEpoch = epoch;
    });
    _journalPreparation = operation;
    try {
      await operation;
    } finally {
      _journalPreparation = null;
    }
  }

  Future<void> _journalNative(
    String id,
    Future<void> Function(int nativeId) action, {
    Reminder? schedule,
  }) async {
    final database = _database;
    if (database == null) {
      return _runNative(() => action(stableNotificationId(id)));
    }
    await init();
    await _prepareJournal();
    final epoch = _journalEpoch!;
    final entry = await database.withNotificationJournal(
      (j) => j.begin(
        epoch,
        id,
        action: schedule == null ? 'cancel' : 'schedule',
        triggerUtcMicros: schedule?.triggerTime?.toUtc().microsecondsSinceEpoch,
        noticeRevision: schedule?.noticeRevision,
        attemptedAt: _now(),
      ),
    );
    Future<void> record(String status) => database.withNotificationJournal(
      (j) => j.record(
        epoch,
        id,
        action: schedule == null ? 'cancel' : 'schedule',
        status: status,
        triggerUtcMicros: schedule?.triggerTime?.toUtc().microsecondsSinceEpoch,
        noticeRevision: schedule?.noticeRevision,
        attemptedAt: _now(),
      ),
    );
    try {
      await _runNative(() => action(entry.nativeId));
      await record('submitted');
      if (StartupTrace.retryEnabled) {
        StartupTrace.notificationEvent('native_submitted', {
          'native_id': entry.nativeId,
          'action': schedule == null ? 'cancel' : 'schedule',
        });
      }
    } catch (error) {
      // A failed result write leaves a durable pending intent. Preserve the
      // original native error if even failure bookkeeping cannot be written.
      try {
        await record('failed');
      } catch (_) {}
      if (StartupTrace.retryEnabled) {
        final details = error is PlatformException && error.details is Map
            ? error.details as Map
            : null;
        StartupTrace.notificationEvent('native_failed', {
          'native_id': entry.nativeId,
          'action': schedule == null ? 'cancel' : 'schedule',
          'error_type': error.runtimeType.toString(),
          if (error is PlatformException) 'platform_code': error.code,
          if (details?['domain'] is String) 'os_domain': details!['domain'],
          if (details?['code'] is int) 'os_code': details!['code'],
        });
      }
      rethrow;
    }
  }

  static Future<String> _testDatasetEpoch() async =>
      '00000000-0000-4000-8000-000000000001';

  final Future<String> Function() _readDatasetEpoch;
  final Future<PendingNotificationActions> Function()? pendingActionStore;
  final _actionSignals = StreamController<void>.broadcast();
  Stream<void> get onNotificationAction => _actionSignals.stream;
  ReceivePort? _actionPort;

  void attachNotificationActionReceiver() {
    if (pendingActionStore == null || _actionPort != null) return;
    final port = ReceivePort();
    if (IsolateNameServer.registerPortWithName(port.sendPort, _notificationActionPort)) {
      _actionPort = port;
      port.listen((_) => _actionSignals.add(null));
    } else {
      port.close();
    }
  }

  void detachNotificationActionReceiver() {
    if (_actionPort == null) return;
    IsolateNameServer.removePortNameMapping(_notificationActionPort);
    _actionPort!.close();
    _actionPort = null;
  }

  Future<PendingNotificationActions?> pendingNotificationActions() async =>
      pendingActionStore == null ? null : await pendingActionStore!();

  Future<void> _receiveAction(
    NotificationActionRequest request, {
    String? encodedPayload,
  }) async {
    try {
      final queue = await pendingNotificationActions();
      if (queue == null) {
        return; // Test instances must explicitly inject a temp.
      }
      final mac = macScheduler;
      if (mac != null) {
        try {
          final nativeTime = await mac.takeResponseOccurredAt(
            payload: encodedPayload ?? request.payload.encode(),
            actionId: request.actionId,
          );
          if (nativeTime != null &&
              nativeTime.microsecondsSinceEpoch > 0 &&
              !nativeTime.isAfter(request.occurredAt)) {
            request = NotificationActionRequest(
              payload: request.payload,
              actionId: request.actionId,
              occurredAt: nativeTime,
            );
          }
        } catch (_) {
          // Older native hosts and unavailable/evicted context retain Dart's
          // observation time. They cannot prove the original native time.
        }
      }
      await queue.enqueue(request);
      _actionSignals.add(null);
    } catch (_) {
      debugPrint('Notification action could not be queued.');
    }
  }

  String? _datasetEpoch;
  String? get datasetEpoch => _datasetEpoch;
  final _payloads = StreamController<String>.broadcast();
  final List<String> _pendingPayloads = [];
  Stream<String> get onNotificationPayload => _payloads.stream;
  List<String> takePendingNotificationPayloads() {
    final pending = List<String>.of(_pendingPayloads);
    _pendingPayloads.clear();
    return pending;
  }

  void _receiveNotificationResponse(NotificationResponse response) {
    final action = response.actionId;
    if (action != null && action.isNotEmpty) {
      final payload = NotificationPayload.tryParse(response.payload);
      if (payload != null && NotificationActionRequest.isSupported(action)) {
        unawaited(
          _receiveAction(
            NotificationActionRequest(
              payload: payload,
              actionId: action,
              occurredAt: _now(),
            ),
            encodedPayload: response.payload,
          ),
        );
      }
      return;
    }
    if (response.notificationResponseType !=
            NotificationResponseType.selectedNotification ||
        (response.actionId?.isNotEmpty ?? false)) {
      return;
    }
    final payload = response.payload;
    if (NotificationPayload.tryParse(payload) == null) return;
    if (_payloads.hasListener) {
      _payloads.add(payload!);
    } else {
      if (_pendingPayloads.length >= 32) _pendingPayloads.removeAt(0);
      _pendingPayloads.add(payload!);
    }
  }

  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin;
  final MacOSNotificationScheduler? macScheduler;
  final bool usesNativeNotifications;
  final int? nativePendingLimit;
  final _nativeWindow = <String, ({DateTime? trigger, String? signature})>{};
  String? _nativeWindowEpoch;
  Future<void> _windowTail = Future.value();
  int _windowMutation = 0, _windowReconciled = -1;
  DateTime Function() _now = DateTime.now;
  Future<void>? _initialization;
  bool _initialized = false;
  bool _maintenance = false;
  bool _maintenanceReady = false;
  Future<void>? _pausing;
  bool _strictFailures = false;
  final Set<Future<void>> _operations = {};

  bool get isPausedForMaintenance => _maintenance;

  Future<void> _track(Future<void> Function() action) {
    final result = Future<void>.sync(action);
    late final Future<void> settled;
    settled = result
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() => _operations.remove(settled));
    _operations.add(settled);
    return result;
  }

  /// Stops timer delivery immediately, drains scheduling already in flight,
  /// then cancels native requests. A plugin error deliberately leaves it paused.
  Future<void> pauseForMaintenance() {
    if (_strictFailures) {
      return Future.error(
        StateError('Notification rebuilding is in progress.'),
      );
    }
    if (_pausing != null) return _pausing!;
    _maintenance = true;
    _maintenanceReady = false;
    _invalidateTimers();
    return _pausing = _drainAndCancelAll().whenComplete(() => _pausing = null);
  }

  Future<void> _drainAndCancelAll() async {
    await Future.wait(List<Future<void>>.of(_operations));
    await Future.wait(List<Future<void>>.of(_nativeOperations.values));
    if (usesNativeNotifications) {
      await flutterLocalNotificationsPlugin.cancelAll();
    }
    _maintenanceReady = true;
  }

  void _invalidateTimers() {
    _revisions.clear();
    _scheduledReminders.clear();
    _nativeWindow.clear();
    _nativeWindowEpoch = null;
    _windowMutation++;
    _windowReconciled = -1;
    for (final timer in _activeTimers.values) {
      timer.cancel();
    }
    _activeTimers.clear();
  }

  /// Caller supplies the final database state after commit or rollback. Errors
  /// are observable here, unlike legacy best-effort UI notification requests.
  Future<void> resumeFromReminders(Iterable<Reminder> reminders) async {
    if (!_maintenance || !_maintenanceReady || _strictFailures) {
      throw StateError('Notification maintenance is not ready to resume.');
    }
    _strictFailures = true;
    try {
      _datasetEpoch = await _readDatasetEpoch();
      if (_database != null && usesNativeNotifications) await init();
      final startedAt = _now();
      if (usesNativeNotifications && nativePendingLimit != null) {
        for (final reminder in reminders) {
          if (reminder.canNotify &&
              reminder.noticeAcknowledgedAt == null &&
              (reminder.triggerTime?.isAfter(startedAt) ?? false)) {
            _windowMutation++;
            final revision = ++_nextRevision;
            _revisions[reminder.id] = revision;
            _activeTimers.remove(reminder.id)?.cancel();
            _scheduledReminders[reminder.id] = reminder;
          }
        }
        await init();
        if (!_initialized) {
          throw StateError('Native notification initialization failed.');
        }
        await _reconcileNativeWindow(strict: true);
      } else {
        final batch = <Future<void>>[];
        for (final reminder in reminders) {
          if (reminder.canNotify &&
              reminder.noticeAcknowledgedAt == null &&
              (reminder.triggerTime?.isAfter(startedAt) ?? false)) {
            batch.add(_scheduleReminder(reminder));
            if (batch.length == NotificationService.reconciliationBatchSize) {
              // Default Future.wait drains every admitted task on failure before
              // cleanup cancels all native requests. No later batch is admitted.
              await Future.wait(batch);
              batch.clear();
            }
          }
        }
        await Future.wait(batch);
      }
      _maintenance = false;
      _maintenanceReady = false;
      // Timers start only after the whole rebuild succeeds. An occurrence that
      // became due while native scheduling was blocked is delivered once now.
      for (final reminder in _scheduledReminders.values) {
        _armTimer(reminder, _revisions[reminder.id]!);
      }
    } catch (_) {
      _invalidateTimers();
      _maintenanceReady = false;
      if (usesNativeNotifications) {
        try {
          await flutterLocalNotificationsPlugin.cancelAll();
          _maintenanceReady = true;
        } catch (_) {
          // The caller keeps recovery blocked and can retry reconciliation.
        }
      } else {
        _maintenanceReady = true;
      }
      rethrow;
    } finally {
      _strictFailures = false;
    }
  }

  final Map<String, Timer> _activeTimers = {};
  final Map<String, int> _revisions = {};
  final Map<String, Future<void>> _nativeOperations = {};
  final Map<String, Reminder> _scheduledReminders = {};
  int _nextRevision = 0;
  final StreamController<Reminder> _reminderDueController =
      StreamController<Reminder>.broadcast();
  bool _isImmersiveModeActive = false;
  NotificationDeliveryScope _deliveryScope = NotificationDeliveryScope.always;
  bool _isAppActive = true;
  String _notificationLanguage = 'en';
  String? _registeredNotificationLanguage;
  bool _languageNeedsReconcile = false;
  Future<void> _languageTail = Future.value();

  Stream<Reminder> get onReminderDue => _reminderDueController.stream;

  Future<void> scheduleReminderStrict(Reminder reminder);
  Future<void> _scheduleReminder(Reminder reminder, {bool strict = false});
  Future<void> _reconcileNativeWindow({required bool strict});
  void _armTimer(Reminder reminder, int revision);
  Future<void> _cancelNative(String id, {bool strict = false});

  Future<void> init() {
    // UI route readiness calls init repeatedly. Reuse the completed native
    // initialization instead of reopening local files on every widget build.
    // Native mutations still read the durable epoch in _prepareJournal, and
    // recovery refreshes _datasetEpoch before requesting initialization.
    if (_initialized &&
        (_database == null ||
            !usesNativeNotifications ||
            (_journalEpoch != null && _journalEpoch == _datasetEpoch))) {
      return _initialization!;
    }
    return _track(() async {
      await _initializeOnce();
      if (_database != null && usesNativeNotifications && !_initialized) {
        throw StateError('Native notification initialization failed.');
      }
      // Capture cold-launch payloads before migration removes legacy notices.
      // Even an empty database needs this migration, otherwise old IDs from a
      // failed deletion could survive indefinitely with nothing to reschedule.
      if (_initialized && (!_maintenance || _strictFailures)) {
        await _prepareJournal();
      }
    });
  }

  Future<void> _initializeOnce() {
    if (_initialization != null) return _initialization!;
    late final Future<void> pending;
    pending = _initialize().whenComplete(() {
      if (!_initialized && identical(_initialization, pending)) {
        _initialization = null;
      }
    });
    return _initialization = pending;
  }

  Future<void> _initialize({bool rethrowFailures = false}) async {
    final language = _notificationLanguage;
    try {
      tz.setLocalLocation(tz.UTC);
      _datasetEpoch = await _readDatasetEpoch();

      if (usesNativeNotifications) {
        final initialized = await _initializeNativePlugin(language);
        // In plugin 17.2.x Darwin returns the authorization request result.
        // With every request flag false it returns false after successfully
        // registering callbacks. Android's false still means initialization
        // failed; exceptions on every platform remain failures.
        final darwin =
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS;
        if (initialized == false && !darwin) {
          throw StateError('Native notification initialization failed.');
        }
        final launch = await flutterLocalNotificationsPlugin
            .getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true &&
            launch?.notificationResponse != null) {
          _receiveNotificationResponse(launch!.notificationResponse!);
        }
      }
      _registeredNotificationLanguage = language;
      _initialized = true;
    } catch (e) {
      if (_strictFailures || rethrowFailures) rethrow;
      debugPrint('Notification init error: $e');
    }
  }

  Future<bool?> _initializeNativePlugin(String language) async {
    InitializationSettings buildSettings(String androidDefaultIcon) =>
        InitializationSettings(
          android: AndroidInitializationSettings(androidDefaultIcon),
          iOS: DarwinInitializationSettings(
            requestSoundPermission: false,
            requestBadgePermission: false,
            requestAlertPermission: false,
            notificationCategories: NotificationActionPresentation.categories(
              'ios',
              language,
            ),
          ),
          macOS: DarwinInitializationSettings(
            requestSoundPermission: false,
            requestBadgePermission: false,
            requestAlertPermission: false,
            notificationCategories: NotificationActionPresentation.categories(
              'macos',
              language,
            ),
          ),
        );

    try {
      return await flutterLocalNotificationsPlugin.initialize(
        buildSettings('ic_stat_dontforget'),
        onDidReceiveNotificationResponse: _receiveNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationActionBackground,
      );
    } on PlatformException catch (e) {
      if (e.code != 'invalid_icon') rethrow;
      debugPrint(
        'Primary Android notification icon missing; falling back to @mipmap/ic_launcher: $e',
      );
      return flutterLocalNotificationsPlugin.initialize(
        buildSettings('@mipmap/ic_launcher'),
        onDidReceiveNotificationResponse: _receiveNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            notificationActionBackground,
      );
    }
  }
}

class NotificationService extends _NotificationServiceBase
    with _NotificationPolicy, _NotificationDelivery {
  static final _instances = Expando<NotificationService>();

  // Journal admission and OS concurrency are independent: larger groups can
  // share durable writes without flooding the platform notification plugin.
  static const reconciliationBatchSize = 256;
  static const nativeConcurrency = 32;

  factory NotificationService() =>
      NotificationService.forDatabase(DatabaseHelper.instance);

  factory NotificationService.forDatabase(DatabaseHelper database) =>
      _instances[database] ??= NotificationService._internal(database);

  NotificationService._internal(super.database) : super._internal();

  @visibleForTesting
  NotificationService.forTesting(
    super.flutterLocalNotificationsPlugin, {
    required super.usesNativeNotifications,
    super.now,
    super.readDatasetEpoch,
    super.database,
    super.macScheduler,
    super.nativePendingLimit,
    super.pendingActionStore,
    super.windowsToastHandler,
  }) : super._forTesting();
}
