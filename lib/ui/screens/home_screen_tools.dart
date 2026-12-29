part of 'home_screen.dart';

/// Media playback/preview, workspace tool switching, command palette, global
/// keyboard shortcuts, and inline search bar for [HomeScreen].
extension _HomeScreenTools on _HomeScreenState {
  void _confirmClearCompleted() {
    if (!mounted || !_runtimeActive || _confirmClearCompletedOpen) return;
    _confirmClearCompletedOpen = true;
    unawaited(
      confirmAndClearCompletedTasks(
        context,
        ref,
        ref.read(remindersProvider),
      ).whenComplete(() {
        _confirmClearCompletedOpen = false;
      }),
    );
  }

  Future<void> _stopPlaybackManually() async {
    try {
      await _releasePlayback();
    } catch (_) {}
    if (mounted && _runtimeActive) {
      final l10n = AppLocalizations.of(context);
      InlineFeedback.of(context).hideCurrentSnackBar();
      InlineFeedback.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          content: Text(l10n.get('playbackStopped')),
        ),
        dismissAfter: const Duration(seconds: 3),
      );
    }
  }

  Future<void> _playAudio(
    String recordId,
    String path,
    AppLocalizations l10n,
  ) => _serializePlayback(() async {
    if (!_runtimeActive) return;
    if (_playingRecordId == recordId) {
      await _stopPlaybackManually();
      return;
    }
    try {
      await _releasePlayback();
      if (!_runtimeActive) return;
      // This playback control has no position indicator to update.
      final player = AudioPlayer()..positionUpdater = null;
      _audioPlayer = player;
      _playingRecordId = recordId;
      var completed = false;
      _playerCompleteSubscription = player.onPlayerComplete.listen((_) {
        completed = true;
        unawaited(
          _serializePlayback(() async {
            if (identical(_audioPlayer, player)) await _releasePlayback();
          }).catchError((Object _) {}),
        );
      });
      await player.play(DeviceFileSource(path));
      if (!mounted || completed || !_runtimeActive) return;
      final feedback = InlineFeedback.of(context);
      final message = SnackBar(
        duration: const Duration(seconds: 6),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        content: Text(l10n.get('playingAudio')),
        action: SnackBarAction(
          label: l10n.get('stopPlayback'),
          onPressed: () => unawaited(
            _serializePlayback(() async {
              if (identical(_audioPlayer, player)) {
                await _stopPlaybackManually();
              }
            }),
          ),
        ),
      );
      _dismissPlaybackFeedback = () => feedback.hideSnackBar(message);
      feedback.showSnackBar(message);
    } catch (_) {
      try {
        await _releasePlayback();
      } catch (_) {}
      if (mounted && _runtimeActive) {
        InlineFeedback.of(context).showSnackBar(
          SnackBar(content: Text(l10n.get('audioPlaybackFailed'))),
          tone: FeedbackTone.error,
        );
      }
    }
  });

  void _playMedia(String recordId) async {
    if (!mounted || !_runtimeActive || _openingMediaPreview) return;
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(mediaRecordsProvider.notifier).ready;
    } catch (_) {
      return;
    }
    if (!mounted || !_runtimeActive) return;
    final media = ref.read(mediaRecordByIdProvider)[recordId];
    if (media == null) {
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(l10n.get('mediaUnavailable'))),
        tone: FeedbackTone.warning,
      );
      return;
    }

    final mediaPath = await _mediaStore.resolvePath(media.contentOrPath);
    if (!mounted || !_runtimeActive) return;
    if (media.type == 'audio') {
      await _playAudio(recordId, mediaPath, l10n);
    } else if (media.type == 'image') {
      _openingMediaPreview = true;
      await showWorkspaceImagePreviewDialog(
        context,
        mediaPath,
      ).whenComplete(() => _openingMediaPreview = false);
    } else if (media.type == 'file') {
      _openingMediaPreview = true;
      await showWorkspaceFilePreviewDialog(
        context,
        mediaPath,
        isActive: () => mounted && _runtimeActive,
      ).whenComplete(() => _openingMediaPreview = false);
    } else if (media.type == 'video') {
      unawaited(
        openWorkspaceVideoExternally(
          context,
          mediaPath,
          isActive: () => mounted && _runtimeActive,
        ),
      );
    }
  }

  void _selectTool(_WorkspaceTool tool) {
    if (!mounted || !_runtimeActive || _toolBlocked) return;
    _updateState(() => _activeTool = tool);
  }

  void _openFocusMode() => _selectTool(_WorkspaceTool.focus);

  void _openSpacedRepetitionSheet() {
    if (_toolBlocked) return;
    _preferredReviewId = null;
    _selectTool(_WorkspaceTool.review);
  }

  void _openNoticeReview(Reminder reminder) {
    if (!mounted || !_runtimeActive || _toolBlocked) return;
    final current = ref.read(remindersByIdProvider)[reminder.id];
    if (current == null ||
        !current.reviewNotificationsEnabled ||
        !ref.read(spacedRepetitionServiceProvider).isDue(current)) {
      return;
    }
    _preferredReviewId = current.id;
    _selectTool(_WorkspaceTool.review);
  }

  void _openContextDigest() => _selectTool(_WorkspaceTool.digest);

  IconData _getContextProfileIcon(ContextProfile profile) {
    switch (profile) {
      case ContextProfile.office:
        return Icons.apartment_rounded;
      case ContextProfile.deepWork:
        return Icons.psychology_rounded;
      case ContextProfile.home:
        return Icons.home_rounded;
      case ContextProfile.commute:
        return Icons.directions_subway_rounded;
      case ContextProfile.general:
        return Icons.tune_rounded;
    }
  }

  Future<void> _exportCsvData() async {
    _selectTool(_WorkspaceTool.export);
  }

  void _closeWorkspaceTool() {
    if (!mounted || _toolBlocked) return;
    _updateState(() => _activeTool = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _runtimeActive &&
          _activeTool == null &&
          !_isSearchOpen &&
          ModalRoute.of(context)?.isCurrent == true) {
        _shortcutFocus.requestFocus();
      }
    });
  }

  void _setExportBusy(bool value) {
    if (mounted) _updateState(() => _exportBusy = value);
  }

  void _showMultiAgentGoalDialog() => _selectTool(_WorkspaceTool.agent);

  Future<void> _discardAgentDraft() async {
    if (_agentBusy || _discardDialogOpen || !_runtimeActive) return;
    _discardDialogOpen = true;
    final loc = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(loc.get('unsavedChangesTitle')),
        content: Text(loc.get('agentDiscardMessage')),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(loc.get('keepEditing')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(loc.get('discardChanges')),
          ),
        ],
      ),
    );
    _discardDialogOpen = false;
    if (discard == true && _runtimeActive) _agentGoal.clear();
  }

  Future<void> _submitAgentGoal() async {
    if (_agentBusy ||
        !_runtimeActive ||
        isImeComposing(_agentGoal) ||
        _agentGoal.text.trim().isEmpty) {
      return;
    }
    final submitted = _agentGoal.text;
    _updateState(() => _agentBusy = true);
    try {
      await ref
          .read(homeControllerProvider.notifier)
          .processWithMultiAgent(submitted.trim());
      if (_runtimeActive && _agentGoal.text == submitted) _agentGoal.clear();
    } catch (_) {
      // HomeState exposes the current-session failure; preserve the retry draft.
    } finally {
      if (mounted) _updateState(() => _agentBusy = false);
    }
  }

  Future<void> _runDynamicUrgencyScan() async {
    if (!mounted || !_runtimeActive) return;
    final l10n = AppLocalizations.of(context);
    try {
      final result = await ref
          .read(remindersProvider.notifier)
          .scanAndApplyDynamicUrgency();
      if (!mounted || !_runtimeActive) return;
      final message =
          '${l10n.get('dynamicPromotedCount')}: ${result.changed}'
          '${result.nativeSyncFailures > 0 ? '\n${l10n.get('reminderNativeSyncFailed')}' : ''}';
      InlineFeedback.of(context).showSnackBar(
        SnackBar(content: Text(message)),
        tone: result.nativeSyncFailures > 0
            ? FeedbackTone.warning
            : FeedbackTone.info,
        dismissAfter: result.nativeSyncFailures > 0
            ? null
            : const Duration(seconds: 5),
      );
    } catch (_) {
      if (!mounted || !_runtimeActive) return;
      InlineFeedback.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.get('dynamicScanFailed'))));
    }
  }

  void _openSettings() {
    if (!mounted || !_runtimeActive || _toolBlocked) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const PreferencesScreen()),
    );
  }

  String _contextProfileLabel(AppLocalizations l10n, ContextProfile profile) =>
      l10n.get(switch (profile) {
        ContextProfile.general => 'profileGeneral',
        ContextProfile.office => 'profileOffice',
        ContextProfile.deepWork => 'profileDeepWork',
        ContextProfile.home => 'profileHome',
        ContextProfile.commute => 'profileCommute',
      });

  Future<void> _showContextProfilePicker() async {
    if (!mounted || !_runtimeActive || _toolBlocked) return;
    final l10n = AppLocalizations.of(context);
    final currentProfile = ref.read(contextProfileProvider);
    final selected = await showDialog<ContextProfile>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        key: const ValueKey('context-profile-picker-dialog'),
        title: Text(l10n.get('contextProfileSwitch')),
        children: [
          for (final profile in ContextProfile.values)
            SimpleDialogOption(
              key: ValueKey('pick-profile-${profile.name}'),
              onPressed: () => Navigator.pop(dialogContext, profile),
              child: Row(
                children: [
                  Icon(
                    _getContextProfileIcon(profile),
                    size: 18,
                    color: profile == currentProfile
                        ? Theme.of(dialogContext).colorScheme.primary
                        : null,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(_contextProfileLabel(l10n, profile))),
                  if (profile == currentProfile)
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: Theme.of(dialogContext).colorScheme.primary,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (!mounted || !_runtimeActive || selected == null) return;
    try {
      await ref.read(contextProfileProvider.notifier).setProfile(selected);
    } catch (_) {
      if (!mounted || !_runtimeActive) return;
      InlineFeedback.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.get('reminderUpdateFailed'))));
    }
  }

  bool _openCommandPalette() {
    if (!_runtimeActive ||
        _toolBlocked ||
        _commandPaletteOpen ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _commandPaletteOpen = true;
    final l10n = AppLocalizations.of(context);
    final isImmersive = ref.read(immersiveModeProvider);
    final currentProfile = ref.read(contextProfileProvider);
    final pendingSharedCount = SharedTextInbox.count(
      ref.read(workspaceDraftsProvider),
    );
    final lang = l10n.locale.languageCode;
    final secWorkflow = l10n.get('commandSectionWorkflow');
    final secPlanning = l10n.get('commandSectionPlanning');
    final secMaintenance = l10n.get('commandSectionMaintenance');
    final secTasks = l10n.get('commandSectionTasks');

    List<CommandPaletteAction> searchWorkspaceTasks(String query) {
      final matches = ref
          .read(taskSearchIndexProvider)
          .search(query, includeAllWhenEmpty: false);
      if (matches.isEmpty) return const [];
      return [
        for (final task in matches.take(8))
          CommandPaletteAction(
            id: 'task:${task.id}',
            title: task.taskTitle,
            subtitle: [
              if (task.details.project.isNotEmpty) '@${task.details.project}',
              if (task.triggerTime != null)
                formatLocalDateTime(task.triggerTime!),
              if (task.details.tags.isNotEmpty)
                task.details.tags.take(2).map((t) => '#$t').join(' '),
              if (task.details.project.isEmpty &&
                  task.triggerTime == null &&
                  task.details.tags.isEmpty)
                l10n.get('cat${task.quadrantLevel}'),
            ].join(' · '),
            icon: task.isCompleted
                ? Icons.task_alt_rounded
                : AppTheme.quadrantIcon(task.quadrantLevel),
            section: secTasks,
            onExecute: () {
              if (!mounted || !_runtimeActive) return;
              final fresh = ref.read(remindersByIdProvider)[task.id];
              if (fresh == null || !fresh.isVisible) return;
              Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => TaskDetailScreen(
                    task: fresh,
                    onPlayMedia: fresh.recordId == null
                        ? null
                        : () => _playMedia(fresh.recordId!),
                  ),
                ),
              );
            },
          ),
      ];
    }

    CommandPaletteDialog.show(
      context,
      [
        // Core everyday workflow actions
        CommandPaletteAction(
          id: 'quick_capture',
          title: l10n.get('quickCaptureAction'),
          subtitle: l10n.get('commandQuickCaptureDesc'),
          icon: Icons.add_task_rounded,
          shortcut: 'N',
          section: secWorkflow,
          onExecute: () => ref.read(captureInputCommandProvider).focus?.call(),
        ),
        CommandPaletteAction(
          id: 'search',
          title: l10n.get('searchResults'),
          subtitle: l10n.get('searchHint'),
          icon: Icons.search_rounded,
          shortcut: '/',
          section: secWorkflow,
          onExecute: _openSearch,
        ),
        CommandPaletteAction(
          id: 'focus',
          title: l10n.get('focusTitle'),
          subtitle: l10n.get(isImmersive ? 'focusOn' : 'focusOff'),
          icon: isImmersive ? Icons.shield_rounded : Icons.shield_outlined,
          shortcut: 'F',
          section: secWorkflow,
          onExecute: _openFocusMode,
        ),
        CommandPaletteAction(
          id: 'planning',
          title: planningText(context, 'planning'),
          subtitle: planningText(context, 'planningHint'),
          icon: Icons.event_repeat_rounded,
          shortcut: '/plans',
          section: secWorkflow,
          onExecute: () => _selectTool(_WorkspaceTool.planning),
        ),
        CommandPaletteAction(
          id: 'agent',
          title: l10n.get('multiAgentTitle'),
          subtitle: l10n.get('multiAgentDesc'),
          icon: Icons.auto_awesome_outlined,
          shortcut: '/agent',
          section: secWorkflow,
          onExecute: _showMultiAgentGoalDialog,
        ),
        CommandPaletteAction(
          id: 'scan_urgency',
          title: l10n.get('scanDynamicUrgency'),
          subtitle: l10n.get('scanDynamicUrgencyDesc'),
          icon: Icons.bolt_outlined,
          shortcut: 'U',
          section: secWorkflow,
          onExecute: () => unawaited(_runDynamicUrgencyScan()),
        ),
        CommandPaletteAction(
          id: 'dashboard',
          title: l10n.get('dashboardTitle'),
          subtitle: l10n.get('taskCompletion'),
          icon: Icons.bar_chart_rounded,
          shortcut: 'B',
          section: secWorkflow,
          onExecute: () => _selectTool(_WorkspaceTool.dashboard),
        ),
        CommandPaletteAction(
          id: 'context_profile',
          title: l10n.get('contextProfileSwitch'),
          subtitle: _contextProfileLabel(l10n, currentProfile),
          icon: _getContextProfileIcon(currentProfile),
          section: secWorkflow,
          onExecute: () => unawaited(_showContextProfilePicker()),
        ),
        // Structured study, review, and knowledge tools
        CommandPaletteAction(
          id: 'study',
          title: l10n.get('studyTitle'),
          subtitle: l10n.get('studyIntro'),
          icon: Icons.auto_stories_outlined,
          shortcut: '/study',
          section: secPlanning,
          onExecute: () => _selectTool(_WorkspaceTool.study),
        ),
        CommandPaletteAction(
          id: 'learning-queue',
          title: l10n.get('learningQueueTitle'),
          subtitle: l10n.get('learningBudgetHint'),
          icon: Icons.menu_book_outlined,
          section: secPlanning,
          onExecute: () => _selectTool(_WorkspaceTool.learning),
        ),
        CommandPaletteAction(
          id: 'cards',
          title: l10n.get('spacedRepetitionTitle'),
          subtitle: l10n.get('spacedRepetitionSubtitle'),
          icon: Icons.school_outlined,
          shortcut: 'R',
          section: secPlanning,
          onExecute: _openSpacedRepetitionSheet,
        ),
        CommandPaletteAction(
          id: 'graph',
          title: l10n.get('knowledgeGraphTitle'),
          subtitle: l10n.get('knowledgeGraphSubtitle'),
          icon: Icons.hub_outlined,
          shortcut: 'G',
          section: secPlanning,
          onExecute: () => _selectTool(_WorkspaceTool.graph),
        ),
        CommandPaletteAction(
          id: 'digest',
          title: l10n.get('contextDigestTitle'),
          subtitle: l10n.get('contextDigestDesc'),
          icon: Icons.summarize_outlined,
          shortcut: 'C',
          section: secPlanning,
          onExecute: _openContextDigest,
        ),
        CommandPaletteAction(
          id: 'shared_drafts',
          title: sharedTextLabel(lang, 'title'),
          subtitle: pendingSharedCount > 0
              ? l10n
                    .get('pendingSharedDrafts')
                    .replaceAll('{count}', '$pendingSharedCount')
              : sharedTextLabel(lang, 'hint'),
          icon: Icons.inbox_outlined,
          section: secPlanning,
          onExecute: () => openSharedTextInbox(context, ref),
        ),
        // Maintenance, export, and system settings
        CommandPaletteAction(
          id: 'export',
          title: l10n.get('exportExcel'),
          subtitle: l10n.get('exportExcelDesc'),
          icon: Icons.table_chart_outlined,
          shortcut: 'E',
          section: secMaintenance,
          onExecute: _exportCsvData,
        ),
        CommandPaletteAction(
          id: 'clear_notices',
          title: l10n.get('clearAllNotices'),
          subtitle: l10n.get('commandClearNoticesDesc'),
          icon: Icons.notifications_off_outlined,
          section: secMaintenance,
          onExecute: _clearAllNotices,
        ),
        CommandPaletteAction(
          id: 'clear_completed',
          title: l10n.get('clearCompletedTitle'),
          subtitle: l10n.get('clearCompleted'),
          icon: Icons.cleaning_services_outlined,
          section: secMaintenance,
          onExecute: _confirmClearCompleted,
        ),
        CommandPaletteAction(
          id: 'shortcuts',
          title: shortcutsText(lang, 'title'),
          subtitle: shortcutsText(lang, 'paletteDesc'),
          icon: Icons.keyboard_command_key_rounded,
          shortcut: '?',
          section: secMaintenance,
          onExecute: _openShortcutsDialog,
        ),
        CommandPaletteAction(
          id: 'settings',
          title: l10n.get('settings'),
          subtitle: l10n.get('commandSettingsDesc'),
          icon: Icons.settings_outlined,
          shortcut: ',',
          section: secMaintenance,
          onExecute: _openSettings,
        ),
      ],
      searchTasks: searchWorkspaceTasks,
    ).whenComplete(() {
      _commandPaletteOpen = false;
    });
    return true;
  }

  void _openShortcutsDialog() {
    if (!mounted ||
        !_runtimeActive ||
        _toolBlocked ||
        _shortcutsDialogOpen ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _shortcutsDialogOpen = true;
    KeyboardShortcutsDialog.show(context).whenComplete(() {
      _shortcutsDialogOpen = false;
      if (mounted &&
          _runtimeActive &&
          _activeTool == null &&
          !_isSearchOpen &&
          ModalRoute.of(context)?.isCurrent == true) {
        _shortcutFocus.requestFocus();
      }
    });
  }

  void _handleGlobalKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent ||
        !_runtimeActive ||
        _toolBlocked ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    final primaryFocus = FocusManager.instance.primaryFocus;
    final focusContext = primaryFocus?.context;
    final isTyping =
        focusContext != null &&
        (focusContext.widget is EditableText ||
            focusContext.findAncestorWidgetOfExactType<EditableText>() != null);

    final editable = focusContext?.widget is EditableText
        ? focusContext!.widget as EditableText
        : focusContext?.findAncestorWidgetOfExactType<EditableText>();
    final composing = editable?.controller.value.composing;
    if (composing != null && composing.isValid && !composing.isCollapsed) {
      return;
    }

    final isAlt = HardwareKeyboard.instance.isAltPressed;
    final isCtrl = PlatformShortcuts.isPrimaryCommandModifier(
      isControlPressed: HardwareKeyboard.instance.isControlPressed,
      isMetaPressed: HardwareKeyboard.instance.isMetaPressed,
      isAltPressed: isAlt,
    );

    if (event.logicalKey == LogicalKeyboardKey.escape &&
        _activeTool != null &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      _closeWorkspaceTool();
      return;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape && _isSearchOpen) {
      _closeSearch();
      return;
    }
    if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyF) {
      _openSearch();
      return;
    }

    // Ctrl+K / Cmd+K -> Command Palette
    if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyK) {
      _openCommandPalette();
      return;
    }
    if (isCtrl && event.logicalKey == LogicalKeyboardKey.keyN) {
      ref.read(captureInputCommandProvider).focus?.call();
      return;
    }

    if (isTyping ||
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        isAlt) {
      return;
    }

    final isQuestionKey =
        event.character == '?' ||
        event.logicalKey == LogicalKeyboardKey.question ||
        (event.logicalKey == LogicalKeyboardKey.slash &&
            HardwareKeyboard.instance.isShiftPressed);
    if (isQuestionKey) {
      _openShortcutsDialog();
    } else if (event.logicalKey == LogicalKeyboardKey.slash) {
      _openSearch();
    } else if (event.logicalKey == LogicalKeyboardKey.keyN) {
      ref.read(captureInputCommandProvider).focus?.call();
    } else if (!_isSearchOpen &&
        _activeTool == null &&
        event.logicalKey == LogicalKeyboardKey.digit1) {
      _switchWorkspaceView('today');
    } else if (!_isSearchOpen &&
        _activeTool == null &&
        event.logicalKey == LogicalKeyboardKey.digit2) {
      _switchWorkspaceView('future');
    } else if (!_isSearchOpen &&
        _activeTool == null &&
        event.logicalKey == LogicalKeyboardKey.digit3) {
      _switchWorkspaceView('all');
    } else if (!_isSearchOpen &&
        _activeTool == null &&
        event.logicalKey == LogicalKeyboardKey.digit4) {
      _switchWorkspaceView('board');
    } else if (event.logicalKey == LogicalKeyboardKey.keyG) {
      _selectTool(_WorkspaceTool.graph);
    } else if (event.logicalKey == LogicalKeyboardKey.keyC) {
      _openContextDigest();
    } else if (event.logicalKey == LogicalKeyboardKey.keyU) {
      unawaited(_runDynamicUrgencyScan());
    } else if (event.logicalKey == LogicalKeyboardKey.keyF) {
      _openFocusMode();
    } else if (event.logicalKey == LogicalKeyboardKey.keyR) {
      _openSpacedRepetitionSheet();
    } else if (event.logicalKey == LogicalKeyboardKey.keyB) {
      _selectTool(_WorkspaceTool.dashboard);
    } else if (event.logicalKey == LogicalKeyboardKey.keyE) {
      _exportCsvData();
    } else if (event.logicalKey == LogicalKeyboardKey.comma) {
      _openSettings();
    }
  }

  bool _openSearch() {
    if (!mounted ||
        !_runtimeActive ||
        _toolBlocked ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _updateState(() {
      _activeTool = null;
      _isSearchOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _isSearchOpen &&
          _runtimeActive &&
          ModalRoute.of(context)?.isCurrent == true) {
        _searchFocus.requestFocus();
      }
    });
    return true;
  }

  bool _openSearchWithQuery(String query, {String? filterName}) {
    final trimmed = query.trim();
    final filter = switch (filterName) {
      'overdue' => TaskSearchFilter.overdue,
      'today' => TaskSearchFilter.today,
      'pending' => TaskSearchFilter.pending,
      'completed' => TaskSearchFilter.completed,
      'all' => TaskSearchFilter.all,
      _ => null,
    };
    if (trimmed.isEmpty && filter == null) return _openSearch();
    if (!mounted ||
        !_runtimeActive ||
        _toolBlocked ||
        ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _searchDebounce?.cancel();
    _pendingSearch = null;
    _searchController.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    _updateState(() {
      _activeTool = null;
      _isSearchOpen = true;
      _searchQuery = trimmed;
      _requestedSearchFilter = filter ?? TaskSearchFilter.all;
      _searchFilterRevision++;
    });
    return true;
  }

  void _setSearchQueryInPlace(String query) {
    if (!mounted || !_runtimeActive) return;
    final trimmed = query.trim();
    _searchDebounce?.cancel();
    _pendingSearch = null;
    _searchController.value = TextEditingValue(
      text: trimmed,
      selection: TextSelection.collapsed(offset: trimmed.length),
    );
    _searchKeyboard.reset();
    _updateState(() {
      _activeTool = null;
      _isSearchOpen = true;
      _searchQuery = trimmed;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _searchKeyboard.reset();
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    if (!mounted || !_runtimeActive) return;
    _searchDebounce?.cancel();
    _pendingSearch = null;
    _searchKeyboard.reset();
    _updateState(() {
      _isSearchOpen = false;
      _searchController.clear();
      _searchQuery = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _runtimeActive &&
          !_isSearchOpen &&
          _activeTool == null &&
          ModalRoute.of(context)?.isCurrent == true) {
        _shortcutFocus.requestFocus();
      }
    });
  }

  // A composition can end without a text change. TextField.onChanged misses
  // that commit, whereas the controller also reports composing range changes.
  void _onSearchEditingChanged() {
    if (!mounted || !_runtimeActive || !_isSearchOpen) return;
    if (isImeComposing(_searchController)) {
      _searchDebounce?.cancel();
      _pendingSearch = null;
      return;
    }
    final query = _searchController.text.trim();
    if (query == _pendingSearch) return;
    _searchDebounce?.cancel();
    _pendingSearch = null;
    if (query == _searchQuery) return;
    if (query.isEmpty) return _commitSearch();
    _pendingSearch = query;
    _searchDebounce = Timer(const Duration(milliseconds: 150), _commitSearch);
  }

  void _commitSearch() {
    _searchDebounce?.cancel();
    _pendingSearch = null;
    if (!mounted ||
        !_runtimeActive ||
        !_isSearchOpen ||
        isImeComposing(_searchController)) {
      return;
    }
    final query = _searchController.text.trim();
    if (_searchQuery != query) _updateState(() => _searchQuery = query);
  }

  Widget _buildSearchBar(BuildContext context, AppLocalizations l10n) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide.none,
    );
    return Center(
      child: WorkspaceFrame(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Focus(
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                return KeyEventResult.ignored;
              }
              if (isImeComposing(_searchController)) {
                return KeyEventResult.ignored;
              }
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowDown) {
                return _searchKeyboard.move(1)
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored;
              }
              if (key == LogicalKeyboardKey.arrowUp) {
                return _searchKeyboard.move(-1)
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored;
              }
              if ((key == LogicalKeyboardKey.enter ||
                      key == LogicalKeyboardKey.numpadEnter) &&
                  _searchKeyboard.highlightedIndex >= 0) {
                return _searchKeyboard.openHighlighted()
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
            key: const ValueKey('task-search-field'),
            controller: _searchController,
            focusNode: _searchFocus,
            autofocus: true,
            contextMenuBuilder: buildEditableTextMenu,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 15),
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: l10n.get('searchHint'),
              hintStyle: TextStyle(
                fontSize: 14,
                color: colors.onSurfaceVariant,
              ),
              filled: true,
              fillColor: colors.surfaceContainerLow,
              prefixIcon: IconButton(
                icon: const Icon(Icons.arrow_back, size: 20),
                tooltip: l10n.get('close'),
                onPressed: _closeSearch,
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (context, value, _) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        tooltip: l10n.get('clearSearch'),
                        onPressed: _clearSearch,
                      ),
              ),
              suffixIconConstraints: const BoxConstraints(),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(
                  color: colors.primary.withValues(alpha: 0.45),
                ),
              ),
            ),
            onSubmitted: (_) {
              if (_searchKeyboard.highlightedIndex >= 0) {
                _searchKeyboard.openHighlighted();
              } else {
                _commitSearch();
              }
            },
          ),
          ),
        ),
      ),
    );
  }
}
