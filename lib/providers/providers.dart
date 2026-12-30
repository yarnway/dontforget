import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show DatabaseExecutor;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/database_helper.dart';
import '../models/reminder.dart';
import '../models/ordinary_series.dart';
import '../models/notification_payload.dart';
import '../models/task_details.dart';
import '../models/task_metadata_patch.dart';
import '../models/medication_plan.dart';
import '../models/departure_plan.dart';
import '../services/departure_weather_service.dart';
import '../models/notification_schedule_status.dart';
import '../services/notification_schedule_reader.dart';
import '../services/notification_permission_service.dart';
import '../services/task_attachment_files.dart';
import '../services/notification_service.dart';
import '../services/notification_window.dart';
import '../services/notification_journal.dart';
import '../services/startup_trace.dart';
import '../services/lan_sync_service.dart';
import '../models/study_plan_group.dart';
import '../services/study_plan_service.dart';
import '../services/study_schedule_service.dart';
import '../services/learning_queue_service.dart';
import '../services/word_archive_cleanup_service.dart';
import '../models/vocabulary_entry.dart';
import '../services/dynamic_urgency_service.dart';
import '../services/bidirectional_link_service.dart';
import '../services/capture_automation_policy.dart';
import '../services/scheduled_task_reminder.dart';
import '../services/shared_minute_clock.dart';
import '../services/shared_text_inbox.dart';
import 'database_provider.dart';
import 'focus_context_providers.dart';

export 'database_provider.dart';
export 'focus_context_providers.dart';
export 'media_records_provider.dart';
export 'notification_permission_policy_provider.dart';
export 'settings_provider.dart';

part 'task_management.dart';
part 'study_plan_management.dart';
part 'task_attachments.dart';
part 'departure_routines.dart';
part 'ordinary_routines.dart';
part 'routine_dates.dart';
part 'capture_routines.dart';
part 'reminders_notification_sync.dart';
part 'reminders_occurrence_actions.dart';
part 'reminders_linking_and_urgency.dart';

final departureWeatherProvider = Provider<DepartureWeatherService>((ref) {
  final service = DepartureWeatherService();
  ref.onDispose(service.dispose);
  return service;
});

/// Single shared minute-aligned foreground clock for workspace overview, board,
/// and search views. Eliminates duplicate drifting 1-minute timers.
final sharedMinuteClockProvider = Provider<SharedMinuteClock>((ref) {
  final clock = SharedMinuteClock();
  ref.onDispose(clock.dispose);
  return clock;
});

final studyPlanServiceProvider = Provider<StudyPlanService>((ref) {
  final service = StudyPlanService();
  ref.onDispose(service.dispose);
  return service;
});

final _notificationScheduleReaderProvider =
    Provider<NotificationScheduleReader>((ref) {
      return NotificationScheduleReader(
        ref.read(databaseHelperProvider),
        nativePendingLimit: NotificationWindow.platformLimit,
        isSuppressed: (task) =>
            ref.read(notificationServiceProvider).isSuppressed(task),
      );
    });

/// Reading settings must not instantiate the reminder scheduling controller.
final notificationScheduleStatusReaderProvider =
    Provider<Future<NotificationScheduleStatus> Function()>((ref) {
      return ref.read(_notificationScheduleReaderProvider).read;
    });

final reminderScheduleReaderProvider =
    Provider<Future<ReminderSchedulePhase> Function(Reminder)>((ref) {
      return ref.read(_notificationScheduleReaderProvider).readReminder;
    });

final notificationPermissionReaderProvider =
    Provider<Future<NotificationPermissionSnapshot> Function()>((ref) {
      return NotificationPermissionService().refresh;
    });

final routineScheduleStatusReaderProvider =
    Provider<Future<NotificationScheduleStatus> Function(String)>((ref) {
      final reader = ref.read(_notificationScheduleReaderProvider);
      return (planId) => reader.read(planId: planId);
    });

final remindersProvider =
    StateNotifierProvider<RemindersNotifier, List<Reminder>>((ref) {
      return RemindersNotifier(
        ref.read(databaseHelperProvider),
        notifications: ref.read(notificationServiceProvider),
        runLoadEffects: !ref.read(runtimeRecoveryGateProvider).paused,
      );
    });

/// Derived O(1) lookup index for reminders to avoid O(N) scans inside card/detail widgets.
final remindersByIdProvider = Provider<Map<String, Reminder>>((ref) {
  final list = ref.watch(remindersProvider);
  return {for (final r in list) r.id: r};
});

/// Shared derived list of visible workspace items so HomeScreen, search, and
/// statistics share one filtered projection and keep downstream List identities
/// stable across unrelated header/composer rebuilds.
final workspaceRemindersProvider = Provider<List<Reminder>>((ref) {
  return ref
      .watch(remindersProvider)
      .where((r) => r.isWorkspaceItem)
      .toList(growable: false);
});

enum ReminderNoticePhase { upcoming, due }

enum ReminderActionDisposition { applied, alreadyApplied, stale }

/// An opaque, generation-bound receipt for exactly one card postponement.
/// Only the mutation transaction can create it from its committed rows.
class ReminderPostponeUndo {
  const ReminderPostponeUndo._(this._before, this._after, this._generation);

  final Reminder _before, _after;
  final DataGeneration _generation;
}

class ReminderActionResult {
  const ReminderActionResult(
    this.disposition, {
    this.reminder,
    this.nativeSyncFailed = false,
    this.postponeUndo,
  });

  final ReminderActionDisposition disposition;
  final Reminder? reminder;
  final bool nativeSyncFailed;
  final ReminderPostponeUndo? postponeUndo;
  bool get accepted => disposition != ReminderActionDisposition.stale;
}

class ReminderBatchResult {
  const ReminderBatchResult({this.changed = 0, this.nativeSyncFailures = 0});
  final int changed;
  final int nativeSyncFailures;
}

class StaleReminderOccurrenceException implements Exception {
  const StaleReminderOccurrenceException();
}

class PinLimitException implements Exception {
  const PinLimitException();
}

