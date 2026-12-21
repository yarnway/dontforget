import 'reminder.dart';

typedef FacetCount = ({String label, int count});

/// One traversal per task revision; bounded title samples also feed reviews.
class TaskStatistics {
  TaskStatistics._(
    this.total,
    this.completed,
    this.categories,
    this.completedTitles,
    this.pendingTitles,
    this.overdue,
    this.dueToday,
    this.unscheduledPending,
    this.topTags,
    this.topProjects,
  );

  factory TaskStatistics.from(
    Iterable<Reminder> reminders, {
    DateTime? now,
  }) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final todayStart = DateTime(refNow.year, refNow.month, refNow.day);
    final tomorrowStart = DateTime(refNow.year, refNow.month, refNow.day + 1);
    var total = 0;
    var completed = 0;
    var overdue = 0;
    var dueToday = 0;
    var unscheduledPending = 0;
    final categories = List.filled(4, 0);
    final doneTitles = <String>[];
    final todoTitles = <String>[];
    Map<String, ({String display, int count})>? tagCounts;
    Map<String, ({String display, int count})>? projectCounts;

    for (final task in reminders) {
      total++;
      if (task.isCompleted) {
        completed++;
      } else {
        final trigger = task.triggerTime;
        final event = task.eventTime;
        final isTaskOverdue =
            (trigger != null && trigger.isBefore(refNow)) ||
            (event != null && event.isBefore(refNow));
        if (isTaskOverdue) {
          overdue++;
        } else {
          final schedule = event ?? trigger;
          if (schedule == null) {
            unscheduledPending++;
          } else if (!schedule.isBefore(todayStart) &&
              schedule.isBefore(tomorrowStart)) {
            dueToday++;
          }
        }
      }
      if (task.quadrantLevel >= 1 && task.quadrantLevel <= 4) {
        categories[task.quadrantLevel - 1]++;
      }
      final sample = task.isCompleted ? doneTitles : todoTitles;
      if (sample.length < 6) {
        sample.add(String.fromCharCodes(task.taskTitle.runes.take(160)));
      }
      if (task.detailsJson != null && task.detailsJson!.isNotEmpty) {
        final details = task.details;
        final proj = details.project.trim();
        if (proj.isNotEmpty) {
          final map = projectCounts ??= <String, ({String display, int count})>{};
          final key = proj.toLowerCase();
          final prev = map[key];
          map[key] = prev == null
              ? (display: proj, count: 1)
              : (display: prev.display, count: prev.count + 1);
        }
        if (details.tags.isNotEmpty) {
          final map = tagCounts ??= <String, ({String display, int count})>{};
          for (final rawTag in details.tags) {
            final tag = rawTag.trim();
            if (tag.isEmpty) continue;
            final key = tag.toLowerCase();
            final prev = map[key];
            map[key] = prev == null
                ? (display: tag, count: 1)
                : (display: prev.display, count: prev.count + 1);
          }
        }
      }
    }

    List<FacetCount> rankFacets(
      Map<String, ({String display, int count})>? source,
      int maxItems,
    ) {
      if (source == null || source.isEmpty) return const [];
      final sorted = source.values.toList(growable: false)
        ..sort((a, b) {
          final cmp = b.count.compareTo(a.count);
          return cmp != 0 ? cmp : a.display.compareTo(b.display);
        });
      return List.unmodifiable([
        for (final entry in sorted.take(maxItems))
          (label: entry.display, count: entry.count),
      ]);
    }

    return TaskStatistics._(
      total,
      completed,
      List.unmodifiable(categories),
      List.unmodifiable(doneTitles),
      List.unmodifiable(todoTitles),
      overdue,
      dueToday,
      unscheduledPending,
      rankFacets(tagCounts, 8),
      rankFacets(projectCounts, 6),
    );
  }

  final int total;
  final int completed;
  final List<int> categories;
  final List<String> completedTitles;
  final List<String> pendingTitles;
  final int overdue;
  final int dueToday;
  final int unscheduledPending;
  final List<FacetCount> topTags;
  final List<FacetCount> topProjects;
  int get pending => total - completed;
  double get completionFraction => total == 0 ? 0 : completed / total;
  int get completionPercent => (completionFraction * 100).round();
}
