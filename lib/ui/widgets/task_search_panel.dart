import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../../providers/task_search_provider.dart';
import '../../services/task_search_index.dart';
import '../theme/app_theme.dart';
import 'completed_tasks_toolbar.dart';
import 'task_card.dart';
import 'workspace_frame.dart';

/// Search and browsing share one lazy list, including an empty search query.
class TaskSearchPanel extends ConsumerStatefulWidget {
  const TaskSearchPanel({
    super.key,
    required this.query,
    required this.onClearQuery,
    required this.onPlayMedia,
  });

  final String query;
  final VoidCallback onClearQuery;
  final ValueChanged<String> onPlayMedia;

  @override
  ConsumerState<TaskSearchPanel> createState() => _TaskSearchPanelState();
}

class _TaskSearchPanelState extends ConsumerState<TaskSearchPanel>
    with WidgetsBindingObserver {
  final _scrollController = ScrollController();
  TaskSearchFilter _filter = TaskSearchFilter.all;
  TaskSearchSort _sort = TaskSearchSort.source;
  bool _selectingCompleted = false;
  final Set<String> _selectedCompletedIds = {};
  bool _batchBusy = false;
  Timer? _refresh;
  TaskSearchIndex? _projectedIndex;
  String? _projectedQuery;
  TaskSearchFilter? _projectedFilter;
  TaskSearchSort? _projectedSort;
  int? _projectedMinute;
  List<Reminder> _cachedResults = const [];
  Map<TaskSearchFilter, int> _cachedCounts = const {};
  Map<String, int> _cachedPositions = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _startRefresh();
    }
  }

  @override
  void didUpdateWidget(TaskSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _selectingCompleted = false;
      _selectedCompletedIds.clear();
      _scrollToTop();
    }
  }

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  void _ensureProjected(TaskSearchIndex index, DateTime now) {
    final minute = now.millisecondsSinceEpoch ~/ 60000;
    if (identical(_projectedIndex, index) &&
        _projectedQuery == widget.query &&
        _projectedFilter == _filter &&
        _projectedSort == _sort &&
        _projectedMinute == minute) {
      return;
    }
    final projected = index.project(
      widget.query,
      filter: _filter,
      sort: _sort,
      includeAllWhenEmpty: true,
      now: now,
    );
    _projectedIndex = index;
    _projectedQuery = widget.query;
    _projectedFilter = _filter;
    _projectedSort = _sort;
    _projectedMinute = minute;
    _cachedResults = projected.results;
    _cachedCounts = projected.counts;
    _cachedPositions = {
      for (var i = 0; i < projected.results.length; i++)
        projected.results[i].id: i,
    };
  }

  void _startRefresh() {
    _refresh?.cancel();
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() {});
      _startRefresh();
    } else {
      _refresh?.cancel();
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _scrollController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reset() {
    setState(() {
      _filter = TaskSearchFilter.all;
      _sort = TaskSearchSort.source;
      _selectingCompleted = false;
      _selectedCompletedIds.clear();
    });
    _scrollToTop();
    widget.onClearQuery();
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

  Future<void> _clearAllCompleted(List<Reminder> completed) async {
    if (_batchBusy) return;
    setState(() => _batchBusy = true);
    try {
      final ok = await confirmAndClearCompletedTasks(context, ref, completed);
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
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final index = ref.watch(taskSearchIndexProvider);
    final now = DateTime.now();
    _ensureProjected(index, now);
    final filterCounts = _cachedCounts;
    final results = _cachedResults;
    final positions = _cachedPositions;
    final hasConditions =
        widget.query.trim().isNotEmpty ||
        _filter != TaskSearchFilter.all ||
        _sort != TaskSearchSort.source;
    final filterLabels = {
      TaskSearchFilter.all: 'searchAll',
      TaskSearchFilter.pending: 'searchPending',
      TaskSearchFilter.today: 'searchToday',
      TaskSearchFilter.overdue: 'searchOverdue',
      TaskSearchFilter.completed: 'completed',
    };
    final sortLabels = {
      TaskSearchSort.source: 'searchSortDefault',
      TaskSearchSort.dueSoonest: 'searchSortDue',
      TaskSearchSort.newest: 'searchSortNewest',
    };

    final widthLimit = WorkspaceFrame.widthLimitOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = math.min(constraints.maxWidth, widthLimit);
        final media = MediaQuery.of(context);
        final textScale = media.textScaler.scale(14) / 14;
        final maxColumns = WorkspaceFrame.taskColumnsFor(
          contentWidth,
          viewportHeight: media.size.height,
          textScale: textScale,
        );
        final resultCols = results.length < 2
            ? 1
            : math.min(maxColumns, results.length);
        final resultRowCount = resultCols <= 1
            ? results.length
            : (results.length + resultCols - 1) ~/ resultCols;
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widthLimit),
            child: CustomScrollView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.get('searchBrowseTitle'),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.get('searchBrowseHint'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final filter in TaskSearchFilter.values)
                          Builder(
                            builder: (context) {
                              final count = filterCounts[filter] ?? 0;
                              final highlightOverdue =
                                  filter == TaskSearchFilter.overdue &&
                                  count > 0 &&
                                  filter != _filter;
                              return ChoiceChip(
                                key: ValueKey('search-filter-${filter.name}'),
                                side: highlightOverdue
                                    ? BorderSide(
                                        color: colors.error.withValues(
                                          alpha: 0.45,
                                        ),
                                      )
                                    : null,
                                label: Text(
                                  '${l10n.get(filterLabels[filter]!)} · $count',
                                  style: TextStyle(
                                    fontFeatures: AppTheme.tabularFigures,
                                    color: highlightOverdue
                                        ? colors.error
                                        : null,
                                  ),
                                ),
                                selected: filter == _filter,
                                onSelected: (_) {
                                  if (_filter == filter) return;
                                  setState(() {
                                    _filter = filter;
                                    _selectingCompleted = false;
                                    _selectedCompletedIds.clear();
                                  });
                                  _scrollToTop();
                                },
                              );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            '${l10n.get('searchResults')} · ${results.length}',
                            key: const ValueKey('search-result-count'),
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: AppTheme.tabularFigures,
                            ),
                          ),
                        ),
                        PopupMenuButton<TaskSearchSort>(
                          key: const ValueKey('search-sort'),
                          tooltip: l10n.get('searchSort'),
                          initialValue: _sort,
                          onSelected: (value) {
                            if (_sort == value) return;
                            setState(() => _sort = value);
                            _scrollToTop();
                          },
                          itemBuilder: (_) => [
                            for (final sort in TaskSearchSort.values)
                              CheckedPopupMenuItem(
                                value: sort,
                                checked: sort == _sort,
                                child: Text(l10n.get(sortLabels[sort]!)),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 4,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.sort_rounded, size: 18),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    l10n.get(sortLabels[_sort]!),
                                    style: theme.textTheme.labelLarge,
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_drop_down_rounded,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (hasConditions)
                          TextButton.icon(
                            key: const ValueKey('search-reset'),
                            onPressed: _reset,
                            icon: const Icon(
                              Icons.restart_alt_rounded,
                              size: 18,
                            ),
                            label: Text(l10n.get('searchReset')),
                          ),
                      ],
                    ),
                    Divider(color: colors.outlineVariant),
                    if (_filter == TaskSearchFilter.completed &&
                        results.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      CompletedTasksToolbar(
                        scopeKey: 'search-completed',
                        tasks: results,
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
                            _toggleSelectAllCompleted(results),
                        onDeleteSelected: () =>
                            _deleteSelectedCompleted(results),
                        onReopenSelected: () =>
                            _reopenSelectedCompleted(results),
                        onClearAll: () => _clearAllCompleted(results),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (results.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 32,
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(
                            alpha: 0.65,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          hasConditions
                              ? Icons.search_off_rounded
                              : Icons.checklist_rounded,
                          color: colors.onPrimaryContainer,
                          size: 28,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.get(
                          hasConditions ? 'noSearchResult' : 'searchEmptyTitle',
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.get(
                          hasConditions
                              ? 'searchEmptyHint'
                              : 'searchCreateHint',
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (hasConditions) ...[
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          onPressed: _reset,
                          icon: const Icon(
                            Icons.restart_alt_rounded,
                            size: 18,
                          ),
                          label: Text(l10n.get('searchReset')),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final inCompletedMode =
                          _filter == TaskSearchFilter.completed &&
                          _selectingCompleted;
                      Widget buildResultCard(Reminder task) => TaskCard(
                        key: ValueKey(task.id),
                        task: task,
                        referenceNow: now,
                        selectionMode: inCompletedMode,
                        selected:
                            inCompletedMode &&
                            _selectedCompletedIds.contains(task.id),
                        onToggleSelected: inCompletedMode
                            ? () => _toggleCompletedSelection(task.id)
                            : null,
                        onPlayMedia: () {
                          if (task.recordId != null) {
                            widget.onPlayMedia(task.recordId!);
                          }
                        },
                      );
                      if (resultCols <= 1) {
                        return buildResultCard(results[index]);
                      }
                      final start = index * resultCols;
                      return Row(
                        key: ValueKey('search-row-${results[start].id}'),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var col = 0; col < resultCols; col++) ...[
                            if (col > 0) const SizedBox(width: 12),
                            Expanded(
                              child: start + col < results.length
                                  ? buildResultCard(results[start + col])
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      );
                    },
                    childCount: resultRowCount,
                    findChildIndexCallback: (key) {
                      if (key is! ValueKey<String>) return null;
                      if (resultCols <= 1) return positions[key.value];
                      if (!key.value.startsWith('search-row-')) return null;
                      final firstId = key.value.substring('search-row-'.length);
                      final pos = positions[firstId];
                      return pos != null && pos % resultCols == 0
                          ? pos ~/ resultCols
                          : null;
                    },
                  ),
                ),
              ),
              ],
            ),
          ),
        );
      },
    );
  }
}
