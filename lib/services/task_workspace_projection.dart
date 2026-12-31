import '../models/ordinary_series.dart';
import '../models/reminder.dart';
import '../ui/widgets/completed_tasks_toolbar.dart';

/// Immutable projection of workspace reminders for a specific view and minute.
class TaskWorkspaceProjection {
  const TaskWorkspaceProjection({
    required this.missedTasks,
    required this.completed,
    required this.rows,
    required this.rowIndexByTaskId,
    required this.completedIndexByTaskId,
    required this.completedCount,
    required this.todayCount,
    required this.todayCompletedCount,
    required this.futureCount,
    required this.activeAllCount,
    this.availableProjects = const [],
    this.activeProject,
    this.collapsibleOccurrenceCount = 0,
    this.collapsedMoreByTaskId = const {},
  });

  final List<Reminder> missedTasks;
  final List<Reminder> completed;
  final List<Object> rows;
  final Map<String, int> rowIndexByTaskId;
  final Map<String, int> completedIndexByTaskId;
  final int completedCount;
  final int todayCount;
  final int todayCompletedCount;
  final int futureCount;
  final int activeAllCount;
  final List<({String name, int count})> availableProjects;
  final String? activeProject;
  final int collapsibleOccurrenceCount;
  final Map<String, int> collapsedMoreByTaskId;

  static int compareActiveTasks(Reminder a, Reminder b) {
    final learning = (a.spacedRepetitionLevel > 0 ? 1 : 0).compareTo(
      b.spacedRepetitionLevel > 0 ? 1 : 0,
    );
    if (learning != 0) return learning;
    if ((a.quadrantLevel == 1) != (b.quadrantLevel == 1)) {
      return a.quadrantLevel == 1 ? -1 : 1;
    }
    final at = a.eventTime ?? a.triggerTime ?? a.nextReviewAt;
    final bt = b.eventTime ?? b.triggerTime ?? b.nextReviewAt;
    if (at == null) return bt == null ? a.id.compareTo(b.id) : 1;
    if (bt == null) return -1;
    return at.compareTo(bt);
  }

  static int _compareChronologically(Reminder a, Reminder b) {
    final at = a.eventTime ?? a.triggerTime ?? a.nextReviewAt;
    final bt = b.eventTime ?? b.triggerTime ?? b.nextReviewAt;
    if (at == null) return bt == null ? a.id.compareTo(b.id) : 1;
    if (bt == null) return -1;
    final cmp = at.compareTo(bt);
    return cmp != 0 ? cmp : a.id.compareTo(b.id);
  }

  static String? todayGroupFor(
    Reminder task,
    DateTime now,
    DateTime todayStart,
    DateTime tomorrow,
  ) {
    final deadline = task.eventTime;
    final reminder = task.triggerTime;
    final time = deadline ?? reminder;
    final review =
        task.spacedRepetitionLevel > 0 &&
        (task.nextReviewAt == null || task.nextReviewAt!.isBefore(tomorrow));
    return task.spacedRepetitionLevel > 0
        ? (review ? 'todayReview' : null)
        : (task.capturePending ||
              task.captureProposalJson != null ||
              (task.triggerTime == null &&
                  task.sourceText != null &&
                  task.createdAt?.isBefore(todayStart) == false))
        ? 'captureInbox'
        : task.quadrantLevel == 1 &&
              (task.isPinned || (time?.isBefore(tomorrow) ?? false))
        ? 'todayUrgent'
        : task.isPinned
        ? 'todayPinned'
        : (deadline != null && deadline.isBefore(now)) ||
              (reminder != null && reminder.isBefore(now))
        ? 'todayOverdue'
        : (deadline != null && deadline.isBefore(tomorrow)) ||
              (reminder != null && reminder.isBefore(tomorrow))
        ? 'todayTasks'
        : null;
  }

