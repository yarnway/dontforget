import 'dart:convert';
import 'dart:io';
import 'content/owned_material_activity.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'text_bounds.dart';

/// Owns copies of imported media; source files are never moved or removed.
class LocalMediaStore {
  LocalMediaStore({Future<Directory> Function()? documentsDirectory})
    : _documentsDirectory =
          documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;
  Future<Directory>? _resolvedDocuments;
  static final _importDirectoryName = RegExp(r'^import-[A-Za-z0-9_-]+$');
  static final _windowsIllegalChars = RegExp(r'[<>:"|?*\x00-\x1F\x7F]');
  static final _trailingDotsOrSpaces = RegExp(r'[. ]+$');
  static final _windowsReservedDeviceNames = RegExp(
    r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$',
    caseSensitive: false,
  );

  /// Normalizes a basename so files originating on Android/iOS/macOS/Linux
  /// (which may contain `:`, `?`, `*`, trailing dots, or Windows device names
  /// like `CON.png`) can be safely written on Windows without losing their
  /// extension.
  @visibleForTesting
  static String sanitizeFileName(String rawName) {
    final base = path.basename(rawName);
    var cleaned = base
        .replaceAll(_windowsIllegalChars, '_')
        .replaceFirst(_trailingDotsOrSpaces, '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return 'attachment.bin';
    }
    final dotIndex = cleaned.lastIndexOf('.');
    final hasExt = dotIndex > 0 && dotIndex < cleaned.length - 1;
    final stem = hasExt ? cleaned.substring(0, dotIndex) : cleaned;
    final ext = hasExt ? cleaned.substring(dotIndex) : '';
    final normalizedStem = stem.replaceFirst(_trailingDotsOrSpaces, '');
    if (normalizedStem.isEmpty) {
      cleaned = 'attachment$ext';
    } else if (_windowsReservedDeviceNames.hasMatch(normalizedStem)) {
      cleaned = '_$normalizedStem$ext';
    } else if (normalizedStem != stem) {
      cleaned = '$normalizedStem$ext';
    }
    if (cleaned.length > 180) {
      if (hasExt && ext.length <= 24) {
        final maxStem = 180 - ext.length;
        cleaned = '${truncateUtf16Safe(cleaned.substring(0, cleaned.length - ext.length), maxStem)}$ext';
      } else {
        cleaned = truncateUtf16Safe(cleaned, 180);
      }
    }
    return cleaned;
  }

  /// iOS may relocate Documents during an application update. Keep persisted
  /// paths intact for older versions, and locate owned imports only on demand.
  Future<String> resolvePath(String storedPath) async {
    // Only the layout created by importFile is eligible for rebasing. Never
    // infer ownership from a basename, URI, relative path or traversal.
    if (!storedPath.startsWith('/') ||
        storedPath.startsWith('//') ||
        storedPath.contains('\\') ||
        storedPath.contains('\u0000')) {
      return storedPath;
    }
    final parts = storedPath.split('/');
    if (parts.length < 6 ||
        parts
            .skip(1)
            .any((part) => part.isEmpty || part == '.' || part == '..') ||
        parts[parts.length - 4] != 'Documents' ||
        parts[parts.length - 3] != 'media' ||
        !_importDirectoryName.hasMatch(parts[parts.length - 2])) {
      return storedPath;
    }
    try {
      if (await FileSystemEntity.type(storedPath, followLinks: false) ==
          FileSystemEntityType.file) {
        return storedPath;
      }
      final documents = await (_resolvedDocuments ??= _documentsDirectory());
      final media = path.join(documents.path, 'media');
      final imported = path.join(media, parts[parts.length - 2]);
      final candidate = path.join(imported, parts.last);
      // Allow platform aliases above Documents, but never follow links inside
      // our media tree to an unrelated file or another import directory.
      for (final directory in [media, imported]) {
        if (await FileSystemEntity.type(directory, followLinks: false) !=
            FileSystemEntityType.directory) {
          return storedPath;
        }
      }
      if (await FileSystemEntity.type(candidate, followLinks: false) ==
          FileSystemEntityType.file) {
        return candidate;
      }
    } catch (_) {
      // A missing directory or unavailable platform channel must not break
      // legacy/external paths. The caller retains its normal unavailable UI.
      _resolvedDocuments = null;
    }
    return storedPath;
  }

  Future<String> importFile(String sourcePath) async {
    final documents = await _documentsDirectory();
    final media = Directory(path.join(documents.path, 'media'));
    await media.create(recursive: true);
    // A unique directory also preserves the original display name/extension.
    // Two imports with the same basename cannot overwrite an older attachment.
    final destination = await media.createTemp('import-');
    OwnedMaterialActivity.hold(destination);
    try {
      final safeName = sanitizeFileName(path.basename(sourcePath));
      final copied = await File(
        sourcePath,
      ).copy(path.join(destination.path, safeName));
      // Preserve even a user file whose name equals our optional marker.
      if (!await File(
        path.join(destination.path, OwnedMaterialActivity.markerName),
      ).exists()) {
        await OwnedMaterialActivity.mark(destination, 'original');
      }
      return copied.path;
    } catch (_) {
      try {
        await destination.delete(recursive: true);
      } catch (_) {
        // Preserve the original copy failure if cleanup also fails.
      }
      rethrow;
    } finally {
      OwnedMaterialActivity.releaseDirectory(destination);
    }
  }

  Future<String> importBytes(
    List<int> bytes, {
    required String fileName,
  }) async {
    final trimmedName = path.basename(fileName).trim();
    if (trimmedName.isEmpty ||
        trimmedName == '.' ||
        trimmedName == '..' ||
        trimmedName != fileName ||
        trimmedName.contains('/') ||
        trimmedName.contains('\\') ||
        RegExp(r'[\x00-\x1F\x7F]').hasMatch(trimmedName)) {
      throw const FormatException('Invalid imported media file name');
    }
    final safeName = sanitizeFileName(trimmedName);
    final documents = await _documentsDirectory();
    final media = Directory(path.join(documents.path, 'media'));
    await media.create(recursive: true);
    final destination = await media.createTemp('import-');
    OwnedMaterialActivity.hold(destination);
    try {
      final target = File(path.join(destination.path, safeName));
      await target.writeAsBytes(bytes, flush: true);
      if (!await File(
        path.join(destination.path, OwnedMaterialActivity.markerName),
      ).exists()) {
        await OwnedMaterialActivity.mark(destination, 'original');
      }
      return target.path;
    } catch (_) {
      try {
        await destination.delete(recursive: true);
      } catch (_) {}
      rethrow;
    } finally {
      OwnedMaterialActivity.releaseDirectory(destination);
    }
  }

  Future<void> discardImport(String copied) async {
    try {
      final file = File(copied);
      if (!_importDirectoryName.hasMatch(path.basename(file.parent.path))) {
        return;
      }
      if (await file.exists()) await file.delete();
      final remaining = await file.parent.list(followLinks: false).toList();
      if (remaining.length == 1 &&
          remaining.single is File &&
          path.basename(remaining.single.path) ==
              OwnedMaterialActivity.markerName) {
        final marker = remaining.single as File;
        if (await marker.length() <= 1024) {
          final value = jsonDecode(await marker.readAsString());
          if (value is Map &&
              value['format'] == 'dontforget.material' &&
              value['version'] == 1 &&
              value['role'] == 'original') {
            await marker.delete();
          }
        }
      }
      if (await file.parent.exists() && await file.parent.list().isEmpty) {
        await file.parent.delete();
      }
    } catch (_) {
      // Preserve the original failure. A leftover private copy can be recovered.
    }
  }
}
