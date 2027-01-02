part of 'home_screen.dart';

extension _HomeScreenChrome on _HomeScreenState {
  PreferredSizeWidget _buildHomeAppBar({
    required BuildContext context,
    required AppLocalizations l10n,
    required double toolbarInset,
    required List<Reminder> reminders,
    required SpacedRepetitionService spacedService,
    required int suppressedCount,
  }) => AppBar(
    toolbarHeight: MediaQuery.sizeOf(context).height < 520
        ? 46
        : kToolbarHeight,
    centerTitle: false,
    automaticallyImplyLeading: !_isSearchOpen,
    titleSpacing: _isSearchOpen ? 0 : 12 + toolbarInset,
    actionsPadding: _isSearchOpen || toolbarInset == 0
        ? null
        : EdgeInsetsDirectional.only(end: toolbarInset),
    title: _isSearchOpen
        ? _buildSearchBar(context, l10n)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Image(
                image: ResizeImage(
                  AssetImage('assets/app_icon.png'),
                  width: 84,
                  height: 84,
                ),
                width: 28,
                height: 28,
                filterQuality: FilterQuality.medium,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  l10n.get('appTitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              Consumer(
                builder: (context, ref, _) {
                  final isProcessing = ref.watch(
                    homeControllerProvider.select(
                      (state) => state.isProcessingInBackground,
                    ),
                  );
                  if (!isProcessing) return const SizedBox.shrink();
                  final colors = Theme.of(context).colorScheme;
                  final reduceMotion = MediaQuery.disableAnimationsOf(context);
                  return Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Semantics(
                      liveRegion: true,
                      label: l10n.get('statusBusy'),
                      excludeSemantics: true,
                      child: Container(
                        key: const ValueKey('home-analyzing-pill'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(
                            alpha: 0.78,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (reduceMotion)
                              Icon(
                                Icons.circle,
                                size: 7,
                                color: colors.onPrimaryContainer,
                              )
                            else
                              SizedBox(
                                width: 11,
                                height: 11,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: colors.onPrimaryContainer,
                                ),
                              ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.get('analyzingStatus'),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
    elevation: 0,
    backgroundColor: Colors.transparent,
    actions: _isSearchOpen
        ? null
        : [
            Consumer(
              builder: (context, ref, _) {
                final uiScale = ref.watch(uiScaleProvider);
                if ((uiScale - 1.0).abs() < 0.01) {
                  return const SizedBox.shrink();
                }
                final colors = Theme.of(context).colorScheme;
                final resetLabel = preferencesText(
                  l10n.locale.languageCode,
                  'uiScaleReset',
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Tooltip(
                    message: resetLabel,
                    child: TextButton(
                      key: const ValueKey('appbar-zoom-reset'),
                      onPressed: () =>
                          ref.read(uiScaleProvider.notifier).reset(),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        backgroundColor: colors.secondaryContainer.withValues(
                          alpha: 0.72,
                        ),
                        foregroundColor: colors.onSecondaryContainer,
                        shape: const StadiumBorder(),
                      ),
                      child: Semantics(
                        label: '$resetLabel (${(uiScale * 100).round()}%)',
                        excludeSemantics: true,
                        child: Text(
                          '${(uiScale * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTheme.tabularFigures,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.search_rounded),
              tooltip: l10n.get('searchHint'),
              onPressed: _openSearch,
            ),
            Consumer(
              builder: (context, ref, _) {
                final currentProfile = ref.watch(contextProfileProvider);
                final showProfileButton =
                    currentProfile != ContextProfile.general ||
                    suppressedCount > 0 ||
                    reminders.any(
                      (r) => (r.contextTrigger?.isNotEmpty ?? false),
                    );
                if (!showProfileButton) return const SizedBox.shrink();
                return PopupMenuButton<ContextProfile>(
                  key: const ValueKey('home-context-profile-button'),
                  icon: Icon(
                    _getContextProfileIcon(currentProfile),
                    size: 20,
                    color: currentProfile == ContextProfile.general
                        ? null
                        : Theme.of(context).colorScheme.primary,
                  ),
                  tooltip: l10n.get('contextProfileSwitch'),
                  splashRadius: 18,
                  onSelected: (profile) async {
                    if (!mounted || !_runtimeActive) return;
                    try {
                      await ref
                          .read(contextProfileProvider.notifier)
                          .setProfile(profile);
                    } catch (_) {
                      if (!mounted || !_runtimeActive || !context.mounted) {
                        return;
                      }
                      InlineFeedback.of(context).showSnackBar(
                        SnackBar(
                          content: Text(l10n.get('reminderUpdateFailed')),
                        ),
                      );
                    }
                  },
                  itemBuilder: (context) {
                    return [
                      for (final entry in <(ContextProfile, IconData, String)>[
                        (
                          ContextProfile.general,
                          Icons.tune_rounded,
                          'profileGeneral',
                        ),
                        (
                          ContextProfile.office,
                          Icons.apartment_rounded,
                          'profileOffice',
                        ),
                        (
                          ContextProfile.deepWork,
                          Icons.psychology_rounded,
                          'profileDeepWork',
                        ),
                        (ContextProfile.home, Icons.home_rounded, 'profileHome'),
                        (
                          ContextProfile.commute,
                          Icons.directions_subway_rounded,
                          'profileCommute',
                        ),
                      ])
                        CheckedPopupMenuItem<ContextProfile>(
                          value: entry.$1,
                          checked: currentProfile == entry.$1,
                          child: Row(
                            children: [
                              Icon(entry.$2, size: 18),
                              const SizedBox(width: 8),
                              Expanded(child: Text(l10n.get(entry.$3))),
                            ],
                          ),
                        ),
                    ];
                  },
                );
              },
            ),
            ValueListenableBuilder<DateTime>(
              valueListenable: _noticeClock,
              builder: (context, _, child) {
                final count =
                    _reviewQueue
                        .read(reminders, spacedService, now: _noticeClock.value)
                        .due
                        .length +
                    suppressedCount;
                return Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: child,
                );
              },
              child: Consumer(
                builder: (context, ref, _) {
                  final isImmersive = ref.watch(immersiveModeProvider);
                  return IconButton(
                    icon: Icon(
                      isImmersive
                          ? Icons.shield_rounded
                          : Icons.more_horiz_rounded,
                    ),
                    tooltip: isImmersive
                        ? '${l10n.get('moreTools')} / ${l10n.get('focusOn')}'
                        : l10n.get('moreTools'),
                    onPressed: _openCommandPalette,
                  );
                },
              ),
            ),
            Consumer(
              builder: (context, ref, _) {
                final showIndicator = ref.watch(
                  notificationPermissionPolicyProvider.select(
                    (s) => s.shouldShowQuietIndicator,
                  ),
                );
                if (!showIndicator) return const SizedBox.shrink();
                return IconButton(
                  key: const ValueKey('home-notification-off-indicator'),
                  icon: Icon(
                    Icons.notifications_off_outlined,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  tooltip: notificationPromptText(
                    context,
                    'quietIndicatorTooltip',
                  ),
                  onPressed: () => ref
                      .read(notificationPermissionPolicyProvider.notifier)
                      .revealPromptIfNeeded(),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: l10n.get('settings'),
              onPressed: _openSettings,
            ),
            const SizedBox(width: 4),
          ],
  );

  Widget _buildNoticeBannerColumn(
    BuildContext context,
    List<Reminder> reminders,
  ) => ValueListenableBuilder<DateTime>(
    valueListenable: _noticeClock,
    builder: (context, tick, _) {
      final snapshot = _noticeSnapshot(reminders, tick);
      final visible = snapshot.visible;
      final missed = snapshot.missed;
      if (visible.isEmpty && missed.isEmpty) {
        return const SizedBox.shrink();
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ValueListenableBuilder<Set<String>>(
            valueListenable: _noticeOperations,
            builder: (context, busyIds, _) => ReminderNoticePanel(
              reminders: visible,
              now: snapshot.now,
              busyIds: busyIds,
              onDismiss: _dismissNotice,
              onDismissPhase: (r, {required upcoming}) =>
                  _dismissNotice(r, upcoming: upcoming),
              onOpen: (r) => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => TaskDetailScreen(
                    task: r,
                    onPlayMedia: r.recordId == null
                        ? null
                        : () => _playMedia(r.recordId!),
                  ),
                ),
              ),
              onSnooze: (r) => _actOnNotice(r, snooze: true),
              onSnoozeUntil: (r, until) {
                final at = DateTime.now();
                if (!until.isAfter(at)) return;
                _performNoticeAction(
                  r,
                  () => ref
                      .read(remindersProvider.notifier)
                      .snoozeOccurrence(
                        r,
                        now: at,
                        duration: until.difference(at),
                      ),
                  kind: _NoticeActionKind.snooze,
                );
              },
              onSkip: (r) => _performNoticeAction(
                r,
                () => ref.read(remindersProvider.notifier).skipOccurrence(r),
                kind: _NoticeActionKind.skip,
              ),
              onComplete: (r) => _actOnNotice(r, snooze: false),
              onReview: _toolBlocked ? null : _openNoticeReview,
            ),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _acknowledgingMissed,
            builder: (context, ackBusy, _) => MissedRemindersBar(
              reminders: missed,
              busy: ackBusy,
              onOpenMissed: _openMissedFilter,
              onAcknowledgeAll: () => _acknowledgeAllMissed(missed),
            ),
          ),
        ],
      );
    },
  );

  Widget? _buildActiveToolWidget(List<Reminder> digest) => switch (_activeTool) {
    _WorkspaceTool.focus => FocusModeSheet(
      key: const ValueKey('focus-tool'),
      embedded: true,
      onClose: _closeWorkspaceTool,
    ),
    _WorkspaceTool.export => DataExportSheet(
      key: const ValueKey('export-tool'),
      embedded: true,
      onClose: _closeWorkspaceTool,
      onBusyChanged: _setExportBusy,
    ),
    _WorkspaceTool.review => SpacedRepetitionSheet(
      key: const ValueKey('review-tool'),
      embedded: true,
      initialReminderId: _preferredReviewId,
      onClose: _closeWorkspaceTool,
      onCreateStudyPlan: () => _selectTool(_WorkspaceTool.study),
      onBusyChanged: (value) => _updateState(() => _toolBusy = value),
    ),
    _WorkspaceTool.digest => ContextDigestSheet(
      key: const ValueKey('digest-tool'),
      embedded: true,
      onClose: _closeWorkspaceTool,
      digestReminders: digest,
    ),
    _WorkspaceTool.graph => KnowledgeGraphScreen(
      key: const ValueKey('graph-tool'),
      embedded: true,
      onClose: _closeWorkspaceTool,
    ),
    _WorkspaceTool.dashboard => DashboardScreen(
      key: const ValueKey('dashboard-tool'),
      embedded: true,
      onClose: _closeWorkspaceTool,
      onBusyChanged: (value) => _updateState(() => _toolBusy = value),
    ),
    _WorkspaceTool.agent => AgentGoalPanel(
      key: const ValueKey('agent-tool'),
      controller: _agentGoal,
      busy: _agentBusy,
      onClose: _closeWorkspaceTool,
      onSubmit: _submitAgentGoal,
      onDiscard: _discardAgentDraft,
    ),
    _WorkspaceTool.study => StudyPlanPanel(
      key: const ValueKey('study-tool'),
      draft: _studyDraft,
      onClose: _closeWorkspaceTool,
      onReview: _openSpacedRepetitionSheet,
      onBusyChanged: (value) => _updateState(() => _toolBusy = value),
    ),
    _WorkspaceTool.learning => LearningQueuePanel(
      onClose: _closeWorkspaceTool,
    ),
    _WorkspaceTool.planning => PlanningPanel(onClose: _closeWorkspaceTool),
    null => null,
  };
}