enum _ReminderAction {
  acknowledgeUpcoming,
  acknowledgeDue,
  snooze,
  complete,
  skip,
}

abstract class _RemindersNotifierBase extends StateNotifier<List<Reminder>> {
  final DatabaseHelper _dbHelper;
  final NotificationService _notifications;
  late final Future<void> ready;
  Future<void> _operations = Future<void>.value();
  DataGeneration? _stateGeneration;
  final Map<String, DateTime?> _pendingNotificationRetries = {};
  final Set<String> _pendingNotificationCancellations = {};
  String? _notificationRetryCursor;
  final Map<String, DateTime> _departureWeatherAttempts = {};

  _RemindersNotifierBase(this._dbHelper, this._notifications) : super([]);

  // Capture at enqueue time, not when an older queued operation completes.
  // Failed operations reach their caller without poisoning subsequent work.
  Future<T> _enqueue<T>(
    Future<T> Function(DataGeneration generation) operation, {
    DataGeneration? generation,
    bool requiresCurrentState = true,
  }) async {
    final ticket = generation ?? _dbHelper.captureGeneration();
    _dbHelper.checkGeneration(ticket);
    if (requiresCurrentState && _stateGeneration != null) {
      _dbHelper.checkGeneration(_stateGeneration!);
    }
    final result = _operations.then((_) {
      _dbHelper.checkGeneration(ticket);
      if (requiresCurrentState) {
        final stateGeneration = _stateGeneration;
        if (stateGeneration == null) {
          throw const DatabaseAccessException(
            DatabaseAccessError.staleGeneration,
          );
        }
        _dbHelper.checkGeneration(stateGeneration);
      }
      return operation(ticket);
    });
    _operations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  List<Reminder> get _managedReminders => state;

  void _publishManaged(Iterable<Reminder> saved) {
    if (!mounted) return;
    final updates = {for (final item in saved) item.id: item};
    state = [
      for (final item in state) updates.remove(item.id) ?? item,
      ...updates.values,
    ];
  }

  void _publish(Iterable<Reminder> saved) {
    if (!mounted) return;
    final changes = {for (final reminder in saved) reminder.id: reminder};
    state = [for (final item in state) changes[item.id] ?? item];
  }
}

class RemindersNotifier extends _RemindersNotifierBase
    with
        _RemindersNotificationSync,
        _RemindersOccurrenceActions,
        _RemindersLinkingAndUrgency {
  RemindersNotifier(
    DatabaseHelper dbHelper, {
    NotificationService? notifications,
    bool runLoadEffects = true,
  }) : super(
         dbHelper,
         notifications ?? NotificationService.forDatabase(dbHelper),
       ) {
    ready = _enqueue(
      (generation) =>
          _loadReminders(generation, startup: true, runEffects: runLoadEffects),
      requiresCurrentState: false,
    );
    unawaited(ready.then<void>((_) {}, onError: (Object _, StackTrace __) {}));
  }

  Future<void> _loadReminders(
    DataGeneration generation, {
    bool startup = false,
    bool runEffects = true,
  }) async {
    try {
      final cached = startup
          ? _dbHelper.takeBootstrapReminders(generation)
          : null;
      final List<Reminder> list;
      if (cached != null) {
        _dbHelper.checkGeneration(generation);
        if (!mounted) return;
        list = cached;
      } else {
        final rows = await _dbHelper.read(
          generation,
          (db) => db.query('Reminders'),
        );
        _dbHelper.checkGeneration(generation);
        if (!mounted) {
          return;
        }
        list = rows.map(Reminder.fromJson).toList();
      }
      final previousGeneration = _stateGeneration;
      if (previousGeneration != null &&
          !_dbHelper.isCurrent(previousGeneration)) {
        _pendingNotificationRetries.clear();
        _pendingNotificationCancellations.clear();
        _departureWeatherAttempts.clear();
      }
      _stateGeneration = generation;
      state = list;
      StartupTrace.mark('tasks_loaded');
      // Recovery already rebuilt notifications from the committed database.
      // Loading UI state must not reschedule or mutate it a second time.
      if (!runEffects) return;
      if (state.any(
        (r) => r.details.kind == 'departure' && r.details.planId == null,
      )) {
        await _reconcileDepartures(generation, DateTime.now());
      }
      if (state.any(OrdinarySeries.isOwner)) {
        await _reconcileOrdinary(generation, DateTime.now());
      }
      // Promote before scheduling so startup uses the final saved priority.
      await _applyDynamicUrgency(generation, synchronize: false);
      final journalState = await _notificationJournalState(generation);
      final journal = journalState.entries;
      _rememberUnfinished(journal.values);
      // A process can exit between deleting a row and cancelling its OS
      // request. Retained ID allocations let startup find those orphaned
      // requests even when no failed-cancel result was written.
      final existingIds = state.map((r) => r.id).toSet();
      await _startupBatches(
        journal.values.where(
          (entry) =>
              !existingIds.contains(entry.reminderId) &&
              entry.needsCancellation,
        ),
        (entry) async {
          await _dbHelper.runOperation(
            generation,
            () => _synchronizeNotification(
              entry.reminderId,
              generation,
              () => _notifications.cancelReminderStrict(entry.reminderId),
              cancellation: true,
            ),
          );
        },
      );
      final now = DateTime.now();
      await _startupBatches(state, (reminder) async {
        _dbHelper.checkGeneration(generation);
        if (!mounted) {
          return;
        }
        final entry = journal[reminder.id];
        final needsPastCancel = _requiresPastCancellation(reminder, entry, now);
        if (!reminder.canNotify ||
            reminder.noticeAcknowledgedAt != null ||
            reminder.triggerTime == null ||
            needsPastCancel) {
          // When the current-epoch journal is already established and confirms
          // this non-notifiable task has never been scheduled or is already
          // cancelled, skip issuing redundant disk journal + OS cancel IPCs.
          if (journalState.hasCurrentEpoch &&
              !needsPastCancel &&
              !_pendingNotificationCancellations.contains(reminder.id) &&
              (entry == null || !entry.needsCancellation)) {
            return;
          }
          await _dbHelper.runOperation(generation, () async {
            _dbHelper.checkGeneration(generation);
            await _synchronizeReminder(
              reminder,
              generation,
              cancelOverdue: true,
            );
          });
        } else if (reminder.canNotify &&
            reminder.triggerTime != null &&
            reminder.triggerTime!.isAfter(now)) {
          // Restart must not bypass the persisted quiet-retry cooldown for
          // the SAME failed occurrence. Edits, pending crash intents and old
          // failures still reconcile immediately; manual rebuild is immediate.
          if (entry != null &&
              entry.status == 'failed' &&
              entry.action == 'schedule' &&
              entry.triggerUtcMicros ==
                  reminder.triggerTime!.toUtc().microsecondsSinceEpoch &&
              entry.noticeRevision == reminder.noticeRevision) {
            final attempted = DateTime.tryParse(entry.attemptedAt ?? '');
            if (attempted != null &&
                now.difference(attempted).abs() < const Duration(minutes: 1)) {
              if (StartupTrace.retryEnabled) {
                StartupTrace.notificationEvent('startup_failure_cooldown', {
                  'native_id': entry.nativeId,
                  'attempts': entry.attempts,
                });
              }
              return;
            }
          }
          await _dbHelper.runOperation(generation, () async {
            _dbHelper.checkGeneration(generation);
            await _synchronizeReminder(reminder, generation);
          });
        }
      });
    } catch (error, stack) {
      // Generation/maintenance failures must reach startup and mutation callers.
      _dbHelper.checkGeneration(generation);
      if (startup) {
        rethrow;
      }
      if (mounted) {
        debugPrint('Warning: Reminders load error: $error\n$stack');
      }
    }
  }

  Future<ReminderActionResult> addReminder(Reminder reminder) async {
    final generation = _dbHelper.captureGeneration();
    return addReminderForGeneration(reminder, generation);
  }

  /// A confirmed plan commits all rows before scheduling. Stable preview IDs
  /// make a retry after an uncertain result safe without duplicating tasks.
  Future<ReminderBatchResult> addStudyPlan(
    List<Reminder> reminders,
    DataGeneration generation,
  ) {
    final planned = List<Reminder>.unmodifiable(reminders);
    if (planned.isEmpty ||
        planned.length > 7 ||
        planned.map((r) => r.id).toSet().length != planned.length ||
        planned.any(
          (r) =>
              !r.reviewNotificationsEnabled ||
              r.spacedRepetitionLevel != 1 ||
              r.isCompleted ||
              r.isRecurring ||
              r.recordId != null ||
              r.linkedTaskIds.isNotEmpty ||
              r.triggerTime == null ||
              r.triggerTime != r.nextReviewAt,
        )) {
      throw ArgumentError('Invalid study batch');
    }
    return _enqueue(
      (ticket) => _dbHelper.runOperation(ticket, () async {
        if (!mounted) throw StateError('Study workspace closed');
        final inserted = await _dbHelper.writeTransaction(ticket, (txn) async {
          final existing = <Reminder>[];
          for (final task in planned) {
            final rows = await txn.query(
              'Reminders',
              where: 'id = ?',
              whereArgs: [task.id],
            );
            if (rows.isNotEmpty) existing.add(Reminder.fromJson(rows.single));
          }
          if (existing.isNotEmpty) {
            final plannedById = {for (final p in planned) p.id: p};
            if (existing.length != planned.length ||
                existing.any(
                  (r) => !r.samePersistedState(plannedById[r.id]!),
                )) {
              throw StateError('Study plan already changed');
            }
            return false;
          }
          final now = DateTime.now();
          if (planned.any((r) => !r.triggerTime!.isAfter(now))) {
            throw StateError('Study plan time expired');
          }
          for (final task in planned) {
            await txn.insert('Reminders', task.toJson());
          }
          return true;
        });
        _dbHelper.checkGeneration(ticket);
        if (mounted) {
          final ids = planned.map((r) => r.id).toSet();
          state = [...state.where((r) => !ids.contains(r.id)), ...planned];
        }
        var failures = 0;
        for (final task in planned) {
          if (await _synchronizeReminder(task, ticket)) failures++;
        }
        return ReminderBatchResult(
          changed: inserted ? planned.length : 0,
          nativeSyncFailures: failures,
        );
      }),
      generation: generation,
    );
  }

  Future<ReminderActionResult> addReminderForGeneration(
    Reminder reminder,
    DataGeneration generation,
  ) => _insertReminderForGeneration(reminder, generation, suggestLinks: true);

  /// Undo restores the saved row without treating it as newly authored content.
  /// The deletion generation also prevents old Undo actions crossing recovery.
  Future<ReminderActionResult> restoreDeletedReminder(
    Reminder reminder,
    DataGeneration generation,
  ) => _insertReminderForGeneration(reminder, generation, suggestLinks: false);

  Future<ReminderActionResult> _insertReminderForGeneration(
    Reminder reminder,
    DataGeneration generation, {
    required bool suggestLinks,
  }) => _enqueue(
    (ticket) => _dbHelper.runOperation(ticket, () async {
      if (!mounted) {
        throw StateError('Reminder state is no longer active.');
      }
      Reminder toAdd = reminder;
      final replacements = <String, Reminder>{};
      if (suggestLinks && toAdd.linkedTaskIds.isEmpty && state.isNotEmpty) {
        final suggestedIds = const BiDirectionalLinkService()
            .findSuggestedLinkedIds(toAdd, state);
        if (suggestedIds.isNotEmpty) {
          toAdd = toAdd.copyWith(linkedTaskIds: suggestedIds);
          for (final other in state) {
            if (suggestedIds.contains(other.id) &&
                !other.linkedTaskIds.contains(toAdd.id)) {
              replacements[other.id] = other.copyWith(
                linkedTaskIds: [...other.linkedTaskIds, toAdd.id],
              );
            }
          }
        }
      }
      await _dbHelper.writeTransaction(ticket, (txn) async {
        await txn.insert('Reminders', toAdd.toJson());
        for (final other in replacements.values) {
          await txn.update(
            'Reminders',
            {'linked_task_ids': other.toJson()['linked_task_ids']},
            where: 'id = ?',
            whereArgs: [other.id],
          );
        }
      });
      _dbHelper.checkGeneration(ticket);
      if (mounted) {
        state = [
          for (final item in state) replacements[item.id] ?? item,
          toAdd,
        ];
      }
      return ReminderActionResult(
        ReminderActionDisposition.applied,
        reminder: toAdd,
        nativeSyncFailed:
            _pendingNotificationRetries.containsKey(toAdd.id) ||
                (!toAdd.isCompleted &&
                    toAdd.noticeAcknowledgedAt == null &&
                    (toAdd.triggerTime?.isAfter(DateTime.now()) ?? false))
            ? await _synchronizeReminder(toAdd, ticket)
            : false,
      );
    }),
    generation: generation,
  );

  Future<ReminderActionResult> updateReminder(
    Reminder reminder, {
    Reminder? baseline,
  }) async {
    final generation = _dbHelper.captureGeneration();
    return updateReminderForGeneration(
      reminder,
      generation,
      baseline: baseline,
    );
  }

  Future<ReminderActionResult> updateReminderForGeneration(
    Reminder reminder,
    DataGeneration generation, {
    Reminder? baseline,
  }) => _updateReminderForGeneration(reminder, generation, baseline: baseline);

  /// Postpone through the existing future-edit or due-snooze path, but
  /// capture the pre/post rows within the same transaction for one safe Undo.
  Future<ReminderActionResult> postponeReminderForGeneration(
    Reminder expected,
    DateTime target,
    DataGeneration generation, {
    required DateTime now,
  }) async {
    final trigger = expected.triggerTime;
    if (!_dbHelper.isCurrent(generation) ||
        trigger == null ||
        expected.isCompleted ||
        !expected.isWorkspaceItem ||
        expected.details.kind == 'medication' ||
        (expected.details.kind == 'departure' &&
            expected.details.planId != null) ||
        !target.isAfter(now) ||
        !target.isAfter(DateTime.now())) {
      return const ReminderActionResult(ReminderActionDisposition.stale);
    }
    if (!trigger.isAfter(now)) {
      return _actOnOccurrences(
        [expected],
        [_ReminderAction.snooze],
        now,
        snoozeDuration: target.difference(now),
        postponeGeneration: generation,
      ).then((results) => results.single);
    }
    final data = Map<String, dynamic>.from(expected.details.data)
      ..remove('reminder_lead_minutes');
    final updated = expected.copyWith(
      triggerTime: target,
      timeOrigin: ReminderTimeOrigin.manual,
      detailsJson: expected.details.data.containsKey('reminder_lead_minutes')
          ? expected.details.patch({'data': data}).encode()
          : expected.detailsJson,
    );
    return _updateReminderForGeneration(
      updated,
      generation,
      baseline: expected,
      recordPostpone: true,
    );
  }

  /// Reverse only the exact committed postponement. In particular, do not
  /// bypass the normal independent-date edit guard for arbitrary callers.
  /// Restore its prior schedule and metadata, but never reuse a notice revision.
  Future<ReminderActionResult> undoPostpone(ReminderPostponeUndo undo) async {
    final generation = undo._generation;
    if (!_dbHelper.isCurrent(generation)) {
      return const ReminderActionResult(ReminderActionDisposition.stale);
    }
    return _enqueue(
      (ticket) => _dbHelper.runOperation(ticket, () async {
        if (!mounted) {
          return const ReminderActionResult(ReminderActionDisposition.stale);
        }
        final restored = await _dbHelper.writeTransaction(ticket, (txn) async {
          final rows = await txn.query(
            'Reminders',
            where: 'id = ?',
            whereArgs: [undo._after.id],
          );
          if (rows.isEmpty) return null;
          final current = Reminder.fromJson(rows.single);
          if (!mapEquals(current.toJson(), undo._after.toJson()) ||
              !current.triggerTime!.isAfter(DateTime.now())) {
            return null;
          }
          final next = undo._before.copyWith(
            noticeRevision: current.noticeRevision + 1,
          );
          await txn.update(
            'Reminders',
            next.toJson()..remove('id'),
            where: 'id = ?',
            whereArgs: [next.id],
          );
          return next;
        });
        _dbHelper.checkGeneration(ticket);
        if (restored == null) {
          return const ReminderActionResult(ReminderActionDisposition.stale);
        }
        _publish([restored]);
        return ReminderActionResult(
          ReminderActionDisposition.applied,
          reminder: restored,
          nativeSyncFailed: await _synchronizeReminder(
            restored,
            ticket,
            cancelOverdue: true,
          ),
        );
      }),
      generation: generation,
    );
  }

  Future<ReminderActionResult> adoptLanSyncText(
    LanSyncConflict conflict,
    DataGeneration generation,
  ) async {
    final baseline = state
        .where((task) => task.id == conflict.taskId)
        .firstOrNull;
    if (baseline == null || !conflict.canAdoptText(baseline)) {
      return const ReminderActionResult(ReminderActionDisposition.stale);
    }
    return _updateReminderForGeneration(
      baseline.copyWith(
        taskTitle: conflict.peer.title,
        taskSummary: conflict.local.note == conflict.peer.note
            ? baseline.taskSummary
            : conflict.peer.note,
      ),
      generation,
      baseline: baseline,
      expectedLanConflict: conflict,
    );
  }

  Future<ReminderActionResult> _updateReminderForGeneration(
    Reminder reminder,
    DataGeneration generation, {
    Reminder? baseline,
    LanSyncConflict? expectedLanConflict,
    bool recordPostpone = false,
  }) async {
    if (baseline != null && baseline.id != reminder.id) {
      throw ArgumentError('Reminder edit baseline does not match.');
    }
    _dbHelper.checkGeneration(generation);
    if (_stateGeneration != null) {
      _dbHelper.checkGeneration(_stateGeneration!);
    }
    // Preserve field changes requested before waiting behind another edit.
    final changes = reminder.toJson()
      ..remove('id')
      ..removeWhere((key, _) => _noticeMetadata.contains(key));
    final before =
        baseline ?? state.where((r) => r.id == reminder.id).firstOrNull;
    if (before != null) {
      final values = before.toJson();
      changes.removeWhere((key, value) => values[key] == value);
    }
    return _enqueue(
      (ticket) => _dbHelper.runOperation(ticket, () async {
        if (!mounted) {
          throw StateError('Reminder state is no longer active.');
        }
        var needsNotificationSync = false;
        var cancelOverdue = false;
        ReminderPostponeUndo? postponeUndo;
        final updated = await _dbHelper.writeTransaction(ticket, (txn) async {
          final rows = await txn.query(
            'Reminders',
            where: 'id = ?',
            whereArgs: [reminder.id],
          );
          if (rows.isEmpty) {
            if (expectedLanConflict != null || recordPostpone) return null;
            throw StateError('Task no longer exists.');
          }
          final current = Reminder.fromJson(rows.single);
          if (recordPostpone &&
              (!mapEquals(current.toJson(), before!.toJson()) ||
                  !reminder.triggerTime!.isAfter(DateTime.now()))) {
            return null;
          }
          if (expectedLanConflict != null &&
              !expectedLanConflict.canAdoptText(current)) {
            return null;
          }
          if (changes.containsKey('details_json') &&
              before != null &&
              current.detailsJson != before.detailsJson) {
            throw const StaleReminderOccurrenceException();
          }
          var saved = Reminder.fromJson({...current.toJson(), ...changes});
          if (changes.isNotEmpty) {
            final at = DateTime.now();
            final statusChanged = saved.isCompleted != current.isCompleted;
            final medication = current.details.kind == 'medication';
            saved = saved.copyWith(
              detailsJson: saved.details
                  .record(
                    statusChanged
                        ? saved.isCompleted
                              ? medication
                                    ? 'taken'
                                    : 'completed'
                              : 'reopened'
                        : 'edited',
                    at,
                    scheduled: current.eventTime ?? current.triggerTime,
                  )
                  .patch({
                    if (statusChanged)
                      'completed_at': saved.isCompleted
                          ? at.toIso8601String()
                          : null,
                    if (statusChanged && medication)
                      'dose_outcome': saved.isCompleted ? 'taken' : null,
                    if (statusChanged && medication)
                      'data': {
                        ...saved.details.data,
                        'dose_taken_at': saved.isCompleted
                            ? at.toIso8601String()
                            : null,
                      },
                  })
                  .encode(),
            );
          }
          if (saved.isPinned &&
              (!current.isPinned || current.isCompleted) &&
              !saved.isCompleted) {
            final pinned = await txn.query(
              'Reminders',
              columns: ['id'],
              where: 'is_pinned = 1 AND is_completed = 0',
            );
            if (pinned.length >= 3) throw const PinLimitException();
          }
          if (OrdinarySeries.isOwner(current) &&
              (!OrdinarySeries.isOwner(saved) ||
                  saved.isRecurring ||
                  saved.isCompleted ||
                  saved.triggerTime != null ||
                  saved.eventTime != null)) {
            throw StateError('Edit independent schedules through their plan');
          }
          if (OrdinarySeries.isOccurrence(current) &&
              (!OrdinarySeries.isOccurrence(saved) ||
                  saved.details.planId != current.details.planId ||
                  saved.details.data['scheduled_at'] !=
                      current.details.data['scheduled_at'] ||
                  saved.isRecurring ||
                  saved.spacedRepetitionLevel > 0 ||
                  saved.eventTime != current.eventTime ||
                  (saved.triggerTime != current.triggerTime &&
                      (saved.triggerTime == null ||
                          !saved.triggerTime!.isAfter(DateTime.now()))))) {
            throw StateError('An independent date cannot change its identity');
          }
          if ((current.details.kind == 'medication' ||
                  (current.details.kind == 'departure' &&
                      current.details.planId != null)) &&
              (saved.isRecurring ||
                  saved.spacedRepetitionLevel > 0 ||
                  saved.eventTime != current.eventTime ||
                  saved.triggerTime != current.triggerTime)) {
            throw StateError('Change routine timing through its plan preview');
          }
          // Editing a learning alarm also edits its review date. Clearing the
          // alarm returns it to an app-only review card instead of resurrecting
          // notifications on the next answer.
          if (saved.reviewNotificationsEnabled &&
              changes.containsKey('trigger_time') &&
              !changes.containsKey('next_review_at')) {
            saved = saved.copyWith(
              nextReviewAt: saved.triggerTime ?? saved.nextReviewAt,
              reviewNotificationsEnabled: saved.triggerTime != null,
            );
          }
          if (_scheduleChanged(current, saved)) {
            cancelOverdue = true;
            // A whole old Reminder can carry the pre-snooze time even when its
            // caller intended only a title edit. Never resurrect that occurrence.
            if (reminder.noticeRevision != current.noticeRevision) {
              throw const StaleReminderOccurrenceException();
            }
            saved = saved.copyWith(
              noticeRevision: current.noticeRevision + 1,
              noticeAcknowledgedAt: null,
              upcomingDismissedAt: null,
              snoozedAt: null,
              recurrenceAnchorTime: null,
              recurrenceEventAnchorTime: null,
            );
          }
          if (!_sameTime(current.eventTime, saved.eventTime)) {
            saved = saved.copyWith(recurrenceEventAnchorTime: null);
          }
          needsNotificationSync =
              _nativeContentChanged(current, saved) ||
              (changes.isEmpty &&
                  _pendingNotificationRetries.containsKey(saved.id));
          if (changes.isNotEmpty) {
            await txn.update(
              'Reminders',
              saved.toJson()..remove('id'),
              where: 'id = ?',
              whereArgs: [saved.id],
            );
          }
          if (recordPostpone &&
              !_sameTime(current.triggerTime, saved.triggerTime)) {
            postponeUndo = ReminderPostponeUndo._(current, saved, ticket);
          }
          return saved;
        });
        _dbHelper.checkGeneration(ticket);
        if (updated == null) {
          return const ReminderActionResult(ReminderActionDisposition.stale);
        }
        _publish([updated]);
        return ReminderActionResult(
          changes.isEmpty
              ? ReminderActionDisposition.alreadyApplied
              : ReminderActionDisposition.applied,
          reminder: updated,
          postponeUndo: postponeUndo,
          nativeSyncFailed: needsNotificationSync
              ? await _synchronizeReminder(
                  updated,
                  ticket,
                  cancelOverdue: cancelOverdue,
                )
              : false,
        );
      }),
      generation: generation,
    );
  }

  List<Reminder> _acceptedCaptureRows(
    Reminder current,
    List<Reminder> edited, {
    bool automatic = false,
  }) => [
    for (var i = 0; i < edited.length; i++)
      Reminder.fromJson({
        ...edited[i].toJson(),
        'id': i == 0 ? current.id : '${current.id}:capture:$i',
        'source_text': current.sourceText,
        'record_id': current.recordId,
        'created_at': current.createdAt?.toIso8601String(),
        'capture_pending': 0,
        'capture_proposal_json': null,
        'details_json': _captureDetails(
          i == 0 ? current.details : const TaskDetails(),
          edited[i],
          automatic,
        ).encode(),
        'is_pinned': i == 0 && current.isPinned ? 1 : 0,
        'notice_revision': i == 0 ? current.noticeRevision + 1 : 0,
        'notice_acknowledged_at': null,
        'upcoming_dismissed_at': null,
        'snoozed_at': null,
        'recurrence_anchor_time': null,
        'recurrence_event_anchor_time': null,
      }),
  ];

  TaskDetails _captureDetails(
    TaskDetails original,
    Reminder candidate,
    bool automatic,
  ) {
    final details = candidate.details;
    if (details.kind != 'task' ||
        details.planId != null ||
        OrdinarySeries.isOwner(candidate) ||
        OrdinarySeries.isOccurrence(candidate)) {
      throw const FormatException('Capture needs an ordinary task');
    }
    return ScheduledTaskReminder.withLead(
          original,
          ScheduledTaskReminder.leadOf(candidate),
        )
        .patch({
          'repeat': details.repeat?.toJson() ?? original.repeat?.toJson(),
          'checklist': details.checklist.isEmpty
              ? original.checklist.map((e) => e.toJson()).toList()
              : details.checklist.map((e) => e.toJson()).toList(),
          'tags': automatic || details.tags.isEmpty
              ? original.tags
              : details.tags,
          'project': automatic || details.project.isEmpty
              ? original.project
              : details.project,
        })
        .record(
          automatic ? 'capture_auto_applied' : 'capture_applied',
          DateTime.now(),
        );
  }

  /// Clear, grounded captures apply atomically; uncertain output stays a proposal.
  Future<ReminderBatchResult> enrichCapture(
    Reminder baseline,
    List<Reminder> extracted,
    DataGeneration generation, {
    bool allowAutomatic = true,
    DateTime? now,
  }) => _enqueue(
    (ticket) => _dbHelper.runOperation(ticket, () async {
      final at = now ?? DateTime.now();
      final saved = await _dbHelper.writeTransaction(ticket, (txn) async {
        final rows = await txn.query(
          'Reminders',
          where: 'id = ?',
          whereArgs: [baseline.id],
        );
        if (rows.isEmpty) {
          return (rows: <Reminder>[], automatic: false, taskCount: 0);
        }
        final current = Reminder.fromJson(rows.single);
        if (!current.capturePending || current.isCompleted) {
          return (rows: <Reminder>[], automatic: false, taskCount: 0);
        }
        if (extracted.length > 32) {
          throw const FormatException('Too many extracted tasks');
        }
        final unchanged = current.samePersistedState(baseline);
        var imageSource = false;
        if (current.recordId != null) {
          final media = await txn.query(
            'MediaRecords',
            columns: ['type'],
            where: 'id = ?',
            whereArgs: [current.recordId],
          );
          imageSource = media.firstOrNull?['type'] == 'image';
        }
        final automatic = allowAutomatic && unchanged
            ? CaptureAutomationPolicy.resolve(
                current,
                extracted,
                now: at,
                imageSource: imageSource,
              )
            : null;
        if (automatic != null) {
          final roots = _acceptedCaptureRows(
            current,
            automatic,
            automatic: true,
          );
          final accepted = _independentCaptures(roots, at);
          for (var i = 0; i < accepted.length; i++) {
            if (i == 0) {
              await txn.update(
                'Reminders',
                accepted[i].toJson(),
                where: 'id = ?',
                whereArgs: [current.id],
              );
            } else {
              await txn.insert('Reminders', accepted[i].toJson());
            }
          }
          return (rows: accepted, automatic: true, taskCount: roots.length);
        }
        final saved = current.copyWith(
          capturePending: false,
          captureProposalJson:
              current.sourceText == baseline.sourceText && extracted.isNotEmpty
              ? jsonEncode(extracted.map((r) => r.toJson()).toList())
              : null,
        );
        await txn.update(
          'Reminders',
          saved.toJson(),
          where: 'id = ?',
          whereArgs: [saved.id],
        );
        return (rows: [saved], automatic: false, taskCount: 1);
      });
      _dbHelper.checkGeneration(ticket);
      if (saved.rows.isNotEmpty) _publishManaged(saved.rows);
      var failures = 0;
      if (saved.automatic) {
        for (final row in saved.rows) {
          if (await _synchronizeReminder(row, ticket, cancelOverdue: true)) {
            failures++;
          }
        }
      }
      return ReminderBatchResult(
        changed: saved.taskCount,
        nativeSyncFailures: failures,
      );
    }),
    generation: generation,
  );

  Future<ReminderBatchResult> applyCaptureProposal(
    Reminder expected,
    List<Reminder> edited, {
    DataGeneration? generation,
    DateTime? now,
  }) => _enqueue(
    (ticket) => _dbHelper.runOperation(ticket, () async {
      final at = now ?? DateTime.now();
      if (edited.isEmpty ||
          edited.length > 32 ||
          edited.any(
            (r) =>
                r.taskTitle.trim().isEmpty ||
                (r.triggerTime != null && !r.triggerTime!.isAfter(at)),
          )) {
        throw const FormatException(
          'Review the extracted tasks and their reminder times',
        );
      }
      final saved = await _dbHelper.writeTransaction(ticket, (txn) async {
        final rows = await txn.query(
          'Reminders',
          where: 'id = ?',
          whereArgs: [expected.id],
        );
        if (rows.isEmpty) throw const StaleReminderOccurrenceException();
        final current = Reminder.fromJson(rows.single);
        final expectedFields = expected.toJson();
        final unchanged = current.toJson().entries.every(
          (entry) =>
              _noticeMetadata.contains(entry.key) ||
              expectedFields[entry.key] == entry.value,
        );
        if (current.isCompleted ||
            current.captureProposalJson == null ||
            current.captureProposalJson != expected.captureProposalJson ||
            current.noticeRevision != expected.noticeRevision ||
            !unchanged) {
          throw const StaleReminderOccurrenceException();
        }
        final result = _independentCaptures(
          _acceptedCaptureRows(current, edited),
          at,
        );
        for (var i = 0; i < result.length; i++) {
          final item = result[i];
          if (i == 0) {
            await txn.update(
              'Reminders',
              item.toJson(),
              where: 'id = ?',
              whereArgs: [item.id],
            );
          } else {
            await txn.insert('Reminders', item.toJson());
          }
        }
        return result;
      });
      _dbHelper.checkGeneration(ticket);
      if (mounted) {
        final byId = {for (final item in saved) item.id: item};
        state = [
          for (final item in state) byId.remove(item.id) ?? item,
          ...byId.values,
        ];
      }
      var failures = 0;
      for (final item in saved) {
        if (await _synchronizeReminder(item, ticket, cancelOverdue: true)) {
          failures++;
        }
      }
      return ReminderBatchResult(
        changed: edited.length,
        nativeSyncFailures: failures,
      );
    }),
    generation: generation,
  );

  Future<ReminderBatchResult> gradeWord(
    Reminder expected,
    String key,
    int grade, {
    DateTime? now,
    DataGeneration? generation,
    int dailyLimit = 20,
    int newLimit = 10,
    List<int> intervals = const [1, 2, 4, 7, 15],
  }) => _enqueue(
    (ticket) => _dbHelper.runOperation(ticket, () async {
      final at = now ?? DateTime.now();
      final saved = await _dbHelper.writeTransaction(ticket, (txn) async {
        final tasks = (await txn.query(
          'Reminders',
        )).map(Reminder.fromJson).toList();
        final target = tasks.where((t) => t.id == expected.id).firstOrNull;
        if (target == null ||
            target.isCompleted ||
            target.taskSummary != expected.taskSummary ||
            target.spacedRepetitionLevel <= 0) {
          throw const StaleReminderOccurrenceException();
        }
        final all = LearningQueueService.progress(tasks);
        final queue = LearningQueueService.queue(
          tasks,
          now: at,
          dailyLimit: dailyLimit,
          newLimit: newLimit,
          precomputedProgress: all,
        );
        if (!queue.items.any(
          (item) => item.key == key && item.task.id == expected.id,
        )) {
          throw const StaleReminderOccurrenceException();
        }
        final progress = LearningQueueService.grade(
          all[key],
          grade,
          at,
          target.nextReviewAt ?? target.triggerTime ?? at,
          intervals: intervals,
        );
        all[key] = progress;
        final changed = <Reminder>[];
        for (final task in tasks.where(
          (t) => !t.isCompleted && t.spacedRepetitionLevel > 0,
        )) {
          final words = VocabularyEntry.parseNotes(task.taskSummary ?? '');
          final wordKeys = {
            for (final word in words) LearningQueueService.wordKey(word.word),
          };
          if (!wordKeys.contains(key)) {
            continue;
          }
          final local = LearningQueueService.decode(task.wordProgressJson)
            ..removeWhere((storedKey, _) => !wordKeys.contains(storedKey))
            ..[key] = progress;
          final dates = [
            for (final wordKey in wordKeys)
              all[wordKey]?.due ?? task.nextReviewAt ?? at,
          ]..sort();
          final due = dates.first;
          final clock = (task.nextReviewAt ?? task.triggerTime ?? at).toLocal();
          final day = at.toLocal();
          final alarm = due.isAfter(at)
              ? due
              : DateTime(
                  day.year,
                  day.month,
                  day.day + 1,
                  clock.hour,
                  clock.minute,
                );
          final next = task.copyWith(
            detailsJson: task.details
                .record(
                  'word_review',
                  at,
                  scheduled: task.nextReviewAt,
                  note: '$key:$grade',
                )
                .encode(),
            wordProgressJson: jsonEncode({
              for (final entry in local.entries)
                entry.key: entry.value.toJson(),
            }),
            nextReviewAt: due,
            triggerTime: task.reviewNotificationsEnabled
                ? alarm
                : task.triggerTime,
            noticeRevision: task.noticeRevision + 1,
            noticeAcknowledgedAt: null,
            upcomingDismissedAt: null,
          );
          await txn.update(
            'Reminders',
            next.toJson(),
            where: 'id = ?',
            whereArgs: [next.id],
          );
          changed.add(next);
        }
        return changed;
      });
      _dbHelper.checkGeneration(ticket);
      _publish(saved);
      var failures = 0;
      for (final task in saved) {
        if (await _synchronizeReminder(task, ticket, cancelOverdue: true)) {
          failures++;
        }
      }
      return ReminderBatchResult(
        changed: saved.length,
        nativeSyncFailures: failures,
      );
    }),
    generation: generation,
  );

  static bool _nativeContentChanged(Reminder a, Reminder b) =>
      _scheduleChanged(a, b) ||
      a.taskTitle != b.taskTitle ||
      a.taskSummary != b.taskSummary ||
      a.quadrantLevel != b.quadrantLevel;

  static DateTime _eventForTrigger(Reminder current, DateTime trigger) {
    final event = current.recurrenceEventAnchorTime ?? current.eventTime!;
    final alarm = current.recurrenceAnchorTime ?? current.triggerTime!;
    final dayOffset = DateTime.utc(
      event.year,
      event.month,
      event.day,
    ).difference(DateTime.utc(alarm.year, alarm.month, alarm.day)).inDays;
    return event.isUtc
        ? DateTime.utc(
            trigger.year,
            trigger.month,
            trigger.day + dayOffset,
            event.hour,
            event.minute,
            event.second,
            event.millisecond,
            event.microsecond,
          )
        : DateTime(
            trigger.year,
            trigger.month,
            trigger.day + dayOffset,
            event.hour,
            event.minute,
            event.second,
            event.millisecond,
            event.microsecond,
          );
  }

  static const _noticeMetadata = {
    'notice_revision',
    'notice_acknowledged_at',
    'upcoming_dismissed_at',
    'snoozed_at',
    'recurrence_anchor_time',
    'recurrence_event_anchor_time',
  };

  static bool _sameTime(DateTime? a, DateTime? b) =>
      a == null ? b == null : b != null && a.isAtSameMomentAs(b);

  static bool _scheduleChanged(Reminder a, Reminder b) =>
      !_sameTime(a.triggerTime, b.triggerTime) ||
      a.isCompleted != b.isCompleted ||
      a.isRecurring != b.isRecurring ||
      a.recurrenceRule != b.recurrenceRule ||
      a.canNotify != b.canNotify ||
      a.details.paused != b.details.paused ||
      a.isVisible != b.isVisible ||
      jsonEncode(a.details.repeat?.toJson()) !=
          jsonEncode(b.details.repeat?.toJson());

  Future<ReminderActionResult> trashTask(
    Reminder expected,
    DataGeneration generation,
  ) => _lifecycleResult(expected, 'trash', generation);
  Future<ReminderActionResult> restoreTrashedTask(
    Reminder expected,
    DataGeneration generation,
  ) => _lifecycleResult(expected, 'restore', generation);

  Future<ReminderActionResult> deleteReminder(String id) =>
      _enqueue((generation) => _deleteReminder(id, generation));

  Future<ReminderActionResult> deleteReminderForGeneration(
    String id,
    DataGeneration generation,
  ) =>
      _enqueue((ticket) => _deleteReminder(id, ticket), generation: generation);

  Future<ReminderActionResult> _deleteReminder(
    String id,
    DataGeneration generation,
  ) => _dbHelper.runOperation(generation, () async {
    if (!mounted) {
      throw StateError('Reminder state is no longer active.');
    }
    final result = await _dbHelper.writeTransaction(generation, (txn) async {
      final rows = await txn.query(
        'Reminders',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        return (deleted: null, archived: const <Reminder>[]);
      }
      final target = Reminder.fromJson(rows.single);
      final archived = await _archiveLearning(txn, target);
      await txn.delete('Reminders', where: 'id = ?', whereArgs: [id]);
      return (deleted: target, archived: archived);
    });
    _dbHelper.checkGeneration(generation);
    if (mounted) {
      final archivedById = {for (final r in result.archived) r.id: r};
      state = [
        for (final r in state)
          if (r.id != id) archivedById.remove(r.id) ?? r,
        ...archivedById.values,
      ];
    }
    return ReminderActionResult(
      result.deleted == null
          ? ReminderActionDisposition.alreadyApplied
          : ReminderActionDisposition.applied,
      reminder: result.deleted,
      nativeSyncFailed: await _synchronizeNotification(
        id,
        generation,
        () => _notifications.cancelReminderStrict(id),
        cancellation: true,
      ),
    );
  });

  Future<ReminderBatchResult> clearCompletedReminders() => _enqueue(
    (generation) => _dbHelper.runOperation(generation, () async {
      if (!mounted) {
        throw StateError('Reminder state is no longer active.');
      }
      final result = await _dbHelper.writeTransaction(generation, (txn) async {
        final rows = (await txn.query('Reminders', where: 'is_completed = 1'))
            .map(Reminder.fromJson)
            .where((row) => row.details.data['learning_archive'] != true)
            .toList();
        final archived = <Reminder>[];
        for (final row in rows) {
          archived.addAll(await _archiveLearning(txn, row));
          await txn.delete('Reminders', where: 'id = ?', whereArgs: [row.id]);
        }
        return (ids: rows.map((row) => row.id).toList(), archived: archived);
      });
      _dbHelper.checkGeneration(generation);
      if (mounted && (result.ids.isNotEmpty || result.archived.isNotEmpty)) {
        final removed = result.ids.toSet();
        final archivedById = {for (final r in result.archived) r.id: r};
        state = [
          for (final r in state)
            if (!removed.contains(r.id)) archivedById.remove(r.id) ?? r,
          ...archivedById.values,
        ];
      }
      var failures = 0;
      if (result.ids.isNotEmpty) {
        final journalState = await _notificationJournalState(generation);
        final journal = journalState.entries;
        for (final id in result.ids) {
          final needsCancel =
              !journalState.hasCurrentEpoch ||
              _pendingNotificationRetries.containsKey(id) ||
              _pendingNotificationCancellations.contains(id) ||
              (journal[id]?.needsCancellation ?? false);
          if (!needsCancel) continue;
          if (await _synchronizeNotification(
            id,
            generation,
            () => _notifications.cancelReminderStrict(id),
            cancellation: true,
          )) {
            failures++;
          }
        }
        try {
          await _dbHelper.compactDatabase(
            generation,
            minReclaimableBytes: 64 * 1024,
          );
        } catch (_) {
          // Compaction is best-effort and must not fail a committed clear.
        }
      }
      return ReminderBatchResult(
        changed: result.ids.length,
        nativeSyncFailures: failures,
      );
    }),
  );

  Future<void> refreshReminders() =>
      _enqueue(_loadReminders, requiresCurrentState: false);

  /// Reparse floating local dates and rebuild timers/native requests together.
  /// Propagate read/reconciliation errors so the timezone observer retries.
  Future<void> refreshForTimeZoneChange() => _enqueue(
    (generation) => _loadReminders(generation, startup: true),
    requiresCurrentState: false,
  );
}
