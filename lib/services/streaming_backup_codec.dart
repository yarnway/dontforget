part of 'streaming_backup_service.dart';

const _offMainSnapshotRowThreshold = 128;

Uint8List _encodeSnapshotBytesSync(Map<String, dynamic> snapshot) =>
    Uint8List.fromList(utf8.encode(jsonEncode(snapshot)));

/// Encodes a redacted DB snapshot to UTF-8 JSON bytes once (offloading larger
/// exports to a background isolate so the UI stays responsive).
Future<Uint8List> _encodeSnapshotBytes(Map<String, dynamic> snapshot) {
  final reminders = snapshot['reminders'];
  final media = snapshot['media_records'];
  final rowCount =
      (reminders is List ? reminders.length : 0) +
      (media is List ? media.length : 0);
  if (rowCount >= _offMainSnapshotRowThreshold) {
    return Isolate.run(() => _encodeSnapshotBytesSync(snapshot));
  }
  return Future.value(_encodeSnapshotBytesSync(snapshot));
}

/// Assembles the v2 bundle manifest directly from pre-encoded [snapshotBytes]
/// without re-serializing the snapshot payload a second time.
Uint8List _assembleBundleManifestBytes(
  Uint8List snapshotBytes,
  List<Map<String, dynamic>> attachments,
  List<String> missingMedia,
) {
  final prefix = utf8.encode(
    '{"format":"dontforget.bundle","bundle_version":2,"snapshot":',
  );
  final middle = utf8.encode(',"attachments":${jsonEncode(attachments)}');
  final suffix = utf8.encode(',"missing_media":${jsonEncode(missingMedia)}}');
  final out = Uint8List(
    prefix.length + snapshotBytes.length + middle.length + suffix.length,
  );
  var offset = 0;
  out.setRange(offset, offset + prefix.length, prefix);
  offset += prefix.length;
  out.setRange(offset, offset + snapshotBytes.length, snapshotBytes);
  offset += snapshotBytes.length;
  out.setRange(offset, offset + middle.length, middle);
  offset += middle.length;
  out.setRange(offset, offset + suffix.length, suffix);
  return out;
}

Future<void> _safeDirectory(Directory directory) async {
  final type = await FileSystemEntity.type(directory.path, followLinks: false);
  if (type != FileSystemEntityType.notFound &&
      type != FileSystemEntityType.directory) {
    throw const FormatException('Unsafe backup directory');
  }
  await directory.create(recursive: true);
}

Future<void> _validSource(File file) async {
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file ||
      await file.length() > StreamingBackupService.maxFileBytes) {
    throw const FormatException('Invalid backup source');
  }
}

Future<String> _hashFile(File file, int limit, void Function() check) async {
  final digest = _HashSink();
  var size = 0;
  await for (final data in file.openRead()) {
    check();
    size += data.length;
    if (size > limit) throw const FormatException('Attachment too large');
    digest.add(data);
  }
  return digest.finish();
}

class _DigestOutput implements Sink<hashes.Digest> {
  String? value;
  @override
  void add(hashes.Digest event) => value = event.toString();
  @override
  void close() {}
}

class _HashSink {
  final output = _DigestOutput();
  late final sink = hashes.sha256.startChunkedConversion(output);
  void add(List<int> data) => sink.add(data);
  String finish() {
    sink.close();
    return output.value!;
  }
}

