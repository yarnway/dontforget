import 'dart:convert';

import '../widgets/inline_feedback.dart';
import '../widgets/task_metadata_editor.dart';
import '../widgets/task_attachments_panel.dart';
import '../../models/task_details.dart';
import '../../services/recovery/runtime_gate.dart';
import '../widgets/live_reminder_button.dart';
import '../widgets/foreground_time_builder.dart';
import '../widgets/vocabulary_deck.dart';
import '../widgets/editor_keyboard_actions.dart';
import '../widgets/editable_text_menu.dart';
import '../widgets/linked_task_tile.dart';
import '../widgets/task_context_trigger_editor.dart';
import '../widgets/task_link_picker_dialog.dart';
import '../formatters/local_date_time.dart';
import '../../data/database_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/reminder.dart';
import '../../models/task_statistics.dart';
import '../../models/vocabulary_entry.dart';
import '../../providers/providers.dart';
import '../../services/context_trigger_service.dart';
import '../../services/notification_permission_service.dart';
import '../../services/notification_schedule_reader.dart';
import '../../services/scheduled_task_reminder.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/planning_strings.dart';
import '../../l10n/routine_policy_strings.dart';
import '../widgets/planning_panel.dart';
import '../widgets/notification_permission_prompt.dart';
import '../widgets/workspace_frame.dart';
import '../theme/app_theme.dart';
import 'knowledge_graph_screen.dart';
import 'settings_screen.dart';
import 'notification_repair_screen.dart';

part 'task_reader_screen.dart';
part 'task_detail_actions.dart';

/// An explicit editor, opened by the detail reader’s Edit action.
class TaskEditScreen extends ConsumerStatefulWidget {
  final Reminder task;
  final VoidCallback? onPlayMedia;
  final DataGeneration? originGeneration;
  final RuntimeRecoveryToken? originToken;

  const TaskEditScreen({
    super.key,
    required this.task,
    this.onPlayMedia,
    this.originGeneration,
    this.originToken,
  });

  @override
  ConsumerState<TaskEditScreen> createState() => _TaskEditScreenState();
}

typedef _DetailDraft = ({
  String metadata,
  bool metadataValid,
  String title,
  String summary,
  int quadrant,
  int originalQuadrant,
  bool promoted,
  DateTime? time,
  DateTime? eventTime,
  int? reminderLead,
  bool acceptedSuggestion,
  String recurrence,
  bool completed,
  String contextType,
  String wifi,
  String prompt,
  String profile,
});

class _TaskEditScreenState extends ConsumerState<TaskEditScreen> {
  late Reminder _statusReference;
  Future<
    ({ReminderSchedulePhase phase, NotificationPermissionStatus permission})
  >?
  _statusRead;
  late TextEditingController _titleController;
  late TextEditingController _summaryController;
  late int _selectedQuadrant;
  late int _originalQuadrant;
  late bool _isDynamicallyPromoted;
  late DateTime? _selectedTime;
  int? _reminderLead;
  bool _acceptedSuggestion = false;
  late DateTime? _eventTime;
  late String _selectedRecurrenceRule;
  late bool _isCompleted;
  late List<String> _linkedTaskIds;
  late _DetailDraft _savedDraft;
  bool _reportedDirty = false;
  bool _allowPop = false;
  bool _exitDialogOpen = false;
  DataGeneration? _editorGeneration;
  RuntimeRecoveryToken? _editorToken;
  late TaskDetails _detailsDraft;
  late String _savedMetadata;
  bool _metadataValid = true;
  bool _showTitleError = false;
  List<String> _suggestedTags = const <String>[];
  List<String> _suggestedProjects = const <String>[];

  Map<String, dynamic> _metadataFields(TaskDetails details) => {
    'project': details.project,
    'tags': details.tags,
    'checklist': details.checklist.map((e) => e.toJson()).toList(),
  };
  String _metadataIdentity(TaskDetails details) =>
      jsonEncode(_metadataFields(details));
  bool _isSaving = false;
  bool _nativeSavePending = false;
  bool _editingVocabulary = false;
  String? _parsedVocabularySource;
  bool _hasVocabulary = false;
  bool get _vocabularyNotes {
    final source = _summaryController.text;
    if (_parsedVocabularySource != source) {
      _parsedVocabularySource = source;
      _hasVocabulary = VocabularyEntry.parseNotes(source).isNotEmpty;
    }
    return widget.task.reviewNotificationsEnabled || _hasVocabulary;
  }

