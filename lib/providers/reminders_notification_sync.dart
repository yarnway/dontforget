part of 'providers.dart';

/// Notification journal inspection, batched startup reconciliation, quiet
/// foreground retries, and strict OS schedule/cancel synchronization.
mixin _RemindersNotificationSync on _RemindersNotifierBase {
  // Bound admitted work while the service separately caps native calls.
  // Allow independent intents/results to share a
  // durable journal replacement. Future.wait drains the batch before recovery
  // or a following batch can proceed, even when one operation throws.
  Future<void> _startupBatches<T>(
    Iterable<T> values,
    Future<void> Function(T) operation,
  ) async {
    final pending = <Future<void>>[];
    for (final value in values) {
      pending.add(operation(value));
      if (pending.length == NotificationService.reconciliationBatchSize) {
        await Future.wait(pending);
        pending.clear();
      }
    }
    await Future.wait(pending);
  }

  Future<Map<String, NotificationJournalEntry>> _notificationEntries(
    DataGeneration generation,
  ) async => (await _notificationJournalState(generation)).entries;

  Future<({bool hasCurrentEpoch, Map<String, NotificationJournalEntry> entries})>
  _notificationJournalState(DataGeneration generation) async {
    final snapshot = await _dbHelper.withNotificationJournal((j) => j.read());
    _dbHelper.checkGeneration(generation);
    if (snapshot == null) {
      return (
        hasCurrentEpoch: false,
        entries: const <String, NotificationJournalEntry>{},
      );
    }
    final epoch = await _dbHelper.readNotificationEpoch();
    _dbHelper.checkGeneration(generation);
    if (snapshot.epoch != epoch) {
      return (
        hasCurrentEpoch: false,
        entries: const <String, NotificationJournalEntry>{},
      );
    }
    return (hasCurrentEpoch: true, entries: snapshot.entries);
  }

  void _rememberUnfinished(Iterable<NotificationJournalEntry> entries) {
    for (final entry in entries.where((e) => e.unfinished)) {
      _pendingNotificationRetries[entry.reminderId] = DateTime.tryParse(
        entry.attemptedAt ?? '',
      );
      if (entry.action == 'cancel') {
        _pendingNotificationCancellations.add(entry.reminderId);
      }
    }
  }

  bool _requiresPastCancellation(
    Reminder reminder,
    NotificationJournalEntry? entry,
    DateTime now,
  ) {
    if (reminder.triggerTime == null || reminder.triggerTime!.isAfter(now)) {
      return false;
    }
    if (_pendingNotificationCancellations.contains(reminder.id) ||
        (entry?.action == 'cancel' && (entry?.unfinished ?? false))) {
      return true;
    }
    // Preserve a delivered current occurrence. Cancel a previous occurrence
    // when a time edit committed but the process exited before native sync.
    return entry?.action == 'schedule' &&
        (entry!.triggerUtcMicros !=
                reminder.triggerTime!.toUtc().microsecondsSinceEpoch ||
            entry.noticeRevision != reminder.noticeRevision);
  }

  /// Quiet foreground retries process durable unfinished work and failures
  /// observed before an intent could be persisted (for example plugin init).
  /// A manual rebuild remains immediate and reconciles all saved occurrences.
  Future<({int attempted, int failed})> retryFailedNotificationDelivery({
    required bool canSchedule,
    required bool Function() isActive,
    DateTime? now,
  }) => _enqueue(
    (generation) => _dbHelper.runOperation(generation, () async {
      void checkCurrent() {
        _dbHelper.checkGeneration(generation);
        if (!mounted || _notifications.isPausedForMaintenance) {
          throw StateError('Reminder runtime is unavailable.');
        }
      }

      checkCurrent();
      if (!isActive()) return (attempted: 0, failed: 0);
      final instant = now ?? DateTime.now();
      final entries = await _notificationEntries(generation);
      checkCurrent();
      final failureTimes = <String, DateTime?>{
        for (final entry in entries.values)
          if (entry.unfinished)
            entry.reminderId: DateTime.tryParse(entry.attemptedAt ?? ''),
        for (final failure in _pendingNotificationRetries.entries)
          if (!(entries[failure.key]?.unfinished ?? false))
            failure.key: failure.value,
      };
      final candidates =
          failureTimes.keys.where((id) {
            final attempted = failureTimes[id];
            // A clock moved backwards must not strand a retry indefinitely.
            return attempted == null ||
                instant.difference(attempted).abs() >=
                    const Duration(minutes: 1);
          }).toList()..sort(
            (a, b) => (failureTimes[a]?.microsecondsSinceEpoch ?? 0).compareTo(
              failureTimes[b]?.microsecondsSinceEpoch ?? 0,
            ),
          );
      var attempted = 0;
      var failed = 0;
      final cursor = candidates.indexOf(_notificationRetryCursor ?? '');
      final start = cursor < 0 ? 0 : cursor + 1;
      // Bound both native calls and SQL reads. Rotate so permission-blocked
      // schedules cannot starve cancellation work later in the journal.
      final batch = [
        ...candidates.skip(start),
        ...candidates.take(start),
      ].take(8);
      for (final id in batch) {
        checkCurrent();
        if (!isActive()) break;
        _notificationRetryCursor = id;
        final rows = await _dbHelper.read(
          generation,
          (db) =>
              db.query('Reminders', where: 'id = ?', whereArgs: [id], limit: 1),
        );
        checkCurrent();
        if (!isActive()) break;
        final reminder = rows.isEmpty ? null : Reminder.fromJson(rows.single);
        final cancel =
            reminder == null ||
            !reminder.canNotify ||
            reminder.noticeAcknowledgedAt != null ||
            reminder.triggerTime == null ||
            _requiresPastCancellation(reminder, entries[id], instant);
        // Do not replay an expired current occurrence, even after a failure.
        if (!cancel &&
            (!canSchedule || !reminder.triggerTime!.isAfter(instant))) {
          continue;
        }
        attempted++;
        if (await _synchronizeNotification(
          id,
          generation,
          () => cancel
              ? _notifications.cancelReminderStrict(id)
              : _notifications.scheduleReminderStrict(reminder),
          cancellation: cancel,
        )) {
          failed++;
        }
      }
      return (attempted: attempted, failed: failed);
    }),
  );

  /// Explicitly reconcile saved occurrences after permission or native errors.
  /// This does not edit tasks, acknowledge past occurrences, or request access.
  Future<({int attempted, int failed})> retryNotificationDelivery({
    DateTime? now,
  }) => _enqueue(
    (generation) => _dbHelper.runOperation(generation, () async {
      void checkCurrent() {
        _dbHelper.checkGeneration(generation);
        if (!mounted) throw StateError('Reminder state is no longer active.');
        if (_notifications.isPausedForMaintenance) {
          throw StateError('Notification recovery is in progress.');
        }
      }

      checkCurrent();
      await _notifications.init();
      checkCurrent();
      final journal = await _notificationEntries(generation);
      _rememberUnfinished(journal.values);
      checkCurrent();
      final rows = await _dbHelper.read(
        generation,
        (db) => db.query('Reminders'),
      );
      checkCurrent();
      var attempted = 0;
      var failed = 0;
      final existingIds = <String>{};
      final instant = now ?? DateTime.now();
      for (final row in rows) {
        checkCurrent();
        final reminder = Reminder.fromJson(row);
        existingIds.add(reminder.id);
        final cancel =
            !reminder.canNotify ||
            reminder.noticeAcknowledgedAt != null ||
            reminder.triggerTime == null ||
            _requiresPastCancellation(
              reminder,
              journal[reminder.id],
              instant,
            );
        // Existing overdue notices remain available. Retrying must not replay
        // them, erase their delivered banner, or persist an acknowledgement.
        if (!cancel && !reminder.triggerTime!.isAfter(instant)) {
          continue;
        }
        attempted++;
        try {
          if (cancel) {
            await _notifications.cancelReminderStrict(reminder.id);
          } else {
            await _notifications.scheduleReminderStrict(reminder);
          }
          _pendingNotificationRetries.remove(reminder.id);
          _pendingNotificationCancellations.remove(reminder.id);
        } catch (_) {
          _pendingNotificationRetries[reminder.id] = DateTime.now();
          if (cancel) {
            _pendingNotificationCancellations.add(reminder.id);
          } else {
            _pendingNotificationCancellations.remove(reminder.id);
          }
          failed++;
        }
        // Recovery/disposal is not a native failure to collect and continue.
        checkCurrent();
      }
      // A failed cancellation can outlive the saved row in this session.
      // Retain that ID until cancellation succeeds; do not recreate the task.
      final orphaned = <String>{
        ..._pendingNotificationRetries.keys.toSet().difference(existingIds),
        for (final entry in journal.values)
          if (!existingIds.contains(entry.reminderId) &&
              entry.needsCancellation)
            entry.reminderId,
      };
      for (final id in orphaned) {
        checkCurrent();
        attempted++;
        try {
          await _notifications.cancelReminderStrict(id);
          _pendingNotificationRetries.remove(id);
          _pendingNotificationCancellations.remove(id);
        } catch (_) {
          _pendingNotificationRetries[id] = DateTime.now();
          _pendingNotificationCancellations.add(id);
          failed++;
        }
        checkCurrent();
      }
      return (attempted: attempted, failed: failed);
    }),
  );

  /// Runs inside the mutation queue and its database admission, after commit.
  /// A native failure never turns a saved row into a failed database write.
  Future<bool> _synchronizeReminder(
    Reminder reminder,
    DataGeneration generation, {
    bool cancelOverdue = false,
  }) async {
    _dbHelper.checkGeneration(generation);
    if (!mounted) throw StateError('Reminder state is no longer active.');
    final cancel =
        !reminder.canNotify ||
        reminder.noticeAcknowledgedAt != null ||
        reminder.triggerTime == null;
    if (!cancel && !reminder.triggerTime!.isAfter(DateTime.now())) {
      // Do not replay an overdue occurrence or erase its delivered banner.
      // Moving a future alarm into the past must still remove its old request.
      return cancelOverdue ||
              _pendingNotificationCancellations.contains(reminder.id)
          ? _synchronizeNotification(
              reminder.id,
              generation,
              () => _notifications.cancelReminderStrict(reminder.id),
              cancellation: true,
            )
          : false;
    }
    return _synchronizeNotification(
      reminder.id,
      generation,
      () => cancel
          ? _notifications.cancelReminderStrict(reminder.id)
          : _notifications.scheduleReminderStrict(reminder),
      cancellation: cancel,
    );
  }

  Future<bool> _synchronizeNotification(
    String id,
    DataGeneration generation,
    Future<void> Function() action, {
    bool cancellation = false,
  }) async {
    _dbHelper.checkGeneration(generation);
    if (!mounted) throw StateError('Reminder state is no longer active.');
    var failed = false;
    try {
      await action();
      _pendingNotificationRetries.remove(id);
      _pendingNotificationCancellations.remove(id);
    } catch (_) {
      failed = true;
      _pendingNotificationRetries[id] = DateTime.now();
      if (cancellation) {
        _pendingNotificationCancellations.add(id);
      } else {
        _pendingNotificationCancellations.remove(id);
      }
    }
    _dbHelper.checkGeneration(generation);
    if (!mounted) throw StateError('Reminder state is no longer active.');
    return failed;
  }
}
