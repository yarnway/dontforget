import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reminder.dart';
import '../../providers/providers.dart';
import '../../providers/task_search_provider.dart';
import '../../services/shared_minute_clock.dart';
import '../../services/task_search_index.dart';
import '../screens/task_detail_screen.dart';
import '../theme/app_theme.dart';
import 'completed_tasks_toolbar.dart';
import 'task_card.dart';
import 'task_filter_bar.dart';
import 'workspace_frame.dart';

/// Lightweight desktop keyboard navigation bridge between the search bar and
/// [TaskSearchPanel] results without duplicating search projection state.
class TaskSearchKeyboardController extends ChangeNotifier {
  int _highlightedIndex = -1;
  int _resultCount = 0;
  VoidCallback? _openCallback;

  int get highlightedIndex => _highlightedIndex;

  void syncCount(int count, VoidCallback? openCallback) {
    _resultCount = count;
    _openCallback = openCallback;
    if (_highlightedIndex >= count) {
      _highlightedIndex = count == 0 ? -1 : count - 1;
    }
  }

  bool move(int delta) {
    if (_resultCount <= 0) return false;
    final next = _highlightedIndex < 0
        ? (delta >= 0 ? 0 : _resultCount - 1)
        : (_highlightedIndex + delta) % _resultCount;
    if (next == _highlightedIndex) return false;
    _highlightedIndex = next;
    notifyListeners();
    return true;
  }

  void reset() {
    if (_highlightedIndex == -1) return;
    _highlightedIndex = -1;
    notifyListeners();
  }

  bool openHighlighted() {
    if (_highlightedIndex < 0 ||
        _highlightedIndex >= _resultCount ||
        _openCallback == null) {
      return false;
    }
    _openCallback!();
    return true;
  }
}

/// Search and browsing share one lazy list, including an empty search query.
class TaskSearchPanel extends ConsumerStatefulWidget {
  const TaskSearchPanel({
    super.key,
    required this.query,
    required this.onClearQuery,
    required this.onPlayMedia,
    this.onSelectQuery,
    this.requestedFilter,
    this.filterRequestRevision = 0,
    this.keyboardController,
  });

  final String query;
  final VoidCallback onClearQuery;
  final ValueChanged<String> onPlayMedia;
  final ValueChanged<String>? onSelectQuery;
  final TaskSearchFilter? requestedFilter;
  final int filterRequestRevision;
  final TaskSearchKeyboardController? keyboardController;

  @override
  ConsumerState<TaskSearchPanel> createState() => _TaskSearchPanelState();
}