  static ({
    List<Reminder> kept,
    int collapsibleCount,
    Map<String, int> moreByTaskId,
  })
  _foldRecurringOccurrences(
    List<Reminder> tasks, {
    required bool collapse,
  }) {
    final byPlanId = <String, List<Reminder>>{};
    for (final task in tasks) {
      final planId = task.details.planId;
      if (planId != null &&
          planId.isNotEmpty &&
          OrdinarySeries.isOccurrence(task)) {
        byPlanId.putIfAbsent(planId, () => <Reminder>[]).add(task);
      }
    }
    var collapsibleCount = 0;
    final earliestIdByPlan = <String, String>{};
    final moreByTaskId = <String, int>{};
    for (final entry in byPlanId.entries) {
      final occs = entry.value;
      if (occs.length <= 1) continue;
      collapsibleCount += occs.length - 1;
      if (collapse) {
        var earliest = occs.first;
        for (var i = 1; i < occs.length; i++) {
          if (_compareChronologically(occs[i], earliest) < 0) {
            earliest = occs[i];
          }
        }
        earliestIdByPlan[entry.key] = earliest.id;
        moreByTaskId[earliest.id] = occs.length - 1;
      }
    }
    if (!collapse || earliestIdByPlan.isEmpty) {
      return (
        kept: tasks,
        collapsibleCount: collapsibleCount,
        moreByTaskId: const {},
      );
    }
    final kept = <Reminder>[
      for (final task in tasks)
        if (!OrdinarySeries.isOccurrence(task) ||
            task.details.planId == null ||
            !earliestIdByPlan.containsKey(task.details.planId) ||
            earliestIdByPlan[task.details.planId] == task.id)
          task,
    ];
    return (
      kept: kept,
      collapsibleCount: collapsibleCount,
      moreByTaskId: moreByTaskId,
    );
  }

