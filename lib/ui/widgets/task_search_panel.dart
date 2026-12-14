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
import 'task_filter_bar.dart';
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

  void _selectFilter(TaskSearchFilter value) {
    if (value == _filter) return;
    setState(() {
      _filter = value;
      _selectingCompleted = false;
      _selectedCompletedIds.clear();
    });
    _scrollToTop();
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
    final searchIndex = ref.watch(taskSearchIndexProvider);
    final terms = TaskSearchIndex.termsFor(widget.query);
    final now = DateTime.now();
    _ensureProjected(searchIndex, now);
    final filterCounts = _cachedCounts;
    final results = _cachedResults;
    final positions = _cachedPositions;
    final hasConditions =
        widget.query.trim().isNotEmpty ||
        _filter != TaskSearchFilter.all ||
        _sort != TaskSearchSort.source;
    final allCount = filterCounts[TaskSearchFilter.all] ?? 0;
    final filteredOut = results.isEmpty && allCount > 0;
    final searching = widget.query.trim().isNotEmpty;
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
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SearchToolbar(
                          counts: filterCounts,
                          filter: _filter,
                          sort: _sort,
                          compact: constraints.maxHeight < 360 * textScale,
                          onSelect: _selectFilter,
                          onSort: (value) {
                            if (_sort == value) return;
                            setState(() => _sort = value);
                            _scrollToTop();
                          },
                          onReset: hasConditions ? _reset : null,
                        ),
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
                      padding: EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: constraints.maxHeight < 360 ? 6 : 36,
                      ),
                      child: Column(
                        children: [
                          if (constraints.maxHeight >= 360) ...[
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primaryContainer.withValues(
                                  alpha: .58,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(15),
                                child: Icon(
                                  filteredOut
                                      ? Icons.filter_alt_off_outlined
                                      : searching
                                      ? Icons.search_off_rounded
                                      : Icons.checklist_rounded,
                                  color: colors.onPrimaryContainer,
                                  size: 28,
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            l10n.get(
                              filteredOut
                                  ? 'searchOutsideFilter'
                                  : searching
                                  ? 'noSearchResult'
                                  : 'searchEmptyTitle',
                            ),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (filteredOut)
                            FilledButton.tonalIcon(
                              key: const ValueKey('search-show-all'),
                              onPressed: () =>
                                  _selectFilter(TaskSearchFilter.all),
                              icon: const Icon(
                                Icons.filter_alt_off_outlined,
                                size: 18,
                              ),
                              label: Text(
                                l10n
                                    .get('searchShowAll')
                                    .replaceAll('{count}', '$allCount'),
                              ),
                            )
                          else
                            Text(
                              l10n.get(
                                searching
                                    ? 'searchEmptyHint'
                                    : 'searchCreateHint',
                              ),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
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
                            searchHit: searchIndex.hitFor(task.id, terms),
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
                          final firstId = key.value.substring(
                            'search-row-'.length,
                          );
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

class _SearchToolbar extends StatelessWidget {
  const _SearchToolbar({
    required this.counts,
    required this.filter,
    required this.sort,
    required this.compact,
    required this.onSelect,
    required this.onSort,
    required this.onReset,
  });

  final Map<TaskSearchFilter, int> counts;
  final TaskSearchFilter filter;
  final TaskSearchSort sort;
  final bool compact;
  final ValueChanged<TaskSearchFilter> onSelect;
  final ValueChanged<TaskSearchSort> onSort;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    String sortLabel(TaskSearchSort value) => l10n.get(switch (value) {
      TaskSearchSort.source => 'searchSortDefault',
      TaskSearchSort.dueSoonest => 'searchSortDue',
      TaskSearchSort.newest => 'searchSortNewest',
    });

    final filters = TaskFilterBar(
      singleRow: compact,
      filters: [
        for (final value in TaskSearchFilter.values)
          TaskFilterChip(
            key: ValueKey('search-filter-${value.name}'),
            label: l10n.get(switch (value) {
              TaskSearchFilter.all => 'searchAll',
              TaskSearchFilter.pending => 'searchPending',
              TaskSearchFilter.today => 'viewToday',
              TaskSearchFilter.overdue => 'searchLate',
              TaskSearchFilter.completed => 'completed',
            }),
            tooltip: switch (value) {
              TaskSearchFilter.today => l10n.get('searchToday'),
              TaskSearchFilter.overdue => l10n.get('searchOverdue'),
              _ => null,
            },
            count: counts[value] ?? 0,
            selected: value == filter,
            attention:
                value == TaskSearchFilter.overdue && (counts[value] ?? 0) > 0,
            onSelect: () => onSelect(value),
          ),
      ],
    );
    final resultCount = Semantics(
      liveRegion: true,
      child: Text(
        '${l10n.get('searchResults')} · ${counts[filter] ?? 0}',
        key: const ValueKey('search-result-count'),
        style: theme.textTheme.labelLarge?.copyWith(
          color: colors.onSurfaceVariant,
          fontFeatures: AppTheme.tabularFigures,
        ),
      ),
    );
    final sortButton = PopupMenuButton<TaskSearchSort>(
      key: const ValueKey('search-sort'),
      tooltip: '${l10n.get('searchSort')} · ${sortLabel(sort)}',
      initialValue: sort,
      onSelected: onSort,
      itemBuilder: (_) => [
        for (final value in TaskSearchSort.values)
          CheckedPopupMenuItem(
            value: value,
            checked: value == sort,
            child: Text(sortLabel(value)),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort_rounded, size: 18, color: colors.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                sortLabel(sort),
                style: theme.textTheme.labelLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.arrow_drop_down_rounded, size: 18),
          ],
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wide = constraints.maxWidth >= 960 * scale;
        final controls = Row(
          mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Flexible(
              flex: 5,
              fit: wide ? FlexFit.loose : FlexFit.tight,
              child: resultCount,
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 6,
              fit: wide ? FlexFit.loose : FlexFit.tight,
              child: Align(
                widthFactor: 1,
                alignment: Alignment.centerRight,
                child: sortButton,
              ),
            ),
            if (onReset != null)
              IconButton(
                key: const ValueKey('search-reset'),
                tooltip: l10n.get('searchReset'),
                onPressed: onReset,
                icon: const Icon(Icons.restart_alt_rounded, size: 20),
              ),
          ],
        );
        if (wide) {
          return Row(
            children: [
              Expanded(child: filters),
              const SizedBox(width: 16),
              controls,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [filters, controls],
        );
      },
    );
  }
}
