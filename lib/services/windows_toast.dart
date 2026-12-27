import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'text_bounds.dart';

/// Detailed WinRT `ToastNotifier.Setting` result for desktop diagnostics.
enum WindowsToastSetting {
  enabled,
  disabledForApplication,
  disabledForUser,
  disabledByGroupPolicy,
  disabledByManifest,
  unknown;

  bool? get isEnabled => switch (this) {
    WindowsToastSetting.enabled => true,
    WindowsToastSetting.disabledForApplication ||
    WindowsToastSetting.disabledForUser ||
    WindowsToastSetting.disabledByGroupPolicy ||
    WindowsToastSetting.disabledByManifest => false,
    WindowsToastSetting.unknown => null,
  };

  bool get isBlocked => isEnabled == false;
}

/// Windows toast delivery for reminders.
///
/// The desktop build has no scheduled OS notification channel, so due
/// occurrences are delivered from the running app through the Windows toast
/// API. The script is kept as a pure function so escaping and template
/// selection can be regression-tested without touching the operating system.
class WindowsToast {
  /// Must match the AppUserModelID of the installed Start Menu shortcut
  /// (`windows_installer/installer.iss`) and the runner entry point
  /// (`windows/runner/main.cpp`).
  static const appUserModelId = 'DontForget';

  /// Longest body accepted by the toast template before wrapping degrades.
  static const maxBodyLength = 240;

  /// Upper bound on a PowerShell toast child so a stalled OS toast host can
  /// never wedge recovery, backup restore, or graceful upgrade exit.
  static const processTimeout = Duration(seconds: 10);

