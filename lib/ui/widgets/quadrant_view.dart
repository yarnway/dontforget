import 'inline_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/reminder.dart';
import '../../providers/providers.dart';
import '../../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import 'completed_tasks_toolbar.dart';
import 'task_card.dart';
import 'task_board_data.dart';

class QuadrantView extends ConsumerStatefulWidget {
  final int level;
  final Widget titleIcon;
  final List<Reminder> allReminders;
  final Color bgColor;
  final bool showHeader;
  final bool draggable;
  final DateTime? referenceNow;
  final TaskSectionData? sections;
  final void Function(String recordId) onPlayMedia;
  final ValueChanged<String>? onTagTap;
  final ValueChanged<String>? onProjectTap;

  const QuadrantView({
    super.key,
    required this.level,
    required this.titleIcon,
    required this.allReminders,
    required this.bgColor,
    this.showHeader = true,
    this.draggable = true,
    this.referenceNow,
    this.sections,
    required this.onPlayMedia,
    this.onTagTap,
    this.onProjectTap,
  });

  @override
  ConsumerState<QuadrantView> createState() => _QuadrantViewState();
}

class _QuadrantViewState extends ConsumerState<QuadrantView> {
  bool _isQ4FoldExpanded = false;
  bool _completedExpanded = false;
  final _pendingMoves = <String>{};

  IconData _getEmptyStateIcon() => AppTheme.quadrantIcon(widget.level);

  String _getLevelTitle(AppLocalizations l10n) =>
      l10n.get('cat${widget.level}');

