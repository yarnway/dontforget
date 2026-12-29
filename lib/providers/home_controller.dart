import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import '../l10n/app_localizations.dart';
import '../models/tencent_speech_credentials.dart';
import '../l10n/routine_policy_strings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/media_record.dart';
import '../models/reminder.dart';
import '../models/task_details.dart';
import '../models/agent_models.dart';
import '../services/llm_service.dart';
import '../services/local_media_store.dart';
import '../services/recording_duration_reader.dart';
import '../services/tencent_recording_profile.dart';
import '../services/live_pcm_recording.dart';
import '../services/voice_text_draft.dart';
import '../services/local_speech_service.dart';
import '../services/speech_recognition_service.dart';
import '../l10n/speech_recognition_strings.dart';
import '../services/quick_reminder_parser.dart';
import '../services/scheduled_task_reminder.dart';
import '../services/recovery/runtime_gate.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'providers.dart';

part 'home_voice_session.dart';
part 'home_voice_capture.dart';
part 'home_media_capture.dart';

class HomeState {
  static const _unchanged = Object();
  final bool isLoading;
  final bool isRecording;
  final bool isPreparingRecording;
  final bool isLiveTranscribing;
  final int pendingTasksCount;
  final String? error;
  final String voicePreview;

  HomeState({
    this.isLoading = false,
    this.isRecording = false,
    this.isPreparingRecording = false,
    this.isLiveTranscribing = false,
    this.pendingTasksCount = 0,
    this.error,
    this.voicePreview = '',
  });

  bool get isProcessingInBackground => pendingTasksCount > 0;

  HomeState copyWith({
    bool? isLoading,
    bool? isRecording,
    bool? isPreparingRecording,
    bool? isLiveTranscribing,
    int? pendingTasksCount,
    Object? error = _unchanged,
    String? voicePreview,
  }) {
    return HomeState(
      isLoading: isLoading ?? this.isLoading,
      isRecording: isRecording ?? this.isRecording,
      isPreparingRecording: isPreparingRecording ?? this.isPreparingRecording,
      isLiveTranscribing: isLiveTranscribing ?? this.isLiveTranscribing,
      pendingTasksCount: pendingTasksCount ?? this.pendingTasksCount,
      error: identical(error, _unchanged) ? this.error : error as String?,
      voicePreview: voicePreview ?? this.voicePreview,
    );
  }
}

final homeControllerProvider = StateNotifierProvider<HomeController, HomeState>(
  (ref) {
    return HomeController(ref);
  },
);

abstract class _HomeControllerBase extends StateNotifier<HomeState> {
  static final RegExp _pathSepPattern = RegExp(r'[/\\]');
  static final RegExp _commandPrefixPattern = RegExp(r'^/(agent|goal)\s+');

  final Ref _ref;
  final DatabaseHelper _database;
  final AudioRecorder? _injectedRecorder;
  AudioRecorder? _lazyRecorder;
  AudioRecorder? get _activeRecorder => _injectedRecorder ?? _lazyRecorder;
  AudioRecorder _ensureAudioRecorder() =>
      _injectedRecorder ?? (_lazyRecorder ??= AudioRecorder());
  final Future<Directory> Function() _temporaryDirectory;
  final RuntimeRecoveryGate _runtime;
  late final RuntimeRecoveryToken? _birth;
  Future<void> _recorderOperations = Future<void>.value();
  bool _nativeRecording = false;
  Future<bool>? _recordingStart;
  final Future<XFile?> Function(ImageSource) _pickImage;
  final Future<XFile?> Function() _pickVideo;
  final Future<PlatformFile?> Function() _pickFile;
  final Future<String> Function(String) _importFile;
  final Map<Object, DataGeneration> _pending = {};
  final Set<String> _activeCaptures = {};
  DataGeneration? _recordingGeneration;
  String? _recordingOutputPath;
  LivePcmRecording? _pcmRecording;
  LiveSpeechSession? _liveSpeech;
  LiveSpeechSession? _previewSpeech;
  LivePcmRecording? _livePreviewOwner;
  bool _liveSpeechAllowsFileFallback = false;

