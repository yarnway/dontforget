import 'dart:async';
import 'dart:math' as math;
import '../../services/recovery/runtime_gate.dart';
import 'package:uuid/uuid.dart';
import '../../providers/workspace_drafts_provider.dart';
import '../../providers/global_capture_provider.dart';
import '../../services/quick_reminder_parser.dart';
import '../../services/llm_service.dart';
import '../../services/local_speech_service.dart';
import '../formatters/local_date_time.dart';
import '../theme/app_theme.dart';
import '../../providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/home_controller.dart';
import '../../models/settings.dart';
import '../../l10n/app_localizations.dart';
import 'composer_media_sheet.dart';
import 'editable_text_menu.dart';
import 'inline_feedback.dart';
import 'pending_capture_dialog.dart';
import 'recording_pulse.dart';
import 'voice_capture_feedback.dart';
import 'live_voice_text_dialog.dart';
import '../../services/voice_text_draft.dart';
import 'windows_composer_layout.dart';
import 'workspace_frame.dart';

part 'input_bottom_bar_drafts.dart';
part 'input_bottom_bar_voice.dart';

// A separate type lets RawGestureDetector replace the recognizer when changing
// input mode; a recognizer's deadline cannot be changed after construction.
class _QuickVoiceHoldRecognizer extends LongPressGestureRecognizer {
  _QuickVoiceHoldRecognizer()
    : super(duration: const Duration(milliseconds: 200));
}

class InputBottomBar extends ConsumerStatefulWidget {
  const InputBottomBar({super.key});

  @override
  ConsumerState<InputBottomBar> createState() => _InputBottomBarState();
}

class _InputBottomBarState extends ConsumerState<InputBottomBar> {
  final _textController = TextEditingController();
  final _focusNode = FocusNode();
  late final CaptureInputCommand _captureCommand;
  late final bool Function() _focusCapture;
  late final bool Function(String) _insertSnippetCapture;
  bool _isLongPressRecording = false;
  bool _desktopVoiceDraft = false;
  Future<bool>? _pendingRecordingStart;
  bool _isFinishingLongPress = false;
  Offset _voiceOrigin = Offset.zero;
  final _voiceGesture = VoiceCaptureGesture();
  VoiceReleaseAction _voiceAction = VoiceReleaseAction.save;
  bool _isTranscribing = false;
  bool _voiceEditorOpen = false;
  bool _voiceEditorClosing = false;
  bool _voiceMode = false;
  bool _voiceTextDraft = false;
  // Keep the modal semantics in the overlay, independent of the input anchor.
  OverlayEntry? _captureOverlay;
  MediaQueryData? _captureMedia;
  ThemeData? _captureTheme;
  Locale? _captureLocale;
  bool _captureOverlaySyncScheduled = false;
  bool _captureOverlayWanted = false;
  bool _retainCaptureBackdrop = false;
  HomeController? _heldRecorder;
  DateTime? _quickTime;
  String? _parsedCacheText;
  int? _parsedCacheMinute;
  DateTime? _parsedCacheTime;
  String? _parsedCacheRecurrence;
  List<String> _parsedCacheTags = const [];
  String? _parsedCacheProject;
  int? _parsedCachePriority;
  int _parsedCacheChecklistCount = 0;

  // Cached WindowsComposerLayout inputs to avoid redundant TextPainter.layout
  // calls during unrelated rebuilds (focus, hover, background badge ticks).
  ({
    String text,
    double width,
    double availableHeight,
    TextStyle style,
    TextScaler textScaler,
    TextDirection direction,
    Locale? locale,
    bool showSummary,
  })?
  _cachedWinLayoutKey;
  WindowsComposerLayout? _cachedWinLayout;

