part of 'task_card.dart';

/// User interactions, context menus, and persistence actions for [TaskCard].
extension _TaskCardActions on _TaskCardState {
  void _showMessage(
    String message, {
    FeedbackTone tone = FeedbackTone.info,
    Duration? dismissAfter,
  }) {
    if (!mounted) return;
    final isNativeSyncFailure =
        message == AppLocalizations.of(context).get('reminderNativeSyncFailed');
    final effectiveTone = isNativeSyncFailure ? FeedbackTone.warning : tone;
    final effectiveDismiss =
        isNativeSyncFailure ||
            effectiveTone == FeedbackTone.warning ||
            effectiveTone == FeedbackTone.error
        ? null
        : (dismissAfter ?? const Duration(seconds: 5));
    InlineFeedback.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: isNativeSyncFailure ? notificationRepairAction(context) : null,
      ),
      tone: effectiveTone,
      dismissAfter: effectiveDismiss,
    );
  }

  Future<void> _decomposeToMicroHabits() async {
    if (_isDecomposing || _isBusy) return;
    _updateState(() => _isDecomposing = true);
    final l10n = AppLocalizations.of(context);
    try {
      final database = ref.read(databaseHelperProvider);
      final generation = database.captureGeneration();
      final settings = ref.read(settingsProvider);
      final habits = await ref
          .read(llmServiceProvider)
          .decomposeTaskToMicroHabits(
            widget.task,
            settings,
            language: settings.language,
          );
      if (!mounted) return;
      database.checkGeneration(generation);
      // Preserve edits made while the request was running, and do not revive a deleted task.
      final current = ref.read(remindersByIdProvider)[widget.task.id];
      if (current == null) return;
      await ref
          .read(remindersProvider.notifier)
          .updateReminderForGeneration(
            current.copyWith(subTasks: jsonEncode(habits)),
            generation,
            baseline: current,
          );
      database.checkGeneration(generation);
      if (mounted) _updateState(() => _showSubtasks = true);
      _showMessage(
        l10n.get('addMicroHabitsAsSubtasks'),
        tone: FeedbackTone.success,
      );
    } catch (_) {
      _showMessage(l10n.get('taskBreakdownFailed'), tone: FeedbackTone.error);
    } finally {
      if (mounted) _updateState(() => _isDecomposing = false);
    }
  }

  Future<void> _setCompleted(bool completed) async {
    if (_isBusy) return;
    _updateState(() => _isUpdating = true);
    final l10n = AppLocalizations.of(context);
    final task = widget.task;
    final databaseForFeedback = ref.read(databaseHelperProvider);
    final host = InlineFeedback.of(context);
    final repair = notificationRepairAction(context);
    DataGeneration? generationForFeedback;
    void showNativeFailure() {
      final gen = generationForFeedback;
      if (host.mounted &&
          (gen == null || databaseForFeedback.isCurrent(gen))) {
        host.showSnackBar(
          SnackBar(
            content: Text(l10n.get('reminderNativeSyncFailed')),
            action: repair,
          ),
          tone: FeedbackTone.warning,
        );
      }
    }

    try {
      generationForFeedback = databaseForFeedback.captureGeneration();
      if (completed) {
        final notifier = ref.read(remindersProvider.notifier);
        final result = await notifier.completeOccurrence(task);
        if (result.disposition == ReminderActionDisposition.stale) {
          _showMessage(
            l10n.get('reminderOccurrenceChanged'),
            tone: FeedbackTone.warning,
          );
        } else if (result.nativeSyncFailed) {
          showNativeFailure();
        }
      } else {
        final database = ref.read(databaseHelperProvider);
        final generation = database.captureGeneration();
        final result = await database.runOperation(
          generation,
          () => ref
              .read(remindersProvider.notifier)
              .updateReminder(
                task.copyWith(isCompleted: false),
                baseline: task,
              ),
        );
        if (result.nativeSyncFailed) {
          showNativeFailure();
        }
        database.checkGeneration(generation);
      }
    } catch (_) {
      _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
    } finally {
      if (mounted) _updateState(() => _isUpdating = false);
    }
  }

  Future<void> _setChecklistItem(String id, bool done) async {
    if (_isBusy || widget.task.details.kind != 'task') return;
    final database = ref.read(databaseHelperProvider);
    final gate = ref.read(runtimeRecoveryGateProvider);
    final l10n = AppLocalizations.of(context);
    _updateState(() => _isUpdating = true);
    try {
      final token = _checklistToken;
      final generation = _checklistGeneration;
      if (generation == null) throw const RuntimeRecoveryException();
      gate.check(token);
      final result = await database.runOperation(generation, () async {
        gate.check(token);
        return ref
            .read(remindersProvider.notifier)
            .setChecklistItem(widget.task, id, done, generation);
      });
      database.checkGeneration(generation);
      gate.check(token);
      if (result.nativeSyncFailed) {
        _showMessage(
          l10n.get('reminderNativeSyncFailed'),
          tone: FeedbackTone.warning,
        );
      }
    } catch (_) {
      if (!gate.paused) {
        _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
      }
    } finally {
      if (mounted) _updateState(() => _isUpdating = false);
    }
  }

  Future<void> _deleteTask() async {
    if (_isBusy) return;
    _updateState(() => _isDeleting = true);
    final task = widget.task;
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(remindersProvider.notifier);
    final feedback = InlineFeedback.of(context);
    try {
      final database = ref.read(databaseHelperProvider);
      final generation = database.captureGeneration();
      final result = await database.runOperation(
        generation,
        () => notifier.trashTask(task, generation),
      );
      final deleted = result.reminder ?? task;
      database.checkGeneration(generation);
      if (!feedback.mounted) return;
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
                    tone: FeedbackTone.warning,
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
    } catch (_) {
      if (feedback.mounted) {
        feedback.showSnackBar(
          SnackBar(content: Text(l10n.get('taskDeleteFailed'))),
          tone: FeedbackTone.error,
        );
      }
    } finally {
      if (mounted) _updateState(() => _isDeleting = false);
    }
  }

  void _openDetails() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TaskDetailScreen(
          task: widget.task,
          onPlayMedia: widget.onPlayMedia,
        ),
      ),
    );
  }

  void _openEditor() {
    final database = ref.read(databaseHelperProvider);
    final gate = ref.read(runtimeRecoveryGateProvider);
    if (_checklistGeneration == null ||
        !database.isCurrent(_checklistGeneration!) ||
        !gate.isCurrent(_checklistToken)) {
      _showMessage(
        AppLocalizations.of(context).get('reminderOccurrenceChanged'),
      );
      return;
    }
    final candidate = ref.read(remindersByIdProvider)[widget.task.id];
    final latest = candidate != null && candidate.isVisible ? candidate : null;
    if (latest == null) {
      _showMessage(
        AppLocalizations.of(context).get('reminderOccurrenceChanged'),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TaskEditScreen(
          task: Reminder.fromJson(latest.toJson()),
          originGeneration: _checklistGeneration,
          originToken: _checklistToken,
          onPlayMedia: latest.recordId == widget.task.recordId
              ? widget.onPlayMedia
              : null,
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(
    String value,
    IconData icon,
    String label, {
    bool destructive = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return PopupMenuItem(
      value: value,
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }

  bool get _canQuickPostpone {
    final task = widget.task;
    if (task.isCompleted || task.triggerTime == null) return false;
    if (task.details.kind == 'medication') return false;
    if (task.details.kind == 'departure' && task.details.planId != null) {
      return false;
    }
    return true;
  }

  List<PopupMenuEntry<String>> _menuItems(AppLocalizations l10n) {
    final completed = widget.task.isCompleted;
    return [
      _menuItem('edit', Icons.edit_outlined, l10n.get('editTask')),
      if (!completed)
        _menuItem(
          'pin',
          Icons.push_pin_outlined,
          l10n.get(widget.task.isPinned ? 'unpinToday' : 'pinToday'),
        ),
      if (!completed)
        _menuItem(
          'move_category',
          Icons.drive_file_move_outlined,
          l10n.get('moveCategory'),
        ),
      if (_canQuickPostpone)
        _menuItem('postpone', Icons.snooze_outlined, l10n.get('quickPostpone')),
      if (widget.task.canSkipOccurrence)
        _menuItem('skip', Icons.skip_next_outlined, l10n.get('skipOccurrence')),
      _menuItem(
        'duplicate',
        Icons.content_copy_outlined,
        l10n.get('duplicateTask'),
      ),
      if (widget.task.sourceText != null)
        _menuItem('source', Icons.notes_outlined, l10n.get('sourceText')),
      _menuItem(
        'toggle',
        completed
            ? Icons.radio_button_unchecked
            : Icons.check_circle_outline,
        widget.task.details.kind == 'medication' && !completed
            ? planningText(context, 'taken')
            : l10n.get(completed ? 'markUndone' : 'markDone'),
      ),
      if (!completed)
        _menuItem(
          'decompose',
          Icons.psychology_outlined,
          l10n.get('breakdownHabits'),
        ),
      if (!completed)
        _menuItem(
          'toggle_review',
          Icons.school_outlined,
          widget.task.spacedRepetitionLevel > 0
              ? l10n.get('removeReviewCard')
              : l10n.get('convertCard'),
        ),
      const PopupMenuDivider(),
      _menuItem(
        'delete',
        Icons.delete_outline,
        l10n.get('deleteTask'),
        destructive: true,
      ),
    ];
  }

  Future<void> _duplicateTask() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context);
    final database = ref.read(databaseHelperProvider);
    final gate = ref.read(runtimeRecoveryGateProvider);
    if (_checklistGeneration == null ||
        !database.isCurrent(_checklistGeneration!) ||
        !gate.isCurrent(_checklistToken)) {
      _showMessage(l10n.get('reminderOccurrenceChanged'));
      return;
    }
    final latest = ref.read(remindersByIdProvider)[widget.task.id];
    final task = (latest != null && latest.isVisible) ? latest : null;
    if (task == null) {
      _showMessage(l10n.get('reminderOccurrenceChanged'));
      return;
    }
    _updateState(() => _isUpdating = true);
    final feedback = InlineFeedback.of(context);
    try {
      final generation = database.captureGeneration();
      const uuid = Uuid();
      final sourceDetails = task.details;
      final resetChecklist = [
        for (final item in sourceDetails.checklist)
          ChecklistItem(uuid.v4(), item.label, done: false),
      ];
      final hasMeta =
          sourceDetails.project.isNotEmpty ||
          sourceDetails.tags.isNotEmpty ||
          resetChecklist.isNotEmpty;
      final cloned = Reminder(
        id: uuid.v4(),
        createdAt: DateTime.now(),
        taskTitle: task.taskTitle,
        taskSummary: task.taskSummary,
        sourceText: task.sourceText,
        quadrantLevel: task.quadrantLevel,
        subTasks: task.subTasks,
        detailsJson: hasMeta
            ? TaskDetails(
                project: sourceDetails.project,
                tags: List<String>.of(sourceDetails.tags),
                checklist: resetChecklist,
              ).encode()
            : null,
      );
      await ref
          .read(remindersProvider.notifier)
          .addReminderForGeneration(cloned, generation);
      database.checkGeneration(generation);
      if (!feedback.mounted) return;
      feedback.showSnackBar(
        SnackBar(
          content: Text('${l10n.get('taskDuplicated')}: ${cloned.taskTitle}'),
          action: mounted
              ? SnackBarAction(
                  label: l10n.get('editTask'),
                  onPressed: () {
                    if (!mounted) return;
                    final latest = ref.read(remindersByIdProvider)[cloned.id];
                    if (latest == null || !latest.isVisible) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => TaskEditScreen(
                          task: Reminder.fromJson(latest.toJson()),
                          originGeneration: _checklistGeneration,
                          originToken: _checklistToken,
                        ),
                      ),
                    );
                  },
                )
              : null,
        ),
        tone: FeedbackTone.success,
        dismissAfter: const Duration(seconds: 5),
      );
    } catch (_) {
      _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
    } finally {
      if (mounted) _updateState(() => _isUpdating = false);
    }
  }

  Future<void> _showContextMenu(Offset position) async {
    if (_isBusy) return;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx + 1,
        position.dy + 1,
      ),
      color: Theme.of(context).colorScheme.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      items: _menuItems(AppLocalizations.of(context)),
    );
    if (mounted && action != null) await _onAction(action);
  }

  Future<void> _chooseCategory() async {
    if (_isBusy) return;
    final l10n = AppLocalizations.of(context);
    final target = await showTaskCategoryPickerDialog(
      context,
      currentLevel: widget.task.quadrantLevel,
    );
    if (!mounted || target == null || target == widget.task.quadrantLevel) {
      return;
    }
    _updateState(() => _isUpdating = true);
    try {
      final result = await ref
          .read(remindersProvider.notifier)
          .updateReminder(
            widget.task.copyWith(quadrantLevel: target),
            baseline: widget.task,
          );
      if (!mounted) return;
      if (!result.accepted) {
        _showMessage(
          l10n.get('reminderOccurrenceChanged'),
          tone: FeedbackTone.warning,
        );
        return;
      }
      _showMessage(
        result.nativeSyncFailed
            ? l10n.get('reminderNativeSyncFailed')
            : '${l10n.get('movedToQuadrant')}${l10n.get('cat$target')}: ${widget.task.taskTitle}',
        tone: result.nativeSyncFailed
            ? FeedbackTone.warning
            : FeedbackTone.success,
      );
    } catch (_) {
      _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
    } finally {
      if (mounted) _updateState(() => _isUpdating = false);
    }
  }

  Future<void> _choosePostpone() async {
    if (_isBusy || !_canQuickPostpone) {
      return;
    }
    final l10n = AppLocalizations.of(context);
    final choice = await showTaskPostponeDialog(context, widget.task);
    if (!mounted || choice == null) return;
    final now = DateTime.now();
    final currentTrigger = widget.task.triggerTime!;
    final isFuture = currentTrigger.isAfter(now);
    final base = isFuture ? currentTrigger : now;
    final target = await pickSnoozeUntil(context, choice, now: now, base: base);
    if (!mounted || target == null) return;
    final originalTask = widget.task;
    final database = ref.read(databaseHelperProvider);
    final generation = database.captureGeneration();
    final feedback = InlineFeedback.of(context);
    _updateState(() => _isUpdating = true);
    try {
      final notifier = ref.read(remindersProvider.notifier);
      final ReminderActionResult result;
      if (isFuture) {
        final data = Map<String, dynamic>.from(originalTask.details.data)
          ..remove('reminder_lead_minutes');
        final updated = originalTask.copyWith(
          triggerTime: target,
          timeOrigin: ReminderTimeOrigin.manual,
          detailsJson:
              originalTask.details.data.containsKey('reminder_lead_minutes')
              ? originalTask.details.patch({'data': data}).encode()
              : originalTask.detailsJson,
        );
        result = await notifier.updateReminder(updated, baseline: originalTask);
      } else {
        result = await notifier.snoozeOccurrence(
          originalTask,
          now: now,
          duration: target.difference(now),
        );
      }
      if (!mounted) return;
      if (result.disposition == ReminderActionDisposition.stale) {
        _showMessage(
          l10n.get('reminderOccurrenceChanged'),
          tone: FeedbackTone.warning,
        );
      } else if (result.nativeSyncFailed) {
        _showMessage(
          l10n.get('reminderNativeSyncFailed'),
          tone: FeedbackTone.warning,
        );
      } else {
        final savedTask = result.reminder;
        final savedTime = savedTask?.triggerTime ?? target;
        feedback.showSnackBar(
          SnackBar(
            content: Text(
              '${l10n.get('reminderDelayedTo')} ${formatLocalDateTime(savedTime)}',
            ),
            action: savedTask == null
                ? null
                : SnackBarAction(
                    label: l10n.get('undo'),
                    onPressed: () async {
                      try {
                        if (!database.isCurrent(generation)) return;
                        final restored = await database.runOperation(
                          generation,
                          () => notifier.updateReminderForGeneration(
                            savedTask.copyWith(
                              triggerTime: originalTask.triggerTime,
                              timeOrigin: originalTask.timeOrigin,
                              detailsJson: originalTask.detailsJson,
                            ),
                            generation,
                            baseline: savedTask,
                          ),
                        );
                        if (!feedback.mounted) return;
                        if (restored.nativeSyncFailed) {
                          feedback.showSnackBar(
                            SnackBar(
                              content: Text(
                                l10n.get('reminderNativeSyncFailed'),
                              ),
                            ),
                            tone: FeedbackTone.warning,
                          );
                        } else if (!restored.accepted) {
                          feedback.showSnackBar(
                            SnackBar(
                              content: Text(
                                l10n.get('reminderOccurrenceChanged'),
                              ),
                            ),
                            tone: FeedbackTone.warning,
                          );
                        }
                      } catch (_) {
                        if (feedback.mounted) {
                          feedback.showSnackBar(
                            SnackBar(
                              content: Text(l10n.get('reminderUpdateFailed')),
                            ),
                            tone: FeedbackTone.error,
                          );
                        }
                      }
                    },
                  ),
          ),
          tone: FeedbackTone.success,
          dismissAfter: const Duration(seconds: 5),
        );
      }
    } catch (_) {
      _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
    } finally {
      if (mounted) _updateState(() => _isUpdating = false);
    }
  }

  Future<void> _onAction(String action) async {
    if (_isBusy) return;
    if (action == 'edit') {
      _openEditor();
    } else if (action == 'duplicate') {
      await _duplicateTask();
    } else if (action == 'move_category') {
      await _chooseCategory();
    } else if (action == 'postpone') {
      await _choosePostpone();
    } else if (action == 'source') {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(AppLocalizations.of(context).get('sourceText')),
          content: SingleChildScrollView(
            child: SelectableText(widget.task.sourceText ?? ''),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context).get('close')),
            ),
          ],
        ),
      );
    } else if (action == 'pin' || action == 'adopt' || action == 'skip') {
      _updateState(() => _isUpdating = true);
      final loc = AppLocalizations.of(context);
      try {
        final notifier = ref.read(remindersProvider.notifier);
        final result = action == 'skip'
            ? await notifier.skipOccurrence(widget.task)
            : await notifier.updateReminder(
                action == 'pin'
                    ? widget.task.copyWith(isPinned: !widget.task.isPinned)
                    : widget.task.copyWith(
                        triggerTime: widget.task.usableSuggestedTriggerTime,
                        timeOrigin: ReminderTimeOrigin.aiSuggested,
                        suggestedTriggerTime: null,
                      ),
                baseline: widget.task,
              );
        if (result.nativeSyncFailed) {
          _showMessage(
            loc.get('reminderNativeSyncFailed'),
            tone: FeedbackTone.warning,
          );
        } else if (!result.accepted) {
          _showMessage(
            loc.get('reminderOccurrenceChanged'),
            tone: FeedbackTone.warning,
          );
        }
      } on PinLimitException {
        _showMessage(loc.get('pinLimit'), tone: FeedbackTone.warning);
      } catch (_) {
        _showMessage(loc.get('reminderUpdateFailed'), tone: FeedbackTone.error);
      } finally {
        if (mounted) _updateState(() => _isUpdating = false);
      }
    } else if (action == 'toggle') {
      unawaited(HapticFeedback.selectionClick());
      await _setCompleted(!widget.task.isCompleted);
    } else if (action == 'decompose') {
      await _decomposeToMicroHabits();
    } else if (action == 'delete') {
      await _deleteTask();
    } else if (action == 'toggle_review') {
      _updateState(() => _isUpdating = true);
      final l10n = AppLocalizations.of(context);
      try {
        final service = ref.read(spacedRepetitionServiceProvider);
        final updated = widget.task.spacedRepetitionLevel > 0
            ? service.disableCard(widget.task)
            : service.enableCard(widget.task);
        final database = ref.read(databaseHelperProvider);
        final generation = database.captureGeneration();
        await database.runOperation(generation, () async {
          await ref
              .read(remindersProvider.notifier)
              .updateReminder(updated, baseline: widget.task);
        });
      } catch (_) {
        _showMessage(l10n.get('reminderUpdateFailed'), tone: FeedbackTone.error);
      } finally {
        if (mounted) _updateState(() => _isUpdating = false);
      }
    }
  }
}
