import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'windows_toast.dart';

/// Cross-platform helper for opening the OS notification settings page and
/// probing Windows system toast enablement.
class SystemNotificationSettings {
  const SystemNotificationSettings({
    this._platform,
    this._launchUri,
    this._openAndroidSettings,
    this._queryWindowsToast,
    this._queryWindowsToastSetting,
  });

  static const _channel = MethodChannel(
    'com.yarnway.dontforget/system_settings',
  );

  final TargetPlatform? _platform;
  final Future<bool> Function(Uri uri)? _launchUri;
  final Future<bool> Function()? _openAndroidSettings;
  final Future<bool?> Function()? _queryWindowsToast;
  final Future<WindowsToastSetting> Function()? _queryWindowsToastSetting;

  TargetPlatform? get platform =>
      kIsWeb ? null : (_platform ?? defaultTargetPlatform);

  bool get canOpenSystemSettings => switch (platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => true,
    _ => false,
  };

  Future<bool> openSystemNotificationSettings() async {
    final target = platform;
    try {
      switch (target) {
        case TargetPlatform.android:
          if (_openAndroidSettings != null) {
            return await _openAndroidSettings();
          }
          final opened = await _channel.invokeMethod<bool>(
            'openNotificationSettings',
          );
          return opened == true;
        case TargetPlatform.iOS:
          return await _openUri(Uri.parse('app-settings:'));
        case TargetPlatform.macOS:
          return await _openUri(
            Uri.parse(
              'x-apple.systempreferences:com.apple.Notifications-Settings.extension',
            ),
          );
        case TargetPlatform.windows:
          return await _openUri(Uri.parse('ms-settings:notifications'));
        default:
          return false;
      }
    } catch (_) {
      return false;
    }
  }

  Future<bool> _openUri(Uri uri) async {
    if (_launchUri != null) {
      return _launchUri(uri);
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<WindowsToastSetting> readWindowsToastSetting() async {
    if (platform != TargetPlatform.windows) return WindowsToastSetting.unknown;
    if (_queryWindowsToastSetting != null) {
      return _queryWindowsToastSetting();
    }
    if (_queryWindowsToast != null) {
      final enabled = await _queryWindowsToast();
      return switch (enabled) {
        true => WindowsToastSetting.enabled,
        false => WindowsToastSetting.disabledForUser,
        null => WindowsToastSetting.unknown,
      };
    }
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return WindowsToastSetting.unknown;
    }
    return WindowsToast.queryDetailedNotificationSetting();
  }

  Future<bool?> readWindowsToastEnabled() async =>
      (await readWindowsToastSetting()).isEnabled;
}