  bool _isDeleting = false;
  bool _attachmentBusy = false;
  bool get _isMutating => _isSaving || _isDeleting || _attachmentBusy;

  // Context Trigger state
  late String _contextTriggerType; // 'none', 'wifi', 'profile'
  late TextEditingController _wifiSsidController;
  late TextEditingController _contextPromptController;
  late String _contextProfileValue;
  late String? _initialContextFormValue;

  @override
  void initState() {
    super.initState();
    try {
      _editorGeneration =
          widget.originGeneration ??
          ref.read(databaseHelperProvider).captureGeneration();
      _editorToken =
          widget.originToken ?? ref.read(runtimeRecoveryGateProvider).capture();
    } catch (_) {
      // Opening during maintenance leaves the form readable but unable to save.
    }
    _detailsDraft = widget.task.details;
    _savedMetadata = _metadataIdentity(_detailsDraft);
    try {
      if (ref.exists(remindersProvider)) {
        final stats = TaskStatistics.from(
          ref
              .read(remindersProvider)
              .where((r) => r.isWorkspaceItem),
        );
        _suggestedTags = [for (final entry in stats.topTags) entry.label];
        _suggestedProjects = [
          for (final entry in stats.topProjects) entry.label,
        ];
      }
    } catch (_) {}
    _titleController = TextEditingController(text: widget.task.taskTitle);
    _summaryController = TextEditingController(
      text: widget.task.taskSummary ?? '',
    );
    _selectedQuadrant = widget.task.quadrantLevel;
    _originalQuadrant = widget.task.originalQuadrantLevel;
    _isDynamicallyPromoted = widget.task.isDynamicallyPromoted;
    _selectedTime = widget.task.triggerTime;
    _reminderLead = ScheduledTaskReminder.leadOf(widget.task);
    _statusReference = widget.task;
    _eventTime = widget.task.eventTime;
    _selectedRecurrenceRule =
        widget.task.isRecurring && widget.task.recurrenceRule != null
        ? widget.task.recurrenceRule!
        : 'none';
    _isCompleted = widget.task.isCompleted;
    _linkedTaskIds = List<String>.from(widget.task.linkedTaskIds);

    final rule = ContextTriggerRule.tryParse(widget.task.contextTrigger);
    if (rule != null) {
      _contextTriggerType = rule.type;
      if (rule.type == 'wifi') {
        _wifiSsidController = TextEditingController(text: rule.value);
        _contextProfileValue = 'office';
      } else {
        _wifiSsidController = TextEditingController();
        _contextProfileValue = rule.value.isNotEmpty ? rule.value : 'office';
      }
      _contextPromptController = TextEditingController(text: rule.prompt ?? '');
    } else {
      _contextTriggerType = 'none';
      _wifiSsidController = TextEditingController();
      _contextProfileValue = 'office';
      _contextPromptController = TextEditingController();
    }
    _initialContextFormValue = _contextFormValue();
    _savedDraft = _captureDraft();
    for (final controller in [
      _titleController,
      _summaryController,
      _wifiSsidController,
      _contextPromptController,
    ]) {
      controller.addListener(_draftChanged);
    }
  }

  Future<
    ({ReminderSchedulePhase phase, NotificationPermissionStatus permission})
  >
  _readReminderStatus(Reminder task) async {
    final phase = Future<ReminderSchedulePhase>.sync(
      () => ref.read(reminderScheduleReaderProvider)(task),
    ).catchError((Object _) => ReminderSchedulePhase.unknown);
    final permission = Future<NotificationPermissionStatus>.sync(
      () async => (await ref.read(
        notificationPermissionReaderProvider,
      )()).authorization.status,
    ).catchError((Object _) => NotificationPermissionStatus.unknown);
    return (phase: await phase, permission: await permission);
  }

  void _refreshReminderStatus() {
    final pending = _readReminderStatus(_statusReference);
    setState(() {
      _statusRead = pending;
    });
  }