  _HomeControllerBase(
    this._ref, {
    Future<XFile?> Function(ImageSource)? pickImage,
    Future<XFile?> Function()? pickVideo,
    Future<PlatformFile?> Function()? pickFile,
    Future<String> Function(String)? importFile,
    AudioRecorder? audioRecorder,
    Future<Directory> Function()? temporaryDirectory,
  }) : _runtime = _ref.read(runtimeRecoveryGateProvider),
       _injectedRecorder = audioRecorder,
       _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
       _database = _ref.read(databaseHelperProvider),
       _pickImage =
           pickImage ?? ((source) => ImagePicker().pickImage(source: source)),
       _pickVideo =
           pickVideo ??
           (() => ImagePicker().pickVideo(source: ImageSource.gallery)),
       _pickFile = pickFile ?? (() => FilePicker.pickFile(type: FileType.any)),
       _importFile = importFile ?? LocalMediaStore().importFile,
       super(HomeState()) {
    _birth = _runtime.paused ? null : _runtime.capture();
    if (_birth != null) _runtime.register(this, _quiesce);
  }

  @override
  void dispose() {
    _runtime.unregister(this);
    unawaited(
      _serializeRecorder(() async {
        try {
          await _discardRecording();
        } finally {
          await _activeRecorder?.dispose();
        }
      }).catchError((Object _) {}),
    );
    super.dispose();
  }

  Future<T> _serializeRecorder<T>(Future<T> Function() action) {
    final result = _recorderOperations.then((_) => action());
    _recorderOperations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return result;
  }

  Future<void> _discardRecording() async {
    _liveSpeech?.cancel();
    _previewSpeech?.cancel();
    _previewSpeech = null;
    _liveSpeech = null;
    _livePreviewOwner = null;
    _liveSpeechAllowsFileFallback = false;
    _recordingGeneration = null;
    _recordingOutputPath = null;
    final pcm = _pcmRecording;
    _pcmRecording = null;
    Object? cancelError;
    StackTrace? cancelStack;
    if (_nativeRecording) {
      try {
        // cancel removes the unconfirmed temporary capture; it never imports it.
        // Only clear _nativeRecording once cancel succeeds so recovery retries
        // will attempt native cleanup again after a transient platform error.
        await _activeRecorder?.cancel();
        _nativeRecording = false;
      } catch (error, stack) {
        cancelError = error;
        cancelStack = stack;
      }
    }
    try {
      await pcm?.discard();
    } catch (error, stack) {
      cancelError ??= error;
      cancelStack ??= stack;
    }
    if (cancelError != null) {
      Error.throwWithStackTrace(cancelError, cancelStack!);
    }
  }

  Future<void> _quiesce() async {
    _pending.clear();
    _activeCaptures.clear();
    if (mounted) state = HomeState();
    _ref.read(speechRecognitionServiceProvider).cancel();
    await _ref.read(localSpeechServiceProvider).cancel();
    await _serializeRecorder(_discardRecording);
  }

  bool _isCurrent(DataGeneration generation) =>
      mounted && _runtime.isCurrent(_birth) && _database.isCurrent(generation);

  void _check(DataGeneration generation) {
    _runtime.check(_birth);
    _database.checkGeneration(generation);
    if (!mounted) {
      throw StateError('Input controller is no longer active.');
    }
  }

  String _t(String key, [Map<String, String> params = const {}]) {
    var value = AppLocalizations(
      Locale(_ref.read(settingsProvider).language),
    ).get(key);
    for (final entry in params.entries) {
      value = value.replaceAll('{${entry.key}}', entry.value);
    }
    return value;
  }

  DataGeneration? _beginInput() {
    if (!mounted || !_runtime.isCurrent(_birth)) {
      return null;
    }
    try {
      return _database.captureGeneration();
    } on DatabaseAccessException {
      state = state.copyWith(error: _t('dataTemporarilyUnavailable'));
      return null;
    }
  }

  void _publishPendingCount({bool clearError = false}) {
    if (mounted && _runtime.isCurrent(_birth)) {
      // Operation bookkeeping can settle after maintenance; only current work
      // contributes to the new session, and no old result/error is published.
      final count = _pending.values.where(_database.isCurrent).length;
      state = clearError
          ? state.copyWith(error: null, pendingTasksCount: count)
          : state.copyWith(pendingTasksCount: count);
    }
  }

  Object _startPending(DataGeneration generation) {
    _check(generation);
    final operation = Object();
    _pending[operation] = generation;
    _publishPendingCount(clearError: true);
    return operation;
  }

  void _finishPending(Object operation) {
    _pending.remove(operation);
    _publishPendingCount();
  }

