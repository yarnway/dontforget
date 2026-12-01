part of 'input_bottom_bar.dart';

/// Hold-to-record gestures, full-screen voice capture overlay, live voice text
/// editor dialog, and desktop voice dictation for [InputBottomBar].
extension _InputBottomBarVoice on _InputBottomBarState {
  void _removeCaptureOverlay() {
    final entry = _captureOverlay;
    _captureOverlay = null;
    entry?.remove();
    entry?.dispose();
  }

  void _releaseCaptureBackdrop() {
    if (!_retainCaptureBackdrop) return;
    _retainCaptureBackdrop = false;
    _removeCaptureOverlay();
  }

  void _scheduleCaptureOverlay() {
    if (_captureOverlaySyncScheduled) return;
    _captureOverlaySyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _captureOverlaySyncScheduled = false;
      if (!mounted) return;
      if (_retainCaptureBackdrop && _current) return;
      if (!_captureOverlayWanted || !_isLongPressRecording || !_current) {
        _removeCaptureOverlay();
        return;
      }
      if (_captureOverlay != null) {
        _captureOverlay!.markNeedsBuild();
        return;
      }
      final overlay = Overlay.of(context);
      final container = ProviderScope.containerOf(context, listen: false);
      final entry = OverlayEntry(
        builder: (overlayContext) {
          if (!mounted) {
            return const SizedBox.shrink();
          }
          final rootMedia = MediaQuery.of(overlayContext);
          return Positioned.fill(
            child: BlockSemantics(
              child: MediaQuery(
                data: _captureMedia!.copyWith(
                  padding: rootMedia.padding,
                  viewPadding: rootMedia.viewPadding,
                  viewInsets: rootMedia.viewInsets,
                ),
                child: InheritedTheme.captureAll(
                  context,
                  UncontrolledProviderScope(
                    container: container,
                    child: Semantics(
                      container: true,
                      explicitChildNodes: true,
                      child: AbsorbPointer(
                        absorbing: !_accessibleVoiceSession,
                        child: Consumer(
                          builder: (_, ref, _) {
                            final state = ref.watch(
                              homeControllerProvider.select(
                                (s) => (
                                  isRecording: s.isRecording,
                                  isLiveTranscribing: s.isLiveTranscribing,
                                  voicePreview: s.voicePreview,
                                ),
                              ),
                            );
                            final platform = _captureTheme?.platform;
                            final mobileSpeechCapable =
                                platform == TargetPlatform.android ||
                                platform == TargetPlatform.iOS;
                            final localSupported = ref.watch(
                              localSpeechServiceProvider.select(
                                (s) => s.supported,
                              ),
                            );
                            final live =
                                state.isLiveTranscribing ||
                                localSupported ||
                                mobileSpeechCapable ||
                                ref.watch(
                                  settingsProvider.select(
                                    (s) =>
                                        s.speech.isConfigured ||
                                        LLMService.supportsAudioTranscription(
                                          s,
                                        ),
                                  ),
                                );
                            return VoiceCaptureFeedback(
                              action: _voiceAction,
                              fullScreen: true,
                              preparing:
                                  !state.isRecording && !_retainCaptureBackdrop,
                              selectionOpen: _voiceGesture.selectionOpen,
                              transcript: state.voicePreview,
                              liveTranscription: live,
                              onAccessibleAction: _accessibleVoiceSession
                                  ? _completeAccessibleVoiceAction
                                  : null,
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      );
      _captureOverlay = entry;
      overlay.insert(entry);
    });
  }

  Future<void> _startLongPressRecording(LongPressStartDetails details) =>
      _beginHeldRecording(
        details.globalPosition,
        editable: ![
          TargetPlatform.iOS,
          TargetPlatform.android,
        ].contains(Theme.of(context).platform),
      );

  Future<void> _startAccessibleVoiceRecording() {
    if (!_current || _voiceBusy) return Future.value();
    _accessibleVoiceSession = true;
    return _beginHeldRecording(Offset.zero, editable: false);
  }

  void _completeAccessibleVoiceAction(VoiceReleaseAction action) {
    if (!_current || !_isLongPressRecording || _isFinishingLongPress) return;
    _voiceAction = action;
    _accessibleVoiceSession = false;
    unawaited(_finishLongPressRecording());
  }

  Future<void> _beginHeldRecording(
    Offset origin, {
    bool editable = false,
  }) async {
    if (!_current) return;
    final composing = _textController.value.composing;
    if (editable && composing.isValid && !composing.isCollapsed) return;
    if ((!editable && !_voiceMode && _textController.text.isNotEmpty) ||
        _isTranscribing ||
        _pendingRecordingStart != null ||
        ref.read(homeControllerProvider).isRecording ||
        ref.read(homeControllerProvider).isPreparingRecording) {
      return;
    }
    if (editable) {
      _focusNode.requestFocus();
    } else {
      _focusNode.unfocus();
    }
    _updateState(() {
      _voiceOrigin = origin;
      _voiceGesture.reset();
      _desktopVoiceDraft = editable;
      _voiceAction = editable
          ? VoiceReleaseAction.text
          : VoiceReleaseAction.save;
      _isLongPressRecording = true;
    });
    final controller = ref.read(homeControllerProvider.notifier);
    _heldRecorder = controller;
    final operation = controller.startRecording();
    _pendingRecordingStart = operation;
    final started = await operation;
    if (!mounted || !identical(_pendingRecordingStart, operation)) return;
    if (!started) {
      _removeCaptureOverlay();
      _updateState(() {
        _isLongPressRecording = false;
        _accessibleVoiceSession = false;
        if (!_isFinishingLongPress) {
          _pendingRecordingStart = null;
          _heldRecorder = null;
          _desktopVoiceDraft = false;
        }
      });
    } else if (_isLongPressRecording && !_isFinishingLongPress) {
      if (_desktopVoiceDraft ||
          _voiceAction == VoiceReleaseAction.text ||
          _voiceAction == VoiceReleaseAction.send ||
          (_voiceGesture.selectionOpen &&
              _voiceAction != VoiceReleaseAction.cancel)) {
        controller.startGestureTranscription();
      } else {
        controller.prepareRecordingTranscription();
      }
      // The ready feedback must follow native start, never precede the mic.
      unawaited(HapticFeedback.heavyImpact());
    }
  }

  Future<void> _finishLongPressRecording() async {
    if (!_current) return;
    final operation = _pendingRecordingStart;
    if (!mounted || operation == null || _isFinishingLongPress) return;
    _isFinishingLongPress = true;
    final controller = ref.read(homeControllerProvider.notifier);
    final action = _voiceAction;
    var sendText = false;
    VoiceTextDraft? voiceDraft;
    final mobile =
        Theme.of(context).platform == TargetPlatform.android ||
        Theme.of(context).platform == TargetPlatform.iOS;
    unawaited(HapticFeedback.mediumImpact());
    _retainCaptureBackdrop =
        mobile &&
        action == VoiceReleaseAction.text &&
        _captureOverlay != null &&
        !MediaQuery.disableAnimationsOf(context);
    if (!_retainCaptureBackdrop) _removeCaptureOverlay();
    _updateState(() {
      _isLongPressRecording = false;
      _isTranscribing =
          action == VoiceReleaseAction.text ||
          action == VoiceReleaseAction.send;
    });
    // Permission or native startup may finish after the user releases their press.
    // Wait for that same start before stopping, so a late start cannot keep recording.
    try {
      if (await operation) {
        if (!mounted || !_current) {
          await controller.cancelRecording();
          return;
        }
        switch (action) {
          case VoiceReleaseAction.cancel:
            await controller.cancelRecording();
          case VoiceReleaseAction.save:
            await controller.stopRecordingAndProcess();
          case VoiceReleaseAction.text:
          case VoiceReleaseAction.send:
            voiceDraft = mobile ? controller.createVoiceTextDraft() : null;
            final result =
                voiceDraft?.result ??
                controller.stopRecordingToText(canAcceptDraft: () => _current);
            if (mobile && action == VoiceReleaseAction.text) {
              _updateState(() {
                _voiceMode = false;
                _voiceTextDraft = true;
              });
              sendText =
                  await _editVoiceDraft(result, draft: voiceDraft) && _current;
              break;
            }
            final text = await result;
            if (_current &&
                mobile &&
                ref.read(homeControllerProvider).error != null &&
                ref.read(homeControllerProvider).voicePreview.isNotEmpty) {
              _updateState(() {
                _voiceMode = false;
                _voiceTextDraft = true;
              });
              sendText = await _editVoiceDraft(
                Future.value(text),
                draft: voiceDraft,
              );
              break;
            }
            if (_current && text != null) {
              _updateState(() {
                _voiceMode = false;
                _voiceTextDraft = true;
              });
              final current = _textController.text;
              final draft = current.isEmpty ? text : '$current\n$text';
              _textController.value = TextEditingValue(
                text: draft,
                selection: TextSelection.collapsed(offset: draft.length),
              );
              sendText =
                  action == VoiceReleaseAction.send &&
                  ref.read(homeControllerProvider).error == null;
              if (!sendText) _focusTextAfterBuild();
            }
        }
      }
    } finally {
      _releaseCaptureBackdrop();
      await voiceDraft?.release(sentText: sendText);
      if (mounted && identical(_pendingRecordingStart, operation)) {
        _updateState(() {
          _pendingRecordingStart = null;
          _isFinishingLongPress = false;
          _isTranscribing = false;
          _heldRecorder = null;
          _desktopVoiceDraft = false;
          _accessibleVoiceSession = false;
        });
      }
    }
    if (sendText && _current) await _submitText();
  }

  Future<bool> _editVoiceDraft(
    Future<String?> result, {
    VoiceTextDraft? draft,
  }) async {
    final prefix = _textController.text;
    final initial = ref.read(homeControllerProvider).voicePreview;
    final mobile =
        Theme.of(context).platform == TargetPlatform.android ||
        Theme.of(context).platform == TargetPlatform.iOS;
    _updateState(() => _voiceEditorOpen = true);
    MobileVoiceEditorRoute? route;
    Animation<double>? transition;
    void releaseBackdrop(AnimationStatus status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.reverse) {
        _releaseCaptureBackdrop();
      }
    }

    try {
      Widget buildEditor(BuildContext context) => LiveVoiceTextDialog(
        result: result,
        prefix: prefix,
        initial: initial,
        onSendOriginal: draft == null
            ? null
            : () async {
                final sent = await draft.sendOriginal();
                if (sent && mounted) {
                  _voiceTextDraft = prefix.isNotEmpty;
                  _textController.value = TextEditingValue(
                    text: prefix,
                    selection: TextSelection.collapsed(offset: prefix.length),
                  );
                }
                return sent;
              },
        onChanged: (text) {
          if (_current) {
            if (text.isNotEmpty) _voiceTextDraft = true;
            _textController.value = TextEditingValue(
              text: text,
              selection: TextSelection.collapsed(offset: text.length),
            );
          }
        },
      );
      if (!mobile) {
        return await showDialog<bool>(context: context, builder: buildEditor) ==
            true;
      }
      final navigator = Navigator.of(context, rootNavigator: true);
      route = MobileVoiceEditorRoute(
        context: context,
        builder: buildEditor,
        themes: InheritedTheme.capture(from: context, to: navigator.context),
        reduceMotion: MediaQuery.disableAnimationsOf(context),
      );
      final selection = navigator.push(route);
      transition = route.animation;
      transition?.addStatusListener(releaseBackdrop);
      if (transition?.isCompleted ?? false) _releaseCaptureBackdrop();
      return await selection == true;
    } finally {
      transition?.removeStatusListener(releaseBackdrop);
      _releaseCaptureBackdrop();
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        FocusScope.of(context).unfocus();
      }
      if (route != null) await route.completed;
      if (mounted) {
        _updateState(() {
          _voiceEditorOpen = false;
          _voiceEditorClosing = true;
        });
      }
    }
  }

  void _moveLongPress(LongPressMoveUpdateDetails details) {
    if (!_isLongPressRecording || _isFinishingLongPress) return;
    final selectionWasOpen = _voiceGesture.selectionOpen;
    final selected = _voiceGesture.update(
      details.globalPosition - _voiceOrigin,
    );
    final action =
        _desktopVoiceDraft &&
            (selected == VoiceReleaseAction.save ||
                selected == VoiceReleaseAction.send)
        ? VoiceReleaseAction.text
        : selected;
    if (_desktopVoiceDraft ||
        action == VoiceReleaseAction.text ||
        action == VoiceReleaseAction.send ||
        (_voiceGesture.selectionOpen && action != VoiceReleaseAction.cancel)) {
      ref.read(homeControllerProvider.notifier).startGestureTranscription();
    } else if (_voiceGesture.selectionOpen) {
      ref.read(homeControllerProvider.notifier).prepareRecordingTranscription();
    }
    if (action == _voiceAction &&
        selectionWasOpen == _voiceGesture.selectionOpen) {
      return;
    }
    HapticFeedback.selectionClick();
    _updateState(() => _voiceAction = action);
    _captureOverlay?.markNeedsBuild();
  }

  void _cancelLongPress() {
    _voiceAction = VoiceReleaseAction.cancel;
    _finishLongPressRecording();
  }

  Future<void> _toggleDesktopVoiceDraft() async {
    if (!_current || _isTranscribing) return;
    if (_pendingRecordingStart != null) {
      await _finishLongPressRecording();
    } else if (ref.read(homeControllerProvider).isRecording) {
      // A recording may also have been started by the application shortcut.
      _heldRecorder = ref.read(homeControllerProvider.notifier);
      _pendingRecordingStart = Future.value(true);
      _voiceAction = VoiceReleaseAction.text;
      await _finishLongPressRecording();
    } else {
      await _beginHeldRecording(Offset.zero, editable: true);
    }
  }
}
