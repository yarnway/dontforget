part of 'input_bottom_bar.dart';

/// Draft persistence, text submission, failed-capture recovery, and quick-time
/// selection helpers for [InputBottomBar].
extension _InputBottomBarDrafts on _InputBottomBarState {
  Future<void> _restoreDraft() async {
    try {
      final store = _draftStore;
      if (!store.loaded) await store.ready;
      if (!_current || _draftTouched) return;
      final draft = ref.read(workspaceDraftsProvider)['capture'];
      if (draft is! Map || draft['text'] is! String) return;
      _restoring = true;
      _quickTime = DateTime.tryParse(draft['time']?.toString() ?? '');
      _memoOnly = draft['memo'] == true;
      _voiceTextDraft = draft['voiceText'] == true;
      _captureId = draft['id'] is String ? draft['id'] as String : _captureId;
      _textController.text = draft['text'] as String;
      _restoring = false;
      if (mounted) _updateState(() {});
    } catch (_) {
      if (mounted) _updateState(() => _draftSaveFailed = true);
    }
  }

  void _persistDraft({bool immediate = false}) {
    if (_restoring || !_current) return;
    _draftTouched = true;
    final text = _textController.text;
    final value = text.isEmpty && _quickTime == null && !_memoOnly
        ? null
        : {
            'text': text,
            'time': _quickTime?.toIso8601String(),
            'memo': _memoOnly,
            if (_voiceTextDraft) 'voiceText': true,
            'id': _captureId,
          };
    final write = immediate || value == null
        ? _draftStore.put('capture', value)
        : _draftStore.putDebounced('capture', value);
    unawaited(
      write.then(
        (_) {
          if (mounted && _draftSaveFailed) {
            _updateState(() => _draftSaveFailed = false);
          }
        },
        onError: (Object _) {
          if (mounted) _updateState(() => _draftSaveFailed = true);
        },
      ),
    );
  }

  void _inputChanged() {
    final text = _textController.text;
    final focused = _focusNode.hasFocus;
    if (text == _lastText && focused == _lastFocused) return;
    if (text.isEmpty) _voiceTextDraft = false;
    if (!_restoring && text != _lastText) {
      _draftRevision++;
      // An edited draft must not reuse an ID that may already have committed.
      _captureId = const Uuid().v4();
      _persistDraft();
    }

    _lastText = text;
    _lastFocused = focused;
    _updateState(() {});
  }

