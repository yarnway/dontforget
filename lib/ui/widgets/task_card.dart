import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../data/database_helper.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/planning_strings.dart';
import '../../models/reminder.dart';
import '../../models/task_details.dart';
import '../../providers/home_controller.dart';
import '../../providers/providers.dart';
import '../../services/recovery/runtime_gate.dart';
import '../../services/task_search_index.dart';
import '../formatters/local_date_time.dart';
import '../screens/notification_repair_screen.dart';
import '../screens/task_detail_screen.dart';
import '../theme/app_theme.dart';
import 'capture_preview_dialog.dart';
import 'inline_feedback.dart';
import 'task_category_picker_dialog.dart';
import 'task_postpone_dialog.dart';
import 'task_snooze_picker.dart';

part 'task_card_actions.dart';
part 'task_card_sections.dart';

class TaskCard extends ConsumerStatefulWidget {
  final Reminder task;
  final VoidCallback onPlayMedia;
  final DateTime? referenceNow;
  final TaskSearchHit? searchHit;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelected;
  final bool embeddedInGroup;
  final bool showBottomDivider;
  final ValueChanged<String>? onTagTap;
  final ValueChanged<String>? onProjectTap;
  final int? collapsedSeriesMoreCount;
  final VoidCallback? onSeriesTap;

  const TaskCard({
    super.key,
    required this.task,
    required this.onPlayMedia,
    this.referenceNow,
    this.searchHit,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelected,
    this.embeddedInGroup = false,
    this.showBottomDivider = false,
    this.onTagTap,
    this.onProjectTap,
    this.collapsedSeriesMoreCount,
    this.onSeriesTap,
  });

