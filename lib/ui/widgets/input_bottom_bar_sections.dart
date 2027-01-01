part of 'input_bottom_bar.dart';

extension _InputBottomBarSections on _InputBottomBarState {
  Widget _buildTimeOptionsButton({
    required AppLocalizations l10n,
    required bool captureBusy,
    required DateTime? displayedTime,
  }) => PopupMenuButton<String>(
    key: const ValueKey('capture-time-options'),
    tooltip: l10n.get('quickChoose'),
    enabled: !captureBusy,
    icon: Icon(
      _memoOnly ? Icons.notes_outlined : Icons.schedule_outlined,
      color: displayedTime != null || _memoOnly
          ? Theme.of(context).colorScheme.primary
          : null,
    ),
    onSelected: (value) {
      final now = DateTime.now();
      switch (value) {
        case 'in30m':
          _selectTime(now.add(const Duration(minutes: 30)));
        case 'in1h':
          _selectTime(now.add(const Duration(hours: 1)));
        case 'evening':
          _selectTime(QuickReminderParser.tonight(now));
        case 'morning':
          _selectTime(QuickReminderParser.tomorrowMorning(now));
        case 'nextMonday':
          _selectTime(QuickReminderParser.nextMondayMorning(now));
        case 'custom':
          _pickQuickTime();
        case 'memo':
          _selectTime(null, memo: true);
        case 'reset':
          _selectTime(null);
      }
    },
    itemBuilder: (_) => [
      for (final entry in const {
        'in30m': 'quickIn30m',
        'in1h': 'quickIn1h',
        'evening': 'quickEvening',
        'morning': 'quickMorning',
        'nextMonday': 'quickNextMonday',
        'custom': 'quickChoose',
        'memo': 'memoOnly',
        'reset': 'quickReset',
      }.entries)
        PopupMenuItem(value: entry.key, child: Text(l10n.get(entry.value))),
    ],
  );

  Widget _buildMobileModeToggle({
    required AppLocalizations l10n,
    required bool isRecordingNow,
    required bool voiceMode,
    required bool captureBusy,
  }) => IconButton(
    key: const ValueKey('composer-mode-toggle'),
    icon: Icon(
      isRecordingNow && _pendingRecordingStart == null
          ? Icons.stop_circle_rounded
          : voiceMode
          ? Icons.keyboard_outlined
          : Icons.mic_none_rounded,
    ),
    tooltip: isRecordingNow && _pendingRecordingStart == null
        ? l10n.get('recordingClickStop')
        : l10n.get(voiceMode ? 'switchToText' : 'switchToVoice'),
    onPressed: isRecordingNow && _pendingRecordingStart == null
        ? () => ref.read(homeControllerProvider.notifier).toggleRecording()
        : captureBusy
        ? null
        : _toggleInputMode,
  );

