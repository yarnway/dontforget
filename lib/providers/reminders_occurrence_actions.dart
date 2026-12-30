part of 'providers.dart';

/// Transactional occurrence actions (acknowledge, snooze, complete, skip,
/// and notification action responses).
mixin _RemindersOccurrenceActions
    on _RemindersNotifierBase, _RemindersNotificationSync {
  Future<ReminderActionResult> acknowledgeOccurrence(
    Reminder expected, {
    required ReminderNoticePhase phase,
    DateTime? now,
  }) => _actOnOccurrences(
    [expected],
    [
      phase == ReminderNoticePhase.upcoming
          ? _ReminderAction.acknowledgeUpcoming
          : _ReminderAction.acknowledgeDue,
    ],
    now ?? DateTime.now(),
  ).then((results) => results.single);

  Future<List<ReminderActionResult>> acknowledgeOccurrences(
    List<Reminder> expected, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final snapshot = List<Reminder>.of(expected);
    return _actOnOccurrences(snapshot, [
      for (final item in snapshot)
        item.triggerTime?.isAfter(at) ?? false
            ? _ReminderAction.acknowledgeUpcoming
            : _ReminderAction.acknowledgeDue,
    ], at);
  }

  Future<ReminderActionResult> snoozeOccurrence(
    Reminder expected, {
    DateTime? now,
    Duration duration = const Duration(minutes: 5),
  }) {
    if (duration <= Duration.zero) {
      return Future.error(ArgumentError.value(duration, 'duration'));
    }
    return _actOnOccurrences(
      [expected],
      [_ReminderAction.snooze],
      now ?? DateTime.now(),
      snoozeDuration: duration,
    ).then((results) => results.single);
  }

  Future<ReminderActionResult> completeOccurrence(
    Reminder expected, {
    DateTime? now,
  }) => _actOnOccurrences(
    [expected],
    [_ReminderAction.complete],
    now ?? DateTime.now(),
  ).then((results) => results.single);

  /// Payload validation is repeated under the existing operation/generation
  /// gate and in the same transaction that edits the occurrence.
  Future<ReminderActionResult> performNotificationAction(
    Reminder expected, {
    required NotificationPayload payload,
    required String actionId,
    required DateTime occurredAt,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final action = switch (actionId) {
      'complete' => _ReminderAction.complete,
      'snooze_15' || 'snooze_60' => _ReminderAction.snooze,
      'skip_occurrence' => _ReminderAction.skip,
      _ => null,
    };
    if (action == null ||
        (action == _ReminderAction.skip && !expected.canSkipOccurrence) ||
        occurredAt.isAfter(at.add(const Duration(minutes: 5)))) {
      return Future.value(
        const ReminderActionResult(ReminderActionDisposition.stale),
      );
    }
    var target = occurredAt.add(
      Duration(minutes: actionId == 'snooze_60' ? 60 : 15),
    );
    if (!target.isAfter(at)) target = at.add(const Duration(minutes: 1));
    return _actOnOccurrences(
      [expected],
      [action],
      at,
      snoozeDuration: target.difference(at),
      notificationPayload: payload,
    ).then((results) => results.single);
  }

  Future<ReminderActionResult> skipOccurrence(
    Reminder expected, {
    DateTime? now,
  }) => _actOnOccurrences(
    [expected],
    [_ReminderAction.skip],
    now ?? DateTime.now(),
  ).then((results) => results.single);

  Future<List<ReminderActionResult>> _actOnOccurrences(
    List<Reminder> expected,
    List<_ReminderAction> actions,
    DateTime now, {
    Duration snoozeDuration = const Duration(minutes: 5),
    NotificationPayload? notificationPayload,
    DataGeneration? postponeGeneration,
  }) => _enqueue(
    (generation) => _dbHelper.runOperation(generation, () async {
      if (!mounted) {
        return [
          for (final _ in expected)
            const ReminderActionResult(ReminderActionDisposition.stale),
        ];
      }
      final epoch = notificationPayload == null
          ? null
          : await _dbHelper.readNotificationEpoch();
      _dbHelper.checkGeneration(generation);
      final results = await _dbHelper.writeTransaction(generation, (txn) async {
        final saved = <ReminderActionResult>[];
        for (var index = 0; index < expected.length; index++) {
          final wanted = expected[index];
          final action = actions[index];
          final rows = await txn.query(
            'Reminders',
            where: 'id = ?',
            whereArgs: [wanted.id],
          );
          final current = rows.isEmpty ? null : Reminder.fromJson(rows.single);
          if (current == null ||
              (postponeGeneration != null &&
                  (!mapEquals(current.toJson(), wanted.toJson()) ||
                      !now.add(snoozeDuration).isAfter(DateTime.now()))) ||
              (notificationPayload != null &&
                  (!notificationPayload.matches(
                        current,
                        currentDatasetEpoch: epoch!,
                      ) ||
                      (action == _ReminderAction.skip &&
                          !current.canSkipOccurrence))) ||
              (!current.isVisible ||
                  current.details.paused ||
                  current.isCompleted ||
                  OrdinarySeries.isOwner(current) ||
                  current.details.kind == 'medicationPlan') ||
              (action == _ReminderAction.skip && !current.canSkipOccurrence) ||
              current.occurrenceIdentity != wanted.occurrenceIdentity ||
              (action == _ReminderAction.snooze &&
                  (!current.canNotify ||
                      current.noticeAcknowledgedAt != null)) ||
              (action != _ReminderAction.complete &&
                  current.triggerTime == null) ||
              ((action == _ReminderAction.snooze ||
                      action == _ReminderAction.acknowledgeDue) &&
                  current.triggerTime!.isAfter(now))) {
            saved.add(
              const ReminderActionResult(ReminderActionDisposition.stale),
            );
            continue;
          }
          Reminder next;
          if (action == _ReminderAction.acknowledgeUpcoming ||
              action == _ReminderAction.acknowledgeDue) {
            final upcoming = action == _ReminderAction.acknowledgeUpcoming;
            if ((upcoming
                    ? current.upcomingDismissedAt
                    : current.noticeAcknowledgedAt) !=
                null) {
              saved.add(
                ReminderActionResult(
                  ReminderActionDisposition.alreadyApplied,
                  reminder: current,
                ),
              );
              continue;
            }
            next = upcoming
                ? current.copyWith(upcomingDismissedAt: now)
                : current.copyWith(noticeAcknowledgedAt: now);
          } else {
            final snooze = action == _ReminderAction.snooze;
            // A retained calendar anchor can precede the current occurrence.
            // Completing that occurrence early must still advance past it.
            final cutoff = current.triggerTime?.isAfter(now) ?? false
                ? current.triggerTime!
                : now;
            final nextTime = snooze
                ? now.add(snoozeDuration)
                : current.getNextOccurrence(after: cutoff);
            next = current.copyWith(
              triggerTime: nextTime ?? current.triggerTime,
              timeOrigin: snooze
                  ? ReminderTimeOrigin.manual
                  : ReminderTimeOrigin.unknown,
              eventTime:
                  !snooze &&
                      nextTime != null &&
                      current.details.kind == 'departure'
                  ? nextTime.add(
                      Duration(minutes: current.details.data['lead'] as int),
                    )
                  : !snooze &&
                        nextTime != null &&
                        current.eventTime != null &&
                        current.details.repeat != null &&
                        (current.details.repeat!.anchor != null ||
                            !current.details.repeat!.exceptions.isEmpty ||
                            !const {
                              'monthly',
                              'yearly',
                            }.contains(current.recurrenceRule))
                  ? RemindersNotifier._eventForTrigger(current, nextTime)
                  : !snooze && nextTime != null && current.eventTime != null
                  ? current
                        .copyWith(
                          triggerTime:
                              current.recurrenceEventAnchorTime ??
                              current.eventTime,
                          recurrenceAnchorTime:
                              current.recurrenceEventAnchorTime ??
                              current.eventTime,
                        )
                        .getNextOccurrence(
                          after: current.eventTime!.isAfter(now)
                              ? current.eventTime
                              : now,
                        )
                  : current.eventTime,
              detailsJson:
                  current.detailsJson == null &&
                      current.details.kind == 'task' &&
                      current.details.history.isEmpty
                  ? const TaskDetails()
                        .record(
                          snooze
                              ? 'snoozed'
                              : action == _ReminderAction.skip
                              ? 'skipped'
                              : 'completed',
                          now,
                          scheduled: current.eventTime ?? current.triggerTime,
                        )
                        .patch({
                          'completed_at': nextTime == null
                              ? now.toIso8601String()
                              : null,
                        })
                        .encode()
                  : current.details
                        .record(
                          snooze
                              ? 'snoozed'
                              : action == _ReminderAction.skip
                              ? current.details.kind == 'medication'
                                    ? 'not_taken'
                                    : 'skipped'
                              : current.details.kind == 'medication'
                              ? 'taken'
                              : 'completed',
                          now,
                          scheduled: current.eventTime ?? current.triggerTime,
                        )
                        .patch({
                          'completed_at': nextTime == null
                              ? now.toIso8601String()
                              : null,
                          if (!snooze && current.details.kind == 'medication')
                            'dose_outcome': action == _ReminderAction.skip
                                ? 'not_taken'
                                : 'taken',
                          if (!snooze && current.details.kind == 'medication')
                            'data': {
                              ...current.details.data,
                              'dose_taken_at': action == _ReminderAction.skip
                                  ? null
                                  : now.toIso8601String(),
                            },
                          if (!snooze && nextTime != null)
                            'checklist': [
                              for (final item in current.details.checklist)
                                item
                                    .copyWith(done: item.once && item.done)
                                    .toJson(),
                            ],
                        })
                        .encode(),
              isCompleted: nextTime == null,
              isPinned: snooze ? current.isPinned : false,
              noticeRevision: current.noticeRevision + 1,
              noticeAcknowledgedAt: null,
              upcomingDismissedAt: null,
              snoozedAt: snooze ? now : null,
              recurrenceAnchorTime: snooze || nextTime != null
                  ? current.recurrenceAnchorTime ?? current.triggerTime
                  : null,
              recurrenceEventAnchorTime: snooze || nextTime != null
                  ? current.recurrenceEventAnchorTime ?? current.eventTime
                  : null,
            );
          }
          if (action == _ReminderAction.snooze &&
              current.details.kind == 'departure' &&
              current.details.planId != null &&
              current.eventTime != null) {
            final owners = await txn.query(
              'Reminders',
              where: 'id = ?',
              whereArgs: [current.details.planId],
            );
            if (owners.isEmpty) throw const StaleReminderOccurrenceException();
            final owner = Reminder.fromJson(owners.single);
            final plan = _buildDeparturePlan(owner);
            next = next.copyWith(
              taskSummary: plan.summaryFor(
                current.eventTime!,
                current.details.checklist,
                delivery: next.triggerTime,
                language:
                    current.details.data['notification_language'] as String? ??
                    'zh',
              ),
            );
          }
          await txn.update(
            'Reminders',
            next.toJson()..remove('id'),
            where: 'id = ?',
            whereArgs: [next.id],
          );
          saved.add(
            ReminderActionResult(
              ReminderActionDisposition.applied,
              reminder: next,
              postponeUndo:
                  postponeGeneration != null && action == _ReminderAction.snooze
                  ? ReminderPostponeUndo._(current, next, generation)
                  : null,
            ),
          );
        }
        return saved;
      });
      _dbHelper.checkGeneration(generation);
      _publish(results.map((r) => r.reminder).whereType<Reminder>());
      final reconciled = <ReminderActionResult>[];
      for (var index = 0; index < results.length; index++) {
        final result = results[index];
        if (!result.accepted ||
            actions[index] == _ReminderAction.acknowledgeUpcoming) {
          reconciled.add(result);
          continue;
        }
        final saved = result.reminder!;
        final failed = await _synchronizeNotification(
          saved.id,
          generation,
          () => saved.isCompleted || saved.noticeAcknowledgedAt != null
              ? _notifications.cancelReminderStrict(saved.id)
              : _notifications.scheduleReminderStrict(saved),
          cancellation: saved.isCompleted || saved.noticeAcknowledgedAt != null,
        );
        _dbHelper.checkGeneration(generation);
        reconciled.add(
          ReminderActionResult(
            result.disposition,
            reminder: result.reminder,
            postponeUndo: result.postponeUndo,
            nativeSyncFailed: failed,
          ),
        );
      }
      return reconciled;
    }),
    generation: postponeGeneration,
  );
}
