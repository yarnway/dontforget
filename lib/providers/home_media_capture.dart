part of 'home_controller.dart';

/// Image, file, and video import plus AI extraction pipelines.
mixin _HomeMediaCapture on _HomeControllerBase {
  static const int _maxInlineTextFileBytes = 500 * 1024;
  static const int _isolateBase64ThresholdBytes = 64 * 1024;

  /// Offloads multi-MB image base64 encoding off the UI isolate while keeping
  /// tiny payloads fast and synchronous-overhead-free.
  Future<String> _encodeFileBase64(String path) async {
    final bytes = await File(path).readAsBytes();
    if (bytes.length < _isolateBase64ThresholdBytes) {
      return base64Encode(bytes);
    }
    return Isolate.run(() => base64Encode(bytes));
  }

  /// Reads UTF-8 text from small attachments, returning [largeFallback] or
  /// [errorFallback] when the file exceeds 500 KB or is binary/unreadable.
  Future<String> _readTextFilePreview(
    String path,
    DataGeneration generation, {
    required String Function(int length) largeFallback,
    required String errorFallback,
  }) async {
    try {
      final file = File(path);
      final length = await file.length();
      _check(generation);
      if (length < _maxInlineTextFileBytes) {
        return await file.readAsString();
      }
      return largeFallback(length);
    } catch (_) {
      _check(generation);
      return errorFallback;
    }
  }

  Future<void> processImageWithSource(ImageSource source) async {
    final generation = _beginInput();
    if (generation == null) {
      return;
    }
    try {
      final selected = await _pickImage(source);
      _check(generation);
      if (selected == null) {
        return;
      }
      _launch(
        generation,
        () async {
          final savedPath = await _saveFileToLocal(selected.path, generation);
          _check(generation);
          final id = await _saveMedia(
            'image',
            savedPath,
            generation,
            durableCapture: true,
          );
          _check(generation);
          final settings = _ref.read(settingsProvider);
          final service = _ref.read(llmServiceProvider);
          // Avoid reading & base64-encoding multi-MB photos when AI extraction
          // is not configured; fall straight back to the local image memo.
          final base64Image = settings.hasConfiguredExtraction
              ? await _encodeFileBase64(savedPath)
              : '';
          _check(generation);
          final tasks = await service.extractTasksFromImage(
            base64Image,
            settings,
          );
          _check(generation);
          await _saveTasks(
            tasks,
            generation,
            recordId: id,
            originalText: selected.name,
            preview: settings.hasConfiguredExtraction,
          );
        },
        failureMessage: _t('imageParseNotice'),
        explainModelError: true,
      );
    } catch (error) {
      _reportError(generation, _t('imagePickFailed', {'error': '$error'}));
    }
  }

  Future<void> processImage() => processImageWithSource(ImageSource.gallery);

  Future<void> processFile() async {
    final generation = _beginInput();
    if (generation == null) {
      return;
    }
    try {
      final file = await _pickFile();
      _check(generation);
      if (file == null || file.path == null) {
        return;
      }
      _launch(
        generation,
        () async {
          final savedPath = await _saveFileToLocal(file.path!, generation);
          _check(generation);
          final id = await _saveMedia(
            'file',
            savedPath,
            generation,
            durableCapture: true,
          );
          final content = await _readTextFilePreview(
            savedPath,
            generation,
            largeFallback: (length) =>
                '文档附件: ${file.name} (文件大小: ${(length / 1024).toStringAsFixed(1)} KB)',
            errorFallback: '文档附件: ${file.name}',
          );
          _check(generation);
          final settings = _ref.read(settingsProvider);
          final tasks = await _ref
              .read(llmServiceProvider)
              .extractTasksFromFile(file.name, content, settings);
          _check(generation);
          await _saveTasks(
            tasks,
            generation,
            recordId: id,
            originalText: content,
            preview: settings.hasConfiguredExtraction,
          );
        },
        failureMessage: _t('documentParseNotice'),
        explainModelError: true,
      );
    } catch (error) {
      _reportError(generation, _t('filePickFailed', {'error': '$error'}));
    }
  }

  Future<void> processVideo() async {
    final generation = _beginInput();
    if (generation == null) {
      return;
    }
    try {
      final selected = await _pickVideo();
      _check(generation);
      if (selected == null) {
        return;
      }
      _launch(
        generation,
        () async {
          final savedPath = await _saveFileToLocal(selected.path, generation);
          _check(generation);
          final id = await _saveMedia(
            'video',
            savedPath,
            generation,
            durableCapture: true,
          );
          _check(generation);
          final settings = _ref.read(settingsProvider);
          final tasks = await _ref
              .read(llmServiceProvider)
              .extractTasksFromVideo(selected.name, settings);
          _check(generation);
          await _saveTasks(
            tasks,
            generation,
            recordId: id,
            originalText: selected.name,
            preview: settings.hasConfiguredExtraction,
          );
        },
        failureMessage: _t('videoParseNotice'),
        explainModelError: true,
      );
    } catch (error) {
      _reportError(generation, _t('videoPickFailed', {'error': '$error'}));
    }
  }
}
