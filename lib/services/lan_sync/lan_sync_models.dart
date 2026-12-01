import '../../models/ordinary_series.dart';
import '../../models/reminder.dart';

class LanSyncServerInfo {
  final bool isRunning;
  final String ip;
  final int port;
  final String pin;

  LanSyncServerInfo({
    required this.isRunning,
    required this.ip,
    required this.port,
    required this.pin,
  });
}

typedef LanSyncPeerAddress = ({String host, int port});

typedef LanSyncTaskContent = ({String title, String note, bool inTrash});

enum LanSyncFailure {
  invalidPin,
  pinLocked,
  payloadTooLarge,
  timeout,
  unreachable,
  invalidResponse,
  storageUnavailable,
  unknown,
}

class LanSyncConflict {
  const LanSyncConflict({
    required this.taskId,
    required this.local,
    required this.peer,
  });

  final String taskId;
  final LanSyncTaskContent local, peer;

  bool canAdoptText(Reminder reminder) =>
      reminder.id == taskId &&
      reminder.isVisible &&
      !reminder.capturePending &&
      reminder.details.kind == 'task' &&
      !OrdinarySeries.isOwner(reminder) &&
      !OrdinarySeries.isOccurrence(reminder) &&
      contentOf(reminder) == local &&
      (peer.title == local.title || peer.title.trim().isNotEmpty) &&
      (local.title != peer.title || local.note != peer.note);

  bool canAdoptTrash(Reminder reminder) =>
      local.inTrash != peer.inTrash &&
      reminder.id == taskId &&
      !reminder.capturePending &&
      !reminder.isRecurring &&
      reminder.details.kind == 'task' &&
      reminder.details.planId == null &&
      reminder.details.archivedAt == null &&
      !OrdinarySeries.isOwner(reminder) &&
      !OrdinarySeries.isOccurrence(reminder) &&
      contentOf(reminder) == local;

  static LanSyncTaskContent contentOf(Reminder reminder) => (
    title: reminder.taskTitle,
    note: reminder.taskSummary ?? '',
    inTrash: reminder.details.deletedAt != null,
  );
}
