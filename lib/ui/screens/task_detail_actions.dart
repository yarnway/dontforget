part of 'task_detail_screen.dart';

/// Persistence, deletion, time picking, and bidirectional link actions for
/// [TaskEditScreen].
extension _TaskEditScreenActions on _TaskEditScreenState {
  Future<void> _requestExit() async {
    if (_isMutating || _exitDialogOpen || _allowPop) return;
    if (_captureDraft() == _savedDraft) {
      _finishPop();
      return;
    }
    _exitDialogOpen = true;
    final l10n = AppLocalizations.of(context);
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.get('unsavedChangesTitle')),
        content: Text(l10n.get('unsavedChangesMessage')),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, 'keep'),
            child: Text(l10n.get('keepEditing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(l10n.get('discardChanges')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: Text(l10n.get('saveAndLeave')),
          ),
        ],
      ),
    );
    _exitDialogOpen = false;
    if (!mounted) return;
    if (choice == 'discard') _finishPop();
    if (choice == 'save') await _save();
  }

  String? _contextFormValue() {
    final prompt = _contextPromptController.text.trim();
    if (_contextTriggerType == 'wifi' &&
        _wifiSsidController.text.trim().isNotEmpty) {
      return ContextTriggerRule(
        type: 'wifi',
        value: _wifiSsidController.text.trim(),
        prompt: prompt.isEmpty ? null : prompt,
      ).toJsonString();
    }
    if (_contextTriggerType == 'profile') {
      return ContextTriggerRule(
        type: 'profile',
        value: _contextProfileValue,
        prompt: prompt.isEmpty ? null : prompt,
      ).toJsonString();
    }
    return null;
  }

  Future<void> _save() async {
    if (_isMutating) return;
    final submittedDraft = _captureDraft();
    if (submittedDraft == _savedDraft && !_nativeSavePending) {
      _finishPop();
      return;
    }
    final submittedDetails = _detailsDraft;
    final l10n = AppLocalizations.of(context);
    final title = _titleController.text.trim();
    if (title.isEmpty || !_metadataValid) {
      if (title.isEmpty && !_showTitleError && mounted) {
        _updateState(() => _showTitleError = true);
      }
      InlineFeedback.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text(
            l10n.get(
              title.isEmpty ? 'taskTitleRequired' : 'taskChecklistInvalid',
            ),
          ),
        ),
        tone: FeedbackTone.warning,
      );
      return;
    }

    String? recurrenceDesc;
    switch (_selectedRecurrenceRule) {
      case 'daily':
        recurrenceDesc = l10n.get('repeatDaily');
        break;
      case 'workday':
        recurrenceDesc = l10n.get('repeatWorkday');
        break;
      case 'weekly':
        recurrenceDesc = l10n.get('repeatWeekly');
        break;
      case 'monthly':
        recurrenceDesc = l10n.get('repeatMonthly');
        break;
      case 'yearly':
        recurrenceDesc = l10n.get('repeatYearly');
        break;
      default:
        recurrenceDesc = null;
    }

    final summary = _summaryController.text.trim();

    final baseline = widget.task;
    final leadChanged = submittedDraft.reminderLead != _savedDraft.reminderLead;
    final alarmChanged = submittedDraft.time != _savedDraft.time;
    final eventChanged = submittedDraft.eventTime != _savedDraft.eventTime;
    final updateTimeOrigin = alarmChanged || _acceptedSuggestion || leadChanged;
    final current = ref.read(remindersByIdProvider)[baseline.id];
    if (current == null ||
        ((leadChanged ||
                (submittedDraft.reminderLead != null && eventChanged)) &&
            (current.eventTime != _statusReference.eventTime ||
                current.occurrenceIdentity !=
                    _statusReference.occurrenceIdentity))) {
      InlineFeedback.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.get('reminderUpdateFailed'))));
      return;
    }
    final initialRule = baseline.isRecurring
        ? baseline.recurrenceRule ?? 'none'
        : 'none';
    final recurrenceChanged = _selectedRecurrenceRule != initialRule;
    final newContextTrigger = _contextFormValue();
    final removedLinks = baseline.linkedTaskIds
        .where((id) => !_linkedTaskIds.contains(id))
        .toSet();
    final addedLinks = _linkedTaskIds.where(
      (id) => !baseline.linkedTaskIds.contains(id),
    );
    final mergedLinks = <String>{
      ...current.linkedTaskIds.where((id) => !removedLinks.contains(id)),
      ...addedLinks,
    }.toList();
    // An editor can stay open while AI, synchronization or urgency promotion changes
    // the same task. Apply only fields changed from the form's opening baseline.
    final updatedTask = current.copyWith(
      taskTitle: _titleController.text != baseline.taskTitle
          ? title
          : current.taskTitle,
      taskSummary: _summaryController.text != (baseline.taskSummary ?? '')
          ? (summary.isEmpty ? null : summary)
          : current.taskSummary,
      quadrantLevel: _selectedQuadrant != baseline.quadrantLevel
          ? _selectedQuadrant
          : current.quadrantLevel,
      originalQuadrantLevel:
          _originalQuadrant != baseline.originalQuadrantLevel
          ? _originalQuadrant
          : current.originalQuadrantLevel,
      isDynamicallyPromoted:
          _isDynamicallyPromoted != baseline.isDynamicallyPromoted
          ? _isDynamicallyPromoted
          : current.isDynamicallyPromoted,
      triggerTime: alarmChanged ? _selectedTime : current.triggerTime,
      timeOrigin: updateTimeOrigin
          ? (_selectedTime == null
                ? ReminderTimeOrigin.unknown
                : _acceptedSuggestion
                ? ReminderTimeOrigin.aiSuggested
                : ReminderTimeOrigin.manual)
          : current.timeOrigin,
      eventTime: eventChanged ? _eventTime : current.eventTime,
      suggestedTriggerTime: updateTimeOrigin
          ? null
          : current.suggestedTriggerTime,
      isCompleted: _isCompleted != baseline.isCompleted
          ? _isCompleted
          : current.isCompleted,
      isRecurring: recurrenceChanged
          ? _selectedRecurrenceRule != 'none'
          : current.isRecurring,
      recurrenceRule: recurrenceChanged
          ? _selectedRecurrenceRule
          : current.recurrenceRule,
      recurrenceDescription: recurrenceChanged
          ? recurrenceDesc
          : current.recurrenceDescription,
      linkedTaskIds: mergedLinks,
      contextTrigger: newContextTrigger != _initialContextFormValue
          ? newContextTrigger
          : current.contextTrigger,
    );

    final notifier = ref.read(remindersProvider.notifier);
    final feedback = InlineFeedback.of(context);
    _updateState(() => _isSaving = true);
    try {
      final database = ref.read(databaseHelperProvider);
      final generation = _editorGeneration;
      if (generation == null) throw StateError('Editor unavailable');
      final gate = ref.read(runtimeRecoveryGateProvider);
      gate.check(_editorToken);
      final metadataChanged =
          _metadataIdentity(submittedDetails) != _savedMetadata;
      final result = await database.runOperation(generation, () async {
        gate.check(_editorToken);
        var saveBaseline = current;
        var saveTask = updatedTask;
        var metadataSyncFailed = false;
        if (metadataChanged) {
          // Reject a concurrent metadata edit before changing any field. Merge
          // only these three fields so routine/history data is never copied.
          if (current.details.kind != 'task' ||
              _metadataIdentity(current.details) != _savedMetadata) {
            throw const StaleReminderOccurrenceException();
          }
          final metadataResult = await notifier.editTaskDetails(
            current,
            current.details.patch(_metadataFields(submittedDetails)),
            generation,
          );
          saveBaseline = metadataResult.reminder!;
          metadataSyncFailed = metadataResult.nativeSyncFailed;
          // If a later field write fails, a retry must preserve this successful
          // metadata write instead of treating it as someone else's change.
          _savedMetadata = _metadataIdentity(submittedDetails);
          saveTask = updatedTask.copyWith(
            detailsJson: saveBaseline.detailsJson,
            noticeRevision: saveBaseline.noticeRevision,
          );
        }
        gate.check(_editorToken);
        if (leadChanged || alarmChanged || eventChanged) {
          final details = ScheduledTaskReminder.withLead(
            saveBaseline.details,
            submittedDraft.reminderLead,
          );
          if (!identical(details, saveBaseline.details)) {
            saveTask = saveTask.copyWith(detailsJson: details.encode());
          }
        }
        final saved = await notifier.updateReminder(
          saveTask,
          baseline: saveBaseline,
        );
        return ReminderActionResult(
          saved.disposition,
          reminder: saved.reminder,
          nativeSyncFailed: saved.nativeSyncFailed || metadataSyncFailed,
        );
      });
      database.checkGeneration(generation);
      gate.check(_editorToken);
      if (!mounted) return;
      if (result.reminder case final saved?) {
        _statusReference = saved;
        _statusRead = null;
      }
      _savedDraft = submittedDraft;
      _nativeSavePending = result.nativeSyncFailed;
      _reportedDirty = _captureDraft() != _savedDraft;
      if (result.nativeSyncFailed) {
        feedback.showSnackBar(
          SnackBar(
            content: Text(l10n.get('reminderNativeSyncFailed')),
            action: notificationRepairAction(context),
          ),
          tone: FeedbackTone.warning,
        );
        return;
      }
      feedback.showSnackBar(
        SnackBar(content: Text(l10n.get('changesSaved'))),
        tone: FeedbackTone.success,
        dismissAfter: const Duration(seconds: 5),
      );
      // A focused text input can still receive keyboard/IME updates while the
      // pointer is blocked during the write. Keep any newer draft on screen.
      if (_reportedDirty) return;
      _updateState(() => _isSaving = false);
      _finishPop();
    } catch (_) {
      if (mounted) {
        feedback.showSnackBar(
          SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      if (mounted && _isSaving) _updateState(() => _isSaving = false);
    }
  }

  Future<void> _delete() async {
    if (_isMutating) return;
    final l10n = AppLocalizations.of(context);
    final task = ref.read(remindersByIdProvider)[widget.task.id];
    if (task == null) {
      InlineFeedback.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.get('taskDeleteFailed'))));
      return;
    }
    final notifier = ref.read(remindersProvider.notifier);
    // The feedback host survives this route and owns Undo after the editor closes.
    final feedback = InlineFeedback.of(context);
    _updateState(() => _isDeleting = true);
    try {
      final database = ref.read(databaseHelperProvider);
      final generation = _editorGeneration;
      if (generation == null) throw StateError('Editor unavailable');
      final result = await database.runOperation(
        generation,
        () => notifier.trashTask(task, generation),
      );
      final deleted = result.reminder ?? task;
      database.checkGeneration(generation);
      if (feedback.mounted) {
        feedback.showSnackBar(
          SnackBar(
            content: Text(
              result.nativeSyncFailed
                  ? l10n.get('reminderNativeDeleteFailed')
                  : '${l10n.get('deletedTask')}: ${deleted.taskTitle}',
            ),
            action: SnackBarAction(
              label: l10n.get('undo'),
              onPressed: () async {
                try {
                  final restored = await database.runOperation(
                    generation,
                    () => notifier.restoreTrashedTask(deleted, generation),
                  );
                  if (restored.nativeSyncFailed && feedback.mounted) {
                    feedback.showSnackBar(
                      SnackBar(
                        content: Text(l10n.get('reminderNativeSyncFailed')),
                      ),
                    );
                  }
                } catch (_) {
                  if (feedback.mounted) {
                    feedback.showSnackBar(
                      SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
                      tone: FeedbackTone.error,
                    );
                  }
                }
              },
            ),
          ),
          tone: result.nativeSyncFailed
              ? FeedbackTone.warning
              : FeedbackTone.info,
          dismissAfter: result.nativeSyncFailed
              ? null
              : const Duration(seconds: 5),
        );
      }
      if (mounted) {
        _updateState(() => _isDeleting = false);
        _finishPop();
      }
    } catch (_) {
      if (mounted) {
        feedback.showSnackBar(
          SnackBar(content: Text(l10n.get('taskDeleteFailed'))),
        );
      }
    } finally {
      if (mounted && _isDeleting) _updateState(() => _isDeleting = false);
    }
  }

  Future<void> _pickDateTime({bool event = false}) async {
    if (_pickingDateTime || _isMutating) return;
    _pickingDateTime = true;
    try {
      final initialDate =
          (event ? _eventTime : _selectedTime)?.toLocal() ?? DateTime.now();
      final now = DateTime.now();
      final pickedDate = await showDatePicker(
        context: context,
        initialDate: initialDate,
        firstDate: DateTime(
          initialDate.year < now.year - 1 ? initialDate.year : now.year - 1,
        ),
        lastDate: DateTime(
          initialDate.year > now.year + 5 ? initialDate.year + 1 : now.year + 6,
        ),
      );

      if (pickedDate != null && mounted) {
        final pickedTime = await showTimePicker(
          context: context,
          initialTime: TimeOfDay.fromDateTime(initialDate),
        );

        if (pickedTime != null && mounted) {
          _updateState(() {
            final selected = DateTime(
              pickedDate.year,
              pickedDate.month,
              pickedDate.day,
              pickedTime.hour,
              pickedTime.minute,
            );
            if (event) {
              _setEventTime(selected);
            } else {
              _setAlarmTime(selected);
            }
          });
        }
      }
    } finally {
      _pickingDateTime = false;
    }
  }

  bool get _canChooseAdvanceReminder =>
      ScheduledTaskReminder.canSetLead(widget.task);

  void _setEventTime(DateTime? time) {
    _eventTime = time;
    if (_canChooseAdvanceReminder &&
        (_reminderLead != null || (time != null && _selectedTime == null))) {
      final lead = _reminderLead ?? ScheduledTaskReminder.defaultLeadMinutes;
      final trigger = ScheduledTaskReminder.timeFor(
        time,
        DateTime.now(),
        lead: lead,
      );
      _setAlarmTime(trigger, lead: trigger == null ? null : lead);
    }
  }

  void _setAlarmTime(DateTime? time, {int? lead, bool suggested = false}) {
    _selectedTime = time;
    _reminderLead = lead;
    _acceptedSuggestion = suggested;
  }

  Widget _buildAdvanceReminderChoices(DateTime event, AppLocalizations l10n) {
    return ForegroundTimeBuilder(
      boundary: event,
      builder: (context, now) => Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final minutes in ScheduledTaskReminder.leadMinutes)
            ChoiceChip(
              label: Text(
                l10n
                    .get('reminderBeforeEventMinutes')
                    .replaceAll('{minutes}', '$minutes'),
              ),
              selected: _reminderLead == minutes,
              onSelected:
                  _isMutating ||
                      !event.subtract(Duration(minutes: minutes)).isAfter(now)
                  ? null
                  : (_) {
                      final time = event.subtract(Duration(minutes: minutes));
                      if (!time.isAfter(DateTime.now())) return;
                      _updateState(() => _setAlarmTime(time, lead: minutes));
                    },
            ),
        ],
      ),
    );
  }

  void _applyQuickTime(Duration offset) {
    _updateState(() => _setAlarmTime(DateTime.now().add(offset)));
  }

  void _applyFixedHour(int hour, {bool tomorrow = false}) {
    final now = DateTime.now();
    final target = nextReminderClockTime(now, hour, tomorrow: tomorrow);
    _updateState(() => _setAlarmTime(target));
  }

  Color _getCategoryColor(int level) =>
      AppTheme.quadrantColor(Theme.of(context).brightness, level);

  IconData _getCategoryIcon(int level) => AppTheme.quadrantIcon(level);

  String _getCategoryName(AppLocalizations l10n, int level) {
    switch (level) {
      case 1:
        return l10n.get('cat1');
      case 2:
        return l10n.get('cat2');
      case 3:
        return l10n.get('cat3');
      case 4:
      default:
        return l10n.get('cat4');
    }
  }

  Future<void> _changeLink(String otherId, {required bool remove}) async {
    if (_isMutating) return;
    final l10n = AppLocalizations.of(context);
    _updateState(() => _isSaving = true);
    try {
      final database = ref.read(databaseHelperProvider);
      final generation = _editorGeneration;
      if (generation == null) throw StateError('Editor unavailable');
      final notifier = ref.read(remindersProvider.notifier);
      await database.runOperation(generation, () async {
        if (remove) {
          await notifier.unlinkTwoTasks(widget.task.id, otherId);
        } else {
          await notifier.linkTwoTasks(widget.task.id, otherId);
        }
      });
      database.checkGeneration(generation);
      if (!mounted) return;
      _updateState(() {
        if (remove) {
          _linkedTaskIds.remove(otherId);
        } else if (!_linkedTaskIds.contains(otherId)) {
          _linkedTaskIds.add(otherId);
        }
      });
    } catch (_) {
      if (mounted) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('reminderUpdateFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      if (mounted) _updateState(() => _isSaving = false);
    }
  }

  Widget _buildLinkedTaskChip(String linkedId, Reminder? target) {
    return LinkedTaskTile(
      key: ValueKey('linked-task-$linkedId'),
      task: target,
      categoryColor: _getCategoryColor(target?.quadrantLevel ?? 4),
      onOpen: _isMutating || target == null
          ? null
          : () {
              final playMedia = ref
                  .read(workspaceToolsCommandProvider)
                  .playMedia;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TaskDetailScreen(
                    task: target,
                    onPlayMedia: target.recordId == null || playMedia == null
                        ? null
                        : () => playMedia(target.recordId!),
                  ),
                ),
              );
            },
      onUnlink: _isMutating ? null : () => _changeLink(linkedId, remove: true),
    );
  }

  Future<void> _showAddLinkDialog(AppLocalizations l10n) async {
    if (_openingLinkDialog || _isMutating) return;
    _openingLinkDialog = true;
    try {
      final allReminders = ref.read(remindersProvider);
      final available = allReminders
          .where(
            (r) =>
                r.isWorkspaceItem &&
                r.id != widget.task.id &&
                !_linkedTaskIds.contains(r.id),
          )
          .toList();
      final selectedId = await showTaskLinkPickerDialog(
        context,
        available: available,
      );
      if (selectedId != null && mounted) {
        await _changeLink(selectedId, remove: false);
      }
    } finally {
      _openingLinkDialog = false;
    }
  }
}
