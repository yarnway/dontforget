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

/// Cached summary of non-empty quick-filter facets present in a [TaskSearchIndex].
class TaskSearchFacets {
  const TaskSearchFacets({
    required this.projects,
    required this.tags,
    required this.priority1Count,
    required this.pinnedCount,
    required this.mediaCount,
    required this.checklistCount,
    required this.recurringCount,
  });

  final List<({String label, int count})> projects;
  final List<({String label, int count})> tags;
  final int priority1Count;
  final int pinnedCount;
  final int mediaCount;
  final int checklistCount;
  final int recurringCount;

  bool get isEmpty =>
      projects.isEmpty &&
      tags.isEmpty &&
      priority1Count == 0 &&
      pinnedCount == 0 &&
      mediaCount == 0 &&
      checklistCount == 0 &&
      recurringCount == 0;
}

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
  TaskSearchFacets? _cachedFacets;
  static final _whitespace = RegExp(r'[\s\u3000]+');

  /// Single-pass lazily cached facet counts for quick-filter chips.
  TaskSearchFacets get facets => _cachedFacets ??= _computeFacets();

  TaskSearchFacets _computeFacets() {
    final projectCounts = <String, ({String label, int count})>{};
    final tagCounts = <String, ({String label, int count})>{};
    var priority1 = 0;
    var pinned = 0;
    var media = 0;
    var checklist = 0;
    var recurring = 0;
    for (final entry in _entries) {
      final task = entry.task;
      final details = task.details;
      if (!task.isCompleted && task.quadrantLevel == 1) priority1++;
      if (task.isPinned) pinned++;
      if ((task.recordId != null && task.recordId!.isNotEmpty) ||
          details.attachmentIds.isNotEmpty) {
        media++;
      }
      if (details.checklist.isNotEmpty) checklist++;
      if (task.isRecurring || details.data['ordinary_occurrence'] == true) {
        recurring++;
      }
      final project = details.project.trim();
      if (project.isNotEmpty) {
        final key = project.toLowerCase();
        final prev = projectCounts[key];
        projectCounts[key] = (
          label: prev?.label ?? project,
          count: (prev?.count ?? 0) + 1,
        );
      }
      for (final rawTag in details.tags) {
        final tag = rawTag.trim();
        if (tag.isEmpty) continue;
        final key = tag.toLowerCase();
        final prev = tagCounts[key];
        tagCounts[key] = (
          label: prev?.label ?? tag,
          count: (prev?.count ?? 0) + 1,
        );
      }
    }
    List<({String label, int count})> topEntries(
      Map<String, ({String label, int count})> source,
    ) {
      final list = source.values.toList()
        ..sort((a, b) {
          final cmp = b.count.compareTo(a.count);
          return cmp != 0
              ? cmp
              : a.label.toLowerCase().compareTo(b.label.toLowerCase());
        });
      return list.length > 4 ? list.sublist(0, 4) : list;
    }

    return TaskSearchFacets(
      projects: topEntries(projectCounts),
      tags: topEntries(tagCounts),
      priority1Count: priority1,
      pinnedCount: pinned,
      mediaCount: media,
      checklistCount: checklist,
      recurringCount: recurring,
    );
  }

  /// Adds or removes [token] (case-insensitive exact token match) in [query].
  static String toggleQueryToken(String query, String token) {
    final target = token.trim();
    if (target.isEmpty) return query.trim();
    final targetLower = target.toLowerCase();
    final existing = query
        .trim()
        .split(_whitespace)
        .where((part) => part.isNotEmpty)
        .toList();
    var removed = false;
    final next = <String>[];
    for (final part in existing) {
      if (part.toLowerCase() == targetLower) {
        removed = true;
      } else {
        next.add(part);
      }
    }
    if (!removed) next.add(target);
    return next.join(' ');
  }

  static bool hasQueryToken(String query, String token) {
    final targetLower = token.trim().toLowerCase();
    if (targetLower.isEmpty) return false;
    return termsFor(query).contains(targetLower);
  }

  static List<String> termsFor(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const [];
    final seen = <String>{};
    final result = <String>[];
    for (final part in normalized.split(_whitespace)) {
      if (part.isNotEmpty && seen.add(part)) {
        result.add(part);
      }
    }
    return result;
  }

  static int? _priorityQuadrantForTerm(String term) {
    if (term.length == 2 && (term[0] == '!' || term[0] == '！')) {
      final level = term.codeUnitAt(1) - 0x30;
      if (level >= 1 && level <= 4) return level;
    }
    return null;
  }

  static String _normalizeOperatorTerm(String term) =>
      term.contains('：') ? term.replaceFirst('：', ':') : term;

  static bool? _operatorMatches(Reminder task, String term, DateTime now) {
    final normalized = _normalizeOperatorTerm(term);
    return switch (normalized) {
      'is:pinned' => task.isPinned,
      'is:recurring' =>
        task.isRecurring || task.details.data['ordinary_occurrence'] == true,
      'is:done' => task.isCompleted,
      'is:todo' => !task.isCompleted,
      'is:overdue' =>
        !task.isCompleted &&
            ((task.triggerTime != null && task.triggerTime!.isBefore(now)) ||
                (task.eventTime != null && task.eventTime!.isBefore(now))),
      'has:media' =>
        (task.recordId != null && task.recordId!.isNotEmpty) ||
            task.details.attachmentIds.isNotEmpty,
      'has:checklist' => task.details.checklist.isNotEmpty,
      'has:due' => task.triggerTime != null || task.eventTime != null,
      'no:due' => task.triggerTime == null && task.eventTime == null,
      _ => null,
    };
  }

  static bool isStructuredOperator(String term) =>
      _priorityQuadrantForTerm(term) != null ||
      const {
        'is:pinned',
        'is:recurring',
        'is:done',
        'is:todo',
        'is:overdue',
        'has:media',
        'has:checklist',
        'has:due',
        'no:due',
      }.contains(_normalizeOperatorTerm(term));

  static bool _fieldMatchesTerm(_Field field, String term) {
    if (term.length > 1 && (term.startsWith('@') || term.startsWith('＠'))) {
      final needle = term.substring(1);
      if (field.kind == TaskSearchField.project) {
        return field.text.contains(needle);
      }
      final canonical = '@$needle';
      // Match a standalone mention anywhere, not only the first occurrence:
      // `mail@team @team` still contains the `@team` token.
      for (final variant in term.startsWith('＠') ? [canonical, term] : [term]) {
        for (
          var idx = field.text.indexOf(variant);
          idx != -1;
          idx = field.text.indexOf(variant, idx + 1)
        ) {
          if (idx == 0 || _whitespace.hasMatch(field.text[idx - 1])) {
            return true;
          }
        }
      }
      return false;
    }
    if (field.text.contains(term)) return true;
    if (field.kind == TaskSearchField.tag &&
        term.length > 1 &&
        (term.startsWith('#') || term.startsWith('＃'))) {
      return field.text.contains(term.substring(1));
    }
    return false;
  }

  static bool _entryMatchesTerm(_Entry entry, String term, DateTime now) {
    final priority = _priorityQuadrantForTerm(term);
    if (priority != null) return entry.task.quadrantLevel == priority;
    final op = _operatorMatches(entry.task, term, now);
    if (op != null) return op;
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
      if (isStructuredOperator(term)) continue;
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
          !terms.every((term) => _entryMatchesTerm(entry, term, localNow))) {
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
