part of 'task_card.dart';

/// Visual sub-sections for [TaskCard]: metadata badges, media trigger,
/// hover quick actions, interactive checklist, and micro-habits list.
extension _TaskCardSections on _TaskCardState {
  Text _resultText(
    String text, {
    required TextStyle style,
    required int maxLines,
    required TextOverflow overflow,
  }) {
    final terms = widget.searchHit?.terms;
    if (terms == null || terms.isEmpty) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    final colors = Theme.of(context).colorScheme;
    final accent = TextStyle(
      backgroundColor: Color.alphaBlend(
        colors.primary.withValues(
          alpha: colors.brightness == Brightness.dark ? .28 : .18,
        ),
        colors.surfaceContainerLow,
      ),
      color: colors.onSurface,
      fontWeight: FontWeight.w700,
    );
    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    var cursor = 0;
    // Match literal terms in the same case-folded text as the search index.
    // Never apply offsets from a length-changing conversion to source text.
    // Bound span creation to the opening portion of these 2–3 line previews.
    if (lower.length == text.length) {
      final ranges = <(int, int)>[];
      // TaskSearchIndex.termsFor() already deduplicates terms; skip operators.
      for (final term in terms) {
        if (term.isEmpty || TaskSearchIndex.isStructuredOperator(term)) {
          continue;
        }
        for (
          var start = lower.indexOf(term);
          start >= 0 && start < 1024;
          start = lower.indexOf(term, start + term.length)
        ) {
          ranges.add((start, start + term.length));
        }
      }
      ranges.sort((a, b) {
        final cmp = a.$1.compareTo(b.$1);
        return cmp != 0 ? cmp : b.$2.compareTo(a.$2);
      });
      final merged = <(int, int)>[];
      for (final range in ranges) {
        if (merged.isEmpty || range.$1 > merged.last.$2) {
          merged.add(range);
        } else if (range.$2 > merged.last.$2) {
          merged[merged.length - 1] = (merged.last.$1, range.$2);
        }
      }
      for (final (start, end) in merged) {
        if (start > cursor) {
          spans.add(TextSpan(text: text.substring(cursor, start)));
        }
        spans.add(TextSpan(text: text.substring(start, end), style: accent));
        cursor = end;
      }
    }
    if (cursor < text.length) spans.add(TextSpan(text: text.substring(cursor)));
    return Text.rich(
      TextSpan(children: spans),
      semanticsLabel: text,
      style: style,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  Widget _matchHint(
    Set<TaskSearchField> fields,
    AppLocalizations l10n,
    ColorScheme colors,
  ) {
    final labels = fields.map(
      (field) => l10n.get(switch (field) {
        TaskSearchField.project => 'taskProject',
        TaskSearchField.tag => 'taskTags',
        TaskSearchField.checklist => 'taskChecklist',
        TaskSearchField.subtask => 'taskMicroHabits',
        TaskSearchField.source => 'sourceText',
        TaskSearchField.title => 'taskTitleLabel',
        TaskSearchField.summary => 'captureProposalSummary',
      }),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12.5, top: 4),
      child: Row(
        key: ValueKey('search-match-${widget.task.id}'),
        children: [
          Icon(Icons.manage_search_rounded, size: 17, color: colors.primary),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              l10n
                  .get('searchMatchedIn')
                  .replaceAll('{fields}', labels.join(' · ')),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge(
    String label,
    IconData icon,
    Color color, {
    Key? key,
    bool tabular = false,
    VoidCallback? onTap,
    String? tooltip,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final body = Container(
      key: onTap == null ? key : null,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.085),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: color,
                fontFeatures: tabular ? AppTheme.tabularFigures : null,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return body;
    return Semantics(
      button: true,
      label: tooltip ?? label,
      child: Tooltip(
        message: tooltip ?? label,
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: body,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMetadataBadges({
    required AppLocalizations l10n,
    required ColorScheme colors,
    required Reminder task,
    required DateTime now,
    required bool isOverdue,
    required bool isDueSoon,
    required bool sharedTime,
  }) {
    final details = task.details;
    final reminderTimeColor = isOverdue
        ? colors.error
        : isDueSoon
        ? colors.primary
        : colors.onSurfaceVariant;
    final eventTimeColor =
        !task.isCompleted &&
            task.eventTime != null &&
            task.eventTime!.isBefore(now)
        ? colors.error
        : (sharedTime && isDueSoon)
        ? colors.primary
        : colors.onSurfaceVariant;
    return <Widget>[
      if (details.project.isNotEmpty)
        _badge(
          details.project,
          Icons.folder_outlined,
          widget.onProjectTap != null
              ? colors.primary
              : colors.onSurfaceVariant,
          onTap: widget.onProjectTap == null
              ? null
              : () => widget.onProjectTap!(details.project),
          tooltip: widget.onProjectTap == null
              ? null
              : l10n
                    .get('filterByProjectHint')
                    .replaceAll('{project}', details.project),
        ),
      for (final tag in details.tags.take(3))
        _badge(
          tag,
          Icons.tag,
          widget.onTagTap != null ? colors.primary : colors.onSurfaceVariant,
          onTap: widget.onTagTap == null ? null : () => widget.onTagTap!(tag),
          tooltip: widget.onTagTap == null
              ? null
              : l10n.get('filterByTagHint').replaceAll('{tag}', tag),
        ),
      if (details.tags.length > 3)
        _badge(
          '+${details.tags.length - 3}',
          Icons.tag,
          colors.onSurfaceVariant,
        ),
      if (task.isPinned && !task.isCompleted)
        _badge(
          l10n.get('todayPinned'),
          Icons.push_pin_outlined,
          colors.primary,
        ),
      if (task.isCompleted && details.completedAt != null)
        _badge(
          '${l10n.get('completedAtShort')}: ${formatLocalDateTime(details.completedAt!)}',
          Icons.task_alt_rounded,
          colors.onSurfaceVariant,
          tabular: true,
        ),
      if (task.eventTime != null)
        _badge(
          '${l10n.get(sharedTime ? 'taskTimeAndReminder' : 'eventTimeShort')}: ${formatLocalDateTime(task.eventTime!)}',
          Icons.event_outlined,
          eventTimeColor,
          tabular: true,
        ),
      if (task.isEmotionFiltered)
        _badge(
          l10n.get('emotionFilteredBadge'),
          Icons.spa_outlined,
          colors.primary,
        ),
      if (task.isDynamicallyPromoted &&
          !task.isCompleted &&
          task.quadrantLevel == 1)
        _badge(
          l10n.get('priorityRaisedBadge'),
          Icons.bolt_outlined,
          colors.error,
        ),
      if (task.triggerTime != null && !sharedTime)
        _badge(
          '${l10n.get('reminderTimeShort')}: ${formatLocalDateTime(task.triggerTime!)}',
          Icons.access_time,
          reminderTimeColor,
          tabular: true,
        ),
      if (task.triggerTime != null &&
          task.timeOrigin == ReminderTimeOrigin.aiSuggested)
        _badge(
          l10n.get('reminderSourceAi'),
          Icons.auto_awesome_outlined,
          colors.primary,
        ),
      if (isOverdue)
        _badge(
          formatReminderOverdueDuration(l10n, task.triggerTime!, now),
          Icons.schedule_rounded,
          colors.error,
          tabular: true,
        ),
      if (isDueSoon && !isOverdue && task.triggerTime != null)
        _badge(
          formatReminderTimeRemaining(l10n, task.triggerTime!, now),
          Icons.hourglass_bottom_rounded,
          colors.primary,
          tabular: true,
        ),
      if (!task.isCompleted &&
          !sharedTime &&
          !isOverdue &&
          task.eventTime != null &&
          task.eventTime!.isBefore(now))
        _badge(
          l10n.get('deadlinePassed'),
          Icons.event_busy_outlined,
          colors.error,
        ),
      if (task.isRecurring || details.data['ordinary_occurrence'] == true)
        _badge(
          task.recurrenceDescription ?? l10n.get('recurrencePeriodic'),
          Icons.autorenew_rounded,
          colors.primary,
        ),
      if ((widget.collapsedSeriesMoreCount ?? 0) > 0)
        _badge(
          l10n
              .get('seriesMoreOccurrences')
              .replaceAll('{count}', '${widget.collapsedSeriesMoreCount}'),
          Icons.layers_outlined,
          colors.tertiary,
          key: ValueKey('task-series-badge-${task.id}'),
          tabular: true,
          onTap: widget.onSeriesTap,
          tooltip: widget.onSeriesTap == null
              ? null
              : l10n.get('seriesBadgeTooltip'),
        ),
      if (task.spacedRepetitionLevel > 0)
        _badge(
          'Lv.${task.spacedRepetitionLevel}',
          Icons.school_outlined,
          colors.primary,
        ),
      if (task.linkedTaskIds.isNotEmpty)
        _badge('${task.linkedTaskIds.length}', Icons.link, colors.primary),
      if (task.contextTrigger?.isNotEmpty ?? false)
        _badge(
          l10n.get('contextTriggerTitle'),
          Icons.near_me_outlined,
          colors.primary,
        ),
    ];
  }

  Widget _buildMediaButton(
    BuildContext context,
    AppLocalizations l10n,
    ColorScheme colors,
    Reminder task,
    List<String> attachmentIds,
  ) {
    if (attachmentIds.isNotEmpty) {
      return _mediaActionButton(
        colors: colors,
        taskId: task.id,
        icon: Icons.attach_file_rounded,
        label: '${l10n.get('taskAttachments')} · ${attachmentIds.length}',
        onPressed: _isBusy ? null : _openDetails,
      );
    }
    final recordId = task.recordId;
    if (recordId == null) return const SizedBox.shrink();
    return Consumer(
      builder: (context, ref, _) {
        final media = ref.watch(
          mediaRecordByIdProvider.select((byId) => byId[recordId]),
        );
        final mediaIcon = switch (media?.type) {
          'audio' => Icons.mic_none,
          'image' => Icons.image_outlined,
          'video' => Icons.videocam_outlined,
          'file' => Icons.description_outlined,
          _ => null,
        };
        if (mediaIcon == null) return const SizedBox.shrink();
        return _mediaActionButton(
          colors: colors,
          taskId: task.id,
          icon: mediaIcon,
          label: l10n.get('playOrPreview'),
          onPressed: _isBusy ? null : widget.onPlayMedia,
        );
      },
    );
  }

  Widget _mediaActionButton({
    required ColorScheme colors,
    required String taskId,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => TextButton(
    key: ValueKey('media-$taskId'),
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: colors.primary,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    ),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );

  Widget _buildHoverActions({
    required AppLocalizations l10n,
    required ColorScheme colors,
    required Reminder task,
    required bool expanded,
  }) {
    // Reserve space only with a pointing device. A hover must never move the
    // row under the pointer or put a destructive action on top of the title.
    final tracker = RendererBinding.instance.mouseTracker;
    return ListenableBuilder(
      listenable: tracker,
      builder: (context, child) =>
          tracker.mouseIsConnected ? child! : const SizedBox.shrink(),
      child: ValueListenableBuilder<bool>(
        valueListenable: _hovered,
        builder: (context, hovered, child) => Visibility(
          visible: hovered && !_isBusy,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: child!,
        ),
        child: Row(
          key: ValueKey('hover-actions-${task.id}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!task.isCompleted && (expanded || !_canQuickPostpone))
              IconButton(
                key: ValueKey('hover-pin-${task.id}'),
                tooltip: l10n.get(task.isPinned ? 'unpinToday' : 'pinToday'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  task.isPinned
                      ? Icons.push_pin_rounded
                      : Icons.push_pin_outlined,
                  size: 18,
                  color: task.isPinned
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                onPressed: () => _onAction('pin'),
              ),
            if (_canQuickPostpone)
              IconButton(
                key: ValueKey('hover-postpone-${task.id}'),
                tooltip: l10n.get('quickPostpone'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  Icons.snooze_outlined,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
                onPressed: _choosePostpone,
              ),
            IconButton(
              key: ValueKey('hover-edit-${task.id}'),
              tooltip: l10n.get('editTask'),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(
                Icons.edit_outlined,
                size: 18,
                color: colors.onSurfaceVariant,
              ),
              onPressed: _openEditor,
            ),
            if (!task.isCompleted && expanded)
              IconButton(
                key: ValueKey('hover-delete-${task.id}'),
                tooltip: l10n.get('deleteTask'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: colors.error,
                ),
                onPressed: _deleteTask,
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildChecklistSection({
    required AppLocalizations l10n,
    required ColorScheme colors,
    required Reminder task,
  }) {
    final details = task.details;
    final checklistDone = details.checklist.where((e) => e.done).length;
    return [
      Semantics(
        expanded: _showChecklist,
        child: TextButton(
          key: ValueKey('checklist-${task.id}'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: colors.primary,
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => _updateState(() => _showChecklist = !_showChecklist),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.checklist_rounded, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n
                          .get('taskChecklistProgress')
                          .replaceAll('{done}', '$checklistDone')
                          .replaceAll('{total}', '${details.checklist.length}'),
                      style: const TextStyle(
                        fontFeatures: AppTheme.tabularFigures,
                      ),
                    ),
                  ),
                  Icon(_showChecklist ? Icons.expand_less : Icons.expand_more),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: checklistDone / details.checklist.length,
                  minHeight: 3,
                  backgroundColor: colors.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ),
      if (_showChecklist)
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in details.checklist)
              Material(
                color: Colors.transparent,
                child: CheckboxListTile(
                  key: ValueKey('checklist-item-${task.id}-${item.id}'),
                  value: item.done,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    item.label,
                    style: item.done
                        ? TextStyle(
                            decoration: TextDecoration.lineThrough,
                            color: colors.onSurfaceVariant,
                          )
                        : null,
                  ),
                  onChanged: _isBusy || details.kind != 'task'
                      ? null
                      : (value) {
                          HapticFeedback.selectionClick();
                          _setChecklistItem(item.id, value ?? false);
                        },
                ),
              ),
          ],
        ),
    ];
  }

  List<Widget> _buildSubtasksSection({
    required AppLocalizations l10n,
    required ColorScheme colors,
    required Reminder task,
    required List<String> subTasks,
  }) {
    return [
      const SizedBox(height: 6),
      Semantics(
        expanded: _showSubtasks,
        child: TextButton(
          key: ValueKey('subtasks-${task.id}'),
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: colors.primary,
            alignment: Alignment.centerLeft,
          ),
          onPressed: () => _updateState(() => _showSubtasks = !_showSubtasks),
          child: Row(
            children: [
              const Icon(Icons.checklist_rounded, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${l10n.get('taskMicroHabits')} (${subTasks.length})',
                ),
              ),
              Tooltip(
                message: l10n.get(
                  _showSubtasks ? 'collapseSubtasks' : 'expandSubtasks',
                ),
                child: Icon(
                  _showSubtasks ? Icons.expand_less : Icons.expand_more,
                ),
              ),
            ],
          ),
        ),
      ),
      if (_showSubtasks)
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final subTask in subTasks)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 8, 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: TextStyle(color: colors.primary)),
                    Expanded(
                      child: Text(
                        subTask,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
    ];
  }
}