class _TaskSearchPanelState extends ConsumerState<TaskSearchPanel>
    with CompletedTaskSelectionMixin<TaskSearchPanel> {
  final _scrollController = ScrollController();
  TaskSearchFilter _filter = TaskSearchFilter.all;
  TaskSearchSort _sort = TaskSearchSort.source;
  SharedMinuteClock? _minuteClock;
  TaskSearchIndex? _projectedIndex;
  String? _projectedQuery;
  TaskSearchFilter? _projectedFilter;
  TaskSearchSort? _projectedSort;
  int? _projectedMinute;
  List<Reminder> _cachedResults = const [];
  Map<TaskSearchFilter, int> _cachedCounts = const {};
  Map<String, int> _cachedPositions = const {};
  final Map<String, TaskSearchHit?> _cachedHitsById = {};
  TaskSearchIndex? _hitCacheIndex;
  String? _hitCacheQuery;

  TaskSearchHit? _cachedHitFor(
    TaskSearchIndex index,
    String id,
    List<String> terms,
  ) {
    if (terms.isEmpty) return null;
    if (!identical(_hitCacheIndex, index) || _hitCacheQuery != widget.query) {
      _hitCacheIndex = index;
      _hitCacheQuery = widget.query;
      _cachedHitsById.clear();
    }
    if (_cachedHitsById.containsKey(id)) return _cachedHitsById[id];
    if (_cachedHitsById.length >= 256) _cachedHitsById.clear();
    return _cachedHitsById[id] = index.hitFor(id, terms);
  }

  @override
  void initState() {
    super.initState();
    if (widget.requestedFilter != null) {
      _filter = widget.requestedFilter!;
    }
    widget.keyboardController?.addListener(_onKeyboardChanged);
    final clock = ref.read(sharedMinuteClockProvider);
    clock.addListener(_onMinuteTick);
    _minuteClock = clock;
  }

  void _onMinuteTick() {
    if (mounted) setState(() {});
  }

  void _onKeyboardChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(TaskSearchPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.keyboardController, oldWidget.keyboardController)) {
      oldWidget.keyboardController?.removeListener(_onKeyboardChanged);
      widget.keyboardController?.addListener(_onKeyboardChanged);
    }
    if (widget.filterRequestRevision != oldWidget.filterRequestRevision &&
        widget.requestedFilter != null) {
      _filter = widget.requestedFilter!;
      resetCompletedSelection();
      widget.keyboardController?.reset();
      _scrollToTop();
      return;
    }
    if (oldWidget.query != widget.query) {
      resetCompletedSelection();
      widget.keyboardController?.reset();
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

  @override
  void dispose() {
    widget.keyboardController?.removeListener(_onKeyboardChanged);
    widget.keyboardController?.syncCount(0, null);
    _minuteClock?.removeListener(_onMinuteTick);
    _scrollController.dispose();
    super.dispose();
  }

  void _openTask(Reminder task) {
    if (!mounted) return;
    final fresh = ref.read(remindersByIdProvider)[task.id];
    final target = fresh ?? task;
    if (!target.isVisible) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TaskDetailScreen(
          task: target,
          onPlayMedia: target.recordId == null
              ? null
              : () => widget.onPlayMedia(target.recordId!),
        ),
      ),
    );
  }

  void _toggleFacet(String token) {
    final onSelect = widget.onSelectQuery;
    if (onSelect == null) return;
    onSelect(TaskSearchIndex.toggleQueryToken(widget.query, token));
  }

  void _selectFilter(TaskSearchFilter value) {
    if (value == _filter) return;
    setState(() {
      _filter = value;
      resetCompletedSelection();
    });
    _scrollToTop();
  }

  void _reset() {
    setState(() {
      _filter = TaskSearchFilter.all;
      _sort = TaskSearchSort.source;
      resetCompletedSelection();
    });
    _scrollToTop();
    widget.onClearQuery();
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
    final facets = searchIndex.facets;
    final keyboardCtrl = widget.keyboardController;
    keyboardCtrl?.syncCount(results.length, () {
      final idx = keyboardCtrl.highlightedIndex;
      if (idx >= 0 && idx < results.length) {
        _openTask(results[idx]);
      }
    });
    final highlightedIndex = keyboardCtrl?.highlightedIndex ?? -1;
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
                        if (constraints.maxHeight >= 360 * textScale &&
                            !facets.isEmpty &&
                            widget.onSelectQuery != null)
                          _QuickFacetStrip(
                            facets: facets,
                            query: widget.query,
                            onToggle: _toggleFacet,
                          ),
                        if (_filter == TaskSearchFilter.completed &&
                            results.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          CompletedTasksToolbar(
                            scopeKey: 'search-completed',
                            tasks: results,
                            selectionMode: selectingCompleted,
                            selectedIds: selectedCompletedIds,
                            busy: batchBusy,
                            onEnterSelection: enterCompletedSelection,
                            onExitSelection: exitCompletedSelection,
                            onToggleSelectAll: () =>
                                toggleSelectAllCompleted(results),
                            onDeleteSelected: () =>
                                deleteSelectedCompleted(results),
                            onReopenSelected: () =>
                                reopenSelectedCompleted(results),
                            onClearAll: () => clearCompletedBatch(results),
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
                              selectingCompleted;
                          Widget buildResultCard(Reminder task, int flatIndex) {
                            final isHighlighted =
                                highlightedIndex >= 0 &&
                                flatIndex == highlightedIndex;
                            final card = TaskCard(
                              key: ValueKey(task.id),
                              task: task,
                              referenceNow: now,
                              searchHit: _cachedHitFor(
                                searchIndex,
                                task.id,
                                terms,
                              ),
                              selectionMode: inCompletedMode,
                              selected:
                                  inCompletedMode &&
                                  selectedCompletedIds.contains(task.id),
                              onToggleSelected: inCompletedMode
                                  ? () => toggleCompletedSelection(task.id)
                                  : null,
                              onTagTap: widget.onSelectQuery == null
                                  ? null
                                  : (tag) => _toggleFacet('#$tag'),
                              onProjectTap: widget.onSelectQuery == null
                                  ? null
                                  : (proj) => _toggleFacet('@$proj'),
                              onPlayMedia: () {
                                if (task.recordId != null) {
                                  widget.onPlayMedia(task.recordId!);
                                }
                              },
                            );
                            if (!isHighlighted) return card;
                            return DecoratedBox(
                              key: ValueKey('search-highlighted-${task.id}'),
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: colors.primary,
                                  width: 2,
                                ),
                              ),
                              child: card,
                            );
                          }
                          if (resultCols <= 1) {
                            return buildResultCard(results[index], index);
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
                                      ? buildResultCard(
                                          results[start + col],
                                          start + col,
                                        )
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
      TaskSearchSort.priority => 'searchSortPriority',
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

class _QuickFacetStrip extends StatelessWidget {
  const _QuickFacetStrip({
    required this.facets,
    required this.query,
    required this.onToggle,
  });

  final TaskSearchFacets facets;
  final String query;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final items = <({String token, String label, IconData icon})>[
      if (facets.priority1Count > 0)
        (
          token: '!1',
          label: l10n.get('priorityShort1'),
          icon: Icons.priority_high_rounded,
        ),
      if (facets.pinnedCount > 0)
        (
          token: 'is:pinned',
          label: l10n.get('searchFacetPinned'),
          icon: Icons.push_pin_outlined,
        ),
      if (facets.mediaCount > 0)
        (
          token: 'has:media',
          label: l10n.get('searchFacetMedia'),
          icon: Icons.attach_file_rounded,
        ),
      if (facets.checklistCount > 0)
        (
          token: 'has:checklist',
          label: l10n.get('searchFacetChecklist'),
          icon: Icons.checklist_rounded,
        ),
      if (facets.recurringCount > 0)
        (
          token: 'is:recurring',
          label: l10n.get('searchFacetRecurring'),
          icon: Icons.autorenew_rounded,
        ),
      for (final project in facets.projects)
        (
          token: '@${project.label}',
          label: '@${project.label}',
          icon: Icons.folder_outlined,
        ),
      for (final tag in facets.tags)
        (
          token: '#${tag.label}',
          label: '#${tag.label}',
          icon: Icons.tag_rounded,
        ),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 2),
      child: SingleChildScrollView(
        key: const ValueKey('search-quick-facets'),
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Builder(
                builder: (context) {
                  final item = items[i];
                  final selected = TaskSearchIndex.hasQueryToken(
                    query,
                    item.token,
                  );
                  return FilterChip(
                    key: ValueKey('search-facet-${item.token}'),
                    selected: selected,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    avatar: Icon(
                      item.icon,
                      size: 15,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                    ),
                    label: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    onSelected: (_) => onToggle(item.token),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
