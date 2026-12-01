part of 'providers.dart';

/// Bidirectional task linking and dynamic urgency promotion scans.
mixin _RemindersLinkingAndUrgency
    on _RemindersNotifierBase, _RemindersNotificationSync {
  Future<void> linkTwoTasks(String id1, String id2) =>
      _enqueue((generation) async {
        if (id1 == id2 || !mounted) {
          return;
        }
        Reminder? task1;
        Reminder? task2;
        for (final item in state) {
          if (item.id == id1) {
            task1 = item;
          } else if (item.id == id2) {
            task2 = item;
          }
          if (task1 != null && task2 != null) break;
        }
        if (task1 == null || task2 == null) {
          return;
        }
        final replacements = <String, Reminder>{
          if (!task1.linkedTaskIds.contains(id2))
            id1: task1.copyWith(linkedTaskIds: [...task1.linkedTaskIds, id2]),
          if (!task2.linkedTaskIds.contains(id1))
            id2: task2.copyWith(linkedTaskIds: [...task2.linkedTaskIds, id1]),
        };
        if (replacements.isEmpty) return;
        await _dbHelper.writeTransaction(generation, (txn) async {
          for (final item in replacements.values) {
            await txn.update(
              'Reminders',
              {'linked_task_ids': item.toJson()['linked_task_ids']},
              where: 'id = ?',
              whereArgs: [item.id],
            );
          }
        });
        _dbHelper.checkGeneration(generation);
        if (mounted) {
          state = [for (final item in state) replacements[item.id] ?? item];
        }
      });

  Future<void> unlinkTwoTasks(String id1, String id2) =>
      _enqueue((generation) async {
        if (!mounted) {
          return;
        }
        final replacements = <String, Reminder>{};
        for (final item in state) {
          final otherId = item.id == id1 ? id2 : (item.id == id2 ? id1 : null);
          if (otherId != null && item.linkedTaskIds.contains(otherId)) {
            replacements[item.id] = item.copyWith(
              linkedTaskIds: item.linkedTaskIds
                  .where((id) => id != otherId)
                  .toList(),
            );
          }
        }
        if (replacements.isEmpty) return;
        await _dbHelper.writeTransaction(generation, (txn) async {
          for (final item in replacements.values) {
            await txn.update(
              'Reminders',
              {'linked_task_ids': item.toJson()['linked_task_ids']},
              where: 'id = ?',
              whereArgs: [item.id],
            );
          }
        });
        _dbHelper.checkGeneration(generation);
        if (mounted) {
          state = [for (final item in state) replacements[item.id] ?? item];
        }
      });

  Future<ReminderBatchResult> scanAndApplyDynamicUrgency() =>
      _enqueue(_applyDynamicUrgency);

  Future<ReminderBatchResult> _applyDynamicUrgency(
    DataGeneration generation, {
    bool synchronize = true,
  }) {
    _dbHelper.checkGeneration(generation);
    if (!mounted) {
      throw StateError('Reminder state is no longer active.');
    }
    // Most heartbeats have no candidate. Avoid a whole-table SQL read/write
    // transaction in that case; a LAN refresh evaluates its newly loaded rows.
    final candidates = const DynamicUrgencyService().evaluatePromotions(state);
    if (identical(candidates, state)) {
      return Future.value(const ReminderBatchResult());
    }
    return _dbHelper.runOperation(generation, () async {
      final result = await _dbHelper.writeTransaction(generation, (txn) async {
        // LAN writes may have changed a row since the last provider refresh.
        final original = (await txn.query(
          'Reminders',
        )).map(Reminder.fromJson).toList();
        final updated = const DynamicUrgencyService().evaluatePromotions(
          original,
        );
        final promoted = [
          for (var i = 0; i < updated.length; i++)
            if (!identical(updated[i], original[i])) updated[i],
        ];
        for (final item in promoted) {
          await txn.update(
            'Reminders',
            {
              'quadrant_level': item.quadrantLevel,
              'original_quadrant_level': item.originalQuadrantLevel,
              'is_dynamically_promoted': item.isDynamicallyPromoted ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [item.id],
          );
        }
        return (updated: updated, promoted: promoted);
      });
      _dbHelper.checkGeneration(generation);
      if (mounted) state = result.updated;
      var failures = 0;
      if (synchronize) {
        for (final item in result.promoted) {
          if (await _synchronizeReminder(item, generation)) failures++;
        }
      }
      return ReminderBatchResult(
        changed: result.promoted.length,
        nativeSyncFailures: failures,
      );
    });
  }
}
