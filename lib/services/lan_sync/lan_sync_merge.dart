import 'package:sqflite/sqflite.dart';

import '../../models/departure_plan.dart';
import '../../models/media_record.dart';
import '../../models/medication_plan.dart';
import '../../models/reminder.dart';
import '../../models/task_details.dart';
import 'lan_sync_models.dart';

/// Stateless validation and SQLite merge engine for LAN sync payloads.
abstract final class LanSyncMergeEngine {
  static List<Reminder> parseReminders(Map<String, dynamic> data) {
    try {
      return (data['reminders'] as List).map((row) {
        final reminder = Reminder.fromJson(row as Map<String, dynamic>);
        if (reminder.quadrantLevel < 1 || reminder.quadrantLevel > 4) {
          throw const FormatException('Invalid quadrantLevel');
        }
        final details = reminder.details;
        if (details.kind == 'medicationPlan') {
          MedicationPlan.fromJson(details.data);
        }
        if (details.kind == 'medication') Medicine.fromJson(details.data);
        if (details.kind == 'departure') DeparturePlan.fromJson(details.data);
        return reminder;
      }).toList();
    } catch (_) {
      throw const FormatException('Invalid sync reminders');
    }
  }

  static Future<Set<String>> merge(
    DatabaseExecutor db,
    List<Reminder> incoming, {
    List<MediaRecord> incomingMedia = const <MediaRecord>[],
    Map<String, String> stagedPaths = const <String, String>{},
    Map<String, LanSyncConflict>? conflicts,
  }) async {
    final usedStaged = <String>{};
    final newlyInsertedMediaIds = <String>{};
    var knownMediaIds = <String>{};
    final needsMediaLookup =
        incomingMedia.isNotEmpty ||
        incoming.any(
          (r) => r.recordId != null || r.details.attachmentIds.isNotEmpty,
        );
    if (needsMediaLookup) {
      final rows = await db.query('MediaRecords', columns: ['id']);
      knownMediaIds = {for (final row in rows) row['id'] as String};
    }
    for (final record in incomingMedia) {
      if (knownMediaIds.contains(record.id)) continue;
      if (record.type == 'text') {
        await db.insert('MediaRecords', record.toJson());
        knownMediaIds.add(record.id);
        newlyInsertedMediaIds.add(record.id);
        continue;
      }
      final stagedPath = stagedPaths[record.id];
      if (stagedPath == null) continue;
      await db.insert(
        'MediaRecords',
        MediaRecord(
          id: record.id,
          type: record.type,
          contentOrPath: stagedPath,
          createdAt: record.createdAt,
        ).toJson(),
      );
      usedStaged.add(record.id);
      knownMediaIds.add(record.id);
      newlyInsertedMediaIds.add(record.id);
    }

    final existingById = <String, Map<String, Object?>>{
      for (final row in await db.query('Reminders'))
        if (row['id'] is String) row['id'] as String: row,
    };

    for (final reminder in incoming) {
      final stored = existingById[reminder.id];
      if (stored == null) {
        // A peer's acknowledgement belongs to that device. Keep the shared
        // effective time and recurrence anchor, but start a local occurrence.
        var candidate = reminder.copyWith(
          noticeRevision: 0,
          noticeAcknowledgedAt: null,
          upcomingDismissedAt: null,
        );
        if (candidate.details.attachmentIds.any(
          (id) => !knownMediaIds.contains(id),
        )) {
          final validAttachments = [
            for (final id in candidate.details.attachmentIds)
              if (knownMediaIds.contains(id)) id,
          ];
          candidate = candidate.copyWith(
            detailsJson: candidate.details
                .patch({'attachment_ids': validAttachments})
                .encode(),
          );
        }
        final row = candidate.toJson();
        if (candidate.recordId != null &&
            !knownMediaIds.contains(candidate.recordId)) {
          row['record_id'] = null;
        }
        await db.insert('Reminders', row);
        existingById[reminder.id] = row;
        continue;
      }
      final completes = stored['is_completed'] != 1 && reminder.isCompleted;
      final hasNewAttachments =
          newlyInsertedMediaIds.isNotEmpty &&
          reminder.details.attachmentIds.any(newlyInsertedMediaIds.contains);
      if (conflicts == null && !completes && !hasNewAttachments) continue;
      final current = Reminder.fromJson(stored);
      if (conflicts != null) {
        final local = LanSyncConflict.contentOf(current);
        final peer = LanSyncConflict.contentOf(reminder);
        if (local != peer) {
          conflicts[reminder.id] = LanSyncConflict(
            taskId: reminder.id,
            local: local,
            peer: peer,
          );
        }
      }
      final addedAttachments =
          current.details.kind == 'task' && reminder.details.kind == 'task'
          ? [
              for (final id in reminder.details.attachmentIds)
                if (newlyInsertedMediaIds.contains(id) &&
                    knownMediaIds.contains(id) &&
                    !current.details.attachmentIds.contains(id))
                  id,
            ]
          : const <String>[];
      final canAddAttachments =
          addedAttachments.isNotEmpty &&
          current.details.attachmentIds.length < TaskDetails.maxAttachments;
      if (completes || canAddAttachments) {
        // Completion wins, and newly received peer attachments are linked,
        // without overwriting this device's newer title, snooze time, or
        // locally assigned revision.
        var updated = current;
        if (canAddAttachments) {
          final mergedIds = [
            ...current.details.attachmentIds,
            ...addedAttachments,
          ].take(TaskDetails.maxAttachments).toList();
          updated = updated.copyWith(
            detailsJson: current.details
                .patch({'attachment_ids': mergedIds})
                .encode(),
          );
        }
        if (completes) {
          final completedAt = reminder.details.completedAt ?? DateTime.now();
          final doseTakenAt =
              current.details.kind == 'medication' &&
                  reminder.details.data['dose_taken_at'] is String
              ? reminder.details.data['dose_taken_at'] as String
              : null;
          final completionPatch = <String, dynamic>{
            'completed_at': completedAt.toIso8601String(),
            if (current.details.kind == 'medication' &&
                reminder.details.doseOutcome != null)
              'dose_outcome': reminder.details.doseOutcome,
            if (doseTakenAt != null)
              'data': {
                ...updated.details.data,
                'dose_taken_at': doseTakenAt,
              },
          };
          var nextDetails = updated.details.patch(completionPatch);
          if (!nextDetails.history.any((e) => e.action == 'completed')) {
            nextDetails = nextDetails.record('completed', completedAt);
          }
          updated = updated.copyWith(
            isCompleted: true,
            noticeRevision: current.noticeRevision + 1,
            noticeAcknowledgedAt: null,
            upcomingDismissedAt: null,
            snoozedAt: null,
            recurrenceAnchorTime: null,
            recurrenceEventAnchorTime: null,
            detailsJson: nextDetails.encode(),
          );
        }
        final updatedRow = updated.toJson();
        await db.update(
          'Reminders',
          updatedRow,
          where: 'id = ?',
          whereArgs: [reminder.id],
        );
        existingById[reminder.id] = updatedRow;
      }
    }
    return usedStaged;
  }
}