  void _reportError(DataGeneration generation, String message) {
    if (_isCurrent(generation)) {
      state = state.copyWith(error: message);
    }
  }

  void _launch(
    DataGeneration generation,
    Future<void> Function() action, {
    required String failureMessage,
    bool explainModelError = false,
  }) {
    final operation = _startPending(generation);
    unawaited(
      Future<void>(() async {
        try {
          _check(generation);
          await action();
        } catch (error) {
          if (_isCurrent(generation)) {
            final message = explainModelError
                ? '$failureMessage: ${_ref.read(llmServiceProvider).formatLocalizedErrorMessage(error, _ref.read(settingsProvider).language)}'
                : failureMessage;
            _reportError(generation, message);
          }
        } finally {
          _finishPending(operation);
        }
      }),
    );
  }

  Future<String> _saveFileToLocal(String path, DataGeneration generation) =>
      _database.runOperation(generation, () async {
        _check(generation);
        return _importFile(path);
      });

  Future<void> _saveTasks(
    List<Reminder> tasks,
    DataGeneration generation, {
    String? recordId,
    String? originalText,
    bool preview = false,
  }) async {
    if (recordId != null) {
      final notifier = _ref.read(remindersProvider.notifier);
      final raw = _ref.read(remindersByIdProvider)['capture:$recordId'];
      if (raw != null) {
        if (preview && !raw.capturePending) return;
        var source = raw.copyWith(
          sourceText: originalText ?? raw.sourceText,
          taskSummary: raw.taskSummary == raw.sourceText
              ? originalText ?? raw.taskSummary
              : raw.taskSummary,
        );
        final updatedSource = await notifier.updateReminderForGeneration(
          source,
          generation,
          baseline: raw,
        );
        source = updatedSource.reminder ?? source;
        if (preview) {
          final label = AppLocalizations(
            Locale(_ref.read(settingsProvider).language),
          ).get('capturedAttachment');
          final result = await notifier.enrichCapture(
            source,
            tasks,
            generation,
            allowAutomatic:
                raw.taskTitle == label && raw.details.history.isEmpty,
          );
          if (result.nativeSyncFailures > 0) {
            _reportError(
              generation,
              AppLocalizations(
                Locale(_ref.read(settingsProvider).language),
              ).get('reminderNativeSyncFailed'),
            );
          }
        } else if (tasks.isNotEmpty) {
          final memo = Reminder.fromJson({
            ...tasks.first.toJson(),
            'id': raw.id,
            'record_id': recordId,
            'source_text': source.sourceText,
            'capture_pending': 0,
            'trigger_time': null,
          });
          await notifier.updateReminderForGeneration(
            memo,
            generation,
            baseline: source,
          );
        }
        return;
      }
    }
    for (final task in tasks) {
      _check(generation);
      var saved = recordId == null ? task : task.copyWith(recordId: recordId);
      final result = await _ref
          .read(remindersProvider.notifier)
          .addReminderForGeneration(saved, generation);
      _check(generation);
      if (result.nativeSyncFailed) {
        final language = _ref.read(settingsProvider).language;
        _reportError(
          generation,
          AppLocalizations(Locale(language)).get('reminderNativeSyncFailed'),
        );
      }
    }
  }

  Future<String> _saveMedia(
    String type,
    String path,
    DataGeneration generation, {
    bool durableCapture = false,
    String? recordId,
  }) async {
    _check(generation);
    final id = recordId ?? const Uuid().v4();
    final media = _ref.read(mediaRecordsProvider.notifier);
    await media.ready;
    _check(generation);
    if (recordId == null ||
        !_ref.read(mediaRecordByIdProvider).containsKey(id)) {
      await media.addRecordForGeneration(
        MediaRecord(
          id: id,
          type: type,
          contentOrPath: path,
          createdAt: DateTime.now(),
        ),
        generation,
      );
    }
    _check(generation);
    if (durableCapture) {
      final settings = _ref.read(settingsProvider);
      final name = path.split(_pathSepPattern).last;
      await _ref
          .read(remindersProvider.notifier)
          .addReminderForGeneration(
            Reminder(
              id: 'capture:$id',
              recordId: id,
              taskTitle: AppLocalizations(
                Locale(settings.language),
              ).get('capturedAttachment'),
              taskSummary: name,
              sourceText: name,
              quadrantLevel: 2,
              capturePending: settings.hasConfiguredExtraction,
            ),
            generation,
          );
      _check(generation);
    }
    return id;
  }
}