  Future<void> _openNotificationSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(area: SettingsArea.notifications),
      ),
    );
    if (mounted) _refreshReminderStatus();
  }

  Widget _reminderStatus(AppLocalizations l10n) {
    final draftChanged =
        _selectedTime != _statusReference.triggerTime ||
        _isCompleted != _statusReference.isCompleted ||
        _selectedQuadrant != _statusReference.quadrantLevel ||
        _selectedRecurrenceRule !=
            (_statusReference.isRecurring
                ? _statusReference.recurrenceRule ?? 'none'
                : 'none');
    if (draftChanged) return Text(l10n.get('reminderStatusDraft'));
    return FutureBuilder<
      ({ReminderSchedulePhase phase, NotificationPermissionStatus permission})
    >(
      future: _statusRead,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final statusKey = data == null
            ? (_statusRead == null
                  ? 'reminderStatusNotChecked'
                  : 'reminderStatusChecking')
            : switch (data.phase) {
                ReminderSchedulePhase.unknown => 'reminderStatusUnknown',
                ReminderSchedulePhase.noReminder => 'reminderStatusNone',
                ReminderSchedulePhase.inactive => 'reminderStatusInactive',
                ReminderSchedulePhase.elapsed => 'reminderStatusElapsed',
                ReminderSchedulePhase.submitted => 'reminderStatusSubmitted',
                ReminderSchedulePhase.policyPaused => 'reminderStatusPaused',
                ReminderSchedulePhase.deferred => 'reminderStatusDeferred',
                ReminderSchedulePhase.needsAttention =>
                  'reminderStatusAttention',
              };
        final permissionKey = switch (data?.permission) {
          NotificationPermissionStatus.granted =>
            'notificationPermissionGranted',
          NotificationPermissionStatus.provisional =>
            'notificationPermissionProvisional',
          NotificationPermissionStatus.notEnabled =>
            'notificationPermissionNotEnabled',
          NotificationPermissionStatus.unsupported =>
            'notificationPermissionUnsupported',
          _ => 'notificationPermissionUnknown',
        };
        return Column(
          key: const ValueKey('task-reminder-status'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data != null)
              Text(
                l10n.get('reminderStatusSnapshot'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            Semantics(liveRegion: true, child: Text(l10n.get(statusKey))),
            if (data != null)
              Text(
                '${l10n.get('reminderStatusPermission')}: ${l10n.get(permissionKey)}',
              ),
            Wrap(
              children: [
                TextButton(
                  onPressed: _refreshReminderStatus,
                  child: Text(l10n.get('reminderStatusRefresh')),
                ),
                TextButton(
                  onPressed: _openNotificationSettings,
                  child: Text(l10n.get('reminderStatusSettings')),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    _wifiSsidController.dispose();
    _contextPromptController.dispose();
    super.dispose();
  }

  _DetailDraft _captureDraft() => (
    metadata: _metadataIdentity(_detailsDraft),
    metadataValid: _metadataValid,
    title: _titleController.text,
    summary: _summaryController.text,
    quadrant: _selectedQuadrant,
    originalQuadrant: _originalQuadrant,
    promoted: _isDynamicallyPromoted,
    time: _selectedTime,
    eventTime: _eventTime,
    reminderLead: _reminderLead,
    acceptedSuggestion: _acceptedSuggestion,
    recurrence: _selectedRecurrenceRule,
    completed: _isCompleted,
    contextType: _contextTriggerType,
    wifi: _wifiSsidController.text,
    prompt: _contextPromptController.text,
    profile: _contextProfileValue,
  );

  void _draftChanged() {
    final dirty = _captureDraft() != _savedDraft;
    final clearTitleError =
        _showTitleError && _titleController.text.trim().isNotEmpty;
    // Selection/caret changes and subsequent keystrokes in a dirty form do not
    // rebuild the whole detail page just to maintain the navigation guard.
    if (mounted && (dirty != _reportedDirty || clearTitleError)) {
      setState(() {
        _reportedDirty = dirty;
        if (clearTitleError) _showTitleError = false;
      });
    }
  }

  void _finishPop() {
    if (_allowPop) return;
    setState(() => _allowPop = true);
    // Let PopScope see the completed write/discard before popping the route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  bool _pickingDateTime = false;
  bool _openingLinkDialog = false;

  void _updateState(VoidCallback fn) => setState(fn);

  @override
  Widget build(BuildContext context) {
    // Form controls without text listeners also change the draft. Compute this
    // before building either the Live Activity action or the navigation guard.
    _reportedDirty = _captureDraft() != _savedDraft;
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final primaryColor = colors.primary;
    final catColor = _getCategoryColor(_selectedQuadrant);

    Widget sectionCard(Widget child, {EdgeInsetsGeometry? padding}) => Material(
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
            padding ??
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: child,
      ),
    );

    final editorInset = WorkspaceFrame.horizontalInsetOf(
      context,
      page: true,
      pageBaseWidth: 1040,
      pageMaxWidth: 1040,
    );
    final scaffold = Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                l10n.get('editTask'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (_reportedDirty) ...[
              const SizedBox(width: 8),
              Tooltip(
                message: l10n.get('unsavedChangesIndicator'),
                child: Semantics(
                  label: l10n.get('unsavedChangesIndicator'),
                  child: Container(
                    key: const ValueKey('detail-unsaved-dot'),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.tertiary,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        centerTitle: false,
        elevation: 0,
        backgroundColor: Colors.transparent,
        leadingWidth: 56 + editorInset,
        leading: Padding(
          padding: EdgeInsetsDirectional.only(start: editorInset),
          child: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            tooltip: l10n.get('cancel'),
            onPressed: _isMutating ? null : _requestExit,
          ),
        ),
        actionsPadding: editorInset == 0
            ? null
            : EdgeInsetsDirectional.only(end: editorInset),
        actions: [
          // Toggle Complete
          IconButton(
            icon: Icon(
              _isCompleted
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: _isCompleted ? colors.primary : colors.onSurfaceVariant,
              size: 22,
            ),
            tooltip: _isCompleted
                ? l10n.get('markUndone')
                : widget.task.details.kind == 'medication'
                ? planningText(context, 'taken')
                : l10n.get('markDone'),
            onPressed: _isMutating
                ? null
                : () {
                    setState(() {
                      _isCompleted = !_isCompleted;
                    });
                  },
          ),
          // Delete
          IconButton(
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 22,
              color: colors.error,
            ),
            tooltip: l10n.get('deleteTask'),
            onPressed: _isMutating ? null : _delete,
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          border: Border(
            top: BorderSide(
              color: colors.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              12 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: WorkspacePageFrame(
              baseWidth: 1008,
              maxExpandedWidth: 1008,
              alignment: Alignment.center,
              heightFactor: 1,
              child: Row(
                children: [
                  OutlinedButton(
                    key: const ValueKey('detail-editor-back'),
                    onPressed: _isMutating ? null : _requestExit,
                    child: Text(
                      MaterialLocalizations.of(context).backButtonTooltip,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.save_outlined, size: 18),
                      label: Text(
                        l10n.get('saveChanges'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      key: const ValueKey('detail-save'),
                      onPressed: _isMutating ? null : _save,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: WorkspacePageFrame(
        baseWidth: 1040,
        maxExpandedWidth: 1040,
        child: SafeArea(
            child: AbsorbPointer(
              absorbing: _isMutating,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 12.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.task.details.data['ordinary_occurrence'] ==
                            true &&
                        widget.task.details.planId != null)
                      OutlinedButton.icon(
                        key: const ValueKey('detail-independent-plan'),
                        icon: const Icon(Icons.event_repeat),
                        label: Text(routineText(context, 'manageCapturedPlan')),
                        onPressed: _isMutating
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (c) => Scaffold(
                                    appBar: AppBar(
                                      title: Text(
                                        routineText(c, 'manageCapturedPlan'),
                                      ),
                                    ),
                                    body: PlanningPanel(
                                      initialOrdinaryId:
                                          widget.task.details.planId,
                                      onClose: () => Navigator.pop(c),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    if (const {
                          'medication',
                          'departure',
                        }.contains(widget.task.details.kind) &&
                        widget.task.details.planId != null)
                      OutlinedButton.icon(
                        icon: Icon(
                          widget.task.details.kind == 'departure'
                              ? Icons.directions_walk
                              : Icons.medication_outlined,
                        ),
                        label: Text(
                          planningText(
                            context,
                            widget.task.details.kind == 'departure'
                                ? 'editDeparturePlan'
                                : 'editMedicationPlan',
                          ),
                        ),
                        onPressed: _isMutating
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (routeContext) => Scaffold(
                                    appBar: AppBar(
                                      title: Text(
                                        planningText(
                                          routeContext,
                                          widget.task.details.kind ==
                                                  'departure'
                                              ? 'departure'
                                              : 'medication',
                                        ),
                                      ),
                                    ),
                                    body: PlanningPanel(
                                      initialMedicationId:
                                          widget.task.details.kind ==
                                              'medication'
                                          ? widget.task.details.planId
                                          : null,
                                      initialDepartureId:
                                          widget.task.details.kind ==
                                              'departure'
                                          ? widget.task.details.planId
                                          : null,
                                      onClose: () =>
                                          Navigator.pop(routeContext),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    // 1. Status & Category Banner Card
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: catColor.withValues(alpha: 0.35),
                          width: 1,
                        ),
                      ),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Icon(
                            _getCategoryIcon(_selectedQuadrant),
                            color: catColor,
                            size: 20,
                          ),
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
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
                                    color: _isCompleted
                                        ? colors.primary
                                        : colors.secondary,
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
                                    color: _isCompleted
                                        ? colors.primary
                                        : colors.secondary,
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

                    // Dynamic Promotion Alert Banner
                    if (!_isCompleted &&
                        _selectedQuadrant == 1 &&
                        _isDynamicallyPromoted) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: colors.error.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: colors.error.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.bolt,
                              color: colors.error,
                              size: 20,
                            ),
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
                                setState(() {
                                  _selectedQuadrant = _originalQuadrant;
                                  _isDynamicallyPromoted = false;
                                });
                              },
                              child: Text(
                                l10n.get('revertToQ2'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 14),

                    // 2. Task Title Input
                    sectionCard(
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
                              decoration: _isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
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
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.never,
                            ),
                            maxLines: 2,
                            minLines: 1,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 3. Supplemental Details / Notes (详情信息补充)
                    sectionCard(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Icon(
                                Icons.notes_rounded,
                                size: 16,
                                color: primaryColor,
                              ),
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
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.45,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: false,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                labelText: l10n.get('taskDetailsSupplement'),
                                floatingLabelBehavior:
                                    FloatingLabelBehavior.never,
                                hintText: l10n.get('supplementHint'),
                                hintStyle: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant.withValues(
                                    alpha: 0.72,
                                  ),
                                ),
                              ),
                              maxLines: 6,
                              minLines: 3,
                            ),
                          if (_vocabularyNotes) ...[
                            if (_editingVocabulary)
                              Text(
                                l10n.get('vocabEditHint'),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: TextButton.icon(
                                key: const ValueKey('detail-edit-vocabulary'),
                                onPressed: _isMutating
                                    ? null
                                    : () => setState(
                                        () => _editingVocabulary =
                                            !_editingVocabulary,
                                      ),
                                icon: Icon(
                                  _editingVocabulary
                                      ? Icons.style_outlined
                                      : Icons.edit_outlined,
                                ),
                                label: Text(
                                  l10n.get(
                                    _editingVocabulary
                                        ? 'vocabPreview'
                                        : 'vocabEdit',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    if (widget.task.details.kind == 'task') ...[
                      sectionCard(
                        TaskMetadataEditor(
                          details: _detailsDraft,
                          enabled: !_isMutating,
                          suggestedTags: _suggestedTags,
                          suggestedProjects: _suggestedProjects,
                          onChanged: (details) =>
                              setState(() => _detailsDraft = details),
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
                      sectionCard(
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
                      sectionCard(
                        ExpansionTile(
                          key: const ValueKey('detail-micro-habits'),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          tilePadding: EdgeInsets.zero,
                          title: Text(l10n.get('taskMicroHabits')),
                          children: [
                            for (final habit in widget.task.subTasksView)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(habit),
                              ),
                          ],
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (widget.task.sourceText != null) ...[
                      sectionCard(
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
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    sectionCard(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            key: const ValueKey('event-time-editor'),
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.event_outlined,
                              color: primaryColor,
                            ),
                            title: Text(l10n.get('eventTimeShort')),
                            subtitle: Text(
                              _eventTime == null
                                  ? l10n.get('notSet')
                                  : formatLocalDateTime(_eventTime!),
                            ),
                            onTap: _isMutating
                                ? null
                                : () => _pickDateTime(event: true),
                            trailing: _eventTime == null
                                ? null
                                : IconButton(
                                    tooltip: l10n.get('clear'),
                                    icon: const Icon(Icons.clear),
                                    onPressed: _isMutating
                                        ? null
                                        : () => setState(
                                            () => _setEventTime(null),
                                          ),
                                  ),
                          ),
                          if (_canChooseAdvanceReminder &&
                              _eventTime != null) ...[
                            const SizedBox(height: 4),
                            _buildAdvanceReminderChoices(_eventTime!, l10n),
                          ],
                          if (widget.task.usableSuggestedTriggerTime != null)
                            TextButton(
                              onPressed:
                                  _isMutating ||
                                      !widget.task.usableSuggestedTriggerTime!
                                          .isAfter(DateTime.now())
                                  ? null
                                  : () => setState(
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
                    // 4. Reminder Time Section (提示时间与快捷设定)
                    sectionCard(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Icon(
                                Icons.access_time_rounded,
                                size: 16,
                                color: primaryColor,
                              ),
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
                                  onPressed: () =>
                                      setState(() => _setAlarmTime(null)),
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
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                alignment: Alignment.centerLeft,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colors.outlineVariant.withValues(
                                      alpha: 0.65,
                                    ),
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
                                            ? Theme.of(
                                                context,
                                              ).textTheme.bodyMedium?.color
                                            : Theme.of(
                                                context,
                                              ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      l10n.get('tapToChange'),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: primaryColor,
                                      ),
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
                                    : _selectedTime !=
                                          _statusReference.triggerTime
                                    ? 'reminderSourceManual'
                                    : switch (_statusReference.timeOrigin) {
                                        ReminderTimeOrigin.aiSuggested =>
                                          'reminderSourceAi',
                                        ReminderTimeOrigin.manual =>
                                          'reminderSourceManual',
                                        ReminderTimeOrigin.unknown =>
                                          'reminderSourceUnknown',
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

                          // Quick Presets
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
                                onPressed: () => _applyQuickTime(
                                  const Duration(minutes: 15),
                                ),
                              ),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.hourglass_top_rounded,
                                  size: 13,
                                ),
                                label: Text(
                                  l10n.get('in1Hour'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () =>
                                    _applyQuickTime(const Duration(hours: 1)),
                              ),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.nightlight_round,
                                  size: 13,
                                ),
                                label: Text(
                                  l10n.get('tonight20'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () => _applyFixedHour(20),
                              ),
                              ActionChip(
                                avatar: const Icon(
                                  Icons.wb_sunny_rounded,
                                  size: 13,
                                ),
                                label: Text(
                                  l10n.get('tomorrow9'),
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () =>
                                    _applyFixedHour(9, tomorrow: true),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 5. Category Selection & Recurrence Setting Card
                    sectionCard(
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
                                    onSelected: (_) => setState(
                                      () => _selectedQuadrant = level,
                                    ),
                                  ),
                                ),
                            ],
                          ),

                          const SizedBox(height: 14),

                          // Recurrence Rule Dropdown
                          Text(
                            l10n.get('recurrenceLabel'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _selectedRecurrenceRule,
                            decoration: InputDecoration(
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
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
                                setState(() => _selectedRecurrenceRule = val);
                              }
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 6. Bi-directional Links (双向链接 / 关联备忘)
                    sectionCard(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              Icon(
                                Icons.link,
                                size: 16,
                                color: primaryColor,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                l10n.get('bidirectionalLinks'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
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
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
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
                                        return _buildLinkedTaskChip(
                                          linkedId,
                                          target,
                                        );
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

                    // 7. Context Trigger Section (情境感知触发器)
                    sectionCard(
                      TaskContextTriggerEditor(
                        type: _contextTriggerType,
                        profileValue: _contextProfileValue,
                        wifiSsidController: _wifiSsidController,
                        promptController: _contextPromptController,
                        onTypeChanged: (value) =>
                            setState(() => _contextTriggerType = value),
                        onProfileChanged: (value) =>
                            setState(() => _contextProfileValue = value),
                      ),
                    ),

                    const SizedBox(height: 14),
                    TaskAttachmentsPanel(
                      task: widget.task,
                      enabled: !_isSaving && !_isDeleting,
                      onBusyChanged: (busy) {
                        if (mounted) setState(() => _attachmentBusy = busy);
                      },
                    ),

                    // 8. Media Attachment if any
                    if (widget.task.recordId != null) ...[
                      const SizedBox(height: 14),
                      sectionCard(
                        Row(
                          children: [
                            Icon(
                              Icons.attach_file_rounded,
                              size: 18,
                              color: primaryColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.get('linkedInputRecord'),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (widget.onPlayMedia != null)
                              FilledButton.tonalIcon(
                                icon: const Icon(
                                  Icons.play_arrow_rounded,
                                  size: 16,
                                ),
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

                    const SizedBox(height: 24),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ),
      ),
    );
    return PopScope(
      canPop: _allowPop || (!_isMutating && !_reportedDirty),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _requestExit();
      },
      child: EditorKeyboardActions(
        onSave: () {
          if (!_exitDialogOpen) _save();
        },
        onExit: _requestExit,
        child: scaffold,
      ),
    );
  }
}