Uint8List _u32(int value) =>
    (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
int _int(Uint8List data) => ByteData.sublistView(data).getUint32(0);
bool _equal(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<Uint8List> _derive(String password, List<int> salt) =>
    Isolate.run(() async {
      final key = await Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: StreamingBackupService.kdfIterations,
        bits: 256,
      ).deriveKeyFromPassword(password: password, nonce: salt);
      return Uint8List.fromList(await key.extractBytes());
    });

/// Long-lived worker isolate reused across every 1 MiB AES-256-GCM frame in a
/// backup or restore operation so multi-hundred-MiB backups spawn 1 isolate
/// instead of hundreds and avoid boxed List<int> copies.
class _AesGcmWorker {
  _AesGcmWorker._(this._isolate, this._commands, this._responses) {
    _subscription = _responses.listen((message) {
      final completer = _pending;
      _pending = null;
      if (completer == null || completer.isCompleted) return;
      if (message is TransferableTypedData) {
        completer.complete(message.materialize().asUint8List());
      } else if (message == 'auth_error') {
        completer.completeError(const BackupPasswordException());
      } else {
        completer.completeError(FormatException('Backup crypto failed: $message'));
      }
    });
  }

  final Isolate _isolate;
  final SendPort _commands;
  final ReceivePort _responses;
  late final StreamSubscription<dynamic> _subscription;
  Completer<Uint8List>? _pending;
  bool _closed = false;

  static Future<_AesGcmWorker> spawn(Uint8List key) async {
    final initPort = ReceivePort();
    final responsePort = ReceivePort();
    final isolate = await Isolate.spawn(
      _workerMain,
      (
        initPort.sendPort,
        responsePort.sendPort,
        TransferableTypedData.fromList([key]),
      ),
    );
    final commandPort = await initPort.first as SendPort;
    initPort.close();
    return _AesGcmWorker._(isolate, commandPort, responsePort);
  }

  Future<Uint8List> crypt(
    Uint8List input,
    Uint8List nonce,
    Uint8List aad, {
    required bool encrypt,
  }) {
    if (_closed) {
      throw StateError('Backup crypto worker is closed');
    }
    final completer = Completer<Uint8List>();
    _pending = completer;
    _commands.send((
      encrypt,
      TransferableTypedData.fromList([input]),
      TransferableTypedData.fromList([nonce]),
      TransferableTypedData.fromList([aad]),
    ));
    return completer.future;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _commands.send(null);
    unawaited(_subscription.cancel());
    _responses.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }

  static Future<void> _workerMain(
    (SendPort, SendPort, TransferableTypedData) args,
  ) async {
    final (initPort, responsePort, transferableKey) = args;
    final keyBytes = transferableKey.materialize().asUint8List();
    final secretKey = SecretKey(keyBytes);
    final cipher = AesGcm.with256bits();
    final commandPort = ReceivePort();
    initPort.send(commandPort.sendPort);
    try {
      await for (final message in commandPort) {
        if (message == null) break;
        final (
          bool encrypt,
          TransferableTypedData rawInput,
          TransferableTypedData rawNonce,
          TransferableTypedData rawAad,
        ) = message as (
          bool,
          TransferableTypedData,
          TransferableTypedData,
          TransferableTypedData,
        );
        final input = rawInput.materialize().asUint8List();
        final nonce = rawNonce.materialize().asUint8List();
        final aad = rawAad.materialize().asUint8List();
        try {
          if (encrypt) {
            final box = await cipher.encrypt(
              input,
              secretKey: secretKey,
              nonce: nonce,
              aad: aad,
            );
            final ct = box.cipherText;
            final mac = box.mac.bytes;
            final out = Uint8List(ct.length + mac.length)
              ..setAll(0, ct)
              ..setAll(ct.length, mac);
            responsePort.send(TransferableTypedData.fromList([out]));
          } else {
            final plain = await cipher.decrypt(
              SecretBox(
                Uint8List.sublistView(input, 0, input.length - 16),
                nonce: nonce,
                mac: Mac(Uint8List.sublistView(input, input.length - 16)),
              ),
              secretKey: secretKey,
              aad: aad,
            );
            final out = plain is Uint8List ? plain : Uint8List.fromList(plain);
            responsePort.send(TransferableTypedData.fromList([out]));
          }
        } on SecretBoxAuthenticationError {
          responsePort.send('auth_error');
        } catch (error) {
          responsePort.send(error.toString());
        }
      }
    } finally {
      keyBytes.fillRange(0, keyBytes.length, 0);
      commandPort.close();
    }
  }
}

Uint8List _concat3(List<int> a, List<int> b, [List<int>? c]) {
  final out = Uint8List(a.length + b.length + (c?.length ?? 0))
    ..setAll(0, a)
    ..setAll(a.length, b);
  if (c != null) out.setAll(a.length + b.length, c);
  return out;
}

class _FrameWriter {
  _FrameWriter(
    this.output,
    this.header,
    this.noncePrefix,
    this.worker,
    this.check,
    this.total,
    this.progress,
  );
  final RandomAccessFile output;
  final Uint8List header;
  final List<int> noncePrefix;
  final _AesGcmWorker? worker;
  final void Function() check;
  final int total;
  final BackupProgressCallback? progress;
  final buffer = Uint8List(StreamingBackupService.chunkBytes);
  int used = 0, sequence = 0, completed = 0;
  Future<void> add(List<int> data) async {
    var offset = 0;
    while (offset < data.length) {
      check();
      final count = min(buffer.length - used, data.length - offset);
      buffer.setRange(used, used + count, data, offset);
      used += count;
      offset += count;
      if (used == buffer.length) await _flush();
    }
  }

  Future<void> _flush() async {
    if (used == 0) return;
    check();
    final size = _u32(used), seq = _u32(sequence++);
    final slice = Uint8List.sublistView(buffer, 0, used);
    final bytes = worker == null
        ? slice
        : await worker!.crypt(
            slice,
            _concat3(noncePrefix, seq),
            _concat3(header, seq, size),
            encrypt: true,
          );
    check();
    await output.writeFrom(size);
    await output.writeFrom(bytes);
    completed += used;
    used = 0;
    progress?.call(BackupProgress('write', completed, total));
  }

  Future<void> finish() async {
    await _flush();
    if (completed != total) {
      throw const FormatException('Backup payload changed');
    }
  }
}

class _FileReader {
  _FileReader(this.input, this.check);
  final RandomAccessFile input;
  final void Function() check;
  final digest = _HashSink();
  int read = 0;
  Future<Uint8List> take(int count) async {
    check();
    if (count < 0 || count > StreamingBackupService.maxManifestBytes) {
      throw const FormatException('Invalid backup read');
    }
    final result = Uint8List(count);
    var offset = 0;
    while (offset < count) {
      check();
      final data = await input.read(
        min(count - offset, StreamingBackupService.chunkBytes + 16),
      );
      if (data.isEmpty) throw const FormatException('Truncated backup');
      read += data.length;
      if (read > StreamingBackupService.maxFileBytes) {
        throw const FormatException('Backup too large');
      }
      digest.add(data);
      result.setRange(offset, offset + data.length, data);
      offset += data.length;
    }
    return result;
  }

  Future<String> finish() async {
    check();
    if ((await input.read(1)).isNotEmpty) {
      throw const FormatException('Trailing backup bytes');
    }
    return digest.finish();
  }
}

class _PayloadReader {
  _PayloadReader(
    this.file,
    this.headerBytes,
    this.header,
    this.worker,
    this.check,
    this.progress,
  ) : _noncePrefix = worker == null
          ? null
          : base64Decode(header['nonce'] as String);
  final _FileReader file;
  final Uint8List headerBytes;
  final Map<String, dynamic> header;
  final _AesGcmWorker? worker;
  final Uint8List? _noncePrefix;
  final void Function() check;
  final BackupProgressCallback? progress;
  Uint8List buffer = Uint8List(0);
  int offset = 0, read = 0, sequence = 0, decoded = 0;
  Future<Uint8List> take(int count) async {
    if (count < 0 ||
        count > StreamingBackupService.maxManifestBytes ||
        read + count > header['payload_bytes']) {
      throw const FormatException('Invalid backup payload');
    }
    final result = Uint8List(count);
    var copied = 0;
    while (copied < count) {
      check();
      if (offset == buffer.length) {
        final sizeBytes = await file.take(4), size = _int(sizeBytes);
        final expected = min(
          StreamingBackupService.chunkBytes,
          (header['payload_bytes'] as int) - decoded,
        );
        if (size <= 0 || size != expected) {
          throw const FormatException('Invalid backup frame');
        }
        final bytes = await file.take(size + (worker == null ? 0 : 16)),
            seq = _u32(sequence++);
        buffer = worker == null
            ? bytes
            : await worker!.crypt(
                bytes,
                _concat3(_noncePrefix!, seq),
                _concat3(headerBytes, seq, sizeBytes),
                encrypt: false,
              );
        decoded += size;
        offset = 0;
        progress?.call(
          BackupProgress('read', decoded, header['payload_bytes'] as int),
        );
      }
      final n = min(count - copied, buffer.length - offset);
      result.setRange(copied, copied + n, buffer, offset);
      offset += n;
      copied += n;
    }
    read += count;
    return result;
  }

  Future<void> finish() async {
    check();
    if (read != header['payload_bytes'] || offset != buffer.length) {
      throw const FormatException('Incomplete backup payload');
    }
  }
}