  @override
  ConsumerState<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends ConsumerState<TaskCard> {
  static final _whitespace = RegExp(r'\s+');
  bool _isDecomposing = false;
  bool _isUpdating = false;
  bool _isDeleting = false;
  bool _showSubtasks = false;
  bool _showChecklist = false;
  final _hovered = ValueNotifier<bool>(false);
  DataGeneration? _checklistGeneration;
  RuntimeRecoveryToken? _checklistToken;

  @override
  void initState() {
    super.initState();
    try {
      _checklistGeneration = ref
          .read(databaseHelperProvider)
          .captureGeneration();
      _checklistToken = ref.read(runtimeRecoveryGateProvider).capture();
    } catch (_) {
      // A card opened during recovery remains readable until it is remounted.
    }
  }

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  bool get _isBusy => _isUpdating || _isDeleting;

  void _updateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final task = widget.task;
    if (!task.isVisible) return const SizedBox.shrink();
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final subTasks = task.subTasksView;
    final extraFields = widget.searchHit?.extraFields;
    final details = task.details;
    final summary = task.taskSummary?.trim();
    final now = widget.referenceNow ?? DateTime.now();
    final isOverdue =
        !task.isCompleted &&
        task.triggerTime != null &&
        task.triggerTime!.isBefore(now);
    final isDueSoon =
        !task.isCompleted &&
        !isOverdue &&
        task.triggerTime != null &&
        task.triggerTime!.difference(now) <= const Duration(hours: 24);
    final trimmedTitle = task.taskTitle.trim();
    final showSummary =
        summary != null &&
        summary.isNotEmpty &&
        summary != trimmedTitle &&
        summary.replaceAll(_whitespace, ' ') !=
            trimmedTitle.replaceAll(_whitespace, ' ');
    final sharedTime =
        task.eventTime != null &&
        task.triggerTime != null &&
        task.eventTime!.isAtSameMomentAs(task.triggerTime!);
    final priorityColor = AppTheme.quadrantColor(
      brightness,
      task.quadrantLevel,
    );
    final metadata = _buildMetadataBadges(
      l10n: l10n,
      colors: colors,
      task: task,
      now: now,
      isOverdue: isOverdue,
      isDueSoon: isDueSoon,
      sharedTime: sharedTime,
    );

    final baseSurfaceColor = task.isCompleted
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerLow;
    final cardSurfaceColor = widget.selectionMode && widget.selected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: isDark ? 0.14 : 0.07),
            baseSurfaceColor,
          )
        : baseSurfaceColor;
    final embeddedRadius = BorderRadius.circular(10);
    final cardRadius = widget.embeddedInGroup
        ? embeddedRadius
        : BorderRadius.circular(16);

    return RepaintBoundary(
      child: Dismissible(
      key: ValueKey(task.id),
      direction: _isBusy || widget.selectionMode
          ? DismissDirection.none
          : DismissDirection.endToStart,
      background: Container(
        margin: widget.embeddedInGroup
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: cardRadius,
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      // The provider removes a successfully deleted row. A failed write leaves it usable.
      confirmDismiss: (_) async {
        await _deleteTask();
        return false;
      },
      // Animate the inherited theme once. A second background-only animation
      // can leave a white card behind already-light dark-theme text.
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered.value) _hovered.value = true;
        },
        onExit: (_) {
          if (_hovered.value) _hovered.value = false;
        },
        child: ValueListenableBuilder<bool>(
          valueListenable: _hovered,
          builder: (context, hovered, cardContent) => Container(
            key: ValueKey('task-surface-${task.id}'),
            margin: widget.embeddedInGroup
                ? EdgeInsets.zero
                : const EdgeInsets.only(bottom: 8),
            decoration: widget.embeddedInGroup
                ? BoxDecoration(
                    color: widget.selectionMode && widget.selected
                        ? colors.primary.withValues(alpha: isDark ? 0.14 : 0.08)
                        : hovered
                        ? colors.onSurface.withValues(
                            alpha: isDark ? 0.055 : 0.035,
                          )
                        : Colors.transparent,
                    borderRadius:
                        hovered || (widget.selectionMode && widget.selected)
                        ? embeddedRadius
                        : null,
                    border: widget.showBottomDivider && !hovered
                        ? Border(
                            bottom: BorderSide(
                              color: colors.outlineVariant.withValues(
                                alpha: 0.38,
                              ),
                              width: 0.8,
                            ),
                          )
                        : null,
                  )
                : BoxDecoration(
                    color: cardSurfaceColor,
                    borderRadius: cardRadius,
                    border: Border.all(
                      color: widget.selectionMode && widget.selected
                          ? colors.primary
                          : hovered
                          ? (task.isCompleted
                                ? colors.primary.withValues(alpha: 0.45)
                                : priorityColor.withValues(alpha: 0.5))
                          : isOverdue
                          ? colors.error.withValues(alpha: 0.38)
                          : (!task.isCompleted && task.isPinned)
                          ? colors.primary.withValues(alpha: 0.34)
                          : colors.outlineVariant.withValues(
                              alpha: isDark ? 0.38 : 0.48,
                            ),
                    ),
                    boxShadow: task.isCompleted
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark
                                    ? (hovered ? 0.28 : 0.14)
                                    : (hovered ? 0.075 : 0.028),
                              ),
                              blurRadius: hovered ? 14 : 6,
                              offset: Offset(0, hovered ? 4 : 1.5),
                            ),
                          ],
                  ),
            child: cardContent,
          ),
          child: InkWell(
            borderRadius: cardRadius,
            onTap: widget.selectionMode
                ? () {
                    HapticFeedback.selectionClick();
                    widget.onToggleSelected?.call();
                  }
                : _openDetails,
            onSecondaryTapUp: widget.selectionMode
                ? null
                : (details) => _showContextMenu(details.globalPosition),
            child: Padding(
              padding: widget.embeddedInGroup
                  ? const EdgeInsets.symmetric(horizontal: 10, vertical: 10)
                  : const EdgeInsets.all(12),
              child: LayoutBuilder(
                builder: (context, cardConstraints) {
                  final allowHoverActions =
                      cardConstraints.maxWidth >= 440 && !widget.selectionMode;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (widget.selectionMode)
                            SizedBox(
                              width: 48,
                              height: 48,
                              child: Checkbox(
                                key: ValueKey('select-${task.id}'),
                                semanticLabel:
                                    '${l10n.get('selectTask')}: ${task.taskTitle}',
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                value: widget.selected,
                                onChanged: _isBusy
                                    ? null
                                    : (_) {
                                        HapticFeedback.selectionClick();
                                        widget.onToggleSelected?.call();
                                      },
                              ),
                            ),
                          Expanded(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 3.5,
                                  height: 18,
                                  margin: const EdgeInsets.only(
                                    top: 1.5,
                                    right: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    color: task.isCompleted
                                        ? colors.outlineVariant
                                        : priorityColor,
                                    borderRadius: BorderRadius.circular(999),
                                    boxShadow:
                                        !task.isCompleted &&
                                            task.quadrantLevel == 1 &&
                                            isDark
                                        ? [
                                            BoxShadow(
                                              color: priorityColor.withValues(
                                                alpha: 0.38,
                                              ),
                                              blurRadius: 6,
                                            ),
                                          ]
                                        : null,
                                  ),
                                ),
                                Expanded(
                                  child: _resultText(
                                    task.taskTitle,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                      color: task.isCompleted
                                          ? colors.onSurfaceVariant
                                          : colors.onSurface,
                                      decoration: task.isCompleted
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (allowHoverActions)
                            _buildHoverActions(
                              l10n: l10n,
                              colors: colors,
                              task: task,
                              expanded: cardConstraints.maxWidth >= 560,
                            ),
                          if (!widget.selectionMode) ...[
                            SizedBox(
                              width: 48,
                              height: 48,
                              child: Checkbox(
                                key: ValueKey('complete-${task.id}'),
                                semanticLabel:
                                    '${l10n.get(task.isCompleted ? 'markUndone' : 'markDone')}: ${task.taskTitle}',
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                value: task.isCompleted,
                                onChanged: _isBusy
                                    ? null
                                    : (value) {
                                        HapticFeedback.selectionClick();
                                        if (value != null) {
                                          _setCompleted(value);
                                        }
                                      },
                              ),
                            ),
                            if (task.isCompleted)
                              IconButton(
                                key: ValueKey('delete-${task.id}'),
                                tooltip:
                                    '${l10n.get('deleteTask')}: ${task.taskTitle}',
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: colors.onSurfaceVariant,
                                ),
                                onPressed: _isBusy ? null : _deleteTask,
                              ),
                            PopupMenuButton<String>(
                              key: ValueKey('actions-${task.id}'),
                              tooltip: l10n.get('taskActions'),
                              enabled: !_isBusy,
                              constraints: const BoxConstraints(
                                minWidth: 200,
                                maxWidth: 320,
                              ),
                              color: colors.surfaceContainer,
                              surfaceTintColor: Colors.transparent,
                              icon: Icon(
                                Icons.more_horiz_rounded,
                                size: 20,
                                color: colors.onSurfaceVariant,
                              ),
                              itemBuilder: (_) => _menuItems(l10n),
                              onSelected: _onAction,
                            ),
                          ],
                        ],
                      ),
                      if (showSummary)
                        Padding(
                          padding: const EdgeInsets.only(left: 12.5, top: 2),
                          child: _resultText(
                            task.taskSummary!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                              height: 1.4,
                            ),
                          ),
                        ),
                      if (extraFields != null && extraFields.isNotEmpty)
                        _matchHint(extraFields, l10n, colors),
                      if (metadata.isNotEmpty)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 12.5,
                            top: 8,
                          ),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: metadata,
                          ),
                        ),
                      if (isOverdue && _canQuickPostpone)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: TextButton.icon(
                            key: ValueKey('overdue-postpone-${task.id}'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: colors.error,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            onPressed: _isBusy ? null : _choosePostpone,
                            icon: const Icon(Icons.snooze_outlined, size: 17),
                            label: Text(l10n.get('quickPostpone')),
                          ),
                        ),
                      if (task.usableSuggestedTriggerTime != null &&
                          !task.isCompleted)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          children: [
                            Text(
                              '${l10n.get('suggestedReminder')}: ${formatLocalDateTime(task.usableSuggestedTriggerTime!)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            TextButton(
                              key: ValueKey('adopt-time-${task.id}'),
                              onPressed:
                                  _isBusy ||
                                      !task.usableSuggestedTriggerTime!.isAfter(
                                        now,
                                      )
                                  ? null
                                  : () => _onAction('adopt'),
                              child: Text(l10n.get('adoptSuggestion')),
                            ),
                          ],
                        ),
                      if (task.capturePending && !task.isCompleted)
                        Consumer(
                          builder: (context, ref, _) {
                            final pendingCount = ref.watch(
                              homeControllerProvider.select(
                                (s) => s.pendingTasksCount,
                              ),
                            );
                            final controller = ref.read(
                              homeControllerProvider.notifier,
                            );
                            final running =
                                controller.isCaptureRunning(task.id) ||
                                (task.recordId != null && pendingCount > 0);
                            return TextButton.icon(
                              key: ValueKey('retry-capture-${task.id}'),
                              onPressed: running
                                  ? null
                                  : () => controller.retryCapture(task),
                              icon: const Icon(
                                Icons.auto_awesome_outlined,
                                size: 16,
                              ),
                              label: Text(
                                l10n.get(
                                  running
                                      ? 'captureOrganizing'
                                      : 'captureContinue',
                                ),
                              ),
                            );
                          },
                        ),
                      if (task.captureProposalJson != null && !task.isCompleted)
                        TextButton.icon(
                          key: ValueKey('preview-capture-${task.id}'),
                          onPressed: _isBusy
                              ? null
                              : () => showDialog<void>(
                                  context: context,
                                  builder: (_) =>
                                      CapturePreviewDialog(task: task),
                                ),
                          icon: const Icon(Icons.preview_outlined, size: 16),
                          label: Text(l10n.get('capturePreview')),
                        ),
                      if (task.recordId != null ||
                          details.attachmentIds.isNotEmpty)
                        _buildMediaButton(
                          context,
                          l10n,
                          colors,
                          task,
                          details.attachmentIds,
                        ),
                      if (details.checklist.isNotEmpty)
                        ..._buildChecklistSection(
                          l10n: l10n,
                          colors: colors,
                          task: task,
                        ),
                      if (subTasks.isNotEmpty)
                        ..._buildSubtasksSection(
                          l10n: l10n,
                          colors: colors,
                          task: task,
                          subTasks: subTasks,
                        ),
                      if (_isDecomposing)
                        LinearProgressIndicator(
                          semanticsLabel: l10n.get('breakdownLoading'),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }
}
