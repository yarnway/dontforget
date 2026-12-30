part of 'providers.dart';

/// AI capture proposal enrichment/application and spaced-repetition vocabulary
/// word grading for [RemindersNotifier].
mixin _RemindersCaptureAndReview
    on _RemindersNotifierBase, _RemindersNotificationSync {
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
          final accepted = (this as RemindersNotifier)._independentCaptures(
            roots,
            at,
          );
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
              _RemindersNotifierBase._noticeMetadata.contains(entry.key) ||
              expectedFields[entry.key] == entry.value,
        );
        if (current.isCompleted ||
            current.captureProposalJson == null ||
            current.captureProposalJson != expected.captureProposalJson ||
            current.noticeRevision != expected.noticeRevision ||
            !unchanged) {
          throw const StaleReminderOccurrenceException();
        }
        final result = (this as RemindersNotifier)._independentCaptures(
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
}