  Widget _buildInputSurface({
    required BuildContext context,
    required AppLocalizations l10n,
    required ColorScheme colors,
    required bool isMobile,
    required bool isWindows,
    required bool compact,
    required bool voiceMode,
    required bool isRecording,
    required bool isRecordingNow,
    required bool isPreparingRecording,
    required bool idleVoiceTarget,
    required bool canHold,
    required bool accessibleNav,
    required bool enterSends,
    required String inputHint,
    required TextStyle inputStyle,
    required WindowsComposerLayout? windowsLayout,
  }) => RawGestureDetector(
    key: const ValueKey('composer-input-surface'),
    behavior: HitTestBehavior.translucent,
    gestures: {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            () => TapGestureRecognizer(),
            (instance) => instance
              ..onTap = () {
                if (!voiceMode && !isRecording && !_isTranscribing) {
                  _requestTextKeyboard();
                } else if (voiceMode &&
                    canHold &&
                    accessibleNav &&
                    !isRecording &&
                    !_isTranscribing) {
                  unawaited(_startAccessibleVoiceRecording());
                }
              }
              ..onSecondaryTapDown = isMobile && idleVoiceTarget && !voiceMode
                  ? (_) => _openEmptyEditMenu()
                  : null,
          ),
      if (canHold && voiceMode)
        _QuickVoiceHoldRecognizer:
            GestureRecognizerFactoryWithHandlers<_QuickVoiceHoldRecognizer>(
              () => _QuickVoiceHoldRecognizer(),
              (instance) => instance
                ..onLongPressStart = _startLongPressRecording
                ..onLongPressMoveUpdate = _moveLongPress
                ..onLongPressEnd = (_) {
                  unawaited(_finishLongPressRecording());
                }
                ..onLongPressCancel = _cancelLongPress,
            ),
      if (canHold && !voiceMode)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              // The explicit voice target responds quickly, while the text
              // field keeps the standard selection/hold timing. A short tap
              // never starts recording or sends audio to the provider.
              () => LongPressGestureRecognizer(),
              (instance) => instance
                ..onLongPressStart = _startLongPressRecording
                ..onLongPressMoveUpdate = _moveLongPress
                ..onLongPressEnd = (_) {
                  unawaited(_finishLongPressRecording());
                }
                ..onLongPressCancel = _cancelLongPress,
            ),
    },
    child:
        isMobile && (isRecording || isPreparingRecording || _isTranscribing)
        ? ConstrainedBox(
            constraints: BoxConstraints(minHeight: isMobile ? 48 : 0),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: colors.error,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(
                      l10n.get(
                        _isTranscribing
                            ? 'voiceTranscribing'
                            : isPreparingRecording
                            ? 'voicePreparing'
                            : _isLongPressRecording
                            ? !isRecordingNow
                                  ? 'voicePreparing'
                                  : switch (_voiceAction) {
                                      VoiceReleaseAction.save =>
                                        'voiceReleaseSave',
                                      VoiceReleaseAction.cancel =>
                                        'voiceReleaseCancel',
                                      VoiceReleaseAction.text =>
                                        'voiceReleaseText',
                                      VoiceReleaseAction.send =>
                                        'voiceReleaseSend',
                                    }
                            : 'recordingClickStop',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          )
        // iOS TextField's selection recognizer otherwise wins the
        // gesture arena before our hold-to-record recognizer. Only
        // the empty, unfocused surface delegates pointer gestures;
        // typing, selection and IME retain normal TextField behavior.
        : voiceMode
        ? Semantics(
            container: true,
            excludeSemantics: true,
            button: true,
            label: l10n.get('holdToTalk'),
            onTap: canHold && accessibleNav
                ? () => unawaited(_startAccessibleVoiceRecording())
                : null,
            child: Container(
              key: const ValueKey('composer-voice-pad'),
              alignment: Alignment.center,
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Text(
                l10n.get('holdToTalk'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          )
        : IgnorePointer(
            ignoring: isMobile && idleVoiceTarget,
            child: CallbackShortcuts(
              bindings: {
                if (!isMobile &&
                    _isLongPressRecording &&
                    !_isFinishingLongPress)
                  const SingleActivator(LogicalKeyboardKey.escape):
                      _cancelLongPress,
                const SingleActivator(LogicalKeyboardKey.enter): enterSends
                    ? _submitText
                    : _insertLineBreak,
                const SingleActivator(LogicalKeyboardKey.numpadEnter):
                    enterSends ? _submitText : _insertLineBreak,
                const SingleActivator(LogicalKeyboardKey.enter, shift: true):
                    _insertLineBreak,
                const SingleActivator(
                  LogicalKeyboardKey.numpadEnter,
                  shift: true,
                ): _insertLineBreak,
              },
              child: Container(
                key: const ValueKey('composer-text-frame'),
                alignment: isMobile
                    ? Alignment.center
                    : isWindows && !windowsLayout!.expanded
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.topStart,
                constraints: BoxConstraints(
                  minHeight: isMobile
                      ? 48
                      : isWindows
                      ? 44
                      : compact
                      ? 84
                      : 132,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: isWindows
                      ? 10
                      : compact
                      ? 8
                      : 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Semantics(
                  label: _textController.text.isEmpty ? inputHint : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: isMobile || isWindows
                          ? 0
                          : compact
                          ? 68
                          : 112,
                    ),
                    child: Stack(
                      alignment: isMobile
                          ? Alignment.center
                          : isWindows && !windowsLayout!.expanded
                          ? AlignmentDirectional.centerStart
                          : AlignmentDirectional.topStart,
                      children: [
                        if (_textController.text.isEmpty &&
                            (isMobile || isWindows || !_focusNode.hasFocus))
                          Positioned.fill(
                            child: IgnorePointer(
                              child: ExcludeSemantics(
                                child: Align(
                                  alignment: isWindows
                                      ? AlignmentDirectional.centerStart
                                      : Alignment.center,
                                  child: Text(
                                    inputHint,
                                    key: const ValueKey('composer-placeholder'),
                                    textAlign: isWindows
                                        ? TextAlign.start
                                        : TextAlign.center,
                                    maxLines: isMobile || isWindows ? 1 : 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: inputStyle.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        TextField(
                          controller: _textController,
                          focusNode: _focusNode,
                          contextMenuBuilder: buildEditableTextMenu,
                          readOnly:
                              !isMobile &&
                              (isRecording ||
                                  isPreparingRecording ||
                                  _isTranscribing),
                          minLines: isMobile
                              ? 1
                              : isWindows
                              ? windowsLayout!.minLines
                              : compact
                              ? 2
                              : 4,
                          maxLines: isMobile
                              ? 4
                              : isWindows
                              ? windowsLayout!.maxLines
                              : compact
                              ? 4
                              : 8,
                          textAlign: isMobile
                              ? TextAlign.center
                              : TextAlign.start,
                          textAlignVertical:
                              isMobile ||
                                  (isWindows && !windowsLayout!.expanded)
                              ? TextAlignVertical.center
                              : TextAlignVertical.top,
                          keyboardType: TextInputType.multiline,
                          textInputAction: enterSends
                              ? TextInputAction.send
                              : TextInputAction.newline,
                          style: inputStyle,
                          strutStyle: StrutStyle(
                            fontSize: inputStyle.fontSize,
                            height: inputStyle.height,
                            leadingDistribution: TextLeadingDistribution.even,
                            forceStrutHeight: true,
                          ),
                          // Keep the editor free of InputDecorator baseline
                          // and helper spacing; the visible frame owns centering.
                          decoration: null,
                          onSubmitted: enterSends ? (_) => _submitText() : null,
                        ),
                        if (!isMobile &&
                            (isRecording ||
                                isPreparingRecording ||
                                _isTranscribing))
                          Positioned.fill(
                            child: ColoredBox(
                              color: colors.surfaceContainerLowest,
                              child: Center(
                                child: Text(
                                  l10n.get(
                                    _isTranscribing
                                        ? 'voiceTranscribing'
                                        : isPreparingRecording
                                        ? 'voicePreparing'
                                        : _voiceAction ==
                                              VoiceReleaseAction.cancel
                                        ? 'voiceReleaseCancel'
                                        : 'desktopReleaseHint',
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: isWindows ? 1 : null,
                                  overflow: isWindows
                                      ? TextOverflow.ellipsis
                                      : null,
                                  style: inputStyle.copyWith(
                                    color: colors.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
  );

  Widget _buildAttachmentButton({
    required AppLocalizations l10n,
    required bool isMobile,
    required bool captureBusy,
  }) => IconButton(
    key: const ValueKey('composer-attachment'),
    constraints: isMobile
        ? null
        : const BoxConstraints.tightFor(width: 44, height: 44),
    icon: Icon(
      isMobile ? Icons.add_circle_outline_rounded : Icons.attach_file_rounded,
    ),
    tooltip: l10n.get('uploadMaterial'),
    onPressed: captureBusy ? null : () => _showMediaOptionsSheet(context),
  );

  Widget _buildSendButton({
    required AppLocalizations l10n,
    required ColorScheme colors,
    required bool isMobile,
    required bool isWindows,
    required WindowsComposerLayout? windowsLayout,
    required bool captureBusy,
    required bool voiceMode,
  }) => Container(
    key: const ValueKey('composer-send'),
    margin: const EdgeInsets.only(left: 4),
    child: ValueListenableBuilder<TextEditingValue>(
      valueListenable: _textController,
      builder: (context, value, _) {
        final composing = value.composing;
        final isComposing = composing.isValid && !composing.isCollapsed;
        final onSend =
            value.text.trim().isEmpty || isComposing || captureBusy || voiceMode
            ? null
            : _submitText;
        if (!isMobile) {
          if (isWindows && windowsLayout!.iconSend) {
            return SizedBox.square(
              dimension: 44,
              child: IconButton.filled(
                onPressed: onSend,
                tooltip: l10n.get('send'),
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
              ),
            );
          }
          final button = FilledButton(
            onPressed: onSend,
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              minimumSize: const Size(88, 44),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              l10n.get('send'),
              maxLines: isWindows ? 1 : null,
              overflow: isWindows ? TextOverflow.ellipsis : null,
            ),
          );
          return isWindows
              ? SizedBox(width: 88, height: 44, child: button)
              : button;
        }
        return IconButton(
          icon: const Icon(Icons.arrow_upward_rounded, size: 18),
          style: IconButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            padding: const EdgeInsets.all(7),
            shape: const CircleBorder(),
          ),
          tooltip: l10n.get('send'),
          onPressed: onSend,
        );
      },
    ),
  );

  Widget _buildDesktopVoiceButton({
    required AppLocalizations l10n,
    required bool isRecording,
    required bool isPreparingRecording,
  }) => RecordingPulse(
    active: isRecording,
    child: IconButton(
      key: const ValueKey('composer-desktop-voice'),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      icon: Icon(
        isRecording ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
      ),
      tooltip: l10n.get(isRecording ? 'desktopVoiceStop' : 'recordingStart'),
      onPressed:
          isPreparingRecording ||
              _isTranscribing ||
              _submitting ||
              _resolvingPending
          ? null
          : _toggleDesktopVoiceDraft,
    ),
  );

  Widget _buildDesktopToolbar({
    required BuildContext context,
    required AppLocalizations l10n,
    required ColorScheme colors,
    required bool isWindows,
    required bool showTimeOptions,
    required Widget timeOptions,
    required Widget desktopVoice,
    required Widget attachment,
    required Widget send,
    required DateTime? displayedTime,
    required String? detectedRecurrence,
    required int detectedChecklistCount,
    required int? detectedPriority,
    required String? detectedProject,
    required List<String> detectedTags,
    required bool showAiPlanHint,
    bool below = true,
  }) => Padding(
    key: const ValueKey('composer-desktop-toolbar'),
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
    child: Row(
      children: [
        if (!below)
          SizedBox(width: 44, height: 44, child: timeOptions)
        else
          Expanded(
            child: Row(
              children: [
                if (showTimeOptions || isWindows)
                  SizedBox(width: 44, height: 44, child: timeOptions),
                if (displayedTime != null || _memoOnly)
                  Flexible(
                    child: Container(
                      margin: const EdgeInsets.only(left: 4),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _pickQuickTime,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _memoOnly
                                          ? Icons.notes_outlined
                                          : Icons.notifications_active_outlined,
                                      size: 14,
                                      color: colors.onPrimaryContainer,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        _memoOnly
                                            ? l10n.get('memoOnly')
                                            : formatLocalDateTime(
                                                displayedTime!,
                                              ),
                                        key: const ValueKey(
                                          'composer-time-summary',
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: colors.onPrimaryContainer,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('composer-time-clear'),
                            tooltip: l10n.get('clear'),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 36,
                              minHeight: 36,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: colors.onPrimaryContainer,
                            ),
                            onPressed: () {
                              if (_quickTime != null || _memoOnly) {
                                _selectTime(null);
                              } else {
                                _selectTime(null, memo: true);
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                if (showAiPlanHint)
                  Flexible(
                    child: Container(
                      key: const ValueKey('composer-ai-plan-hint'),
                      margin: const EdgeInsets.only(left: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.tertiaryContainer.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 14,
                            color: colors.onTertiaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              l10n.get('composerAiPlanHint'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: colors.onTertiaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (detectedRecurrence != null ||
                    detectedChecklistCount > 0 ||
                    detectedPriority != null ||
                    detectedProject != null ||
                    detectedTags.isNotEmpty)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Text(
                        [
                          if (detectedRecurrence != null) detectedRecurrence,
                          if (detectedChecklistCount > 0)
                            l10n
                                .get('inlineChecklistPreview')
                                .replaceAll('{count}', '$detectedChecklistCount'),
                          if (detectedPriority != null)
                            l10n.get('priorityShort$detectedPriority'),
                          if (detectedProject != null) '@$detectedProject',
                          if (detectedTags.isNotEmpty)
                            detectedTags.map((t) => '#$t').join(' '),
                        ].join(' · '),
                        key: const ValueKey('composer-tag-preview'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: detectedPriority != null
                                  ? AppTheme.quadrantColor(
                                      Theme.of(context).brightness,
                                      detectedPriority,
                                    )
                                  : colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (isWindows)
          SizedBox.square(dimension: 44, child: desktopVoice)
        else
          desktopVoice,
        if (isWindows)
          SizedBox.square(dimension: 44, child: attachment)
        else
          attachment,
        send,
      ],
    ),
  );

  Widget _buildMobileSaveHint({
    required BuildContext context,
    required AppLocalizations l10n,
    required ColorScheme colors,
    required DateTime? displayedTime,
    required String? detectedRecurrence,
    required int detectedChecklistCount,
    required int? detectedPriority,
    required String? detectedProject,
    required List<String> detectedTags,
    required bool showAiPlanHint,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    child: Center(
      child: Container(
        key: const ValueKey('composer-save-hint'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          [
            _memoOnly
                ? l10n.get('memoOnly')
                : displayedTime != null
                ? '${l10n.get('reminderTimeShort')}: ${formatLocalDateTime(displayedTime)}'
                : showAiPlanHint
                ? l10n.get('composerAiPlanHint')
                : l10n.get('captureNoTime'),
            if (showAiPlanHint && displayedTime != null)
              l10n.get('composerAiPlanHint'),
            if (detectedRecurrence != null) detectedRecurrence,
            if (detectedChecklistCount > 0)
              l10n
                  .get('inlineChecklistPreview')
                  .replaceAll('{count}', '$detectedChecklistCount'),
            if (detectedPriority != null)
              l10n.get('priorityShort$detectedPriority'),
            if (detectedProject != null) '@$detectedProject',
            if (detectedTags.isNotEmpty)
              detectedTags.map((t) => '#$t').join(' '),
          ].join(' · '),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ),
    ),
  );

  Widget _buildDesktopVoiceTranscriptPreview({
    required BuildContext context,
    required AppLocalizations l10n,
    required ColorScheme colors,
  }) => Consumer(
    builder: (context, ref, _) {
      final voicePreview = ref.watch(
        homeControllerProvider.select((s) => s.voicePreview),
      );
      if (voicePreview.isEmpty) {
        return const SizedBox.shrink();
      }
      return Container(
        key: const ValueKey('desktop-voice-transcript-preview'),
        width: double.infinity,
        constraints: BoxConstraints(
          maxHeight: math.min(160, MediaQuery.sizeOf(context).height * .25),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                reverse: true,
                child: Text(
                  voicePreview,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                ),
              ),
            ),
            if (_isTranscribing)
              IconButton(
                key: const ValueKey('cancel-pending-transcription'),
                tooltip: l10n.get('cancel'),
                onPressed: () => ref
                    .read(homeControllerProvider.notifier)
                    .cancelLiveTranscription(),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      );
    },
  );
}