  // XML 1.0 forbids ASCII control characters below 0x20 except tab/LF/CR.
  // Stripping them prevents WinRT XmlDocument.LoadXml/CreateTextNode failures.
  static final RegExp _xmlIllegalControlChars = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]',
  );

  // PowerShell 5.1 treats ASCII apostrophe AND Unicode curly single quotes
  // (U+2018, U+2019, U+201A, U+201B) as single-quoted string delimiters.
  static String _escape(String value) => value
      .replaceAll(_xmlIllegalControlChars, '')
      .replaceAll("'", "''")
      .replaceAll('\u2018', '\u2018\u2018')
      .replaceAll('\u2019', '\u2019\u2019')
      .replaceAll('\u201A', '\u201A\u201A')
      .replaceAll('\u201B', '\u201B\u201B')
      .replaceAll('`', '``')
      .replaceAll(r'$', r'`$')
      .replaceAll('\r', '')
      .replaceAll('\n', ' ');

  /// Whether the body would repeat the title instead of adding context.
  static bool bodyDuplicatesTitle(String title, String body) =>
      body.trim().isEmpty || body.trim() == title.trim();

  /// Builds the PowerShell script that shows one toast.
  ///
  /// A toast whose body repeats the title uses the single-line template, so
  /// the bubble does not show the same sentence twice. The audio element is
  /// only silent for low-priority reminders. Protocol activation and action
  /// buttons allow clicking the notification or interactive buttons to launch
  /// or focus the application without requiring COM server registration.
  static String script({
    required String title,
    String body = '',
    bool playSound = true,
    String? launchUri,
    String? completeActionTitle,
    String? completeActionUri,
    String? snoozeActionTitle,
    String? snoozeActionUri,
  }) {
    final safeTitle = _escape(title.trim());
    final rawBody = body.trim();
    final boundedBody = truncateRunes(rawBody, maxBodyLength, suffix: '…');
    final singleLine = bodyDuplicatesTitle(title, body);
    final template = singleLine ? 'ToastText01' : 'ToastText02';
    final trimmedBody = _escape(boundedBody);

    final buffer = StringBuffer()
      ..writeln(
        '[Windows.UI.Notifications.ToastNotificationManager, '
        'Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null',
      )
      ..writeln(
        '\$template = [Windows.UI.Notifications.ToastNotificationManager]'
        '::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]'
        '::$template)',
      );

    if (launchUri != null && launchUri.isNotEmpty) {
      final safeLaunch = _escape(launchUri);
      buffer
        ..writeln(
          "\$template.DocumentElement.SetAttribute('activationType', 'protocol')",
        )
        ..writeln(
          "\$template.DocumentElement.SetAttribute('launch', '$safeLaunch')",
        );
    }

    buffer
      ..writeln('\$textNodes = \$template.GetElementsByTagName(\'text\')')
      ..writeln(
        '\$textNodes.Item(0).AppendChild(\$template.CreateTextNode('
        "'$safeTitle')) > \$null",
      );
    if (!singleLine) {
      buffer.writeln(
        '\$textNodes.Item(1).AppendChild(\$template.CreateTextNode('
        "'$trimmedBody')) > \$null",
      );
    }
    buffer
      ..writeln('\$audio = \$template.CreateElement(\'audio\')')
      ..writeln('\$audio.SetAttribute(\'silent\', \'${!playSound}\')')
      ..writeln('\$template.DocumentElement.AppendChild(\$audio) > \$null');

    final hasActions =
        (completeActionUri != null && completeActionUri.isNotEmpty) ||
        (snoozeActionUri != null && snoozeActionUri.isNotEmpty);
    if (hasActions) {
      buffer.writeln("\$actions = \$template.CreateElement('actions')");
      if (completeActionUri != null && completeActionUri.isNotEmpty) {
        final safeCompleteTitle = _escape(completeActionTitle ?? 'Complete');
        final safeCompleteUri = _escape(completeActionUri);
        buffer
          ..writeln("\$a0 = \$template.CreateElement('action')")
          ..writeln("\$a0.SetAttribute('content', '$safeCompleteTitle')")
          ..writeln("\$a0.SetAttribute('activationType', 'protocol')")
          ..writeln("\$a0.SetAttribute('arguments', '$safeCompleteUri')")
          ..writeln("\$actions.AppendChild(\$a0) > \$null");
      }
      if (snoozeActionUri != null && snoozeActionUri.isNotEmpty) {
        final safeSnoozeTitle = _escape(snoozeActionTitle ?? 'Snooze 15m');
        final safeSnoozeUri = _escape(snoozeActionUri);
        buffer
          ..writeln("\$a1 = \$template.CreateElement('action')")
          ..writeln("\$a1.SetAttribute('content', '$safeSnoozeTitle')")
          ..writeln("\$a1.SetAttribute('activationType', 'protocol')")
          ..writeln("\$a1.SetAttribute('arguments', '$safeSnoozeUri')")
          ..writeln("\$actions.AppendChild(\$a1) > \$null");
      }
      buffer.writeln(
        "\$template.DocumentElement.AppendChild(\$actions) > \$null",
      );
    }

    buffer
      ..writeln(
        '\$notifier = [Windows.UI.Notifications.ToastNotificationManager]'
        '::CreateToastNotifier("$appUserModelId")',
      )
      ..writeln(
        'if (\$null -ne \$notifier.Setting -and \$notifier.Setting -ne '
        '[Windows.UI.Notifications.NotificationSetting]::Enabled) {',
      )
      ..writeln(
        "  [Console]::Error.WriteLine('Windows toast blocked: ' + \$notifier.Setting)",
      )
      ..writeln('  exit 2')
      ..writeln('}')
      ..writeln(
        '\$notification = [Windows.UI.Notifications.ToastNotification]'
        '::new(\$template)',
      )
      ..writeln('\$notifier.Show(\$notification)');
    return buffer.toString();
  }

  /// Pure PowerShell snippet that queries whether Windows toast notifications
  /// are enabled for [appUserModelId]. Outputs `Enabled` or the blocking
  /// `NotificationSetting` enum name.
  static String querySettingScript() =>
      '[Windows.UI.Notifications.ToastNotificationManager, '
      'Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null\n'
      '\$notifier = [Windows.UI.Notifications.ToastNotificationManager]'
      '::CreateToastNotifier("$appUserModelId")\n'
      'if (\$null -ne \$notifier.Setting) { Write-Output \$notifier.Setting.ToString() }';

  /// Parses the WinRT `NotificationSetting` enum string returned by PowerShell.
  static WindowsToastSetting parseNotificationSetting(String raw) {
    final value = raw.trim();
    return switch (value) {
      'Enabled' => WindowsToastSetting.enabled,
      'DisabledForApplication' => WindowsToastSetting.disabledForApplication,
      'DisabledForUser' => WindowsToastSetting.disabledForUser,
      'DisabledByGroupPolicy' => WindowsToastSetting.disabledByGroupPolicy,
      'DisabledByManifest' => WindowsToastSetting.disabledByManifest,
      _ => value.startsWith('Disabled')
          ? WindowsToastSetting.disabledForUser
          : WindowsToastSetting.unknown,
    };
  }

  /// Queries the detailed WinRT toast notification setting for this app.
  static Future<WindowsToastSetting> queryDetailedNotificationSetting({
    @visibleForTesting
    Future<ProcessResult> Function(List<String> arguments)? runner,
  }) async {
    final run = runner ?? _runPowerShell;
    try {
      final result = await run([
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        querySettingScript(),
      ]);
      if (result.exitCode != 0) return WindowsToastSetting.unknown;
      return parseNotificationSetting(result.stdout?.toString() ?? '');
    } catch (_) {
      return WindowsToastSetting.unknown;
    }
  }

  /// Queries whether Windows currently allows toast notifications for this app.
  /// Returns `true` when `Enabled`, `false` when blocked by user/app/policy, or
  /// `null` if the query could not be completed.
  static Future<bool?> queryNotificationSetting({
    @visibleForTesting
    Future<ProcessResult> Function(List<String> arguments)? runner,
  }) async => (await queryDetailedNotificationSetting(runner: runner)).isEnabled;

  /// Shows one toast. Failures are reported instead of being swallowed, so a
  /// blocked PowerShell policy is diagnosable from the app log.
  static Future<bool> show({
    required String title,
    String body = '',
    bool playSound = true,
    String? launchUri,
    String? completeActionTitle,
    String? completeActionUri,
    String? snoozeActionTitle,
    String? snoozeActionUri,
    @visibleForTesting
    Future<ProcessResult> Function(List<String> arguments)? runner,
  }) async {
    final run = runner ?? _runPowerShell;
    try {
      final result = await run([
        '-NoProfile',
        '-NonInteractive',
        '-WindowStyle',
        'Hidden',
        '-Command',
        script(
          title: title,
          body: body,
          playSound: playSound,
          launchUri: launchUri,
          completeActionTitle: completeActionTitle,
          completeActionUri: completeActionUri,
          snoozeActionTitle: snoozeActionTitle,
          snoozeActionUri: snoozeActionUri,
        ),
      ]);
      if (result.exitCode != 0) {
        debugPrint(
          'Windows toast failed (exit ${result.exitCode}): ${result.stderr}',
        );
        return false;
      }
      final stderr = result.stderr?.toString().trim() ?? '';
      if (stderr.isNotEmpty) {
        debugPrint('Windows toast stderr: $stderr');
      }
      return true;
    } catch (error) {
      debugPrint('Windows toast error: $error');
      return false;
    }
  }

  /// Resolves Windows PowerShell via `%SystemRoot%` so toast notifications keep
  /// working even when the process inherits a minimal or corrupted `PATH`.
  @visibleForTesting
  static String resolvePowerShellExecutable({
    Map<String, String>? environment,
    bool Function(String path)? fileExists,
  }) {
    final env = environment ?? Platform.environment;
    final exists = fileExists ?? (path) => File(path).existsSync();
    final systemRoot = (env['SystemRoot'] ?? env['WINDIR'] ?? '').trim();
    if (systemRoot.isNotEmpty) {
      final cleanRoot = systemRoot.replaceFirst(RegExp(r'[\\/]+$'), '');
      final fullPath =
          '$cleanRoot\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
      try {
        if (exists(fullPath)) return fullPath;
      } catch (_) {}
    }
    return 'powershell';
  }

  static Future<ProcessResult> _runPowerShell(List<String> arguments) async {
    final process = await Process.start(
      resolvePowerShellExecutable(),
      arguments,
    );
    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    try {
      final exitCode = await process.exitCode.timeout(processTimeout);
      final stdout = await stdoutFuture.timeout(const Duration(seconds: 2));
      final stderr = await stderrFuture.timeout(const Duration(seconds: 2));
      return ProcessResult(process.pid, exitCode, stdout, stderr);
    } on TimeoutException {
      process.kill();
      unawaited(stdoutFuture.catchError((Object _) => ''));
      unawaited(stderrFuture.catchError((Object _) => ''));
      return ProcessResult(
        process.pid,
        -1,
        '',
        'Windows toast timed out after ${processTimeout.inSeconds}s',
      );
    }
  }
}