  Future<void> _moveReminder(Reminder task) async {
    if (task.quadrantLevel == widget.level || !_pendingMoves.add(task.id)) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final title = _getLevelTitle(l10n);
    try {
      final result = await ref
          .read(remindersProvider.notifier)
          .updateReminder(
            task.copyWith(quadrantLevel: widget.level),
            baseline: task,
          );
      if (!mounted) return;
      if (!result.accepted) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderOccurrenceChanged'))),
          tone: FeedbackTone.warning,
        );
        return;
      }
      InlineFeedback.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.nativeSyncFailed
                ? l10n.get('reminderNativeSyncFailed')
                : '${l10n.get('movedToQuadrant')}$title: ${task.taskTitle}',
          ),
        ),
        tone: result.nativeSyncFailed
            ? FeedbackTone.warning
            : FeedbackTone.success,
        dismissAfter: result.nativeSyncFailed
            ? null
            : const Duration(seconds: 5),
      );
    } catch (_) {
      if (!mounted) return;
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
        tone: FeedbackTone.error,
      );
    } finally {
      _pendingMoves.remove(task.id);
    }
  }

  void _playTaskMedia(Reminder task) {
    final recordId = task.recordId;
    if (recordId != null && recordId.isNotEmpty) {
      widget.onPlayMedia(recordId);
    }
  }

  Widget _buildTaskRow(Reminder task, {bool showBottomDivider = false}) {
    final card = TaskCard(
      key: widget.draggable ? null : ValueKey('task-${task.id}'),
      task: task,
      referenceNow: widget.referenceNow,
      embeddedInGroup: true,
      showBottomDivider: showBottomDivider,
      onTagTap: widget.onTagTap,
      onProjectTap: widget.onProjectTap,
      onPlayMedia: () => _playTaskMedia(task),
    );
    if (!widget.draggable) return card;
    return LongPressDraggable<Reminder>(
      key: ValueKey('task-${task.id}'),
      data: task,
      // Keep ordinary clicks on the card's controls out of the drag gesture.
      delay: const Duration(milliseconds: 500),
      feedback: Material(
        elevation: 12,
        borderRadius: BorderRadius.circular(14),
        color: Colors.transparent,
        child: SizedBox(
          width: 260,
          child: Opacity(
            opacity: 0.95,
            child: TaskCard(
              task: task,
              referenceNow: widget.referenceNow,
              onPlayMedia: () {},
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.2, child: card),
      child: card,
    );
  }

  Widget _taskList(
    AppLocalizations l10n,
    TaskSectionData section, {
    bool shrinkWrap = false,
  }) {
    final completed = section.completed;
    final folded = section.folded;
    final count = section.rowCount(
      completedExpanded: _completedExpanded,
      foldedExpanded: _isQ4FoldExpanded,
    );
    Object rowAt(int index) => section.rowAt(
      index,
      completedExpanded: _completedExpanded,
      foldedExpanded: _isQ4FoldExpanded,
    );
    // A fresh sliver needs no key lookup. Build the full index only when
    // Flutter reconciles existing children after an edit/reorder.
    Map<String, int>? indices;
    return ListView.builder(
      key: PageStorageKey('quadrant-list-${widget.level}'),
      primary: false,
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const ClampingScrollPhysics() : null,
      // Four short desktop panels should not each prebuild a phone-sized
      // cache. Keep a quarter viewport ahead/behind each panel.
      scrollCacheExtent: shrinkWrap
          ? null
          : const ScrollCacheExtent.viewport(0.25),
      itemCount: count,
      findChildIndexCallback: (key) {
        if (key is! ValueKey<String>) return null;
        indices ??= {
          for (var i = 0; i < count; i++)
            rowAt(i) is Reminder
                    ? 'task-${(rowAt(i) as Reminder).id}'
                    : '${rowAt(i)}-${widget.level}':
                i,
        };
        return indices![key.value];
      },
      itemBuilder: (context, index) {
        final row = rowAt(index);
        if (row is Reminder) {
          final hasNextTask =
              index + 1 < count && rowAt(index + 1) is Reminder;
          return _buildTaskRow(row, showBottomDivider: hasNextTask);
        }
        final isCompleted = row == 'completed';
        final expanded = isCompleted ? _completedExpanded : _isQ4FoldExpanded;
        final label = isCompleted
            ? l10n.get('completed')
            : l10n.get('autoCollapsedNotice');
        final sectionCount = isCompleted ? completed.length : folded.length;
        return Semantics(
          key: ValueKey('$row-${widget.level}'),
          expanded: expanded,
          child: Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    if (isCompleted) {
                      _completedExpanded = !_completedExpanded;
                    } else {
                      _isQ4FoldExpanded = !_isQ4FoldExpanded;
                    }
                  }),
                  icon: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                  label: Text(
                    '$label ($sectionCount)',
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: TextButton.styleFrom(
                    animationDuration: Duration.zero,
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    alignment: Alignment.centerLeft,
                    minimumSize: const Size(0, 44),
                  ),
                ),
              ),
              if (isCompleted && completed.isNotEmpty)
                IconButton(
                  key: ValueKey('quadrant-clear-completed-${widget.level}'),
                  tooltip:
                      '${l10n.get('clearCompletedTitle')} (${completed.length})',
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  icon: Icon(
                    Icons.delete_sweep_outlined,
                    size: 18,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () =>
                      confirmAndClearCompletedTasks(context, ref, completed),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sections =
        widget.sections ??
        TaskBoardData.project(
          widget.allReminders,
          visibleCategory: widget.level - 1,
          isFolded: ref.watch(dynamicUrgencyServiceProvider).isQ4StagnantFolded,
        ).sections[widget.level - 1];
    final active = sections.active;
    final folded = sections.folded;
    final isEmpty = sections.isEmpty;
    final rowCount = sections.rowCount(
      completedExpanded: _completedExpanded,
      foldedExpanded: _isQ4FoldExpanded,
    );
    final hugContent = !widget.showHeader && !isEmpty && rowCount <= 12;
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DragTarget<Reminder>(
      onWillAcceptWithDetails: (details) =>
          details.data.quadrantLevel != widget.level &&
          !_pendingMoves.contains(details.data.id),
      onAcceptWithDetails: (details) => _moveReminder(details.data),
      builder: (context, candidateData, rejectedData) {
        final isHovered = candidateData.isNotEmpty;
        // Theme already animates its color pairs together. Animating only this
        // surface again leaves an old background behind the new foreground.
        final surface = Container(
          key: ValueKey('quadrant-surface-${widget.level}'),
          decoration: BoxDecoration(
            color: isHovered
                ? Color.alphaBlend(
                    widget.bgColor.withValues(alpha: isDark ? 0.22 : 0.12),
                    colors.surfaceContainerLow,
                  )
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isHovered
                  ? widget.bgColor
                  : colors.outlineVariant.withValues(
                      alpha: isDark ? 0.38 : 0.48,
                    ),
              width: isHovered ? 2.0 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.028),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          padding: widget.showHeader
              ? const EdgeInsets.fromLTRB(10, 10, 10, 8)
              : const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: hugContent ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.showHeader) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 4, 8),
                  child: Row(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: widget.bgColor.withValues(
                            alpha: isDark ? 0.18 : 0.10,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: widget.titleIcon,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _getLevelTitle(l10n),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isHovered) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: widget.bgColor.withValues(
                              alpha: isDark ? 0.28 : 0.16,
                            ),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            l10n.get('dropToMoveHere'),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: widget.bgColor,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Semantics(
                        label:
                            '${l10n.get('pending')}: ${active.length + folded.length}',
                        excludeSemantics: true,
                        child: Container(
                          key: ValueKey('quadrant-count-${widget.level}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (active.length + folded.length) > 0
                                ? widget.bgColor.withValues(
                                    alpha: isDark ? 0.22 : 0.12,
                                  )
                                : colors.onSurface.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${active.length + folded.length}',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: AppTheme.tabularFigures,
                                  color: (active.length + folded.length) > 0
                                      ? colors.onSurface
                                      : colors.onSurfaceVariant,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isEmpty)
                  Divider(
                    height: 1,
                    indent: 6,
                    endIndent: 6,
                    color: colors.outlineVariant.withValues(alpha: 0.36),
                  ),
              ],
              if (hugContent)
                Flexible(
                  fit: FlexFit.loose,
                  child: _taskList(l10n, sections, shrinkWrap: true),
                )
              else
                Expanded(
                  child: isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      color: widget.bgColor.withValues(
                                        alpha: isDark ? 0.16 : 0.09,
                                      ),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      _getEmptyStateIcon(),
                                      size: 26,
                                      color: widget.bgColor.withValues(
                                        alpha: isDark ? 0.85 : 0.78,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    l10n.get('emptyQ${widget.level}'),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 12,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : _taskList(l10n, sections),
                ),
            ],
          ),
        );
        return hugContent
            ? Align(alignment: Alignment.topCenter, child: surface)
            : surface;
      },
    );
  }
}
