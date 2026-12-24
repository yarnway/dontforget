import '../models/reminder.dart';

enum TaskSearchFilter { all, pending, today, overdue, completed }

enum TaskSearchSort { source, dueSoonest, newest, priority }

enum TaskSearchField {
  title,
  summary,
  project,
  tag,
  checklist,
  subtask,
  source,
}

typedef TaskSearchHit = ({
  List<String> terms,
  Set<TaskSearchField> extraFields,
});

typedef _Field = ({TaskSearchField kind, String text});
typedef _Entry = ({Reminder task, List<_Field> fields, int position});

/// An immutable search snapshot. Unchanged text shares its normalized fields
/// with the previous snapshot, while every entry uses the current task object.
class TaskSearchIndex {
  TaskSearchIndex(List<Reminder> reminders, {TaskSearchIndex? previous}) {
    for (var i = 0; i < reminders.length; i++) {
      final task = reminders[i];
      if (!task.isWorkspaceItem) continue;
      final old = previous?._byId[task.id];
      if (old != null && identical(old.task, task) && old.position == i) {
        _entries.add(old);
        _byId[task.id] = old;
        continue;
      }
      final unchanged =
          old != null &&
          old.task.taskTitle == task.taskTitle &&
          old.task.taskSummary == task.taskSummary &&
          old.task.sourceText == task.sourceText &&
          old.task.subTasks == task.subTasks &&
          old.task.detailsJson == task.detailsJson;
      final entry = (
        task: task,
        position: i,
        fields: unchanged
            ? old.fields
            : [
                (
                  kind: TaskSearchField.title,
                  text: task.taskTitle.toLowerCase(),
                ),
                if (task.taskSummary != null)
                  (
                    kind: TaskSearchField.summary,
                    text: task.taskSummary!.toLowerCase(),
                  ),
                (
                  kind: TaskSearchField.project,
                  text: task.details.project.toLowerCase(),
                ),
                for (final tag in task.details.tags)
                  (kind: TaskSearchField.tag, text: tag.toLowerCase()),
                for (final item in task.details.checklist)
                  (
                    kind: TaskSearchField.checklist,
                    text: item.label.toLowerCase(),
                  ),
                for (final text in task.subTasksView)
                  (kind: TaskSearchField.subtask, text: text.toLowerCase()),
                if (task.sourceText != null)
                  (
                    kind: TaskSearchField.source,
                    text: task.sourceText!.toLowerCase(),
                  ),
              ],
      );
      _entries.add(entry);
      _byId[task.id] = entry;
    }
  }

  final List<_Entry> _entries = [];
  final Map<String, _Entry> _byId = {};
  static final _whitespace = RegExp(r'\s+');

  static List<String> termsFor(String query) {
    final normalized = query.trim().toLowerCase();
    return normalized.isEmpty ? const [] : normalized.split(_whitespace);
  }

  static int? _priorityQuadrantForTerm(String term) {
    if (term.length == 2 && (term[0] == '!' || term[0] == '！')) {
      final level = term.codeUnitAt(1) - 0x30;
      if (level >= 1 && level <= 4) return level;
    }
    return null;
  }

  static bool _fieldMatchesTerm(_Field field, String term) {
    if (term.length > 1 && term.startsWith('@')) {
      if (field.kind == TaskSearchField.project) {
        return field.text.contains(term.substring(1));
      }
      // Match a standalone mention anywhere, not only the first occurrence:
      // `mail@team @team` still contains the `@team` token.
      for (
        var idx = field.text.indexOf(term);
        idx != -1;
        idx = field.text.indexOf(term, idx + 1)
      ) {
        if (idx == 0 || _whitespace.hasMatch(field.text[idx - 1])) return true;
      }
      return false;
    }
    if (field.text.contains(term)) return true;
    if (field.kind == TaskSearchField.tag &&
        term.length > 1 &&
        term.startsWith('#')) {
      return field.text.contains(term.substring(1));
    }
    return false;
  }

  static bool _entryMatchesTerm(_Entry entry, String term) {
    final priority = _priorityQuadrantForTerm(term);
    if (priority != null) return entry.task.quadrantLevel == priority;
    return entry.fields.any((field) => _fieldMatchesTerm(field, term));
  }

  /// Explain a visible result without copying original notes into the list.
  /// Title and summary come first, so a term visible there needs no extra hint.
  TaskSearchHit? hitFor(String id, List<String> terms) {
    if (terms.isEmpty) return null;
    final entry = _byId[id];
    if (entry == null) return null;
    final extra = <TaskSearchField>{};
    for (final term in terms) {
      if (_priorityQuadrantForTerm(term) != null) continue;
      for (final field in entry.fields) {
        if (!_fieldMatchesTerm(field, term)) continue;
        if (field.kind != TaskSearchField.title &&
            field.kind != TaskSearchField.summary) {
          extra.add(field.kind);
        }
        break;
      }
    }
    return (terms: terms, extraFields: extra);
  }

