import 'package:flutter/material.dart';

import 'text_bounds.dart';

/// Sanitizes crash/error diagnostic records before writing to local log files
/// so credentials, tokens, URL query parameters, user home paths, and long
/// payloads are never persisted in plaintext, and bounds write bursts from
/// runaway render loops.
final class CrashLogSanitizer {
  CrashLogSanitizer({
    DateTime Function()? clock,
    this.maxEntriesPerWindow = 20,
    this.window = const Duration(seconds: 60),
  }) : _clock = clock ?? DateTime.now;

  static const int maxErrorRunes = 600;
  static const int maxStackFrames = 20;

  final DateTime Function() _clock;
  final int maxEntriesPerWindow;
  final Duration window;
  final List<DateTime> _recentWrites = <DateTime>[];

  static final RegExp _authHeader = RegExp(
    r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{6,}',
    caseSensitive: false,
  );
  static final RegExp _providerKey = RegExp(
    r'\b(sk-[A-Za-z0-9_-]{8,}|AIza[0-9A-Za-z_-]{16,})\b',
  );
  static final RegExp _secretField = RegExp(
    r'([?&,\s{"\x27]|^)(api[_-]?key|apikey|access[_-]?token|refresh[_-]?token|token|secret|password|passphrase|authorization|pin)(\s*[:=]\s*["\x27]?)([^"\x27,\s&}\]]+)',
    caseSensitive: false,
  );
  static final RegExp _urlWithCredentialsOrQuery = RegExp(
    r'(https?://)(?:[^/\s@]+@)?([^/\s?#]+)(/[^\s?#]*)?(?:\?[^\s#]*)?(?:#[^\s]*)?',
    caseSensitive: false,
  );
  static final RegExp _windowsUserHome = RegExp(
    r'[A-Za-z]:\\Users\\[^\\/\s"\x27]+',
    caseSensitive: false,
  );
  static final RegExp _unixUserHome = RegExp(
    r'/(Users|home)/[^/\s"\x27]+',
  );
  static final RegExp _controlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');

  /// Returns `true` if a log entry may be written within the sliding window.
  bool allowWrite() {
    final now = _clock();
    final cutoff = now.subtract(window);
    _recentWrites.removeWhere((t) => !t.isAfter(cutoff));
    if (_recentWrites.length >= maxEntriesPerWindow) {
      return false;
    }
    _recentWrites.add(now);
    return true;
  }

  /// Redacts sensitive tokens, query strings, and OS home directory paths from
  /// [raw], and bounds its length.
  static String sanitizeMessage(Object? raw, {int maxRunes = maxErrorRunes}) {
    if (raw == null) return 'null';
    var text = raw.toString().replaceAll(_controlChars, ' ');
    text = text.replaceAllMapped(
      _authHeader,
      (m) => '${m.group(1)} [REDACTED]',
    );
    text = text.replaceAll(_providerKey, '[REDACTED_KEY]');
    text = text.replaceAllMapped(_secretField, (m) {
      final value = m.group(4) ?? '';
      if (value == 'Bearer' || value == 'Basic' || value == '[REDACTED]') {
        return m.group(0)!;
      }
      return '${m.group(1)}${m.group(2)}${m.group(3)}[REDACTED]';
    });
    text = text.replaceAllMapped(_urlWithCredentialsOrQuery, (m) {
      final full = m.group(0) ?? '';
      final hasQuery = full.contains('?');
      final hasCreds = full.contains('@');
      if (!hasQuery && !hasCreds) return full;
      final scheme = m.group(1) ?? 'https://';
      final host = m.group(2) ?? '';
      final pathPart = m.group(3) ?? '';
      return '$scheme$host$pathPart${hasQuery ? '?[REDACTED]' : ''}';
    });
    text = text.replaceAll(_windowsUserHome, '<USER_HOME>');
    text = text.replaceAll(_unixUserHome, '<USER_HOME>');
    return truncateRunes(text.trim(), maxRunes, suffix: '…');
  }

  /// Redacts OS user home paths from stack traces and retains only the top
  /// [maxFrames] lines.
  static String? sanitizeStack(
    StackTrace? stack, {
    int maxFrames = maxStackFrames,
  }) {
    if (stack == null) return null;
    final lines = stack
        .toString()
        .split('\n')
        .map((line) => line.trimRight())
        .where((line) => line.isNotEmpty)
        .take(maxFrames)
        .map(
          (line) => line
              .replaceAll(_windowsUserHome, '<USER_HOME>')
              .replaceAll(_unixUserHome, '<USER_HOME>')
              .replaceAll(_controlChars, ' '),
        )
        .toList(growable: false);
    return lines.isEmpty ? null : lines.join('\n');
  }

  /// Formats a single sanitized crash-log entry for `error_log.txt`.
  static String formatEntry({
    required DateTime timestamp,
    required Object? error,
    StackTrace? stack,
  }) {
    final safeError = sanitizeMessage(error);
    final safeStack = sanitizeStack(stack);
    final buffer = StringBuffer()
      ..writeln('[${timestamp.toIso8601String()}] Error: $safeError');
    if (safeStack != null) {
      buffer.writeln('Stack:\n$safeStack');
    }
    buffer.writeln();
    return buffer.toString();
  }
}

/// Calm, zero-dependency fallback widget used by `ErrorWidget.builder` in
/// release builds so an unexpected widget subtree error never renders an
/// unstyled blank grey box or leaks raw exception text.
Widget buildReleaseErrorFallbackWidget({String? languageCode}) {
  final lang = (languageCode ?? '').toLowerCase();
  final message = switch (lang) {
    'en' => 'This section could not be displayed.',
    'ja' => 'このセクションを表示できませんでした。',
    _ => '该区域暂时无法显示',
  };
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0x14808080),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0x33808080)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.info_outline_rounded,
                size: 18,
                color: Color(0xFF7A869A),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF7A869A),
                    decoration: TextDecoration.none,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
