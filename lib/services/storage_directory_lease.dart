import 'dart:io';

import 'package:path/path.dart' as p;

/// Cooperative process ownership shared by SQL and local notification stores.
/// Never unlink the lock file: a replacement inode would bypass live locks.
/// POSIX locks are process-scoped, so reject another owner in this isolate before
/// opening any second handle (closing it could release the first owner's lock).
/// As with DatabaseHelper, callers must route storage work to one owner isolate.
class StorageDirectoryLease {
  StorageDirectoryLease._(this.directory, this._handle);
  static final _owners = <String, Object>{};
  static const lockName = '.dontforget.owner.lock';
  final Directory directory;
  RandomAccessFile? _handle;
  Future<void>? _closing;

  /// Normalizes Win32 `GetFinalPathNameByHandleW` verbatim prefixes (`\\?\` and
  /// `\\?\UNC\`) so standard paths and SQLite filenames match across Windows
  /// builds while preserving extended-length prefixes when path >= 248 chars.
  static String normalizeResolvedPath(String rawPath) {
    if (!Platform.isWindows) return rawPath;
    if (rawPath.length > 8 &&
        rawPath.substring(0, 8).toUpperCase() == r'\\?\UNC\') {
      return r'\\' + rawPath.substring(8);
    }
    if (rawPath.startsWith(r'\\?\') &&
        rawPath.length >= 6 &&
        rawPath[5] == ':' &&
        rawPath.length < 248) {
      return rawPath.substring(4);
    }
    return rawPath;
  }

  static Future<bool> _hasNoLinkInAncestry(String path) async {
    var current = p.normalize(p.absolute(path));
    while (true) {
      final type = await FileSystemEntity.type(current, followLinks: false);
      if (type != FileSystemEntityType.directory) return false;
      final parent = p.dirname(current);
      if (p.equals(parent, current)) return true;
      current = parent;
    }
  }

  /// Resolves the canonical path of [directory], rejecting leaf symlinks or
  /// NTFS junctions while tolerating Windows virtual-volume drivers (e.g.
  /// RAMDisks) that return `ERROR_INVALID_FUNCTION`/`ERROR_NOT_SUPPORTED` for
  /// `GetFinalPathNameByHandleW` when every ancestor is a regular directory.
  static Future<String> resolveCanonicalDirectoryPath(
    Directory directory,
  ) async {
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException(
        'A canonical storage directory is required',
      );
    }
    try {
      return normalizeResolvedPath(await directory.resolveSymbolicLinks());
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if (Platform.isWindows &&
          (code == 1 || code == 50 || code == 87) &&
          await _hasNoLinkInAncestry(directory.path)) {
        return normalizeResolvedPath(p.normalize(p.absolute(directory.path)));
      }
      rethrow;
    }
  }

  /// Verifies [directory] is a real non-symlink directory whose path is already
  /// canonical (allowing benign Windows drive-letter case or `\\?\` differences
  /// while rejecting any leaf or ancestor symlink/junction redirection).
  static Future<bool> isCanonicalDirectory(Directory directory) async {
    if (await FileSystemEntity.type(directory.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return false;
    }
    final String resolved;
    try {
      resolved = await resolveCanonicalDirectoryPath(directory);
    } on FileSystemException {
      return false;
    }
    if (!Platform.isWindows) {
      return resolved == directory.path;
    }
    final candidate = normalizeResolvedPath(directory.path);
    if (p.normalize(candidate) != candidate) {
      return false;
    }
    return p.equals(resolved, candidate);
  }

  static String _ownerKey(Directory directory) => Platform.isWindows
      ? p.canonicalize(normalizeResolvedPath(directory.path))
      : directory.path;

  static Future<StorageDirectoryLease> acquire(Directory directory) async {
    if (!await isCanonicalDirectory(directory)) {
      throw const FileSystemException(
        'A canonical storage directory is required',
      );
    }
    final key = _ownerKey(directory);
    final token = Object();
    if (_owners.containsKey(key)) {
      throw const FileSystemException('Storage directory is already owned');
    }
    _owners[key] = token;
    RandomAccessFile? handle;
    try {
      final file = File(p.join(directory.path, lockName));
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const FileSystemException('Unsafe storage lock');
      }
      handle = await file.open(mode: FileMode.append);
      await handle.lock(FileLock.exclusive);
      final lease = StorageDirectoryLease._(directory, handle);
      _owners[key] = lease;
      return lease;
    } catch (_) {
      await handle?.close();
      if (identical(_owners[key], token)) {
        _owners.remove(key);
      }
      rethrow;
    }
  }

  void checkHeld() {
    final key = _ownerKey(directory);
    if (_handle == null ||
        _closing != null ||
        !identical(_owners[key], this)) {
      throw StateError('Storage lease is no longer active');
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    final handle = _handle;
    if (handle == null) return;
    final key = _ownerKey(directory);
    await handle.close();
    _handle = null;
    if (identical(_owners[key], this)) {
      _owners.remove(key);
    }
  }
}