  static bool _matchesFilter(
    Reminder task,
    TaskSearchFilter filter,
    DateTime localNow,
    DateTime today,
    DateTime tomorrow,
  ) {
    final due = task.triggerTime;
    return switch (filter) {
      TaskSearchFilter.all => true,
      TaskSearchFilter.pending => !task.isCompleted,
      TaskSearchFilter.completed => task.isCompleted,
      TaskSearchFilter.today =>
        !task.isCompleted &&
            due != null &&
            !due.isBefore(today) &&
            due.isBefore(tomorrow),
      TaskSearchFilter.overdue =>
        !task.isCompleted && due != null && due.isBefore(localNow),
    };
  }

  /// Projects matching tasks and per-filter counts in one single pass using the
  /// exact same filter predicates, so chip counts always match displayed rows.
  ({List<Reminder> results, Map<TaskSearchFilter, int> counts}) project(
    String query, {
    TaskSearchFilter filter = TaskSearchFilter.all,
    TaskSearchSort sort = TaskSearchSort.source,
    bool includeAllWhenEmpty = false,
    DateTime? now,
  }) {
    final terms = termsFor(query);
    if (terms.isEmpty && !includeAllWhenEmpty) {
      return (
        results: const [],
        counts: const {
          TaskSearchFilter.all: 0,
          TaskSearchFilter.pending: 0,
          TaskSearchFilter.today: 0,
          TaskSearchFilter.overdue: 0,
          TaskSearchFilter.completed: 0,
        },
      );
    }
    final localNow = (now ?? DateTime.now()).toLocal();
    final today = DateTime(localNow.year, localNow.month, localNow.day);
    // Calendar boundaries remain correct on 23- and 25-hour local days.
    final tomorrow = DateTime(localNow.year, localNow.month, localNow.day + 1);
    final matches = <_Entry>[];
    var allCount = 0;
    var pendingCount = 0;
    var todayCount = 0;
    var overdueCount = 0;
    var completedCount = 0;
    for (final entry in _entries) {
      if (terms.isNotEmpty &&
          !terms.every((term) => _entryMatchesTerm(entry, term))) {
        continue;
      }
      final task = entry.task;
      allCount++;
      if (task.isCompleted) {
        completedCount++;
      } else {
        pendingCount++;
        final due = task.triggerTime;
        if (due != null) {
          if (!due.isBefore(today) && due.isBefore(tomorrow)) {
            todayCount++;
          }
          if (due.isBefore(localNow)) {
            overdueCount++;
          }
        }
      }
      if (_matchesFilter(task, filter, localNow, today, tomorrow)) {
        matches.add(entry);
      }
    }
    if (sort != TaskSearchSort.source) {
      matches.sort((a, b) {
        final comparison = switch (sort) {
          TaskSearchSort.dueSoonest => _compareDates(
            a.task.triggerTime,
            b.task.triggerTime,
          ),
          TaskSearchSort.newest => _compareDates(
            a.task.createdAt,
            b.task.createdAt,
            descending: true,
          ),
          TaskSearchSort.priority => _comparePriority(a.task, b.task),
          TaskSearchSort.source => 0,
        };
        return comparison == 0 ? a.position.compareTo(b.position) : comparison;
      });
    }
    return (
      results: [for (final entry in matches) entry.task],
      counts: {
        TaskSearchFilter.all: allCount,
        TaskSearchFilter.pending: pendingCount,
        TaskSearchFilter.today: todayCount,
        TaskSearchFilter.overdue: overdueCount,
        TaskSearchFilter.completed: completedCount,
      },
    );
  }

  List<Reminder> search(
    String query, {
    TaskSearchFilter filter = TaskSearchFilter.all,
    TaskSearchSort sort = TaskSearchSort.source,
    bool includeAllWhenEmpty = false,
    DateTime? now,
  }) => project(
    query,
    filter: filter,
    sort: sort,
    includeAllWhenEmpty: includeAllWhenEmpty,
    now: now,
  ).results;

  static int _comparePriority(Reminder a, Reminder b) {
    if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
    final quadrant = a.quadrantLevel.compareTo(b.quadrantLevel);
    if (quadrant != 0) return quadrant;
    return _compareDates(a.triggerTime, b.triggerTime);
  }

  static int _compareDates(
    DateTime? a,
    DateTime? b, {
    bool descending = false,
  }) {
    if (a == null) return b == null ? 0 : 1;
    if (b == null) return -1;
    return descending ? b.compareTo(a) : a.compareTo(b);
  }
}
