import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../../providers/global_capture_provider.dart';
import '../../providers/workspace_drafts_provider.dart';
import '../theme/app_theme.dart';
import 'completed_tasks_toolbar.dart';
import 'inline_feedback.dart';
import 'task_board.dart';
import 'task_card.dart';
import 'workspace_frame.dart';

/// Daily work and the existing priority board share the same persisted tasks.
class TaskWorkspaceOverview extends ConsumerStatefulWidget {
  const TaskWorkspaceOverview({
    super.key,
    required this.reminders,
    required this.onPlayMedia,
    this.onOpenLearning,
    this.activeView,
    this.onViewChanged,
    this.missedReminders,
  });
  final List<Reminder> reminders;
  final ValueChanged<String> onPlayMedia;
  final VoidCallback? onOpenLearning;
  final String? activeView;
  final ValueChanged<String>? onViewChanged;
  // Home supplies the same selection used by its missed-reminder banner.
  final List<Reminder>? missedReminders;
  @override
  ConsumerState<TaskWorkspaceOverview> createState() =>
      _TaskWorkspaceOverviewState();
}

class _TaskWorkspaceOverviewState extends ConsumerState<TaskWorkspaceOverview>
    with WidgetsBindingObserver {
  Timer? _timer;
  String? _selected;
  bool _showCompleted = false;
  bool _selectingCompleted = false;
  final Set<String> _selectedCompletedIds = {};
  bool _batchBusy = false;
  int _refreshRevision = 0;
  List<Reminder>? _cachedReminders;
  List<Reminder>? _cachedMissedProp;
  String? _cachedView;
  bool? _cachedShowCompleted;
  int? _cachedMinuteBucket;
  int? _cachedRefreshRevision;
  List<Reminder> _cachedMissedTasks = const [];
  List<Reminder> _cachedCompleted = const [];
  List<Object> _cachedRows = const [];
  Map<String, int> _cachedRowIndexByTaskId = const {};
  Map<String, int> _cachedCompletedIndexByTaskId = const {};
  List<Object>? _cachedGridSourceRows;
  int? _cachedGridMaxColumns;
  List<Object> _cachedGridEntries = const [];
  Map<String, int> _cachedGridIndexByKey = const {};
  int _cachedCompletedCount = 0;
  int _cachedTodayCount = 0;
  int _cachedFutureCount = 0;
  int _cachedActiveAllCount = 0;
  String _currentView = 'today';

  static String? _todayGroupFor(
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

  void _ensureProjected(String view, DateTime now) {
    final minuteBucket = now.millisecondsSinceEpoch ~/ 60000;
    if (identical(_cachedReminders, widget.reminders) &&
        identical(_cachedMissedProp, widget.missedReminders) &&
        _cachedView == view &&
        _cachedShowCompleted == _showCompleted &&
        _cachedMinuteBucket == minuteBucket &&
        _cachedRefreshRevision == _refreshRevision) {
      return;
    }
    final missedTasks =
        (widget.missedReminders ?? selectMissedReminders(widget.reminders, now))
            .where((r) => r.isWorkspaceItem)
            .toList();
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final dayAfterTomorrow = DateTime(now.year, now.month, now.day + 2);
    final nextWeekStart = DateTime(now.year, now.month, now.day + 7);
    final rows = <Object>[];
    final completedList = <Reminder>[];
    final tasks = <Reminder>[];
    final todayGroupById = <String, String>{};
    var completedCount = 0;
    var todayCount = 0;
    var futureCount = 0;
    for (final r in widget.reminders) {
      if (r.isCompleted &&
          r.isWorkspaceItem &&
          r.details.data['learning_archive'] != true) {
        completedCount++;
        if (view == 'completed' || (view == 'all' && _showCompleted)) {
          completedList.add(r);
        }
      } else if (!r.isCompleted && r.isWorkspaceItem) {
        tasks.add(r);
        final todayGroup = _todayGroupFor(r, now, todayStart, tomorrow);
        if (todayGroup != null) {
          todayCount++;
          if (view == 'today') {
            todayGroupById[r.id] = todayGroup;
          }
        }
        if ((r.eventTime ?? r.triggerTime ?? r.nextReviewAt)
                ?.isBefore(tomorrow) ==
            false) {
          futureCount++;
        }
      }
    }
    if (completedList.length > 1) {
      completedList.sort(compareCompletedTasksNewestFirst);
    }
    final completed = (view == 'completed' || (view == 'all' && _showCompleted))
        ? completedList
        : const <Reminder>[];
    // Board renders via TaskBoard directly; skip O(N log N) sorting and row build.
    if (view != 'board' && view != 'completed') {
      tasks.sort((a, b) {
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
      });
      if (view == 'today') {
        final groups = <String, List<Reminder>>{
          'todayUrgent': [],
          'todayPinned': [],
          'todayOverdue': [],
          'todayTasks': [],
          'captureInbox': [],
          'todayReview': [],
        };
        for (final task in tasks) {
          final group = todayGroupById[task.id];
          if (group != null) groups[group]!.add(task);
        }
        for (final group in groups.entries) {
          if (group.value.isNotEmpty) {
            rows.addAll([
              (key: group.key, count: group.value.length),
              ...group.value,
            ]);
          }
        }
      } else if (view == 'missed') {
        rows.addAll(missedTasks);
      } else if (view == 'future') {
        final groups = <String, List<Reminder>>{
          'futureTomorrow': [],
          'futureThisWeek': [],
          'futureLater': [],
        };
        for (final task in tasks) {
          final time = task.eventTime ?? task.triggerTime ?? task.nextReviewAt;
          if (time == null || time.isBefore(tomorrow)) continue;
          if (time.isBefore(dayAfterTomorrow)) {
            groups['futureTomorrow']!.add(task);
          } else if (time.isBefore(nextWeekStart)) {
            groups['futureThisWeek']!.add(task);
          } else {
            groups['futureLater']!.add(task);
          }
        }
        for (final group in groups.entries) {
          if (group.value.isNotEmpty) {
            rows.addAll([
              (key: group.key, count: group.value.length),
              ...group.value,
            ]);
          }
        }
      } else {
        rows.addAll(tasks);
      }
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
    _cachedReminders = widget.reminders;
    _cachedMissedProp = widget.missedReminders;
    _cachedView = view;
    _cachedShowCompleted = _showCompleted;
    _cachedMinuteBucket = minuteBucket;
    _cachedRefreshRevision = _refreshRevision;
    _cachedMissedTasks = missedTasks;
    _cachedCompleted = completed;
    _cachedRows = rows;
    _cachedRowIndexByTaskId = rowIndexByTaskId;
    _cachedCompletedIndexByTaskId = completedIndexByTaskId;
    _cachedCompletedCount = completedCount;
    _cachedTodayCount = todayCount;
    _cachedFutureCount = futureCount;
    _cachedActiveAllCount = tasks.length;
  }

  ({List<Object> entries, Map<String, int> indexByKey}) _ensureGridRows(
    List<Object> rows,
    int maxColumns,
  ) {
    if (maxColumns <= 1) {
      return (entries: rows, indexByKey: _cachedRowIndexByTaskId);
    }
    if (identical(_cachedGridSourceRows, rows) &&
        _cachedGridMaxColumns == maxColumns) {
      return (entries: _cachedGridEntries, indexByKey: _cachedGridIndexByKey);
    }
    final entries = <Object>[];
    final indexByKey = <String, int>{};
    var cursor = 0;
    while (cursor < rows.length) {
      final item = rows[cursor];
      if (item is! Reminder) {
        entries.add(item);
        cursor++;
        continue;
      }
      var end = cursor + 1;
      while (end < rows.length && rows[end] is Reminder) {
        end++;
      }
      final runLength = end - cursor;
      final runCols = math.min(maxColumns, runLength);
      if (runCols <= 1) {
        for (var j = cursor; j < end; j++) {
          final reminder = rows[j] as Reminder;
          indexByKey[reminder.id] = entries.length;
          entries.add(reminder);
        }
      } else {
        for (var j = cursor; j < end; j += runCols) {
          final sliceEnd = math.min(j + runCols, end);
          final chunk = <Reminder>[
            for (var k = j; k < sliceEnd; k++) rows[k] as Reminder,
          ];
          final rowKey = 'grid-row-${chunk.first.id}';
          indexByKey[rowKey] = entries.length;
          entries.add((rowKey: rowKey, cols: runCols, tasks: chunk));
        }
      }
      cursor = end;
    }
    _cachedGridSourceRows = rows;
    _cachedGridMaxColumns = maxColumns;
    _cachedGridEntries = entries;
    _cachedGridIndexByKey = indexByKey;
    return (entries: entries, indexByKey: indexByKey);
  }
  @override
  void initState() {
    super.initState();
    if (widget.activeView != null) {
      _selected = widget.activeView;
    }
    WidgetsBinding.instance.addObserver(this);
    _startClock();
  }

  @override
  void didUpdateWidget(TaskWorkspaceOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeView != null &&
        widget.activeView != oldWidget.activeView) {
      _selected = widget.activeView;
    }
  }

  void _startClock() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _currentView != 'board') {
        setState(() => _refreshRevision++);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() => _refreshRevision++);
      _startClock();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _select(String value) {
    setState(() {
      _selected = value;
      _selectingCompleted = false;
      _selectedCompletedIds.clear();
    });
    widget.onViewChanged?.call(value);
    unawaited(
      ref
          .read(workspaceDraftsProvider.notifier)
          .put('homeView', value)
          .catchError((Object _) {
            if (mounted) {
              InlineFeedback.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(context).get('draftSaveFailed'),
                  ),
                ),
                tone: FeedbackTone.error,
              );
            }
          }),
    );
  }

  void _toggleCompletedSelection(String id) {
    setState(() {
      if (!_selectedCompletedIds.remove(id)) {
        _selectedCompletedIds.add(id);
      }
    });
  }

  void _toggleSelectAllCompleted(List<Reminder> completed) {
    final ids = completed.map((t) => t.id).toSet();
    final allSelected =
        ids.isNotEmpty && ids.every(_selectedCompletedIds.contains);
    setState(() {
      if (allSelected) {
        _selectedCompletedIds.removeAll(ids);
      } else {
        _selectedCompletedIds
          ..clear()
          ..addAll(ids);
      }
    });
  }

  Future<void> _deleteSelectedCompleted(List<Reminder> completed) async {
    if (_batchBusy) return;
    final targets = completed
        .where((t) => _selectedCompletedIds.contains(t.id))
        .toList();
    if (targets.isEmpty) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await trashTasksWithUndo(context, ref, targets);
      if (ok && mounted) {
        setState(() {
          _selectedCompletedIds.clear();
          _selectingCompleted = false;
        });
      }
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  Future<void> _reopenSelectedCompleted(List<Reminder> completed) async {
    if (_batchBusy) return;
    final targets = completed
        .where((t) => _selectedCompletedIds.contains(t.id))
        .toList();
    if (targets.isEmpty) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await reopenTasksBatch(context, ref, targets);
      if (ok && mounted) {
        setState(() {
          _selectedCompletedIds.clear();
          _selectingCompleted = false;
        });
      }
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  Future<void> _clearAllCompleted() async {
    if (_batchBusy) return;
    final eligible = widget.reminders
        .where(
          (r) =>
              r.isCompleted &&
              r.isWorkspaceItem &&
              r.details.data['learning_archive'] != true,
        )
        .toList();
    setState(() => _batchBusy = true);
    try {
      final ok = await confirmAndClearCompletedTasks(context, ref, eligible);
      if (ok && mounted) {
        setState(() {
          _selectedCompletedIds.clear();
          _selectingCompleted = false;
        });
      }
    } finally {
      if (mounted) setState(() => _batchBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final stored = ref.watch(
      workspaceDraftsProvider.select((drafts) => drafts['homeView']),
    );
    final view =
        _selected ??
        (const [
              'today',
              'future',
              'all',
              'board',
              'completed',
              'missed',
            ].contains(stored)
            ? stored as String
            : 'today');
    _currentView = view;
    final now = DateTime.now();
    _ensureProjected(view, now);
    final missedTasks = _cachedMissedTasks;
    final rows = _cachedRows;
    final completed = _cachedCompleted;
    final missedCount = missedTasks.length;
    final colors = Theme.of(context).colorScheme;
    final tabCounts = <String, int>{
      'today': _cachedTodayCount,
      'future': _cachedFutureCount,
      'all': _cachedActiveAllCount,
      'completed': _cachedCompletedCount,
    };
    final choices = <String, String>{
      'today': 'viewToday',
      'future': 'viewFuture',
      'all': 'viewAll',
      'board': 'viewBoard',
      if (_cachedCompletedCount > 0 || view == 'completed')
        'completed': 'completed',
      if (missedCount > 0 || view == 'missed') 'missed': 'viewMissed',
    };
    final showEmptyState = view == 'completed'
        ? _cachedCompletedCount == 0
        : (rows.isEmpty && view != 'all') ||
              (view == 'all' && rows.isEmpty && _cachedCompletedCount == 0);
    final hasAnyTasks = _cachedActiveAllCount > 0 || _cachedCompletedCount > 0;
    final frameConstraints = BoxConstraints(
      maxWidth: WorkspaceFrame.widthLimitOf(context),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < 96) return const SizedBox.shrink();
        final contentWidth = math.min(
          constraints.maxWidth,
          frameConstraints.maxWidth,
        );
        final media = MediaQuery.of(context);
        final textScale = media.textScaler.scale(14) / 14;
        final maxColumns = WorkspaceFrame.taskColumnsFor(
          contentWidth,
          viewportHeight: media.size.height,
          textScale: textScale,
        );
        final activeGrid = _ensureGridRows(rows, maxColumns);
        final completedCols = completed.length < 2
            ? 1
            : math.min(maxColumns, completed.length);
        final completedRowCount = completedCols <= 1
            ? completed.length
            : (completed.length + completedCols - 1) ~/ completedCols;
        final shortViewport = media.size.height < 520;
        return Column(
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: frameConstraints,
                child: SizedBox(
                  width: double.infinity,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      shortViewport ? 2 : 4,
                      12,
                      shortViewport ? 2 : 4,
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final entry in choices.entries)
                          Builder(
                            builder: (context) {
                              final selected = view == entry.key;
                              final isMissed = entry.key == 'missed';
                              final count = isMissed
                                  ? missedCount
                                  : (tabCounts[entry.key] ?? 0);
                              final highlightMissed =
                                  isMissed && missedCount > 0 && !selected;
                              final chipTextStyle = TextStyle(
                                fontSize: 13,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: highlightMissed
                                    ? colors.error
                                    : selected
                                    ? colors.onSecondaryContainer
                                    : colors.onSurface,
                              );
                              return ChoiceChip(
                                key: ValueKey('workspace-view-${entry.key}'),
                                showCheckmark: false,
                                visualDensity: VisualDensity(
                                  horizontal: -2,
                                  vertical: shortViewport ? -2 : -1,
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: shortViewport ? 4 : 6,
                                ),
                                labelPadding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                side: BorderSide(
                                  color: highlightMissed
                                      ? colors.error.withValues(alpha: 0.45)
                                      : selected
                                      ? colors.primary.withValues(alpha: 0.28)
                                      : colors.outlineVariant.withValues(
                                          alpha: 0.38,
                                        ),
                                ),
                                label: count > 0
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              loc.get(entry.value),
                                              overflow: TextOverflow.ellipsis,
                                              style: chipTextStyle,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5.5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? colors.onSecondaryContainer
                                                        .withValues(alpha: 0.14)
                                                  : highlightMissed
                                                  ? colors.errorContainer
                                                  : colors
                                                        .surfaceContainerHighest,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              '$count',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                fontFeatures:
                                                    AppTheme.tabularFigures,
                                                color: selected
                                                    ? colors
                                                          .onSecondaryContainer
                                                    : highlightMissed
                                                    ? colors.onErrorContainer
                                                    : colors.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    : Text(
                                        loc.get(entry.value),
                                        style: chipTextStyle,
                                      ),
                                selected: selected,
                                onSelected: (_) => _select(entry.key),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: view == 'board'
                  ? TaskBoard(
                      reminders: widget.reminders,
                      onPlayMedia: widget.onPlayMedia,
                    )
                  : Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: frameConstraints,
                        child: showEmptyState
                                ? Center(
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            width: 56,
                                            height: 56,
                                            decoration: BoxDecoration(
                                              color: colors.primaryContainer
                                                  .withValues(alpha: 0.65),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              view == 'today'
                                                  ? Icons.wb_sunny_outlined
                                                  : view == 'missed'
                                                  ? Icons
                                                        .notifications_none_rounded
                                                  : view == 'completed'
                                                  ? Icons.task_alt_rounded
                                                  : view == 'all'
                                                  ? Icons.checklist_rounded
                                                  : Icons
                                                        .event_available_outlined,
                                              size: 28,
                                              color: colors.onPrimaryContainer,
                                            ),
                                          ),
                                          const SizedBox(height: 14),
                                          Text(
                                            loc.get(
                                              view == 'today'
                                                  ? 'todayEmpty'
                                                  : view == 'missed'
                                                  ? 'emptyMissed'
                                                  : view == 'completed'
                                                  ? 'completedEmpty'
                                                  : view == 'all'
                                                  ? 'allTasksEmpty'
                                                  : 'futureEmpty',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodyMedium
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                  height: 1.5,
                                                ),
                                          ),
                                          const SizedBox(height: 12),
                                          Wrap(
                                            spacing: 8,
                                            runSpacing: 8,
                                            alignment: WrapAlignment.center,
                                            children: [
                                              FilledButton.tonalIcon(
                                                key: const ValueKey(
                                                  'workspace-empty-add',
                                                ),
                                                onPressed: () => ref
                                                    .read(
                                                      captureInputCommandProvider,
                                                    )
                                                    .focus
                                                    ?.call(),
                                                icon: const Icon(
                                                  Icons.add_rounded,
                                                  size: 18,
                                                ),
                                                label: Text(
                                                  loc.get('addFirstTask'),
                                                ),
                                              ),
                                              if (view != 'all' && hasAnyTasks)
                                                TextButton(
                                                  onPressed: () =>
                                                      _select('all'),
                                                  child: Text(
                                                    loc.get('viewAll'),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : CustomScrollView(
                                key: PageStorageKey<String>('workspace-$view'),
                                slivers: [
                                  if (view != 'completed' && rows.isNotEmpty)
                                    SliverPadding(
                                      padding: EdgeInsets.fromLTRB(
                                        12,
                                        shortViewport ? 6 : 10,
                                        12,
                                        shortViewport ? 8 : 12,
                                      ),
                                      sliver: SliverList(
                                        delegate: SliverChildBuilderDelegate((
                                          context,
                                          index,
                                        ) {
                                          final row = activeGrid.entries[index];
                                          if (row
                                              is ({String key, int count})) {
                                            if (row.key == 'todayReview' &&
                                                widget.onOpenLearning != null) {
                                              final colors = Theme.of(
                                                context,
                                              ).colorScheme;
                                              return Padding(
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                      4,
                                                      12,
                                                      4,
                                                      6,
                                                    ),
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  onTap: widget.onOpenLearning,
                                                  child: Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 6,
                                                        ),
                                                    child: Row(
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .auto_stories_outlined,
                                                          size: 16,
                                                          color: colors.primary,
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            loc.get(
                                                              'learningQueueTitle',
                                                            ),
                                                            style: Theme.of(context)
                                                                .textTheme
                                                                .titleSmall
                                                                ?.copyWith(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: colors
                                                                      .primary,
                                                                ),
                                                          ),
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 8,
                                                                vertical: 2,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color: colors
                                                                .primaryContainer,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  999,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            '${row.count}',
                                                            style: Theme.of(context)
                                                                .textTheme
                                                                .labelSmall
                                                                ?.copyWith(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color: colors
                                                                      .onPrimaryContainer,
                                                                ),
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        Icon(
                                                          Icons
                                                              .chevron_right_rounded,
                                                          size: 18,
                                                          color: colors.primary,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              );
                                            }
                                            final colors = Theme.of(
                                              context,
                                            ).colorScheme;
                                            final (icon, accent) =
                                                switch (row.key) {
                                                  'todayUrgent' => (
                                                    Icons
                                                        .notifications_active_outlined,
                                                    colors.error,
                                                  ),
                                                  'todayPinned' => (
                                                    Icons.push_pin_outlined,
                                                    colors.primary,
                                                  ),
                                                  'todayOverdue' => (
                                                    Icons.schedule_rounded,
                                                    colors.error,
                                                  ),
                                                  'captureInbox' => (
                                                    Icons.inbox_outlined,
                                                    colors.tertiary,
                                                  ),
                                                  'futureTomorrow' => (
                                                    Icons.wb_sunny_outlined,
                                                    colors.primary,
                                                  ),
                                                  'futureThisWeek' => (
                                                    Icons.date_range_outlined,
                                                    colors.primary,
                                                  ),
                                                  'futureLater' => (
                                                    Icons.event_note_outlined,
                                                    colors.onSurfaceVariant,
                                                  ),
                                                  _ => (
                                                    Icons.today_outlined,
                                                    colors.primary,
                                                  ),
                                                };
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                top: 12,
                                                bottom: 8,
                                              ),
                                              child: Row(
                                                children: [
                                                  Container(
                                                    width: 24,
                                                    height: 24,
                                                    decoration: BoxDecoration(
                                                      color: accent.withValues(
                                                        alpha: 0.12,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            7,
                                                          ),
                                                    ),
                                                    child: Icon(
                                                      icon,
                                                      size: 14,
                                                      color: accent,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Flexible(
                                                    child: Text(
                                                      loc.get(row.key),
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .titleSmall
                                                          ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            letterSpacing: 0.2,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 7.5,
                                                          vertical: 1.5,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: colors
                                                          .surfaceContainer,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      '${row.count}',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            fontFeatures: AppTheme
                                                                .tabularFigures,
                                                          ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          }
                                          if (row
                                              is ({
                                                String rowKey,
                                                int cols,
                                                List<Reminder> tasks,
                                              })) {
                                            return Row(
                                              key: ValueKey(row.rowKey),
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (
                                                  var col = 0;
                                                  col < row.cols;
                                                  col++
                                                ) ...[
                                                  if (col > 0)
                                                    const SizedBox(width: 12),
                                                  Expanded(
                                                    child:
                                                        col < row.tasks.length
                                                        ? TaskCard(
                                                            key: ValueKey(
                                                              row.tasks[col].id,
                                                            ),
                                                            task:
                                                                row.tasks[col],
                                                            referenceNow: now,
                                                            onPlayMedia: () {
                                                              final id = row
                                                                  .tasks[col]
                                                                  .recordId;
                                                              if (id != null) {
                                                                widget
                                                                    .onPlayMedia(
                                                                      id,
                                                                    );
                                                              }
                                                            },
                                                          )
                                                        : const SizedBox.shrink(),
                                                  ),
                                                ],
                                              ],
                                            );
                                          }
                                          final task = row as Reminder;
                                          return TaskCard(
                                            key: ValueKey(task.id),
                                            task: task,
                                            referenceNow: now,
                                            onPlayMedia: () {
                                              if (task.recordId != null) {
                                                widget.onPlayMedia(
                                                  task.recordId!,
                                                );
                                              }
                                            },
                                          );
                                        },
                                        childCount: activeGrid.entries.length,
                                        findChildIndexCallback: (key) =>
                                            key is ValueKey<String>
                                            ? activeGrid.indexByKey[key.value]
                                            : null,
                                        ),
                                      ),
                                    ),
                                  if (view == 'completed' &&
                                      completed.isNotEmpty)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          8,
                                          12,
                                          6,
                                        ),
                                        child: CompletedTasksToolbar(
                                          scopeKey: 'workspace-completed',
                                          tasks: completed,
                                          selectionMode: _selectingCompleted,
                                          selectedIds: _selectedCompletedIds,
                                          busy: _batchBusy,
                                          onEnterSelection: () => setState(() {
                                            _selectingCompleted = true;
                                            _selectedCompletedIds.clear();
                                          }),
                                          onExitSelection: () => setState(() {
                                            _selectingCompleted = false;
                                            _selectedCompletedIds.clear();
                                          }),
                                          onToggleSelectAll: () =>
                                              _toggleSelectAllCompleted(
                                                completed,
                                              ),
                                          onDeleteSelected: () =>
                                              _deleteSelectedCompleted(
                                                completed,
                                              ),
                                          onReopenSelected: () =>
                                              _reopenSelectedCompleted(
                                                completed,
                                              ),
                                          onClearAll: _clearAllCompleted,
                                          leading: Text(
                                            '${loc.get('completed')} · $_cachedCompletedCount',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  fontFeatures:
                                                      AppTheme.tabularFigures,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (view == 'all' && _cachedCompletedCount > 0)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 4,
                                        ),
                                        child: _showCompleted
                                            ? CompletedTasksToolbar(
                                                scopeKey:
                                                    'workspace-all-completed',
                                                tasks: completed,
                                                selectionMode:
                                                    _selectingCompleted,
                                                selectedIds:
                                                    _selectedCompletedIds,
                                                busy: _batchBusy,
                                                onEnterSelection: () =>
                                                    setState(() {
                                                      _selectingCompleted =
                                                          true;
                                                      _selectedCompletedIds
                                                          .clear();
                                                    }),
                                                onExitSelection: () =>
                                                    setState(() {
                                                      _selectingCompleted =
                                                          false;
                                                      _selectedCompletedIds
                                                          .clear();
                                                    }),
                                                onToggleSelectAll: () =>
                                                    _toggleSelectAllCompleted(
                                                      completed,
                                                    ),
                                                onDeleteSelected: () =>
                                                    _deleteSelectedCompleted(
                                                      completed,
                                                    ),
                                                onReopenSelected: () =>
                                                    _reopenSelectedCompleted(
                                                      completed,
                                                    ),
                                                onClearAll: _clearAllCompleted,
                                                leading: TextButton.icon(
                                                  key: const ValueKey(
                                                    'workspace-completed-toggle',
                                                  ),
                                                  onPressed: () => setState(() {
                                                    _showCompleted =
                                                        !_showCompleted;
                                                    if (!_showCompleted) {
                                                      _selectingCompleted =
                                                          false;
                                                      _selectedCompletedIds
                                                          .clear();
                                                    }
                                                  }),
                                                  icon: Icon(
                                                    _showCompleted
                                                        ? Icons.expand_less
                                                        : Icons.expand_more,
                                                  ),
                                                  label: Text(
                                                    '${loc.get('completed')} · $_cachedCompletedCount',
                                                    style: const TextStyle(
                                                      fontFeatures: AppTheme
                                                          .tabularFigures,
                                                    ),
                                                  ),
                                                ),
                                              )
                                            : Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                alignment:
                                                    WrapAlignment.spaceBetween,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  TextButton.icon(
                                                    key: const ValueKey(
                                                      'workspace-completed-toggle',
                                                    ),
                                                    onPressed: () => setState(
                                                      () => _showCompleted =
                                                          !_showCompleted,
                                                    ),
                                                    icon: const Icon(
                                                      Icons.expand_more,
                                                    ),
                                                    label: Text(
                                                      '${loc.get('completed')} · $_cachedCompletedCount',
                                                      style: const TextStyle(
                                                        fontFeatures: AppTheme
                                                            .tabularFigures,
                                                      ),
                                                    ),
                                                  ),
                                                  TextButton.icon(
                                                    key: const ValueKey(
                                                      'workspace-all-collapsed-clear-completed',
                                                    ),
                                                    style: TextButton.styleFrom(
                                                      minimumSize: const Size(
                                                        48,
                                                        44,
                                                      ),
                                                      foregroundColor:
                                                          colors.error,
                                                    ),
                                                    onPressed: _batchBusy
                                                        ? null
                                                        : _clearAllCompleted,
                                                    icon: const Icon(
                                                      Icons
                                                          .delete_sweep_outlined,
                                                      size: 18,
                                                    ),
                                                    label: Text(
                                                      loc.get(
                                                        'clearCompletedShort',
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                      ),
                                    ),
                                  if ((view == 'completed' ||
                                          (view == 'all' && _showCompleted)) &&
                                      completed.isNotEmpty)
                                    SliverPadding(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        0,
                                        12,
                                        12,
                                      ),
                                      sliver: SliverList(
                                        delegate: SliverChildBuilderDelegate(
                                          (context, index) {
                                            Widget buildCompletedCard(
                                              Reminder task,
                                            ) => TaskCard(
                                              key: ValueKey(task.id),
                                              task: task,
                                              referenceNow: now,
                                              selectionMode:
                                                  _selectingCompleted,
                                              selected: _selectedCompletedIds
                                                  .contains(task.id),
                                              onToggleSelected: () =>
                                                  _toggleCompletedSelection(
                                                    task.id,
                                                  ),
                                              onPlayMedia: () {
                                                if (task.recordId != null) {
                                                  widget.onPlayMedia(
                                                    task.recordId!,
                                                  );
                                                }
                                              },
                                            );
                                            if (completedCols <= 1) {
                                              return buildCompletedCard(
                                                completed[index],
                                              );
                                            }
                                            final start = index * completedCols;
                                            return Row(
                                              key: ValueKey(
                                                'completed-row-${completed[start].id}',
                                              ),
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                for (
                                                  var col = 0;
                                                  col < completedCols;
                                                  col++
                                                ) ...[
                                                  if (col > 0)
                                                    const SizedBox(width: 12),
                                                  Expanded(
                                                    child:
                                                        start + col <
                                                            completed.length
                                                        ? buildCompletedCard(
                                                            completed[start +
                                                                col],
                                                          )
                                                        : const SizedBox.shrink(),
                                                  ),
                                                ],
                                              ],
                                            );
                                          },
                                          childCount: completedRowCount,
                                          findChildIndexCallback: (key) {
                                            if (key is! ValueKey<String>) {
                                              return null;
                                            }
                                            if (completedCols <= 1) {
                                              return _cachedCompletedIndexByTaskId[key
                                                  .value];
                                            }
                                            if (!key.value.startsWith(
                                              'completed-row-',
                                            )) {
                                              return null;
                                            }
                                            final firstId = key.value.substring(
                                              'completed-row-'.length,
                                            );
                                            final pos =
                                                _cachedCompletedIndexByTaskId[firstId];
                                            return pos != null &&
                                                    pos % completedCols == 0
                                                ? pos ~/ completedCols
                                                : null;
                                          },
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}
