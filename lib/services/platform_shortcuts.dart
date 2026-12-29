import 'package:flutter/foundation.dart';

/// Cross-platform keyboard modifier & shortcut helpers (Windows / Linux / macOS / mobile).
abstract final class PlatformShortcuts {
  static bool isMac(TargetPlatform platform) =>
      platform == TargetPlatform.macOS;

  static bool isDesktop(TargetPlatform platform) =>
      platform == TargetPlatform.windows ||
      platform == TargetPlatform.linux ||
      platform == TargetPlatform.macOS;

  static String primaryModifier(TargetPlatform platform) =>
      isMac(platform) ? '⌘' : 'Ctrl';

  static String formatCombo(TargetPlatform platform, String key) =>
      isMac(platform) ? '⌘$key' : 'Ctrl+$key';

  /// Returns true when the primary command modifier (`Ctrl` or `Cmd`) is held
  /// without `Alt`. Excluding `Alt` prevents international Windows/Linux
  /// `AltGr` (`Ctrl+Alt`) character input from accidentally triggering app
  /// shortcuts such as Search, Zoom, or Quick Capture.
  static bool isPrimaryCommandModifier({
    required bool isControlPressed,
    required bool isMetaPressed,
    required bool isAltPressed,
  }) {
    if (isAltPressed) return false;
    return isControlPressed || isMetaPressed;
  }
}