  void _ensureParsedInputCache(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      _parsedCacheText = text;
      _parsedCacheMinute = null;
      _parsedCacheTime = null;
      _parsedCacheRecurrence = null;
      _parsedCacheTags = const [];
      _parsedCacheProject = null;
      _parsedCachePriority = null;
      _parsedCacheChecklistCount = 0;
      return;
    }
    final minute = DateTime.now().millisecondsSinceEpoch ~/ 60000;
    if (_parsedCacheText == text && _parsedCacheMinute == minute) {
      return;
    }
    _parsedCacheText = text;
    _parsedCacheMinute = minute;
    _parsedCacheTime = QuickReminderParser.parse(text);
    _parsedCacheRecurrence = _parsedCacheTime != null
        ? QuickReminderParser.recurrence(trimmed)
        : null;
    _parsedCacheTags = (text.contains('#') || text.contains('＃'))
        ? QuickReminderParser.extractTags(text)
        : const <String>[];
    _parsedCacheProject = (text.contains('@') || text.contains('＠'))
        ? QuickReminderParser.extractProject(text)
        : null;
    _parsedCachePriority = (text.contains('!') || text.contains('！'))
        ? QuickReminderParser.extractPriority(text)
        : null;
    _parsedCacheChecklistCount = (text.contains('\n') || text.contains('\r'))
        ? (QuickReminderParser.extractChecklist(trimmed)?.items.length ?? 0)
        : 0;
  }

  WindowsComposerLayout _measureWindowsLayout({
    required String text,
    required double width,
    required double availableHeight,
    required TextStyle style,
    required TextScaler textScaler,
    required TextDirection direction,
    required Locale? locale,
    required bool showSummary,
  }) {
    final key = (
      text: text,
      width: width,
      availableHeight: availableHeight,
      style: style,
      textScaler: textScaler,
      direction: direction,
      locale: locale,
      showSummary: showSummary,
    );
    if (_cachedWinLayout != null && _cachedWinLayoutKey == key) {
      return _cachedWinLayout!;
    }
    _cachedWinLayoutKey = key;
    return _cachedWinLayout = WindowsComposerLayout.measure(
      text: text,
      width: width,
      availableHeight: availableHeight,
      style: style,
      textScaler: textScaler,
      direction: direction,
      locale: locale,
      showSummary: showSummary,
    );
  }

  String? _recurrenceLabel(AppLocalizations l10n, String? rule) =>
      switch (rule) {
        'daily' => l10n.get('repeatDaily'),
        'workday' => l10n.get('repeatWorkday'),
        'weekly' => l10n.get('repeatWeekly'),
        _ => null,
      };

  void _showToast(String message, {FeedbackTone tone = FeedbackTone.info}) {
    if (!mounted) return;
    final inline = InlineFeedback.maybeOf(context);
    if (inline != null) {
      inline.showSnackBar(SnackBar(content: Text(message)), tone: tone);
    } else {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  bool _memoOnly = false, _submitting = false, _restoring = false;
  bool _draftTouched = false, _draftSaveFailed = false;
  bool _resolvingPending = false;
  bool _pickingQuickTime = false;
  bool _accessibleVoiceSession = false;
  int _draftRevision = 0;
  String _captureId = const Uuid().v4();
  String _lastText = '';
  late final WorkspaceDrafts _draftStore;
  late final RuntimeRecoveryGate _inputRuntime;
  late final RuntimeRecoveryToken? _inputBirth;
  bool get _current => mounted && _inputRuntime.isCurrent(_inputBirth);
  bool get _voiceBusy {
    final state = ref.read(homeControllerProvider);
    return _isLongPressRecording ||
        _pendingRecordingStart != null ||
        _isTranscribing ||
        state.isRecording ||
        state.isPreparingRecording;
  }

  bool _lastFocused = false;

  void _updateState(VoidCallback fn) => setState(fn);

  @override
  void initState() {
    super.initState();
    _inputRuntime = ref.read(runtimeRecoveryGateProvider);
    _inputBirth = _inputRuntime.paused ? null : _inputRuntime.capture();
    _draftStore = ref.read(workspaceDraftsProvider.notifier);
    _captureCommand = ref.read(captureInputCommandProvider);
    _focusCapture = () {
      if (!_current || _voiceBusy || _submitting || _resolvingPending) {
        return false;
      }
      if (_voiceMode) setState(() => _voiceMode = false);
      _focusTextAfterBuild();
      WidgetsBinding.instance.scheduleFrame();
      return true;
    };
    _insertSnippetCapture = (String snippet) {
      if (!_current || _voiceBusy || _submitting || _resolvingPending) {
        return false;
      }
      if (snippet.isEmpty) return _focusCapture();
      if (_voiceMode) setState(() => _voiceMode = false);
      final existing = _textController.text;
      final needsSpace =
          existing.isNotEmpty &&
          !existing.endsWith(' ') &&
          !existing.endsWith('\n') &&
          !existing.endsWith('\u3000');
      final next = needsSpace ? '$existing $snippet' : '$existing$snippet';
      _textController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      _focusTextAfterBuild();
      WidgetsBinding.instance.scheduleFrame();
      return true;
    };
    _captureCommand.focus = _focusCapture;
    _captureCommand.insertSnippet = _insertSnippetCapture;
    _focusNode.addListener(_inputChanged);
    _textController.addListener(_inputChanged);
    unawaited(_restoreDraft());
  }

  @override
  void dispose() {
    _draftStore.flushPending();
    _removeCaptureOverlay();
    if (identical(_captureCommand.focus, _focusCapture)) {
      _captureCommand.focus = null;
    }
    if (identical(_captureCommand.insertSnippet, _insertSnippetCapture)) {
      _captureCommand.insertSnippet = null;
    }
    final pending = _pendingRecordingStart;
    final controller = _heldRecorder;
    if (pending != null && controller != null && !_isFinishingLongPress) {
      // Discard this capture if permission finishes after the input is removed.
      unawaited(
        pending
            .then((started) async {
              if (started) await controller.cancelRecording();
            })
            .catchError((Object _) {}),
      );
    }
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _focusTextAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && !_voiceMode && !_voiceBusy) _requestTextKeyboard();
    });
  }

  void _requestTextKeyboard() {
    if (!_current || _voiceMode || _voiceBusy) return;
    // Focus may already belong to this editor after Android hides the IME or
    // switches keyboards. requestFocus alone does not reopen that connection.
    final editor = _focusNode.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (editor != null) {
      editor.requestKeyboard();
    } else {
      _focusNode.requestFocus();
    }
  }

  void _toggleInputMode() {
    _focusNode.unfocus();
    setState(() => _voiceMode = !_voiceMode);
    if (!_voiceMode) _focusTextAfterBuild();
  }

  void _showMediaOptionsSheet(BuildContext context) =>
      showComposerMediaOptionsSheet(
        context,
        ref.read(homeControllerProvider.notifier),
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildComposer(context, constraints),
  );

  Widget _buildComposer(BuildContext context, BoxConstraints constraints) {
    final l10n = AppLocalizations.of(context);
    final homeState = ref.watch(
      homeControllerProvider.select(
        (s) => (
          isRecording: s.isRecording,
          isPreparingRecording: s.isPreparingRecording,
          isProcessingInBackground: s.isProcessingInBackground,
        ),
      ),
    );
    final rawPending = ref.watch(
      workspaceDraftsProvider.select((d) => d['pendingCaptures']),
    );
    final pending = rawPending is Map
        ? rawPending.entries
              .where(
                (entry) =>
                    entry.key is String &&
                    entry.value is Map &&
                    (entry.value as Map)['text'] is String &&
                    !(entry.key == _captureId &&
                        (entry.value as Map)['text'] == _textController.text),
              )
              .toList()
        : <MapEntry<dynamic, dynamic>>[];
    final enterPreference = ref.watch(
      settingsProvider.select((s) => s.inputSendMode == InputSendMode.enter),
    );
    final enterSends = enterPreference && !_voiceTextDraft;
    final isLocalMode = ref.watch(
      settingsProvider.select((s) => !s.hasConfiguredExtraction),
    );
    final isRecording = homeState.isRecording || _isLongPressRecording;
    final colors = Theme.of(context).colorScheme;
    final platform = Theme.of(context).platform;
    final isMobile =
        platform == TargetPlatform.iOS || platform == TargetPlatform.android;
    final isWindows = platform == TargetPlatform.windows;
    final voiceMode = isMobile && _voiceMode;
    final rawInputText = _textController.text;
    _ensureParsedInputCache(rawInputText);
    final displayedTime = _memoOnly ? null : (_quickTime ?? _parsedCacheTime);
    final detectedRecurrence = _memoOnly || _quickTime != null
        ? null
        : _recurrenceLabel(l10n, _parsedCacheRecurrence);
    final detectedTags = _parsedCacheTags;
    final detectedProject = _parsedCacheProject;
    final detectedPriority = _parsedCachePriority;
    final detectedChecklistCount = _parsedCacheChecklistCount;
    final idleVoiceTarget =
        (voiceMode || (_textController.text.isEmpty && !_focusNode.hasFocus)) &&
        !_isTranscribing;
    final captureBusy =
        isRecording ||
        homeState.isPreparingRecording ||
        _isTranscribing ||
        _pendingRecordingStart != null ||
        _submitting ||
        _resolvingPending;
    // Scaffold removes the consumed inset from its body MediaQuery while the
    // keyboard animates away, so also read the containing view's physical inset.
    final keyboardVisible =
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        View.of(context).viewInsets.bottom > 0;
    final compact =
        !isMobile &&
        (keyboardVisible || MediaQuery.sizeOf(context).height < 600);

    _captureOverlayWanted =
        isMobile &&
        _isLongPressRecording &&
        !keyboardVisible &&
        _current &&
        ModalRoute.of(context)?.isCurrent != false;
    var overlayStyleChanged = false;
    if (_captureOverlayWanted) {
      final media = MediaQuery.of(context), theme = Theme.of(context);
      final locale = Localizations.localeOf(context);
      overlayStyleChanged =
          _captureMedia != media ||
          _captureTheme != theme ||
          _captureLocale != locale;
      _captureMedia = media;
      _captureTheme = theme;
      _captureLocale = locale;
    }
    if (_captureOverlayWanted != (_captureOverlay != null) ||
        (_captureOverlayWanted && overlayStyleChanged)) {
      _scheduleCaptureOverlay();
    }
    // Keep the composer state and draft alive behind its modal editor. Showing
    // a second editor/preview in a keyboard-height background can overflow.
    if (!keyboardVisible) _voiceEditorClosing = false;
    final hideComposer = isMobile && (_voiceEditorOpen || _voiceEditorClosing);
    final inputStyle =
        (isWindows ? Theme.of(context).textTheme.bodyLarge! : const TextStyle())
            .copyWith(
              fontSize: isMobile ? 16 : 15,
              height: 1.45,
              leadingDistribution: TextLeadingDistribution.even,
            );
    final frameWidth = WorkspaceFrame.widthLimitOf(context);
    final windowsLayout = isWindows
        ? _measureWindowsLayout(
            text: _textController.text,
            width: math.max(
              1,
              math.min(
                    frameWidth,
                    constraints.hasBoundedWidth
                        ? constraints.maxWidth
                        : MediaQuery.sizeOf(context).width,
                  ) -
                  40,
            ),
            availableHeight: math.max(
              0,
              MediaQuery.sizeOf(context).height -
                  math.max(
                    MediaQuery.viewInsetsOf(context).bottom,
                    View.of(context).viewInsets.bottom /
                        View.of(context).devicePixelRatio,
                  ),
            ),
            style: inputStyle,
            textScaler: MediaQuery.textScalerOf(context),
            direction: Directionality.of(context),
            locale: Localizations.maybeLocaleOf(context),
            showSummary:
                displayedTime != null ||
                _memoOnly ||
                detectedRecurrence != null ||
                detectedChecklistCount > 0 ||
                detectedTags.isNotEmpty ||
                detectedProject != null ||
                detectedPriority != null,
          )
        : null;
    final inputHint = l10n.get(
      isWindows
          ? 'desktopCompactInputHint'
          : !isMobile
          ? 'desktopInputHint'
          : _focusNode.hasFocus
          ? 'inputTypingHint'
          : isLocalMode
          ? 'localInputHint'
          : 'inputHint',
    );
    final showTimeOptions =
        !isRecording &&
        !voiceMode &&
        (_textController.text.isNotEmpty || _quickTime != null || _memoOnly);
    final canHold = isMobile
        ? idleVoiceTarget
        : !_isTranscribing && !_submitting && !_resolvingPending;
    final timeOptions = PopupMenuButton<String>(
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
    final mobileModeToggle = IconButton(
      key: const ValueKey('composer-mode-toggle'),
      icon: Icon(
        homeState.isRecording && _pendingRecordingStart == null
            ? Icons.stop_circle_rounded
            : voiceMode
            ? Icons.keyboard_outlined
            : Icons.mic_none_rounded,
      ),
      tooltip: homeState.isRecording && _pendingRecordingStart == null
          ? l10n.get('recordingClickStop')
          : l10n.get(voiceMode ? 'switchToText' : 'switchToVoice'),
      onPressed: homeState.isRecording && _pendingRecordingStart == null
          ? () => ref.read(homeControllerProvider.notifier).toggleRecording()
          : captureBusy
          ? null
          : _toggleInputMode,
    );
    final accessibleNav = MediaQuery.accessibleNavigationOf(context);
    final inputSurface = RawGestureDetector(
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
          isMobile &&
              (isRecording || homeState.isPreparingRecording || _isTranscribing)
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
                              : homeState.isPreparingRecording
                              ? 'voicePreparing'
                              : _isLongPressRecording
                              ? !homeState.isRecording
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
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
                                      key: const ValueKey(
                                        'composer-placeholder',
                                      ),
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
                                    homeState.isPreparingRecording ||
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
                            onSubmitted: enterSends
                                ? (_) => _submitText()
                                : null,
                          ),
                          if (!isMobile &&
                              (isRecording ||
                                  homeState.isPreparingRecording ||
                                  _isTranscribing))
                            Positioned.fill(
                              child: ColoredBox(
                                color: colors.surfaceContainerLowest,
                                child: Center(
                                  child: Text(
                                    l10n.get(
                                      _isTranscribing
                                          ? 'voiceTranscribing'
                                          : homeState.isPreparingRecording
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
    final attachment = IconButton(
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
    final send = Container(
      key: const ValueKey('composer-send'),
      margin: const EdgeInsets.only(left: 4),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _textController,
        builder: (context, value, _) {
          final composing = value.composing;
          final isComposing = composing.isValid && !composing.isCollapsed;
          final onSend =
              value.text.trim().isEmpty ||
                  isComposing ||
                  captureBusy ||
                  voiceMode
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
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
    final desktopVoice = RecordingPulse(
      active: isRecording,
      child: IconButton(
        key: const ValueKey('composer-desktop-voice'),
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: Icon(
          isRecording ? Icons.stop_circle_rounded : Icons.mic_none_rounded,
        ),
        tooltip: l10n.get(isRecording ? 'desktopVoiceStop' : 'recordingStart'),
        onPressed:
            homeState.isPreparingRecording ||
                _isTranscribing ||
                _submitting ||
                _resolvingPending
            ? null
            : _toggleDesktopVoiceDraft,
      ),
    );
    Widget desktopToolbar({bool below = true}) => Padding(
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
                          color: colors.primaryContainer.withValues(
                            alpha: 0.55,
                          ),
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
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    6,
                                    4,
                                    6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        _memoOnly
                                            ? Icons.notes_outlined
                                            : Icons
                                                  .notifications_active_outlined,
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
                                                color:
                                                    colors.onPrimaryContainer,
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
                                  .replaceAll(
                                    '{count}',
                                    '$detectedChecklistCount',
                                  ),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shortViewport = MediaQuery.sizeOf(context).height < 520;
    final mobileAvailableHeight =
        MediaQuery.sizeOf(context).height -
        math.max(
          MediaQuery.viewInsetsOf(context).bottom,
          View.of(context).viewInsets.bottom /
              View.of(context).devicePixelRatio,
        );
    final composer = SafeArea(
      top: false,
      child: Container(
        key: const ValueKey('composer-frame'),
        margin: EdgeInsets.fromLTRB(12, 0, 12, shortViewport ? 4 : 8),
        padding: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: isWindows
              ? (shortViewport ? 4 : 6)
              : compact
              ? 2
              : (shortViewport ? 3 : 5),
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(isWindows ? 18 : 24),
          border: Border.all(
            color: isRecording
                ? colors.error.withValues(alpha: 0.72)
                : _focusNode.hasFocus
                ? colors.primary.withValues(alpha: 0.65)
                : colors.outlineVariant.withValues(alpha: isDark ? 0.42 : 0.52),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.055),
              blurRadius: 16,
              offset: const Offset(0, 3),
            ),
            if (_focusNode.hasFocus && !isRecording)
              BoxShadow(
                color: colors.primary.withValues(alpha: 0.14),
                blurRadius: 10,
              ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pending.isNotEmpty && !_submitting)
              TextButton.icon(
                key: const ValueKey('pending-captures'),
                onPressed: _resolvingPending
                    ? null
                    : () => _showPending(
                        pending.first.key as String,
                        pending.first.value as Map,
                      ),
                icon: const Icon(Icons.restore, size: 16),
                label: Text(
                  '${l10n.get('failedInputTitle')} (${pending.length})',
                ),
              ),
            if (isMobile &&
                !isRecording &&
                !voiceMode &&
                ((!keyboardVisible &&
                        MediaQuery.sizeOf(context).height >= 600) ||
                    (keyboardVisible && mobileAvailableHeight >= 340)) &&
                _textController.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                child: Center(
                  child: Container(
                    key: const ValueKey('composer-save-hint'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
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
                            : l10n.get('captureNoTime'),
                        if (detectedRecurrence != null) detectedRecurrence,
                        if (detectedChecklistCount > 0)
                          l10n
                              .get('inlineChecklistPreview')
                              .replaceAll(
                                '{count}',
                                '$detectedChecklistCount',
                              ),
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
              ),
            if (_draftSaveFailed)
              Text(
                l10n.get('draftSaveFailed'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (homeState.isProcessingInBackground && !_isTranscribing)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  semanticsLabel: l10n.get('aiProcessing'),
                ),
              ),
            if (isMobile)
              Row(
                children: [
                  if (showTimeOptions) timeOptions,
                  mobileModeToggle,
                  const SizedBox(width: 4),
                  Expanded(child: inputSurface),
                  attachment,
                  if (!enterSends) send,
                ],
              )
            else if (windowsLayout case final layout?)
              Stack(
                key: const ValueKey('composer-windows-layout'),
                children: [
                  // Stable child ancestry preserves EditableText, its native
                  // IME connection and selection when the footer moves.
                  Padding(
                    padding: EdgeInsets.only(
                      right: layout.footerBelow ? 0 : layout.actionsWidth,
                      bottom: layout.footerBelow ? 48 : 4,
                    ),
                    child: inputSurface,
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    left: layout.footerBelow ? 0 : null,
                    width: layout.footerBelow ? null : layout.actionsWidth,
                    child: desktopToolbar(below: layout.footerBelow),
                  ),
                ],
              )
            else ...[
              inputSurface,
              desktopToolbar(),
            ],
          ],
        ),
      ),
    );
    return hideComposer
        ? const SizedBox.shrink()
        : Align(
            heightFactor: 1,
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: frameWidth),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((!isMobile && isRecording) ||
                      (_isTranscribing && !_voiceEditorOpen))
                    Consumer(
                      builder: (context, ref, _) {
                        final voicePreview = ref.watch(
                          homeControllerProvider.select((s) => s.voicePreview),
                        );
                        if (voicePreview.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Container(
                          key: const ValueKey(
                            'desktop-voice-transcript-preview',
                          ),
                          width: double.infinity,
                          constraints: BoxConstraints(
                            maxHeight: math.min(
                              160,
                              MediaQuery.sizeOf(context).height * .25,
                            ),
                          ),
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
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
                                    style: Theme.of(context).textTheme.bodyLarge
                                        ?.copyWith(
                                          color: colors.onSecondaryContainer,
                                        ),
                                  ),
                                ),
                              ),
                              if (_isTranscribing)
                                IconButton(
                                  key: const ValueKey(
                                    'cancel-pending-transcription',
                                  ),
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
                    ),
                  composer,
                ],
              ),
            ),
          );
  }
}
