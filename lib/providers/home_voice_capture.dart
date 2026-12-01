part of 'home_controller.dart';

/// Audio recording lifecycle, live gesture transcription, voice text drafts,
/// and fallback voice-memo persistence.
mixin _HomeVoiceCapture on _HomeControllerBase {
  Future<bool> startRecording() {
    final pending = _recordingStart;
    if (pending != null) return pending;
    if (state.isRecording) return Future.value(true);
    final operation = _startRecording();
    _recordingStart = operation;
    unawaited(
      operation.whenComplete(() {
        if (identical(_recordingStart, operation)) _recordingStart = null;
      }),
    );
    return operation;
  }

  Future<bool> _startRecording() async {
    final generation = _beginInput();
    if (generation == null) return false;
    _livePreviewOwner = null;
    _liveSpeechAllowsFileFallback = false;
    state = state.copyWith(
      isPreparingRecording: true,
      isLiveTranscribing: false,
      error: null,
      voicePreview: '',
    );
    try {
      final recorder = _ensureAudioRecorder();
      final permitted = await recorder.hasPermission();
      _check(generation);
      if (!permitted) {
        _reportError(
          generation,
          AppLocalizations(
            Locale(_ref.read(settingsProvider).language),
          ).get('microphonePermissionDenied'),
        );
        return false;
      }
      // Windows and mobile must both hydrate saved ASR settings before capture.
      await _ref.read(settingsProvider.notifier).ready;
      _check(generation);
      final tempDir = await _temporaryDirectory();
      _check(generation);
      return await _serializeRecorder(() async {
        _check(generation);
        if (_nativeRecording) return true;
        await tempDir.create(recursive: true);
        _check(generation);
        final settings = _ref.read(settingsProvider);
        final speech = settings.speech;
        final localSpeech = _ref.read(localSpeechServiceProvider);
        final realtime =
            speech.enabled &&
            speech.endpoint == TencentSpeechCredentials.realtimeEndpoint;
        final realtimeConfigured =
            realtime &&
            speech.isConfigured &&
            TencentSpeechCredentials.decode(speech.apiKey) != null;
        final canStreamForGesture =
            realtimeConfigured ||
            speech.isConfigured ||
            localSpeech.supported ||
            LLMService.supportsAudioTranscription(settings);
        String path =
            '${tempDir.path}/audio_${const Uuid().v4()}.${HomeController.recordingExtensionForPlatform(null, realtime)}';
        var nativeStarted = false;
        try {
          _nativeRecording = true;
          // Tencent's speech engines accept 8/16k input. Capture a 16k mono
          // speech track when enabled so the recorded file is ready to upload.
          final config = realtime
              ? tencentRecordingProfile()
              : localSpeech.android && speech.enabled
              ? const RecordConfig(
                  sampleRate: 16000,
                  numChannels: 1,
                  bitRate: 64000,
                )
              : const RecordConfig();
          if (canStreamForGesture) {
            final wavPath = '${tempDir.path}/audio_${const Uuid().v4()}.wav';
            try {
              _pcmRecording = await LivePcmRecording.start(recorder, wavPath);
              path = wavPath;
            } catch (error) {
              if (realtimeConfigured ||
                  !LivePcmRecording.isStreamUnsupportedError(error)) {
                rethrow;
              }
              _pcmRecording = null;
              await recorder.start(config, path: path);
            }
          } else {
            await recorder.start(config, path: path);
          }
          nativeStarted = true;
          _check(generation);
          _recordingOutputPath = path;
          _recordingGeneration = generation;
          state = state.copyWith(
            isRecording: true,
            isPreparingRecording: false,
            error: null,
          );
          // Recognize alongside capture so a later upward/right gesture can
          // display existing text instead of replaying its recorded prefix.
          // This is only available with an enabled, configured real-time service.
          prepareRecordingTranscription();
          return true;
        } catch (_) {
          // If native start succeeded before runtime pause, preserve strict
          // _discardRecording semantics so recovery retries on cancel failure.
          // If start itself threw, never wedge _nativeRecording = true forever.
          if (nativeStarted) {
            if (_nativeRecording) await _discardRecording();
          } else {
            try {
              if (_nativeRecording) await _discardRecording();
            } catch (_) {
              _nativeRecording = false;
            }
          }
          rethrow;
        }
      });
    } catch (error) {
      _reportError(generation, _t('startRecordingFailed', {'error': '$error'}));
      return false;
    } finally {
      if (_isCurrent(generation)) {
        state = state.copyWith(isPreparingRecording: false);
      }
    }
  }

  /// Idempotent for both recorder readiness and subsequent upward gestures.
  /// With enabled real-time ASR, capture is sent before selecting text/save.
  void prepareRecordingTranscription() {
    final generation = _recordingGeneration;
    final pcm = _pcmRecording;
    if (generation == null ||
        pcm == null ||
        _liveSpeech != null ||
        !_isCurrent(generation)) {
      return;
    }
    final settings = _ref.read(settingsProvider).speech;
    try {
      _livePreviewOwner = pcm;
      _liveSpeechAllowsFileFallback = false;
      _liveSpeech = _ref
          .read(speechRecognitionServiceProvider)
          .startRealtime(
            pcm.pcm,
            settings,
            onText: (text) {
              if (_isCurrent(generation) &&
                  identical(_livePreviewOwner, pcm) &&
                  state.voicePreview != text) {
                state = state.copyWith(voicePreview: text);
              }
            },
          );
      _previewSpeech = _liveSpeech;
      state = state.copyWith(isLiveTranscribing: true);
    } on SpeechRecognitionException {
      /* Preserve local audio for explicit retry. */
    }
  }

  /// Starts speech-to-text transcription immediately when the user swipes up
  /// and turns right (or starts desktop voice dictation), without waiting for
  /// finger release across on-device, Tencent, and Whisper backends.
  void startGestureTranscription() {
    prepareRecordingTranscription();
    final generation = _recordingGeneration;
    final pcm = _pcmRecording;
    if (generation == null ||
        pcm == null ||
        _liveSpeech != null ||
        !_isCurrent(generation)) {
      return;
    }
    final settings = _ref.read(settingsProvider);
    final localSpeech = _ref.read(localSpeechServiceProvider);
    void publishPreview(String text) {
      if (_isCurrent(generation) &&
          identical(_livePreviewOwner, pcm) &&
          state.voicePreview != text) {
        state = state.copyWith(voicePreview: text);
      }
    }

    if (!settings.speech.enabled && localSpeech.supported) {
      try {
        _livePreviewOwner = pcm;
        _liveSpeechAllowsFileFallback = true;
        final session = localSpeech.startLive(
          pcm.pcm,
          settings.language,
          onText: publishPreview,
        );
        _liveSpeech = session;
        _previewSpeech = session;
        state = state.copyWith(isLiveTranscribing: true);
        unawaited(
          session.result.then<void>(
            (_) {},
            onError: (Object error, StackTrace _) {
              // If the platform stream method is unavailable, clear _liveSpeech
              // so release seamlessly falls back to file-based transcribe().
              if (identical(_liveSpeech, session) &&
                  (error is MissingPluginException ||
                      error is UnsupportedError ||
                      (error is PlatformException &&
                          error.code == 'speech_unavailable'))) {
                _liveSpeech = null;
                if (identical(_previewSpeech, session)) _previewSpeech = null;
              }
            },
          ),
        );
        return;
      } catch (_) {
        _liveSpeech = null;
        _previewSpeech = null;
      }
    }

    final canSnapshot =
        (settings.speech.enabled && settings.speech.isConfigured) ||
        (!settings.speech.enabled &&
            LLMService.supportsAudioTranscription(settings));
    if (canSnapshot) {
      _livePreviewOwner = pcm;
      _liveSpeechAllowsFileFallback = true;
      final session = _ProgressiveSnapshotTranscriber.start(
        pcm: pcm,
        transcribeFile: (snapPath) => _transcribeCapture(snapPath, generation),
        isActive: () => _isCurrent(generation),
        onText: publishPreview,
      );
      _liveSpeech = session;
      _previewSpeech = session;
      state = state.copyWith(isLiveTranscribing: true);
    }
  }

  void cancelLiveTranscription() {
    _previewSpeech?.cancel();
    if (identical(_liveSpeech, _previewSpeech)) {
      _liveSpeech = null;
      _liveSpeechAllowsFileFallback = false;
    }
    _previewSpeech = null;
    _livePreviewOwner = null;
    if (mounted) {
      state = state.copyWith(voicePreview: '', isLiveTranscribing: false);
    }
  }

  Future<
    ({
      String path,
      DataGeneration generation,
      bool ownedTemporary,
      Future<String>? liveText,
    })?
  >
  _stopCapture({bool transcribe = false}) async {
    final generation = _recordingGeneration;
    if (generation == null) return null;
    final expectedPath = _recordingOutputPath;
    final live = _liveSpeech;
    final allowFallback = _liveSpeechAllowsFileFallback;
    _liveSpeech = null;
    _liveSpeechAllowsFileFallback = false;
    if (!transcribe) {
      live?.cancel();
      _livePreviewOwner = null;
      if (identical(_previewSpeech, live)) _previewSpeech = null;
    }
    _recordingOutputPath = null;
    _recordingGeneration = null;
    try {
      final path = await _serializeRecorder(() async {
        if (!_isCurrent(generation)) {
          await _discardRecording();
          return null;
        }
        final pcm = _pcmRecording;
        _pcmRecording = null;
        final String? path;
        try {
          final nativePath = await _activeRecorder?.stop();
          path = pcm == null ? nativePath : await pcm.finish();
        } catch (_) {
          await pcm?.discard();
          rethrow;
        } finally {
          _nativeRecording = false;
        }
        if (!_isCurrent(generation)) {
          // Stop raced recovery. The result was never confirmed for import.
          if (path != null) {
            final temporary = File(path);
            if (await temporary.exists()) await temporary.delete();
          }
          return null;
        }
        return path;
      });
      if (_isCurrent(generation)) {
        state = state.copyWith(isRecording: false, isLiveTranscribing: false);
        if (path != null) {
          Future<String>? resolvedLiveText;
          if (transcribe && live != null) {
            final candidate = allowFallback
                ? live.result.catchError((Object error, StackTrace stack) {
                    if (error is MissingPluginException ||
                        error is UnsupportedError ||
                        (error is PlatformException &&
                            (error.code == 'speech_unavailable' ||
                                error.code == 'speech_client'))) {
                      return _transcribeCapture(path, generation);
                    }
                    Error.throwWithStackTrace(error, stack);
                  })
                : live.result;
            // Guard against unhandled Zone errors while RecordingDurationReader
            // inspects the WAV file before createVoiceTextDraft awaits liveText.
            unawaited(
              candidate.then<void>((_) {}, onError: (Object _, StackTrace __) {}),
            );
            resolvedLiveText = candidate;
          }
          return (
            path: path,
            generation: generation,
            liveText: resolvedLiveText,
            ownedTemporary:
                expectedPath != null && p.equals(expectedPath, path),
          );
        }
      }
    } catch (error) {
      live?.cancel();
      if (_isCurrent(generation)) {
        state = state.copyWith(isRecording: false, isLiveTranscribing: false);
      }
      _reportError(generation, _t('stopRecordingFailed', {'error': '$error'}));
    }
    return null;
  }

  Future<void> stopRecordingAndProcess() async {
    final capture = await _stopCapture();
    if (capture != null) {
      _processAudio(
        capture.path,
        capture.generation,
        ownedTemporary: capture.ownedTemporary,
      );
    }
  }

  Future<bool> cancelRecording() async {
    final generation = _recordingGeneration;
    if (generation == null) return false;
    try {
      await _serializeRecorder(_discardRecording);
      return true;
    } catch (_) {
      _reportError(
        generation,
        AppLocalizations(
          Locale(_ref.read(settingsProvider).language),
        ).get('voiceCancelFailed'),
      );
      return false;
    } finally {
      if (_isCurrent(generation)) {
        state = state.copyWith(
          isRecording: false,
          isLiveTranscribing: false,
          voicePreview: '',
        );
      }
    }
  }

  Future<String> _transcribeCapture(
    String path,
    DataGeneration generation,
  ) async {
    _check(generation);
    final settings = _ref.read(settingsProvider);
    if (settings.speech.enabled) {
      final text = await _ref
          .read(speechRecognitionServiceProvider)
          .transcribe(path, settings.speech);
      _check(generation);
      return text;
    }
    final local = _ref.read(localSpeechServiceProvider);
    if (local.supported) {
      try {
        final text = await local.transcribe(path, settings.language);
        _check(generation);
        return text;
      } on PlatformException catch (error) {
        _check(generation);
        if (local.android &&
            error.code != 'speech_permission_denied' &&
            error.code != 'speech_cancelled') {
          throw const SpeechRecognitionException('not_configured');
        }
        rethrow;
      }
    }
    return _ref.read(llmServiceProvider).transcribeAudio(path, settings);
  }

  Future<void> _saveVoiceMemo(
    String path,
    DataGeneration generation, {
    String? recordId,
    String? memoId,
  }) async {
    final l10n = AppLocalizations(Locale(_ref.read(settingsProvider).language));
    final id = recordId ?? await _saveMedia('audio', path, generation);
    _check(generation);
    final raw = _ref.read(remindersByIdProvider)['capture:$id'];
    if (raw != null) {
      await _ref
          .read(remindersProvider.notifier)
          .updateReminderForGeneration(
            raw.copyWith(
              taskTitle: l10n.get('voiceMemoTitle'),
              taskSummary: l10n.get('voiceMemoSummary'),
              capturePending: false,
            ),
            generation,
            baseline: raw,
          );
      return;
    }
    await _ref
        .read(remindersProvider.notifier)
        .addReminderForGeneration(
          Reminder(
            id: memoId ?? const Uuid().v4(),
            recordId: id,
            taskTitle: l10n.get('voiceMemoTitle'),
            taskSummary: l10n.get('voiceMemoSummary'),
            quadrantLevel: 2,
            urgencyLevel: 'General',
            importanceLevel: 'Important',
          ),
          generation,
        );
  }

  /// The editor can send this exact capture without recording or recognizing it
  /// again. Recognition and saving share a lease; neither deletes the other's file.
  VoiceTextDraft createVoiceTextDraft() {
    final previewOwner = _livePreviewOwner;
    final captureFuture = _stopCapture(transcribe: true);
    var valid = false,
        saved = false,
        originalRequested = false,
        released = false;
    String? savedPath;
    final recordId = const Uuid().v4();

    void detachPreview({bool cancel = true}) {
      if (identical(_livePreviewOwner, previewOwner)) {
        if (cancel) _previewSpeech?.cancel();
        _livePreviewOwner = null;
        _previewSpeech = null;
      }
    }

    final ready = captureFuture.then((capture) async {
      if (capture == null || !_isCurrent(capture.generation)) return null;
      final duration = await const RecordingDurationReader().read(capture.path);
      if (!_isCurrent(capture.generation)) return null;
      if (duration != null &&
          duration < RecordingDurationReader.minimumCapture) {
        _reportError(
          capture.generation,
          AppLocalizations(
            Locale(_ref.read(settingsProvider).language),
          ).get('recordingTooShort'),
        );
        detachPreview();
        return null;
      }
      valid = true;
      return capture;
    });
    final result = () async {
      final capture = await ready;
      if (capture == null) return null;
      final operation = _startPending(capture.generation);
      try {
        final text =
            await (capture.liveText ??
                _transcribeCapture(capture.path, capture.generation));
        _check(capture.generation);
        if (text.trim().isEmpty) throw const FormatException('Empty speech');
        return originalRequested ? null : text.trim();
      } catch (_) {
        if (_isCurrent(capture.generation) && !originalRequested && !released) {
          _reportError(
            capture.generation,
            AppLocalizations(
              Locale(_ref.read(settingsProvider).language),
            ).get('voiceTextReview'),
          );
        }
        return null;
      } finally {
        _finishPending(operation);
      }
    }();

    Future<bool> saveOriginal() async {
      final capture = await ready;
      if (capture == null || !_isCurrent(capture.generation)) return false;
      originalRequested = true;
      detachPreview();
      final operation = _startPending(capture.generation);
      try {
        savedPath ??= await _saveFileToLocal(capture.path, capture.generation);
        _check(capture.generation);
        await _saveMedia(
          'audio',
          savedPath!,
          capture.generation,
          recordId: recordId,
        );
        _check(capture.generation);
        await _saveVoiceMemo(
          savedPath!,
          capture.generation,
          recordId: recordId,
          memoId: 'capture:$recordId',
        );
        _check(capture.generation);
        saved = true;
        state = state.copyWith(error: null);
        return true;
      } catch (_) {
        if (_isCurrent(capture.generation)) {
          _reportError(
            capture.generation,
            AppLocalizations(
              Locale(_ref.read(settingsProvider).language),
            ).get('voiceMemoSaveFailed'),
          );
        }
        return false;
      } finally {
        _finishPending(operation);
      }
    }

    return VoiceTextDraft(
      result: result,
      saveOriginal: saveOriginal,
      releaseCapture: (sentText) async {
        released = true;
        detachPreview(cancel: false);
        final capture = await captureFuture;
        // Do not make sending edited text wait for a slow final ASR response.
        // The lease keeps the file until that reader has actually completed.
        unawaited(
          () async {
            final text = await result;
            if (capture == null) return;
            if (!sentText &&
                text == null &&
                valid &&
                !saved &&
                _isCurrent(capture.generation)) {
              await saveOriginal();
            }
            if ((!valid ||
                    saved ||
                    sentText ||
                    text != null ||
                    !_isCurrent(capture.generation)) &&
                capture.ownedTemporary) {
              try {
                await File(capture.path).delete();
              } on FileSystemException catch (_) {
                // A failed memo save retains its capture for cache recovery.
              }
            }
            detachPreview();
          }().catchError((Object _) {}),
        );
      },
    );
  }

  /// This path returns a draft only. It never extracts or submits tasks from
  /// recognized text. On a genuine recognition failure, preserve an audio memo.
  Future<String?> stopRecordingToText({bool Function()? canAcceptDraft}) async {
    final previewOwner = _livePreviewOwner;
    final capture = await _stopCapture(transcribe: true);
    if (capture == null) return null;
    final (
      path: path,
      generation: generation,
      ownedTemporary: _,
      liveText: liveText,
    ) = capture;
    if (!_isCurrent(generation)) {
      try {
        await File(path).delete();
      } catch (_) {}
      return null;
    }
    final operation = _startPending(generation);
    var removeTemporary = false;
    try {
      final duration = await const RecordingDurationReader().read(path);
      _check(generation);
      if (duration != null &&
          duration < RecordingDurationReader.minimumCapture) {
        removeTemporary = true;
        _reportError(
          generation,
          AppLocalizations(
            Locale(_ref.read(settingsProvider).language),
          ).get('recordingTooShort'),
        );
        return null;
      }
      final text = await (liveText ?? _transcribeCapture(path, generation));
      _check(generation);
      if (text.trim().isEmpty) {
        throw const FormatException('No recognized speech');
      }
      if (canAcceptDraft != null && !canAcceptDraft()) {
        // Preserve the capture if its destination closes during recognition.
        throw StateError('The voice draft input is no longer available.');
      }
      removeTemporary = true;
      return text.trim();
    } catch (error) {
      if (!_isCurrent(generation)) {
        removeTemporary = true;
        return null;
      }
      if (error is SpeechRecognitionException && error.code == 'cancelled') {
        removeTemporary = true;
        return null;
      }
      try {
        final saved = await _saveFileToLocal(path, generation);
        _check(generation);
        await _saveVoiceMemo(saved, generation);
        removeTemporary = true;
        _reportError(
          generation,
          error is SpeechRecognitionException
              ? speechText(_ref.read(settingsProvider).language, error.code)
              : AppLocalizations(
                  Locale(_ref.read(settingsProvider).language),
                ).get(
                  error is PlatformException &&
                          error.code == 'speech_permission_denied'
                      ? 'voiceSpeechPermissionSaved'
                      : 'voiceTextUnavailableSaved',
                ),
        );
      } catch (_) {
        _reportError(
          generation,
          AppLocalizations(
            Locale(_ref.read(settingsProvider).language),
          ).get('voiceMemoSaveFailed'),
        );
      }
      return null;
    } finally {
      if (removeTemporary) {
        try {
          await File(path).delete();
        } catch (_) {
          /* Only our new capture; cache cleanup may retry. */
        }
      }
      if (identical(_livePreviewOwner, previewOwner)) {
        _livePreviewOwner = null;
        _previewSpeech = null;
      }
      _finishPending(operation);
    }
  }

  Future<void> toggleRecording() async {
    if (state.isRecording) {
      await stopRecordingAndProcess();
    } else {
      await startRecording();
    }
  }

  void _processAudio(
    String path,
    DataGeneration generation, {
    required bool ownedTemporary,
  }) {
    _launch(
      generation,
      () async {
        final duration = await const RecordingDurationReader().read(path);
        _check(generation);
        if (duration != null &&
            duration < RecordingDurationReader.minimumCapture) {
          // Only this just-finished, unimported capture is discarded. Existing
          // attachments and unrecognized formats are never deleted here.
          if (ownedTemporary) {
            try {
              await File(path).delete();
            } on FileSystemException catch (_) {
              // Ignore transient OS file locks on temporary capture files.
            }
          }
          _check(generation);
          _reportError(
            generation,
            AppLocalizations(
              Locale(_ref.read(settingsProvider).language),
            ).get('recordingTooShort'),
          );
          return;
        }
        final savedPath = await _saveFileToLocal(path, generation);
        _check(generation);
        final settings = _ref.read(settingsProvider);
        final service = _ref.read(llmServiceProvider);
        final id = await _saveMedia(
          'audio',
          savedPath,
          generation,
          durableCapture: true,
        );
        _check(generation);
        // Retire only the temporary path allocated for this capture, after
        // the copied attachment and its durable capture record are committed.
        // Failure to reclaim cache must not turn a saved recording into failure.
        if (ownedTemporary && !p.equals(path, savedPath)) {
          try {
            await File(path).delete();
          } on FileSystemException catch (_) {
            // The OS can reclaim a busy cache file later; the durable copy stays.
          }
          _check(generation);
        }
        // Plain release saves original audio. Only the explicit up/right
        // gesture (stopRecordingToText) invokes Tencent file recognition.
        if (_ref.read(localSpeechServiceProvider).android ||
            settings.speech.enabled) {
          await _saveVoiceMemo(savedPath, generation, recordId: id);
          return;
        }
        try {
          final text = await _transcribeCapture(savedPath, generation);
          _check(generation);
          final tasks = await service.extractTasks(text, settings);
          _check(generation);
          await _saveTasks(
            tasks,
            generation,
            recordId: id,
            originalText: text,
            preview: settings.hasConfiguredExtraction,
          );
        } on AudioTranscriptionUnsupportedException catch (_) {
          _check(generation);
          await _saveVoiceMemo(savedPath, generation, recordId: id);
          if (settings.apiKey.trim().isNotEmpty) {
            _reportError(
              generation,
              AppLocalizations(
                Locale(settings.language),
              ).get('voiceTextUnavailableSaved'),
            );
          }
        } on PlatformException catch (error) {
          _check(generation);
          await _saveVoiceMemo(savedPath, generation, recordId: id);
          _reportError(
            generation,
            AppLocalizations(Locale(settings.language)).get(
              error.code == 'speech_permission_denied'
                  ? 'voiceSpeechPermissionSaved'
                  : 'voiceTextUnavailableSaved',
            ),
          );
        }
      },
      failureMessage: _t('voiceParseNotice'),
      explainModelError: true,
    );
  }
}
