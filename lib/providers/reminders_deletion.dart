part of 'providers.dart';

/// Trash/restore lifecycle, single deletion, completed batch clearing, and
/// best-effort post-deletion SQLite freelist compaction for [RemindersNotifier].
mixin _RemindersDeletion on _RemindersNotifierBase, _RemindersNotificationSync {
  // VACUUM rewrites the entire database inside the interactive action queue.
  // Keep eager compaction for small stores; larger stores reuse the freelist
  // until startup maintenance or explicit storage cleanup.
  static const _interactiveCompactionMaxDatabaseBytes = 4 * 1024 * 1024;

  Future<ReminderActionResult> trashTask(
    Reminder expected,
    DataGeneration generation,
  ) => (this as RemindersNotifier)._lifecycleResult(
    expected,
    'trash',
    generation,
  );

  Future<ReminderActionResult> restoreTrashedTask(
    Reminder expected,
    DataGeneration generation,
  ) => (this as RemindersNotifier)._lifecycleResult(
    expected,
    'restore',
    generation,
  );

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
      final archived = await (this as RemindersNotifier)._archiveLearning(
        txn,
        target,
      );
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
    final nativeFailed = await _synchronizeNotification(
      id,
      generation,
      () => _notifications.cancelReminderStrict(id),
      cancellation: true,
    );
    if (result.deleted != null) {
      try {
        await _dbHelper.compactDatabase(
          generation,
          minReclaimableBytes: 64 * 1024,
          maxDatabaseBytes: _interactiveCompactionMaxDatabaseBytes,
        );
      } catch (_) {
        // Compaction is best-effort and must not fail a committed deletion.
      }
    }
    return ReminderActionResult(
      result.deleted == null
          ? ReminderActionDisposition.alreadyApplied
          : ReminderActionDisposition.applied,
      reminder: result.deleted,
      nativeSyncFailed: nativeFailed,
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
          archived.addAll(
            await (this as RemindersNotifier)._archiveLearning(txn, row),
          );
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
            maxDatabaseBytes: _interactiveCompactionMaxDatabaseBytes,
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
}