  /// Projects [reminders] into view-specific grouped rows and tab counts.
  ///
  /// Avoids full-list O(N log N) sorting whenever the active view only needs a
  /// subset (`today`, `future`) or pre-sorted / board views (`missed`, `board`,
  /// `completed`).
  factory TaskWorkspaceProjection.build({
    required List<Reminder> reminders,
    required String view,
    required bool showCompleted,
    required DateTime now,
    List<Reminder>? missedReminders,
    bool collapseRecurringSeries = false,
    String? selectedProject,
  }) {
    final missedTasks =
        (missedReminders ?? selectMissedReminders(reminders, now))
            .where((r) => r.isWorkspaceItem)
            .toList(growable: false);
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final dayAfterTomorrow = DateTime(now.year, now.month, now.day + 2);
    final nextWeekStart = DateTime(now.year, now.month, now.day + 7);

    final includeCompletedList =
        view == 'completed' || (view == 'all' && showCompleted);
    final completedList = <Reminder>[];

    final Map<String, List<Reminder>>? todayGroups = view == 'today'
        ? <String, List<Reminder>>{
            'todayUrgent': <Reminder>[],
            'todayPinned': <Reminder>[],
            'todayOverdue': <Reminder>[],
            'todayTasks': <Reminder>[],
            'captureInbox': <Reminder>[],
            'todayReview': <Reminder>[],
          }
        : null;
    final List<Reminder>? futureCandidates = view == 'future'
        ? <Reminder>[]
        : null;
    final List<Reminder>? allActiveTasks =
        view != 'today' &&
            view != 'future' &&
            view != 'missed' &&
            view != 'board' &&
            view != 'completed'
        ? <Reminder>[]
        : null;

    var completedCount = 0;
    var todayCount = 0;
    var todayCompletedCount = 0;
    var futureCount = 0;
    var activeAllCount = 0;

    for (final r in reminders) {
      if (!r.isWorkspaceItem) continue;
      if (r.isCompleted) {
        if (r.details.data['learning_archive'] != true) {
          completedCount++;
          final completedAt = r.details.completedAt;
          if (completedAt != null &&
              !completedAt.isBefore(todayStart) &&
              completedAt.isBefore(tomorrow)) {
            todayCompletedCount++;
          }
          if (includeCompletedList) {
            completedList.add(r);
          }
        }
        continue;
      }

      activeAllCount++;
      final todayGroup = todayGroupFor(r, now, todayStart, tomorrow);
      if (todayGroup != null) {
        todayCount++;
        todayGroups?[todayGroup]!.add(r);
      }

      final scheduleTime = r.eventTime ?? r.triggerTime ?? r.nextReviewAt;
      if (scheduleTime != null && !scheduleTime.isBefore(tomorrow)) {
        futureCount++;
        futureCandidates?.add(r);
      }

      allActiveTasks?.add(r);
    }

    if (completedList.length > 1) {
      completedList.sort(compareCompletedTasksNewestFirst);
    }
    final completed = includeCompletedList ? completedList : const <Reminder>[];

    var availableProjects = const <({String name, int count})>[];
    String? activeProject;
    var collapsibleOccurrenceCount = 0;
    var collapsedMoreByTaskId = const <String, int>{};

    List<Reminder> applySeriesAndProjectControls(List<Reminder> source) {
      final projectCounts = <String, int>{};
      for (final task in source) {
        final project = task.details.project.trim();
        if (project.isNotEmpty) {
          projectCounts[project] = (projectCounts[project] ?? 0) + 1;
        }
      }
      if (projectCounts.isNotEmpty) {
        final sorted = [
          for (final entry in projectCounts.entries)
            (name: entry.key, count: entry.value),
        ]..sort((a, b) {
            final cmp = b.count.compareTo(a.count);
            return cmp != 0 ? cmp : a.name.compareTo(b.name);
          });
        availableProjects = sorted;
      }
      final trimmedProject = selectedProject?.trim();
      final validProject =
          trimmedProject != null &&
              trimmedProject.isNotEmpty &&
              projectCounts.containsKey(trimmedProject)
          ? trimmedProject
          : null;
      activeProject = validProject;
      final filtered = validProject == null
          ? source
          : [
              for (final task in source)
                if (task.details.project.trim() == validProject) task,
            ];
      final folded = _foldRecurringOccurrences(
        filtered,
        collapse: collapseRecurringSeries,
      );
      collapsibleOccurrenceCount = folded.collapsibleCount;
      collapsedMoreByTaskId = folded.moreByTaskId;
      return folded.kept;
    }

    final rows = <Object>[];
    if (todayGroups != null) {
      for (final group in todayGroups.entries) {
        if (group.value.isNotEmpty) {
          if (group.value.length > 1) {
            group.value.sort(compareActiveTasks);
          }
          rows.add((key: group.key, count: group.value.length));
          rows.addAll(group.value);
        }
      }
    } else if (view == 'missed') {
      rows.addAll(missedTasks);
    } else if (futureCandidates != null) {
      final visibleFuture = applySeriesAndProjectControls(futureCandidates);
      final futureGroups = <String, List<Reminder>>{
        'futureTomorrow': <Reminder>[],
        'futureThisWeek': <Reminder>[],
        'futureLater': <Reminder>[],
      };
      for (final r in visibleFuture) {
        final scheduleTime = r.eventTime ?? r.triggerTime ?? r.nextReviewAt!;
        if (scheduleTime.isBefore(dayAfterTomorrow)) {
          futureGroups['futureTomorrow']!.add(r);
        } else if (scheduleTime.isBefore(nextWeekStart)) {
          futureGroups['futureThisWeek']!.add(r);
        } else {
          futureGroups['futureLater']!.add(r);
        }
      }
      for (final group in futureGroups.entries) {
        if (group.value.isNotEmpty) {
          if (group.value.length > 1) {
            group.value.sort(compareActiveTasks);
          }
          rows.add((key: group.key, count: group.value.length));
          rows.addAll(group.value);
        }
      }
    } else if (allActiveTasks != null) {
      final visibleAll = applySeriesAndProjectControls(allActiveTasks);
      if (visibleAll.length > 1) {
        visibleAll.sort(compareActiveTasks);
      }
      rows.addAll(visibleAll);
    }

    final rowIndexByTaskId = <String, int>{};
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row is Reminder) {
        rowIndexByTaskId[row.id] = i;
      }
    }
    final completedIndexByTaskId = <String, int>{
      for (var i = 0; i < completed.length; i++) completed[i].id: i,
    };

    return TaskWorkspaceProjection(
      missedTasks: missedTasks,
      completed: completed,
      rows: rows,
      rowIndexByTaskId: rowIndexByTaskId,
      completedIndexByTaskId: completedIndexByTaskId,
      completedCount: completedCount,
      todayCount: todayCount,
      todayCompletedCount: todayCompletedCount,
      futureCount: futureCount,
      activeAllCount: activeAllCount,
      availableProjects: availableProjects,
      activeProject: activeProject,
      collapsibleOccurrenceCount: collapsibleOccurrenceCount,
      collapsedMoreByTaskId: collapsedMoreByTaskId,
    );
  }
}