class HomeController extends _HomeControllerBase
    with _HomeVoiceCapture, _HomeMediaCapture {
  HomeController(
    super.ref, {
    super.pickImage,
    super.pickVideo,
    super.pickFile,
    super.importFile,
    super.audioRecorder,
    super.temporaryDirectory,
  });

  static String recordingExtensionForPlatform([
    TargetPlatform? platform,
    bool realtime = false,
  ]) {
    if (realtime) return 'wav';
    final target = platform ?? defaultTargetPlatform;
    return target == TargetPlatform.windows ? 'aac' : 'm4a';
  }

  Future<MultiAgentExecutionResult> processWithMultiAgent(
    String complexGoal,
  ) async {
    _runtime.check(_birth);
    final generation = _database.captureGeneration();
    return _processWithMultiAgent(complexGoal, generation);
  }

  Future<MultiAgentExecutionResult> _processWithMultiAgent(
    String complexGoal,
    DataGeneration generation,
  ) async {
    final trimmed = complexGoal.trim();
    if (trimmed.isEmpty) {
      throw Exception(_t('goalContentRequired'));
    }
    final operation = _startPending(generation);
    try {
      final service = _ref.read(multiAgentServiceProvider);
      final settings = _ref.read(settingsProvider);
      final existingTasks = _ref.read(remindersProvider);
      final result = await service.executePipeline(
        trimmed,
        settings: settings,
        existingTasks: existingTasks,
        language: settings.language,
      );
      _check(generation);
      await _saveTasks(result.scheduledTasks, generation);
      return result;
    } catch (error) {
      _reportError(generation, _t('multiAgentError', {'error': '$error'}));
      rethrow;
    } finally {
      _finishPending(operation);
    }
  }

  Future<bool> processText(
    String text, {
    DateTime? reminderTime,
    bool memoOnly = false,
    String? captureId,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return false;
    }
    final generation = _beginInput();
    if (generation == null) {
      return false;
    }
    if (!memoOnly &&
        (trimmed.startsWith('/agent ') || trimmed.startsWith('/goal '))) {
      final goal = trimmed.replaceFirst(_HomeControllerBase._commandPrefixPattern, '');
      if (goal.isNotEmpty) {
        try {
          await _processWithMultiAgent(goal, generation);
        } catch (_) {
          // The same generation owns both the command and its error state.
          return false;
        }
        return true;
      }
    }
    final settings = _ref.read(settingsProvider);
    final now = DateTime.now();
    final parsed = memoOnly
        ? null
        : QuickReminderParser.parse(trimmed, now: now);
    final localRule = !memoOnly && !settings.hasConfiguredExtraction
        ? QuickReminderParser.recurrence(trimmed)
        : null;
    final needsRecurringPlan =
        !settings.hasConfiguredExtraction &&
        !memoOnly &&
        QuickReminderParser.hasRecurrenceIntent(trimmed) &&
        (localRule == null || parsed == null);
    final event = needsRecurringPlan ? null : parsed;
    final time = memoOnly
        ? null
        : reminderTime ?? ScheduledTaskReminder.defaultTime(event, now);
    if (time != null && !time.isAfter(now)) {
      _reportError(
        generation,
        AppLocalizations(Locale(settings.language)).get('chooseFutureTime'),
      );
      return false;
    }
    final existing = captureId == null
        ? null
        : _ref.read(remindersByIdProvider)[captureId];
    if (existing != null) return existing.sourceText == text;
    final extractedTags = QuickReminderParser.extractTags(trimmed);
    final extractedProject = QuickReminderParser.extractProject(trimmed);
    final extractedPriority = QuickReminderParser.extractPriority(trimmed);
    final extractedChecklist = QuickReminderParser.extractChecklist(trimmed);
    final checklistItems = extractedChecklist == null
        ? const <ChecklistItem>[]
        : [
            for (final label in extractedChecklist.items)
              ChecklistItem(const Uuid().v4(), label),
          ];
    final hasInlineMetadata =
        extractedTags.isNotEmpty ||
        extractedProject != null ||
        checklistItems.isNotEmpty;
    final baseDetails = hasInlineMetadata
        ? TaskDetails(
            project: extractedProject ?? '',
            tags: extractedTags,
            checklist: checklistItems,
          )
        : const TaskDetails();
    final detailsJson = reminderTime == null && time != null
        ? ScheduledTaskReminder.withLead(
            baseDetails,
            ScheduledTaskReminder.defaultLeadMinutes,
          ).encode()
        : hasInlineMetadata
        ? baseDetails.encode()
        : null;
    final rawTitle = extractedChecklist?.title ?? trimmed;
    final local = Reminder(
      id: captureId ?? const Uuid().v4(),
      createdAt: now,
      taskTitle: String.fromCharCodes(rawTitle.runes.take(80)),
      taskSummary: text,
      sourceText: text,
      quadrantLevel: extractedPriority ?? 2,
      triggerTime: time,
      timeOrigin: time == null
          ? ReminderTimeOrigin.unknown
          : ReminderTimeOrigin.manual,
      eventTime: event,
      detailsJson: detailsJson,
      capturePending: settings.hasConfiguredExtraction && !memoOnly,
      isRecurring: localRule != null && parsed != null,
      recurrenceRule: parsed == null ? 'none' : localRule ?? 'none',
    );
    final saving = _startPending(generation);
    var nativeFailed = false;
    try {
      final result = await _ref
          .read(remindersProvider.notifier)
          .addCapturedReminderForGeneration(local, generation);
      _check(generation);
      nativeFailed = result.nativeSyncFailed;
    } catch (_) {
      _reportError(generation, _t('taskSaveIncomplete'));
      _finishPending(saving);
      return false;
    }
    if (local.capturePending) retryCapture(local);
    _finishPending(saving);
    if (nativeFailed) {
      _reportError(
        generation,
        AppLocalizations(
          Locale(settings.language),
        ).get('reminderNativeSyncFailed'),
      );
    } else if (needsRecurringPlan) {
      _reportError(
        generation,
        routinePolicyText(settings.language, 'captureNeedsPlan'),
      );
    }
    return true;
  }

  bool isCaptureRunning(String id) => _activeCaptures.contains(id);

  void retryCapture(Reminder task) {
    final generation = _beginInput();
    if (generation == null) return;
    final current = _ref.read(remindersByIdProvider)[task.id];
    if (current == null ||
        !current.capturePending ||
        !task.capturePending ||
        current.sourceText == null ||
        !_activeCaptures.add(current.id)) {
      return;
    }
    _launch(
      generation,
      () async {
        try {
          final service = _ref.read(llmServiceProvider);
          await _ref.read(mediaRecordsProvider.notifier).ready;
          _check(generation);
          final record = current.recordId == null
              ? null
              : _ref.read(mediaRecordByIdProvider)[current.recordId!];
          if (record != null) {
            final path = await LocalMediaStore().resolvePath(
              record.contentOrPath,
            );
            _check(generation);
            final settings = _ref.read(settingsProvider);
            final name = path.split(_HomeControllerBase._pathSepPattern).last;
            String source = current.sourceText!;
            late List<Reminder> tasks;
            switch (record.type) {
              case 'audio':
                source = await _transcribeCapture(path, generation);
                tasks = await service.extractTasks(source, settings);
              case 'image':
                tasks = await service.extractTasksFromImage(
                  await _encodeFileBase64(path),
                  settings,
                );
              case 'file':
                source = await _readTextFilePreview(
                  path,
                  generation,
                  largeFallback: (_) => source,
                  errorFallback: name,
                );
                tasks = await service.extractTasksFromFile(
                  name,
                  source,
                  settings,
                );
              case 'video':
                tasks = await service.extractTasksFromVideo(name, settings);
              default:
                tasks = await service.extractTasks(source, settings);
            }
            _check(generation);
            await _saveTasks(
              tasks,
              generation,
              recordId: record.id,
              originalText: source,
              preview: true,
            );
            return;
          }
          final tasks = await service.extractTasks(
            current.sourceText!,
            _ref.read(settingsProvider),
          );
          _check(generation);
          final result = await _ref
              .read(remindersProvider.notifier)
              .enrichCapture(current, tasks, generation);
          if (result.nativeSyncFailures > 0) {
            _reportError(
              generation,
              AppLocalizations(
                Locale(_ref.read(settingsProvider).language),
              ).get('reminderNativeSyncFailed'),
            );
          }
        } finally {
          _activeCaptures.remove(current.id);
        }
      },
      failureMessage: _t('originalSavedForLaterAi'),
      explainModelError: true,
    );
  }

  void clearError() {
    if (mounted && _runtime.isCurrent(_birth)) {
      state = state.copyWith(error: null);
    }
  }
}
