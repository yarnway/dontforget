part of 'task_detail_screen.dart';

/// Visual form card sections for [TaskEditScreen], separated from editor state
/// and persistence/save actions for maintainability.
extension _TaskDetailSections on _TaskEditScreenState {
  Widget _sectionCard(
    ColorScheme colors,
    Widget child, {
    EdgeInsetsGeometry? padding,
  }) => Material(
    color: colors.surfaceContainerLow,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(
        color: colors.outlineVariant.withValues(alpha: 0.65),
        width: 1,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: child,
    ),
  );

  List<Widget> _buildStatusBannerSection(
    AppLocalizations l10n,
    ColorScheme colors,
    Color catColor,
  ) => [
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: catColor.withValues(alpha: 0.35), width: 1),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 6,
        children: [
          Icon(_getCategoryIcon(_selectedQuadrant), color: catColor, size: 20),
          const SizedBox(width: 8),
          Text(
            _getCategoryName(l10n, _selectedQuadrant),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: catColor,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _isCompleted
                  ? colors.primary.withValues(alpha: 0.12)
                  : colors.secondary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _isCompleted
                    ? colors.primary.withValues(alpha: 0.4)
                    : colors.secondary.withValues(alpha: 0.4),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isCompleted ? colors.primary : colors.secondary,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  _isCompleted
                      ? l10n.get('statusCompleted')
                      : l10n.get('statusPending'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: _isCompleted ? colors.primary : colors.secondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    LiveReminderButton(
      taskId: widget.task.id,
      hasUnsavedChanges: _reportedDirty,
    ),
    if (!_isCompleted && _selectedQuadrant == 1 && _isDynamicallyPromoted) ...[
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colors.error.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.error.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(Icons.bolt, color: colors.error, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.get('dynamicPromotedAlertTitle'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colors.error,
                    ),
                  ),
                  Text(
                    l10n.get('dynamicPromotedAlertDesc'),
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () {
                _updateState(() {
                  _selectedQuadrant = _originalQuadrant;
                  _isDynamicallyPromoted = false;
                });
              },
              child: Text(
                l10n.get('revertToQ2'),
                style: TextStyle(fontSize: 12, color: colors.error),
              ),
            ),
          ],
        ),
      ),
    ],
  ];

  List<Widget> _buildTitleAndNotesSection(
    AppLocalizations l10n,
    ThemeData theme,
    ColorScheme colors,
  ) {
    final primaryColor = colors.primary;
    return [
      _sectionCard(
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.get('taskTitleLabel'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const ValueKey('detail-title'),
              contextMenuBuilder: buildEditableTextMenu,
              controller: _titleController,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _isCompleted
                    ? colors.onSurfaceVariant
                    : theme.textTheme.bodyLarge?.color,
                decoration: _isCompleted ? TextDecoration.lineThrough : null,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                errorText: _showTitleError
                    ? l10n.get('taskTitleRequired')
                    : null,
                labelText: l10n.get('taskTitleLabel'),
                floatingLabelBehavior: FloatingLabelBehavior.never,
              ),
              maxLines: 2,
              minLines: 1,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _sectionCard(
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Icon(Icons.notes_rounded, size: 16, color: primaryColor),
                const SizedBox(width: 6),
                Text(
                  l10n.get('taskDetailsSupplement'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_vocabularyNotes && !_editingVocabulary)
              VocabularyDeck(content: _summaryController.text)
            else
              TextField(
                key: const ValueKey('detail-summary'),
                contextMenuBuilder: buildEditableTextMenu,
                controller: _summaryController,
                style: const TextStyle(fontSize: 13, height: 1.45),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  contentPadding: EdgeInsets.zero,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  labelText: l10n.get('taskDetailsSupplement'),
                  floatingLabelBehavior: FloatingLabelBehavior.never,
                  hintText: l10n.get('supplementHint'),
                  hintStyle: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.72),
                  ),
                ),
                maxLines: 6,
                minLines: 3,
              ),
            if (_vocabularyNotes) ...[
              if (_editingVocabulary)
                Text(
                  l10n.get('vocabEditHint'),
                  style: theme.textTheme.bodySmall,
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('detail-edit-vocabulary'),
                  onPressed: _isMutating
                      ? null
                      : () => _updateState(
                          () => _editingVocabulary = !_editingVocabulary,
                        ),
                  icon: Icon(
                    _editingVocabulary
                        ? Icons.style_outlined
                        : Icons.edit_outlined,
                  ),
                  label: Text(
                    l10n.get(_editingVocabulary ? 'vocabPreview' : 'vocabEdit'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (widget.task.details.kind == 'task') ...[
        _sectionCard(
          colors,
          TaskMetadataEditor(
            details: _detailsDraft,
            enabled: !_isMutating,
            suggestedTags: _suggestedTags,
            suggestedProjects: _suggestedProjects,
            onChanged: (details) =>
                _updateState(() => _detailsDraft = details),
            onValidityChanged: (valid) {
              _metadataValid = valid;
              _draftChanged();
            },
          ),
        ),
        const SizedBox(height: 14),
      ] else if (widget.task.details.project.isNotEmpty ||
          widget.task.details.tags.isNotEmpty ||
          widget.task.details.checklist.isNotEmpty) ...[
        _sectionCard(
          colors,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.task.details.project.isNotEmpty)
                Text(
                  '${l10n.get('taskProject')}: ${widget.task.details.project}',
                ),
              if (widget.task.details.tags.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in widget.task.details.tags)
                      Chip(label: Text(tag)),
                  ],
                ),
              ],
              if (widget.task.details.checklist.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  l10n
                      .get('taskChecklistProgress')
                      .replaceAll(
                        '{done}',
                        '${widget.task.details.checklist.where((e) => e.done).length}',
                      )
                      .replaceAll(
                        '{total}',
                        '${widget.task.details.checklist.length}',
                      ),
                ),
                Text(
                  l10n.get('taskChecklistReadOnly'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
      if (widget.task.subTasksView.isNotEmpty) ...[
        _sectionCard(
          colors,
          ExpansionTile(
            key: const ValueKey('detail-micro-habits'),
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            title: Text(l10n.get('taskMicroHabits')),
            children: [
              for (final habit in widget.task.subTasksView)
                ListTile(contentPadding: EdgeInsets.zero, title: Text(habit)),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        ),
        const SizedBox(height: 14),
      ],
      if (widget.task.sourceText != null) ...[
        _sectionCard(
          colors,
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            title: Text(l10n.get('sourceText')),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SelectableText(widget.task.sourceText!),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        ),
        const SizedBox(height: 14),
      ],
    ];
  }

  List<Widget> _buildScheduleSection(
    AppLocalizations l10n,
    ColorScheme colors,
  ) {
    final primaryColor = colors.primary;
    return [
      _sectionCard(
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              key: const ValueKey('event-time-editor'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.event_outlined, color: primaryColor),
              title: Text(l10n.get('eventTimeShort')),
              subtitle: Text(
                _eventTime == null
                    ? l10n.get('notSet')
                    : formatLocalDateTime(_eventTime!),
              ),
              onTap: _isMutating ? null : () => _pickDateTime(event: true),
              trailing: _eventTime == null
                  ? null
                  : IconButton(
                      tooltip: l10n.get('clear'),
                      icon: const Icon(Icons.clear),
                      onPressed: _isMutating
                          ? null
                          : () => _updateState(() => _setEventTime(null)),
                    ),
            ),
            if (_canChooseAdvanceReminder && _eventTime != null) ...[
              const SizedBox(height: 4),
              _buildAdvanceReminderChoices(_eventTime!, l10n),
            ],
            if (widget.task.usableSuggestedTriggerTime != null)
              TextButton(
                onPressed:
                    _isMutating ||
                        !widget.task.usableSuggestedTriggerTime!.isAfter(
                          DateTime.now(),
                        )
                    ? null
                    : () => _updateState(
                        () => _setAlarmTime(
                          widget.task.usableSuggestedTriggerTime,
                          suggested: true,
                        ),
                      ),
                child: Text(
                  '${l10n.get('adoptSuggestion')}: ${formatLocalDateTime(widget.task.usableSuggestedTriggerTime!)}',
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _sectionCard(
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Icon(Icons.access_time_rounded, size: 16, color: primaryColor),
                const SizedBox(width: 6),
                Text(
                  l10n.get('triggerTimeLabel'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                if (_selectedTime != null) ...[
                  if (!_isCompleted)
                    ForegroundTimeBuilder(
                      boundary: _selectedTime,
                      builder: (context, now) => Text(
                        '${l10n.get('timeRemaining')}: ${formatReminderTimeRemaining(l10n, _selectedTime!, now)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: !_selectedTime!.isAfter(now)
                              ? colors.error
                              : primaryColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    tooltip: l10n.get('clearTime'),
                    onPressed: () => _updateState(() => _setAlarmTime(null)),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: _pickDateTime,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.65),
                    ),
                  ),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Icon(
                        Icons.calendar_month_outlined,
                        size: 18,
                        color: primaryColor,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _selectedTime != null
                            ? formatLocalDateTime(_selectedTime!)
                            : l10n.get('notSet'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: _selectedTime != null
                              ? FontWeight.w600
                              : FontWeight.normal,
                          color: _selectedTime != null
                              ? Theme.of(context).textTheme.bodyMedium?.color
                              : colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        l10n.get('tapToChange'),
                        style: TextStyle(fontSize: 12, color: primaryColor),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_selectedTime != null) ...[
              Text(
                l10n.get(
                  _acceptedSuggestion
                      ? 'reminderSourceAi'
                      : _selectedTime != _statusReference.triggerTime
                      ? 'reminderSourceManual'
                      : switch (_statusReference.timeOrigin) {
                          ReminderTimeOrigin.aiSuggested => 'reminderSourceAi',
                          ReminderTimeOrigin.manual => 'reminderSourceManual',
                          ReminderTimeOrigin.unknown => 'reminderSourceUnknown',
                        },
                ),
                key: const ValueKey('reminder-time-origin'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
            ],
            _reminderStatus(l10n),
            if (_selectedTime != null && !_isCompleted)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: NotificationPermissionPromptBanner(
                  compact: true,
                  dismissible: false,
                  showDeliveryTips: true,
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.flash_on, size: 13),
                  label: Text(
                    l10n.get('in15Min'),
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () =>
                      _applyQuickTime(const Duration(minutes: 15)),
                ),
                ActionChip(
                  avatar: const Icon(Icons.hourglass_top_rounded, size: 13),
                  label: Text(
                    l10n.get('in1Hour'),
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => _applyQuickTime(const Duration(hours: 1)),
                ),
                ActionChip(
                  avatar: const Icon(Icons.nightlight_round, size: 13),
                  label: Text(
                    l10n.get('tonight20'),
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => _applyFixedHour(20),
                ),
                ActionChip(
                  avatar: const Icon(Icons.wb_sunny_rounded, size: 13),
                  label: Text(
                    l10n.get('tomorrow9'),
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => _applyFixedHour(9, tomorrow: true),
                ),
              ],
            ),
          ],
        ),
      ),
    ];
  }

  Widget _buildQuadrantAndRecurrenceSection(
    AppLocalizations l10n,
    ColorScheme colors,
  ) => _sectionCard(
    colors,
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.get('quadrantLabel'),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final level in [1, 2, 3, 4])
              Semantics(
                inMutuallyExclusiveGroup: true,
                selected: _selectedQuadrant == level,
                child: ChoiceChip(
                  avatar: Icon(
                    _getCategoryIcon(level),
                    size: 18,
                    color: _getCategoryColor(level),
                  ),
                  label: Text(_getCategoryName(l10n, level)),
                  selected: _selectedQuadrant == level,
                  onSelected: (_) =>
                      _updateState(() => _selectedQuadrant = level),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          l10n.get('recurrenceLabel'),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _selectedRecurrenceRule,
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
          ),
          items: [
            DropdownMenuItem(
              value: 'none',
              child: Text(
                l10n.get('repeatNone'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            DropdownMenuItem(
              value: 'daily',
              child: Text(
                l10n.get('repeatDaily'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            DropdownMenuItem(
              value: 'workday',
              child: Text(
                l10n.get('repeatWorkday'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            DropdownMenuItem(
              value: 'weekly',
              child: Text(
                l10n.get('repeatWeekly'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            DropdownMenuItem(
              value: 'monthly',
              child: Text(
                l10n.get('repeatMonthly'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            DropdownMenuItem(
              value: 'yearly',
              child: Text(
                l10n.get('repeatYearly'),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
          onChanged: (val) {
            if (val != null) {
              _updateState(() => _selectedRecurrenceRule = val);
            }
          },
        ),
      ],
    ),
  );

  List<Widget> _buildLinksAndMediaSection(
    AppLocalizations l10n,
    ColorScheme colors,
  ) {
    final primaryColor = colors.primary;
    return [
      _sectionCard(
        colors,
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                Icon(Icons.link, size: 16, color: primaryColor),
                const SizedBox(width: 6),
                Text(
                  l10n.get('bidirectionalLinks'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                TextButton.icon(
                  icon: const Icon(Icons.hub_outlined, size: 14),
                  label: Text(
                    l10n.get('viewInGraph'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => KnowledgeGraphScreen(
                          initialFocusTaskId: widget.task.id,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_linkedTaskIds.isEmpty)
              Text(
                l10n.get('noLinksYet'),
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              )
            else
              Column(
                children: [
                  for (final linkedId in _linkedTaskIds)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Consumer(
                        builder: (context, ref, _) {
                          final target = ref.watch(
                            remindersByIdProvider.select(
                              (byId) => byId[linkedId],
                            ),
                          );
                          return _buildLinkedTaskChip(linkedId, target);
                        },
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_link, size: 16),
              label: Text(
                l10n.get('addLinkedTask'),
                style: const TextStyle(fontSize: 12),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => _showAddLinkDialog(l10n),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _sectionCard(
        colors,
        TaskContextTriggerEditor(
          type: _contextTriggerType,
          profileValue: _contextProfileValue,
          wifiSsidController: _wifiSsidController,
          promptController: _contextPromptController,
          onTypeChanged: (value) =>
              _updateState(() => _contextTriggerType = value),
          onProfileChanged: (value) =>
              _updateState(() => _contextProfileValue = value),
        ),
      ),
      const SizedBox(height: 14),
      TaskAttachmentsPanel(
        task: widget.task,
        enabled: !_isSaving && !_isDeleting,
        onBusyChanged: (busy) {
          if (mounted) _updateState(() => _attachmentBusy = busy);
        },
      ),
      if (widget.task.recordId != null) ...[
        const SizedBox(height: 14),
        _sectionCard(
          colors,
          Row(
            children: [
              Icon(Icons.attach_file_rounded, size: 18, color: primaryColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.get('linkedInputRecord'),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (widget.onPlayMedia != null)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: Text(
                    l10n.get('playOrPreview'),
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: widget.onPlayMedia,
                ),
            ],
          ),
        ),
      ],
    ];
  }
}
