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
import '../../models/vocabulary_entry.dart';
import '../../providers/providers.dart';
import '../../providers/task_statistics_provider.dart';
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
part 'task_detail_sections.dart';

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
        final stats = ref.read(taskStatisticsProvider);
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
    final catColor = _getCategoryColor(_selectedQuadrant);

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
                    // 1. Status & Category Banner Card + Live Activity + Dynamic Promotion
                    ..._buildStatusBannerSection(l10n, colors, catColor),
                    const SizedBox(height: 14),

                    // 2-3. Title, Notes/Vocabulary, Metadata, Micro-habits & Source Text
                    ..._buildTitleAndNotesSection(l10n, theme, colors),

                    // 4. Event Time, Lead Reminder & Alarm Time Section
                    ..._buildScheduleSection(l10n, colors),
                    const SizedBox(height: 14),

                    // 5. Category Selection & Recurrence Setting Card
                    _buildQuadrantAndRecurrenceSection(l10n, colors),
                    const SizedBox(height: 14),

                    // 6-8. Bidirectional Links, Context Trigger, Attachments & Media
                    ..._buildLinksAndMediaSection(l10n, colors),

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