  Future<void> _submitText() async {
    if (_submitting || _resolvingPending || !_current || _voiceBusy) return;
    final composing = _textController.value.composing;
    if (composing.isValid && !composing.isCollapsed) return;
    final text = _textController.text;
    if (text.trim().isEmpty) return;
    final id = _captureId;
    final revision = _draftRevision;
    final time = _quickTime;
    final memo = _memoOnly;
    final voiceText = _voiceTextDraft;
    // Validate pre-write time constraints before recording a pendingCapture so
    // an elapsed quick time never strands a phantom "Record needs review" badge.
    if (time != null && !memo && !time.isAfter(DateTime.now())) {
      InlineFeedback.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).get('chooseFutureTime')),
        ),
        tone: FeedbackTone.warning,
      );
      return;
    }
    _updateState(() {
      _submitting = true;
    });
    bool saved = false;
    try {
      await _updatePending(id, {
        'text': text,
        'id': id,
        'time': time?.toIso8601String(),
        'memo': memo,
        if (voiceText) 'voiceText': true,
      });
      if (!_current) return;
      saved = await ref
          .read(homeControllerProvider.notifier)
          .processText(text, reminderTime: time, memoOnly: memo, captureId: id);
    } catch (_) {
      if (mounted) _updateState(() => _draftSaveFailed = true);
    }
    if (!_current) return;
    if (saved && _draftRevision == revision && _captureId == id) {
      _restoring = true;
      _textController.clear();
      _quickTime = null;
      _memoOnly = false;
      _captureId = const Uuid().v4();
      _restoring = false;
      _persistDraft();
    }
    if (saved) {
      try {
        final store = _draftStore;
        await store.flushed;
        if (!_current || store.failed) throw StateError('Draft save failed');
        await _updatePending(id, null);
      } catch (_) {
        if (mounted) _updateState(() => _draftSaveFailed = true);
      }
    }
    if (mounted) {
      _updateState(() {
        _submitting = false;
      });
    }
  }

  Future<void> _updatePending(String id, Map<String, Object?>? value) async {
    if (!_current) throw StateError('Capture is no longer current');
    final store = _draftStore;
    await store.ready;
    await store.flushed;
    if (!_current || store.failed) throw StateError('Draft save failed');
    final raw = ref.read(workspaceDraftsProvider)['pendingCaptures'];
    if (raw != null && raw is! Map) {
      throw const FormatException('Invalid drafts');
    }
    final pending = raw == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(raw as Map);
    if (value == null) {
      pending.remove(id);
    } else {
      pending[id] = value;
    }
    await store.put('pendingCaptures', pending.isEmpty ? null : pending);
  }

  Future<void> _resolvePending(
    String id,
    Map draft, {
    required bool restore,
  }) async {
    if (_resolvingPending || _submitting || !_current) return;
    final composing = _textController.value.composing;
    if (restore && composing.isValid && !composing.isCollapsed) {
      _showToast(
        AppLocalizations.of(context).get('failedInputComposing'),
        tone: FeedbackTone.warning,
      );
      return;
    }
    _updateState(() => _resolvingPending = true);
    try {
      if (restore) {
        final text = draft['text'] as String;
        final current = _textController.text;
        final combined = current.isEmpty ? text : '$current\n$text';
        if (current.isEmpty) {
          _quickTime = DateTime.tryParse(draft['time']?.toString() ?? '');
          _memoOnly = draft['memo'] == true;
          _voiceTextDraft = draft['voiceText'] == true;
          _captureId = id;
        } else {
          _voiceTextDraft = _voiceTextDraft || draft['voiceText'] == true;
          _captureId = const Uuid().v4();
        }
        _restoring = true;
        _textController.value = TextEditingValue(
          text: combined,
          selection: TextSelection.collapsed(offset: combined.length),
        );
        _restoring = false;
        _draftRevision++;
        _persistDraft();
        final store = _draftStore;
        await store.flushed;
        if (!_current || store.failed) throw StateError('Draft save failed');
      }
      await _updatePending(id, null);
      if (_current && restore) _focusNode.requestFocus();
    } catch (_) {
      if (mounted) _updateState(() => _draftSaveFailed = true);
    } finally {
      if (mounted) _updateState(() => _resolvingPending = false);
    }
  }

  Future<void> _showPending(String id, Map draft) async {
    if (!_current) return;
    final l10n = AppLocalizations.of(context);
    final action = await showPendingCaptureDialog(
      context,
      draft['text'] as String,
    );
    if (!_current || action == null) return;
    if (action == 'copy') {
      try {
        await Clipboard.setData(ClipboardData(text: draft['text'] as String));
        _showToast(l10n.get('failedInputCopied'), tone: FeedbackTone.success);
      } catch (_) {
        _showToast(l10n.get('failedInputCopyFailed'), tone: FeedbackTone.error);
      }
    } else {
      await _resolvePending(id, draft, restore: action == 'restore');
    }
  }

  Future<void> _pickQuickTime() async {
    if (!_current || _pickingQuickTime) return;
    _pickingQuickTime = true;
    try {
      final now = DateTime.now();
      final initial = _quickTime?.isAfter(now) == true
          ? _quickTime!
          : now.add(const Duration(minutes: 15));
      final date = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(now.year, now.month, now.day),
        lastDate: DateTime(now.year + 10),
      );
      if (!mounted || !_current || date == null) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(initial),
      );
      if (!mounted || !_current || time == null) return;
      final selected = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
      if (!selected.isAfter(DateTime.now())) {
        InlineFeedback.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).get('chooseFutureTime')),
          ),
          tone: FeedbackTone.warning,
        );
        return;
      }
      _selectTime(selected);
    } finally {
      _pickingQuickTime = false;
    }
  }

  void _selectTime(DateTime? time, {bool memo = false}) {
    if (!_current) return;
    _updateState(() {
      _draftRevision++;
      _captureId = const Uuid().v4();
      _quickTime = time;
      _memoOnly = memo;
    });
    _persistDraft();
  }

  void _insertLineBreak() {
    if (!_current || _voiceBusy) return;
    final value = _textController.value;
    if (value.composing.isValid && !value.composing.isCollapsed) return;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    _textController.value = TextEditingValue(
      text: value.text.replaceRange(start, end, '\n'),
      selection: TextSelection.collapsed(offset: start + 1),
    );
  }

  void _openEmptyEditMenu() {
    _focusNode.requestFocus();
    // The empty, unfocused surface owns the hold-to-record gesture. A secondary
    // click instead enters text editing before asking the editor for its menu.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_focusNode.hasFocus) return;
      final editor = _focusNode.context
          ?.findAncestorStateOfType<EditableTextState>();
      if (editor == null) return;
      await editor.clipboardStatus.update();
      if (mounted && editor.mounted && _focusNode.hasFocus) {
        editor.showToolbar();
      }
    });
  }
}
