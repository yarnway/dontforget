import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/shortcuts_strings.dart';
import '../../models/reminder.dart';
import '../../providers/global_capture_provider.dart';
import '../../providers/providers.dart';
import '../../providers/workspace_drafts_provider.dart';
import '../../services/quick_reminder_parser.dart';
import '../../services/shared_minute_clock.dart';
import '../../services/task_workspace_projection.dart';
import '../formatters/local_date_time.dart';
import '../theme/app_theme.dart';
import 'completed_tasks_toolbar.dart';
import 'inline_feedback.dart';
import 'task_board.dart';
import 'task_card.dart';
import 'task_filter_bar.dart';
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
    this.onTagTap,
    this.onProjectTap,
  });
  final List<Reminder> reminders;
  final ValueChanged<String> onPlayMedia;
  final VoidCallback? onOpenLearning;
  final String? activeView;
  final ValueChanged<String>? onViewChanged;
  // Home supplies the same selection used by its missed-reminder banner.
  final List<Reminder>? missedReminders;
  final ValueChanged<String>? onTagTap;
  final ValueChanged<String>? onProjectTap;
  @override
  ConsumerState<TaskWorkspaceOverview> createState() =>
      _TaskWorkspaceOverviewState();
}

class _TaskWorkspaceOverviewState extends ConsumerState<TaskWorkspaceOverview>
    with CompletedTaskSelectionMixin<TaskWorkspaceOverview> {
  SharedMinuteClock? _minuteClock;
  String? _selected;
  bool _showCompleted = false;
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
  int _cachedTodayCompletedCount = 0;
  int _cachedFutureCount = 0;
  int _cachedActiveAllCount = 0;
  String _currentView = 'today';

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
    final projection = TaskWorkspaceProjection.build(
      reminders: widget.reminders,
      view: view,
      showCompleted: _showCompleted,
      now: now,
      missedReminders: widget.missedReminders,
    );
    _cachedReminders = widget.reminders;
    _cachedMissedProp = widget.missedReminders;
    _cachedView = view;
    _cachedShowCompleted = _showCompleted;
    _cachedMinuteBucket = minuteBucket;
    _cachedRefreshRevision = _refreshRevision;
    _cachedMissedTasks = projection.missedTasks;
    _cachedCompleted = projection.completed;
    _cachedRows = projection.rows;
    _cachedRowIndexByTaskId = projection.rowIndexByTaskId;
    _cachedCompletedIndexByTaskId = projection.completedIndexByTaskId;
    _cachedCompletedCount = projection.completedCount;
    _cachedTodayCount = projection.todayCount;
    _cachedTodayCompletedCount = projection.todayCompletedCount;
    _cachedFutureCount = projection.futureCount;
    _cachedActiveAllCount = projection.activeAllCount;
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
    final clock = ref.read(sharedMinuteClockProvider);
    clock.addListener(_onMinuteTick);
    _minuteClock = clock;
  }

  void _onMinuteTick() {
    if (mounted && _currentView != 'board') {
      setState(() => _refreshRevision++);
    }
  }

  @override
  void didUpdateWidget(TaskWorkspaceOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeView != null &&
        widget.activeView != oldWidget.activeView) {
      _selected = widget.activeView;
    }
  }

  @override
  void dispose() {
    _minuteClock?.removeListener(_onMinuteTick);
    super.dispose();
  }

  void _select(String value) {
    setState(() {
      _selected = value;
      resetCompletedSelection();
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

  bool _bulkPostponing = false;

  static bool _isEligibleOverdueTask(Reminder row, DateTime now) =>
      !row.isCompleted &&
      !row.details.paused &&
      row.triggerTime != null &&
      row.triggerTime!.isBefore(now) &&
      row.details.kind != 'medication' &&
      !(row.details.kind == 'departure' && row.details.planId != null);

  List<Reminder> _eligibleOverdueInList(
    Iterable<Reminder> items,
    DateTime now,
  ) => [
    for (final row in items)
      if (_isEligibleOverdueTask(row, now)) row,
  ];

  List<Reminder> _eligibleOverdueInSection(
    List<Object> rows,
    String sectionKey,
    DateTime now,
  ) {
    final result = <Reminder>[];
    var inSection = false;
    for (final row in rows) {
      if (row is ({String key, int count})) {
        if (row.key == sectionKey) {
          inSection = true;
          continue;
        }
        if (inSection) break;
      } else if (inSection && row is Reminder) {
        if (_isEligibleOverdueTask(row, now)) result.add(row);
      }
    }
    return result;
  }

  Future<DateTime?> _pickCustomBulkPostponeTime() async {
    final now = DateTime.now();
    final initial = QuickReminderParser.tomorrowMorning(now);
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (!mounted || pickedDate == null) return null;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (!mounted || pickedTime == null) return null;
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
  }

  Future<void> _bulkPostponeOverdue(List<Reminder> overdueTasks) async {
    if (_bulkPostponing || overdueTasks.length < 2) return;
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final previewNow = DateTime.now();
    final options = <(String key, String labelKey, IconData icon, DateTime? at)>[
      (
        'in30m',
        'quickIn30m',
        Icons.timelapse_rounded,
        previewNow.add(const Duration(minutes: 30)),
      ),
      (
        'in1h',
        'quickIn1h',
        Icons.hourglass_bottom_rounded,
        previewNow.add(const Duration(hours: 1)),
      ),
      (
        'evening',
        'quickEvening',
        Icons.nightlight_outlined,
        QuickReminderParser.tonight(previewNow),
      ),
      (
        'morning',
        'quickMorning',
        Icons.wb_sunny_outlined,
        QuickReminderParser.tomorrowMorning(previewNow),
      ),
      (
        'nextMonday',
        'quickNextMonday',
        Icons.date_range_outlined,
        QuickReminderParser.nextMondayMorning(previewNow),
      ),
      (
        'custom',
        'quickChoose',
        Icons.edit_calendar_outlined,
        null,
      ),
    ];
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        key: const ValueKey('overdue-bulk-postpone-dialog'),
        title: Text(l10n.get('bulkPostpone')),
        children: [
          for (final opt in options)
            SimpleDialogOption(
              key: ValueKey('bulk-postpone-${opt.$1}'),
              onPressed: () => Navigator.pop(dialogContext, opt.$1),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(opt.$3, size: 18, color: colors.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          Text(l10n.get(opt.$2)),
                          if (opt.$4 != null)
                            Text(
                              formatLocalDateTime(opt.$4!),
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                                fontFeatures: AppTheme.tabularFigures,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    DateTime? target;
    if (choice == 'custom') {
      target = await _pickCustomBulkPostponeTime();
      if (!mounted || target == null) return;
    } else {
      final now = DateTime.now();
      target = switch (choice) {
        'in30m' => now.add(const Duration(minutes: 30)),
        'in1h' => now.add(const Duration(hours: 1)),
        'evening' => QuickReminderParser.tonight(now),
        'morning' => QuickReminderParser.tomorrowMorning(now),
        'nextMonday' => QuickReminderParser.nextMondayMorning(now),
        _ => null,
      };
    }
    final commitNow = DateTime.now();
    if (target == null || !target.isAfter(commitNow)) {
      if (choice == 'custom' && mounted) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('chooseFutureTime'))),
          tone: FeedbackTone.warning,
        );
      }
      return;
    }
    final now = commitNow;
    setState(() => _bulkPostponing = true);
    var succeeded = 0;
    var failed = 0;
    try {
      final notifier = ref.read(remindersProvider.notifier);
      for (final task in overdueTasks) {
        try {
          final data = Map<String, dynamic>.from(task.details.data)
            ..remove('reminder_lead_minutes');
          final updated = task.copyWith(
            triggerTime: target,
            timeOrigin: ReminderTimeOrigin.manual,
            noticeRevision: task.noticeRevision + 1,
            noticeAcknowledgedAt: null,
            upcomingDismissedAt: null,
            snoozedAt: now,
            detailsJson: task.details.data.containsKey('reminder_lead_minutes')
                ? task.details.patch({'data': data}).encode()
                : task.detailsJson,
          );
          final result = await notifier.updateReminder(updated, baseline: task);
          if (result.disposition == ReminderActionDisposition.applied &&
              !result.nativeSyncFailed) {
            succeeded++;
          } else {
            failed++;
          }
        } catch (_) {
          failed++;
        }
      }
      if (!mounted) return;
      final message = failed == 0
          ? l10n.get('bulkPostponeDone').replaceAll('{count}', '$succeeded')
          : l10n
                .get('bulkPostponePartial')
                .replaceAll('{done}', '$succeeded')
                .replaceAll('{failed}', '$failed');
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(message)),
        tone: failed == 0 ? FeedbackTone.success : FeedbackTone.warning,
      );
    } finally {
      if (mounted) setState(() => _bulkPostponing = false);
    }
  }

  Future<void> _clearAllCompleted() {
    final eligible = widget.reminders
        .where(
          (r) =>
              r.isCompleted &&
              r.isWorkspaceItem &&
              r.details.data['learning_archive'] != true,
        )
        .toList();
    return clearCompletedBatch(eligible);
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
                    child: TaskFilterBar(
                      singleRow: constraints.maxHeight < 300 * textScale,
                      filters: [
                        for (final entry in choices.entries)
                          TaskFilterChip(
                            key: ValueKey('workspace-view-${entry.key}'),
                            label: loc.get(entry.value),
                            selected: view == entry.key,
                            count: switch (entry.key == 'missed'
                                ? missedCount : tabCounts[entry.key]) {
                              final int n when n > 0 => n,
                              _ => null,
                            },
                            attention: entry.key == 'missed' && missedCount > 0,
                            onSelect: () => _select(entry.key),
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
                      onTagTap: widget.onTagTap,
                      onProjectTap: widget.onProjectTap,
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
                                            padding: const EdgeInsets.all(6),
                                            decoration: BoxDecoration(
                                              color: colors.primaryContainer
                                                  .withValues(alpha: 0.24),
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                              border: Border.all(
                                                color: colors.primary
                                                    .withValues(alpha: 0.08),
                                              ),
                                            ),
                                            child: Container(
                                              width: 58,
                                              height: 58,
                                              decoration: BoxDecoration(
                                                color: colors.primaryContainer
                                                    .withValues(alpha: 0.64),
                                                borderRadius:
                                                    BorderRadius.circular(18),
                                                border: Border.all(
                                                  color: colors.primary
                                                      .withValues(alpha: 0.16),
                                                ),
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
                                                color:
                                                    colors.onPrimaryContainer,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 16),
                                          Text(
                                            loc.get(
                                              view == 'today'
                                                  ? 'emptyTodayTitle'
                                                  : view == 'missed'
                                                  ? 'emptyMissedTitle'
                                                  : view == 'completed'
                                                  ? 'emptyCompletedTitle'
                                                  : view == 'all'
                                                  ? 'emptyAllTitle'
                                                  : 'emptyFutureTitle',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.1,
                                                ),
                                          ),
                                          const SizedBox(height: 6),
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 320,
                                            ),
                                            child: Text(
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
                                          ),
                                          const SizedBox(height: 16),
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
                                          if (!shortViewport &&
                                              (view == 'today' ||
                                                  view == 'future' ||
                                                  view == 'all')) ...[
                                            const SizedBox(height: 18),
                                            Text(
                                              shortcutsText(
                                                loc.locale.languageCode,
                                                'starterHint',
                                              ),
                                              textAlign: TextAlign.center,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall
                                                  ?.copyWith(
                                                    color: colors
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              alignment: WrapAlignment.center,
                                              children: [
                                                for (final entry in [
                                                  (
                                                    id: 'workspace-starter-time',
                                                    icon: Icons.schedule_rounded,
                                                    labelKey:
                                                        'starterTimeLabel',
                                                    snippetKey:
                                                        'starterTimeSnippet',
                                                  ),
                                                  (
                                                    id: 'workspace-starter-project',
                                                    icon: Icons.tag_rounded,
                                                    labelKey:
                                                        'starterProjectLabel',
                                                    snippetKey:
                                                        'starterProjectSnippet',
                                                  ),
                                                  (
                                                    id: 'workspace-starter-priority',
                                                    icon: Icons
                                                        .priority_high_rounded,
                                                    labelKey:
                                                        'starterPriorityLabel',
                                                    snippetKey:
                                                        'starterPrioritySnippet',
                                                  ),
                                                ])
                                                  ActionChip(
                                                    key: ValueKey(entry.id),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    avatar: Icon(
                                                      entry.icon,
                                                      size: 15,
                                                      color: colors.primary,
                                                    ),
                                                    label: Text(
                                                      shortcutsText(
                                                        loc.locale.languageCode,
                                                        entry.labelKey,
                                                      ),
                                                    ),
                                                    onPressed: () {
                                                      final snippet =
                                                          shortcutsText(
                                                            loc
                                                                .locale
                                                                .languageCode,
                                                            entry.snippetKey,
                                                          );
                                                      final cmd = ref.read(
                                                        captureInputCommandProvider,
                                                      );
                                                      if (cmd.insertSnippet !=
                                                          null) {
                                                        cmd.insertSnippet!(
                                                          snippet,
                                                        );
                                                      } else {
                                                        cmd.focus?.call();
                                                      }
                                                    },
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  )
                                : CustomScrollView(
                                key: PageStorageKey<String>('workspace-$view'),
                                slivers: [
                                  if (view == 'today' &&
                                      !shortViewport &&
                                      _cachedTodayCompletedCount > 0)
                                    SliverToBoxAdapter(
                                      child: _TodayProgressStrip(
                                        completedToday:
                                            _cachedTodayCompletedCount,
                                        totalToday:
                                            _cachedTodayCompletedCount +
                                            _cachedTodayCount,
                                        onTapCompleted: () =>
                                            _select('completed'),
                                      ),
                                    ),
                                  if (view == 'missed' &&
                                      !_bulkPostponing &&
                                      _eligibleOverdueInList(
                                            missedTasks,
                                            now,
                                          ).length >=
                                          2)
                                    SliverToBoxAdapter(
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          8,
                                          12,
                                          2,
                                        ),
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          alignment: WrapAlignment.spaceBetween,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons
                                                      .history_toggle_off_rounded,
                                                  size: 16,
                                                  color: colors.error,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  '${loc.get('viewMissed')} · $missedCount',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        fontFeatures: AppTheme
                                                            .tabularFigures,
                                                      ),
                                                ),
                                              ],
                                            ),
                                            TextButton.icon(
                                              key: const ValueKey(
                                                'missed-bulk-postpone',
                                              ),
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4,
                                                    ),
                                                minimumSize: const Size(0, 32),
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              onPressed: () =>
                                                  _bulkPostponeOverdue(
                                                    _eligibleOverdueInList(
                                                      missedTasks,
                                                      now,
                                                    ),
                                                  ),
                                              icon: const Icon(
                                                Icons.snooze_outlined,
                                                size: 16,
                                              ),
                                              label: Text(
                                                loc.get('bulkPostpone'),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  if (view != 'completed' && rows.isNotEmpty)
                                    SliverPadding(
                                      padding: EdgeInsets.fromLTRB(
                                        12,
                                        shortViewport ? 2 : 4,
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
                                            final supportsBulkPostpone =
                                                row.key == 'todayOverdue' ||
                                                row.key == 'todayUrgent' ||
                                                row.key == 'todayPinned';
                                            final eligibleOverdue =
                                                supportsBulkPostpone &&
                                                    !_bulkPostponing
                                                ? _eligibleOverdueInSection(
                                                    rows,
                                                    row.key,
                                                    now,
                                                  )
                                                : const <Reminder>[];
                                            final showBulkPostpone =
                                                eligibleOverdue.length >= 2;
                                            final bulkButtonKey = switch (row
                                                .key) {
                                              'todayUrgent' => const ValueKey(
                                                'urgent-bulk-postpone',
                                              ),
                                              'todayPinned' => const ValueKey(
                                                'pinned-bulk-postpone',
                                              ),
                                              _ => const ValueKey(
                                                'overdue-bulk-postpone',
                                              ),
                                            };
                                            final headerTitle = Row(
                                              mainAxisSize: showBulkPostpone
                                                  ? MainAxisSize.min
                                                  : MainAxisSize.max,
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
                                                ConstrainedBox(
                                                  constraints: BoxConstraints(
                                                    maxWidth:
                                                        contentWidth * .55,
                                                  ),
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
                                                if (!showBulkPostpone) ...[
                                                  const SizedBox(width: 10),
                                                  Expanded(
                                                    child: Divider(
                                                      height: 1,
                                                      thickness: 0.75,
                                                      color: colors
                                                          .outlineVariant
                                                          .withValues(
                                                            alpha: 0.36,
                                                          ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            );
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                top: 12,
                                                bottom: 8,
                                              ),
                                              child: showBulkPostpone
                                                  ? SizedBox(
                                                      width: double.infinity,
                                                      child: Wrap(
                                                        spacing: 8,
                                                        runSpacing: 4,
                                                        alignment: WrapAlignment
                                                            .spaceBetween,
                                                        crossAxisAlignment:
                                                            WrapCrossAlignment
                                                                .center,
                                                        children: [
                                                          headerTitle,
                                                          TextButton.icon(
                                                            key: bulkButtonKey,
                                                            style: TextButton.styleFrom(
                                                              visualDensity:
                                                                  VisualDensity
                                                                      .compact,
                                                              padding:
                                                                  const EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        8,
                                                                    vertical: 4,
                                                                  ),
                                                              minimumSize:
                                                                  const Size(
                                                                    0,
                                                                    32,
                                                                  ),
                                                              tapTargetSize:
                                                                  MaterialTapTargetSize
                                                                      .shrinkWrap,
                                                            ),
                                                            onPressed: () =>
                                                                _bulkPostponeOverdue(
                                                                  eligibleOverdue,
                                                                ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .snooze_outlined,
                                                              size: 16,
                                                            ),
                                                            label: Text(
                                                              loc.get(
                                                                'bulkPostpone',
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    )
                                                  : headerTitle,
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
                                                            onTagTap:
                                                                widget.onTagTap,
                                                            onProjectTap: widget
                                                                .onProjectTap,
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
                                            onTagTap: widget.onTagTap,
                                            onProjectTap: widget.onProjectTap,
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
                                          selectionMode: selectingCompleted,
                                          selectedIds: selectedCompletedIds,
                                          busy: batchBusy,
                                          onEnterSelection:
                                              enterCompletedSelection,
                                          onExitSelection:
                                              exitCompletedSelection,
                                          onToggleSelectAll: () =>
                                              toggleSelectAllCompleted(
                                                completed,
                                              ),
                                          onDeleteSelected: () =>
                                              deleteSelectedCompleted(
                                                completed,
                                              ),
                                          onReopenSelected: () =>
                                              reopenSelectedCompleted(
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
                                                    selectingCompleted,
                                                selectedIds:
                                                    selectedCompletedIds,
                                                busy: batchBusy,
                                                onEnterSelection:
                                                    enterCompletedSelection,
                                                onExitSelection:
                                                    exitCompletedSelection,
                                                onToggleSelectAll: () =>
                                                    toggleSelectAllCompleted(
                                                      completed,
                                                    ),
                                                onDeleteSelected: () =>
                                                    deleteSelectedCompleted(
                                                      completed,
                                                    ),
                                                onReopenSelected: () =>
                                                    reopenSelectedCompleted(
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
                                                      resetCompletedSelection();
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
                                                    onPressed: batchBusy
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
                                              onTagTap: widget.onTagTap,
                                              onProjectTap: widget.onProjectTap,
                                              selectionMode:
                                                  selectingCompleted,
                                              selected: selectedCompletedIds
                                                  .contains(task.id),
                                              onToggleSelected: () =>
                                                  toggleCompletedSelection(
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

class _TodayProgressStrip extends StatelessWidget {
  const _TodayProgressStrip({
    required this.completedToday,
    required this.totalToday,
    required this.onTapCompleted,
  });

  final int completedToday;
  final int totalToday;
  final VoidCallback onTapCompleted;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final progress = totalToday <= 0
        ? 0.0
        : (completedToday / totalToday).clamp(0.0, 1.0);
    final percent = (progress * 100).round();
    final label = loc
        .get('todayProgressLabel')
        .replaceAll('{done}', '$completedToday')
        .replaceAll('{total}', '$totalToday');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: Material(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const ValueKey('today-progress-strip'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTapCompleted,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.42),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.task_alt_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$percent%',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3.5,
                    backgroundColor: colors.surfaceContainerHighest,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
