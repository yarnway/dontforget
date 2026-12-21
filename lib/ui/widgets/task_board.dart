import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/providers.dart';
import '../../services/dynamic_urgency_service.dart';
import 'task_board_data.dart';
import '../../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../../models/reminder.dart';
import 'quadrant_view.dart';

/// A single readable category on phones, four quadrants on larger workspaces.
class TaskBoard extends ConsumerStatefulWidget {
  final List<Reminder> reminders;
  final void Function(String) onPlayMedia;
  final ValueChanged<String>? onTagTap;
  final ValueChanged<String>? onProjectTap;

  const TaskBoard({
    super.key,
    required this.reminders,
    required this.onPlayMedia,
    this.onTagTap,
    this.onProjectTap,
  });

  @override
  ConsumerState<TaskBoard> createState() => _TaskBoardState();
}

class _TaskBoardState extends ConsumerState<TaskBoard>
    with WidgetsBindingObserver {
  List<FocusNode>? _categoryFocus;
  List<FocusNode> get _categoryNodes =>
      _categoryFocus ??= List.generate(4, (_) => FocusNode());
  int? _manualCategory;
  Timer? _refresh;
  int _refreshRevision = 0;
  TaskBoardData? _cachedData;
  List<Reminder>? _cachedReminders;
  bool? _cachedCompact;
  int? _cachedManualCategory;
  int? _cachedMinuteBucket;
  int? _cachedRefreshRevision;
  DynamicUrgencyService? _cachedUrgency;

  TaskBoardData _projectBoard(
    List<Reminder> reminders,
    bool compact,
    DynamicUrgencyService urgency,
    DateTime now,
  ) {
    final minuteBucket = now.millisecondsSinceEpoch ~/ 60000;
    if (_cachedData != null &&
        identical(_cachedReminders, reminders) &&
        _cachedCompact == compact &&
        _cachedManualCategory == _manualCategory &&
        _cachedMinuteBucket == minuteBucket &&
        _cachedRefreshRevision == _refreshRevision &&
        identical(_cachedUrgency, urgency)) {
      return _cachedData!;
    }
    final projected = TaskBoardData.project(
      reminders,
      visibleCategory: compact ? _manualCategory : null,
      selectFirstNonEmpty: compact && _manualCategory == null,
      isFolded: (task) => urgency.isQ4StagnantFolded(task, now: now),
    );
    _cachedData = projected;
    _cachedReminders = reminders;
    _cachedCompact = compact;
    _cachedManualCategory = _manualCategory;
    _cachedMinuteBucket = minuteBucket;
    _cachedRefreshRevision = _refreshRevision;
    _cachedUrgency = urgency;
    return projected;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startRefresh();
  }

  void _startRefresh() {
    _refresh?.cancel();
    // Time labels and the 48-hour memo fold need no page-wide heartbeat.
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _refreshRevision++);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() => _refreshRevision++);
      _startRefresh();
    } else {
      _refresh?.cancel();
    }
  }

  @override
  void dispose() {
    _refresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final node in _categoryFocus ?? const <FocusNode>[]) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _handleCategoryKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final next = switch (key) {
      LogicalKeyboardKey.arrowRight => (index + 1) % 4,
      LogicalKeyboardKey.arrowLeft => (index + 3) % 4,
      LogicalKeyboardKey.arrowDown => (index + 2) % 4,
      LogicalKeyboardKey.arrowUp => (index + 2) % 4,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => 3,
      _ => null,
    };
    if (next == null) return KeyEventResult.ignored;
    setState(() => _manualCategory = next);
    _categoryNodes[next].requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = _categoryNodes[next].context;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 150),
        );
      }
    });
    return KeyEventResult.handled;
  }

  Widget _categoryButton(
    BuildContext context,
    int index,
    int pending,
    int selection, {
    bool singleLine = false,
    double minHeight = 52,
  }) {
    final selected = selection == index;
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? colors.onPrimaryContainer : colors.onSurface;
    return Semantics(
      selected: selected,
      child: Focus(
        onKeyEvent: (_, event) => _handleCategoryKey(index, event),
        child: TextButton(
          key: ValueKey('category-${index + 1}'),
          focusNode: _categoryNodes[index],
          onPressed: () => setState(() => _manualCategory = index),
          style: TextButton.styleFrom(
            minimumSize: Size(0, minHeight),
            padding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: minHeight < 50 ? 6 : 8,
            ),
            // AnimatedTheme already interpolates the matching foreground and
            // surface. A second button transition would lag behind that pair.
            animationDuration: Duration.zero,
            foregroundColor: foreground,
            backgroundColor: selected
                ? colors.primaryContainer
                : colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                color: selected
                    ? colors.primary.withValues(alpha: 0.72)
                    : colors.outlineVariant.withValues(alpha: 0.48),
              ),
            ),
          ),
          child: Row(
            children: [
              Icon(AppTheme.quadrantIcon(index + 1), size: 18, color: foreground),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  l10n.get('cat${index + 1}'),
                  maxLines: singleLine ? 1 : null,
                  overflow: singleLine ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Semantics(
                label: '${l10n.get('pending')}: $pending',
                excludeSemantics: true,
                child: Text(
                  '$pending',
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final categoryColors = [
      AppTheme.quadrantColor(brightness, 1),
      AppTheme.quadrantColor(brightness, 2),
      AppTheme.quadrantColor(brightness, 3),
      AppTheme.quadrantColor(brightness, 4),
    ];
    final urgency = ref.watch(dynamicUrgencyServiceProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        // One clock reading gives every row the same boundary and avoids
        // thousands of DateTime allocations in a large wide-board frame.
        final compact =
            constraints.maxWidth < 640 || constraints.maxHeight < 320;
        final projectionTime = DateTime.now();
        final data = _projectBoard(
          widget.reminders,
          compact,
          urgency,
          projectionTime,
        );
        final pending = data.pending;
        final selection = data.visibleCategory ?? 0;
        Widget panel(
          int index, {
          bool showHeader = true,
          bool draggable = true,
        }) => QuadrantView(
          key: ValueKey('quadrant-${index + 1}'),
          level: index + 1,
          showHeader: showHeader,
          draggable: draggable,
          referenceNow: projectionTime,
          titleIcon: Icon(
            AppTheme.quadrantIcon(index + 1),
            size: 20,
            color: categoryColors[index],
          ),
          allReminders: const [],
          sections: data.sections[index],
          bgColor: categoryColors[index],
          onPlayMedia: widget.onPlayMedia,
          onTagTap: widget.onTagTap,
          onProjectTap: widget.onProjectTap,
        );
        if (compact) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final singleRowExpanded =
              constraints.maxHeight < 420 &&
              constraints.maxWidth >= 600 &&
              textScale <= 1.3;
          return Padding(
            padding: constraints.maxHeight < 320
                ? const EdgeInsets.symmetric(horizontal: 12, vertical: 4)
                : const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: _ShortBoardViewport(
              height: constraints.maxHeight,
              child: Column(
                key: const ValueKey('compact-task-board'),
                children: [
                  FocusTraversalGroup(
                    child: singleRowExpanded
                        ? Row(
                            key: const ValueKey('short-category-picker'),
                            children: [
                              for (var index = 0; index < 4; index++) ...[
                                if (index > 0) const SizedBox(width: 8),
                                Expanded(
                                  child: _categoryButton(
                                    context,
                                    index,
                                    pending[index],
                                    selection,
                                    singleLine: true,
                                    minHeight: 44,
                                  ),
                                ),
                              ],
                            ],
                          )
                        : constraints.maxHeight < 320
                        ? SingleChildScrollView(
                            key: const ValueKey('short-category-picker'),
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (var index = 0; index < 4; index++) ...[
                                  if (index > 0) const SizedBox(width: 8),
                                  SizedBox(
                                    width: 180,
                                    child: _categoryButton(
                                      context,
                                      index,
                                      pending[index],
                                      selection,
                                      singleLine: true,
                                      minHeight: 46,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          )
                        : Column(
                            children: [
                              for (var row = 0; row < 2; row++) ...[
                                if (row > 0) const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _categoryButton(
                                        context,
                                        row * 2,
                                        pending[row * 2],
                                        selection,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _categoryButton(
                                        context,
                                        row * 2 + 1,
                                        pending[row * 2 + 1],
                                        selection,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                  ),
                  SizedBox(height: constraints.maxHeight < 320 ? 6 : 10),
                  Expanded(
                    child: panel(
                      selection,
                      showHeader: false,
                      draggable: false,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final gutter = constraints.maxWidth >= 1280 ? 16.0 : 12.0;
        final fourColumnKanban =
            constraints.maxWidth >= 1760 &&
            constraints.maxHeight >= 360 &&
            constraints.maxWidth >= constraints.maxHeight * 1.65;
        if (fourColumnKanban) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              key: const ValueKey('expanded-task-board'),
              children: [
                for (var col = 0; col < 4; col++) ...[
                  if (col > 0) SizedBox(width: gutter),
                  Expanded(child: panel(col)),
                ],
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Column(
            key: const ValueKey('expanded-task-board'),
            children: [
              for (var row = 0; row < 2; row++) ...[
                if (row > 0) SizedBox(height: gutter),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(child: panel(row * 2)),
                      SizedBox(width: gutter),
                      Expanded(child: panel(row * 2 + 1)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// A keyboard can leave less room than the category buttons themselves need.
/// Keep the picker and task list reachable instead of overflowing that viewport.
class _ShortBoardViewport extends StatelessWidget {
  const _ShortBoardViewport({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => height < 96
      ? SingleChildScrollView(child: SizedBox(height: 160, child: child))
      : child;
}
