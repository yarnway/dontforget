import 'dart:io';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'data/database_helper.dart';
import 'data/database_location_migrator.dart';
import 'models/reminder.dart';
import 'services/recovery/database_recovery.dart';
import 'services/recovery/storage_bootstrap.dart';
import 'ui/screens/storage_unavailable_screen.dart';
import 'app.dart';
import 'services/crash_log_sanitizer.dart';
import 'services/startup_trace.dart';
import 'services/desktop_window_service.dart';
import 'services/text_bounds.dart';
import 'services/windows_protocol_service.dart';
import 'services/windows_system_proxy.dart';

/// Maps a startup storage failure to a stable, non-sensitive diagnostic code
/// that never exposes file paths, SQL statements, task content, or credentials.
@visibleForTesting
String classifyStorageBootstrapError(Object error) {
  if (error is DatabaseAccessException) {
    if (error.code == DatabaseAccessError.ownedByAnotherProcess) {
      return 'OWNED_BY_ANOTHER_PROCESS';
    }
    if (error is DatabaseRecoveryRequiredException ||
        error.code == DatabaseAccessError.recoveryRequired) {
      return 'RECOVERY_REQUIRED';
    }
    return 'DB_ACCESS_${error.code.name.toUpperCase()}';
  }
  if (error is DatabaseRecoveryException) {
    return 'RECOVERY_${error.outcome.name.toUpperCase()}';
  }
  if (error is DatabaseLocationMigrationException) {
    return 'LOCATION_MIGRATION_BLOCKED';
  }
  if (error is FileSystemException) {
    final osCode = error.osError?.errorCode;
    return osCode != null ? 'FILESYSTEM_OS_$osCode' : 'FILESYSTEM_IO';
  }
  if (error is ArgumentError) {
    final msg = '${error.message}'.toLowerCase();
    if (msg.contains('sqlite3') ||
        msg.contains('native') ||
        msg.contains('symbol') ||
        msg.contains('library')) {
      return 'SQLITE_FFI_LOAD_ERROR';
    }
    return 'INVALID_ARGUMENT';
  }
  if (error is FormatException) {
    return 'STORAGE_FORMAT_ERROR';
  }
  if (error is StateError) {
    return 'SCHEMA_STATE_ERROR';
  }
  return 'BOOTSTRAP_FAILURE';
}

final _crashLogSanitizer = CrashLogSanitizer();

void _writeSanitizedBootstrapFailureLog(
  String diagnosticCode,
  Object error,
  StackTrace? stack,
) {
  final osCode = error is FileSystemException ? error.osError?.errorCode : null;
  final summary =
      'StorageBootstrap failed: code=$diagnosticCode type=${error.runtimeType}'
      '${osCode != null ? ' osError=$osCode' : ''}';
  // Record only the sanitized classification and top call frames (never raw
  // exception messages, file paths, or row contents).
  final safeFrames = stack == null
      ? null
      : StackTrace.fromString(
          stack.toString().split('\n').take(10).join('\n'),
        );
  _writeCrashLog(summary, safeFrames);
}

void _writeCrashLog(dynamic error, StackTrace? stack) {
  try {
    final safeMessage = CrashLogSanitizer.sanitizeMessage(error);
    final safeStack = CrashLogSanitizer.sanitizeStack(stack);
    debugPrint(
      'DontForget Error: $safeMessage${safeStack == null ? '' : '\n$safeStack'}',
    );
    if (!_crashLogSanitizer.allowWrite()) return;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      final candidateDirs = <String>[];
      if (Platform.isWindows) {
        final localAppData =
            Platform.environment['LOCALAPPDATA'] ??
            Platform.environment['APPDATA'] ??
            Platform.environment['USERPROFILE'];
        if (localAppData != null && localAppData.isNotEmpty) {
          candidateDirs.add(p.join(localAppData, 'DontForget', 'logs'));
        }
        try {
          final exe = Platform.resolvedExecutable;
          // Use only an already existing portable directory. Creating
          // `portable_data` for a log would switch later launches to an
          // empty portable database store.
          final portableRoot = exe.isEmpty
              ? null
              : Directory(p.join(p.dirname(exe), 'portable_data'));
          if (portableRoot != null && portableRoot.existsSync()) {
            // A portable installation keeps its logs beside its data.
            candidateDirs.insert(0, p.join(portableRoot.path, 'logs'));
          }
        } catch (_) {}
      } else {
        candidateDirs.add(
          p.join(Platform.environment['HOME'] ?? '.', '.dontforget', 'logs'),
        );
      }
      final entry = CrashLogSanitizer.formatEntry(
        timestamp: DateTime.now(),
        error: error,
        stack: stack,
      );
      for (final logDir in candidateDirs) {
        try {
          final dir = Directory(logDir);
          if (!dir.existsSync()) {
            dir.createSync(recursive: true);
          }
          final logFile = File(p.join(logDir, 'error_log.txt'));
          const maxLogBytes = 1024 * 1024;
          if (logFile.existsSync() && logFile.lengthSync() >= maxLogBytes) {
            final prev = File(p.join(logDir, 'error_log.txt.prev'));
            if (prev.existsSync()) prev.deleteSync();
            logFile.renameSync(prev.path);
          }
          logFile.writeAsStringSync(entry, mode: FileMode.append);
          break;
        } catch (_) {
          continue;
        }
      }
    }
  } catch (_) {}
}

Future<int> _handleCli(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln('''
======================================================
 DontForget CLI v1.8.40
======================================================
Usage:
  dont_forget --add <content>   (-a) Quickly record a reminder
  dont_forget --list            (-l) List all active reminders
  dont_forget --help            (-h) Show this help message
======================================================''');
    return 0;
  }

  if (args.contains('--list') || args.contains('-l')) {
    final dbHelper = DatabaseHelper.instance;
    final rows = await dbHelper.read(
      dbHelper.captureGeneration(),
      (db) => db.query('Reminders', where: 'is_completed = 0'),
    );
    final active = rows
        .map(Reminder.fromJson)
        .where((r) => r.isWorkspaceItem)
        .toList();
    stdout.writeln('Active Reminders (${active.length}):');
    for (final item in active) {
      final time = item.triggerTime?.toIso8601String() ?? 'Not set';
      stdout.writeln(
        '  - [Q${item.quadrantLevel}] ${item.taskTitle} (Reminder: $time)',
      );
    }
    return 0;
  }

  int addIdx = args.indexOf('--add');
  if (addIdx == -1) addIdx = args.indexOf('-a');
  if (addIdx != -1) {
    final content = args.sublist(addIdx + 1).join(' ').trim();
    if (content.isEmpty) {
      stderr.writeln('Error: Please provide content for --add');
      return 2;
    }

    final dbHelper = DatabaseHelper.instance;
    final title = truncateRunes(content, 30, suffix: '...');
    final reminder = Reminder(
      id: const Uuid().v4(),
      taskTitle: title,
      taskSummary: content,
      quadrantLevel: 2,
      urgencyLevel: 'General',
      importanceLevel: 'Important',
      triggerTime: DateTime.now().add(const Duration(hours: 2)),
    );
    await dbHelper.writeTransaction(
      dbHelper.captureGeneration(),
      (db) => db.insert('Reminders', reminder.toJson()),
    );
    stdout.writeln('[DontForget CLI] Reminder created: "$title"');
    return 0;
  }

  return 0;
}

void main(List<String> args) async {
  StartupTrace.start();
  if (args.isNotEmpty &&
      (args.contains('--add') ||
          args.contains('-a') ||
          args.contains('--list') ||
          args.contains('-l') ||
          args.contains('--help') ||
          args.contains('-h'))) {
    final helpOnly = args.contains('--help') || args.contains('-h');
    final listRequested = !helpOnly && (args.contains('--list') || args.contains('-l'));
    var addIdx = args.indexOf('--add');
    if (addIdx == -1) addIdx = args.indexOf('-a');
    final emptyAdd = !helpOnly &&
        !listRequested &&
        addIdx != -1 &&
        args.sublist(addIdx + 1).join(' ').trim().isEmpty;
    final needsStorage = !helpOnly && !emptyAdd;
    try {
      if (needsStorage) {
        WidgetsFlutterBinding.ensureInitialized();
        WindowsSystemProxy.installIfNeeded();
        await StorageBootstrap(DatabaseHelper.instance).prepare();
      }
      final code = await _handleCli(args);
      if (needsStorage) {
        await DatabaseHelper.instance.close(createBackup: false);
      }
      await stdout.flush();
      await stderr.flush();
      exit(code);
    } catch (error) {
      final busy =
          error is DatabaseAccessException &&
          error.code == DatabaseAccessError.ownedByAnotherProcess;
      stderr.writeln(
        busy
            ? 'Local data is in use. Quit the other DontForget instance before using CLI.'
            : 'The command did not finish. Check saved data and recovery records before retrying.',
      );
      await stdout.flush();
      await stderr.flush();
      exit(busy ? 75 : 1);
    }
  }

  unawaited(
    runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      WindowsSystemProxy.installIfNeeded();
      StartupTrace.bind();
      StartupTrace.mark('binding_ready');

      // Catch framework-level errors
      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        _writeCrashLog(details.exception, details.stack);
      };

      if (kReleaseMode) {
        ErrorWidget.builder = (_) => buildReleaseErrorFallbackWidget(
          languageCode: PlatformDispatcher.instance.locale.languageCode,
        );
      }

      PlatformDispatcher.instance.onError = (error, stack) {
        _writeCrashLog(error, stack);
        return true;
      };

      // Overlap desktop windowManager initialization with storage bootstrap so
      // cold startup does not serialize platform window setup ahead of SQLite.
      final isDesktop =
          Platform.isWindows || Platform.isLinux || Platform.isMacOS;
      final Future<void> windowReady = isDesktop
          ? windowManager.ensureInitialized().catchError((
              Object e,
              StackTrace st,
            ) {
              _writeCrashLog('windowManager ensureInitialized error: $e', st);
            })
          : Future<void>.value();

      // Recovery and process ownership precede every provider, migration and
      // notification startup side effect. Never fall through to default data.
      try {
        final helper = DatabaseHelper.instance;
        if (StartupTrace.enabled) {
          StartupTrace.attach(await helper.acquireOwnership());
        }
        await Future.wait([StorageBootstrap(helper).prepare(), windowReady]);
        StartupTrace.mark('storage_ready');

        if (isDesktop) {
          try {
            await DesktopWindowService.restoreWindow(helper);
          } catch (e, st) {
            _writeCrashLog('restoreWindow error: $e', st);
          }
        }
      } catch (error, stack) {
        await windowReady;
        StartupTrace.fail('storage');
        final busy =
            error is DatabaseAccessException &&
            error.code == DatabaseAccessError.ownedByAnotherProcess;
        final diagnosticCode = classifyStorageBootstrapError(error);
        _writeSanitizedBootstrapFailureLog(diagnosticCode, error, stack);
        if (isDesktop) {
          try {
            await DesktopWindowService.showDefaultFallbackWindow();
          } catch (e, st) {
            _writeCrashLog('showDefaultFallbackWindow error: $e', st);
          }
        }
        final helper = DatabaseHelper.instance;
        final canSwitchPortable =
            !busy && helper.canOfferWindowsPortableFallback();
        runApp(
          StorageUnavailableScreen(
            busy: busy,
            diagnosticCode: diagnosticCode,
            onExit: () => exit(1),
            onUsePortableDirectory: canSwitchPortable
                ? () async {
                    await helper.activateWindowsPortableDirectory();
                    await StorageBootstrap(helper).prepare();
                    if (isDesktop) {
                      try {
                        await DesktopWindowService.restoreWindow(helper);
                      } catch (e, st) {
                        _writeCrashLog('restoreWindow error: $e', st);
                      }
                    }
                    final initialRoute = Platform.isWindows
                        ? WindowsProtocolService.extractRouteFromArgs(args)
                        : null;
                    runApp(
                      ProviderScope(
                        child: MyApp(initialProtocolRoute: initialRoute),
                      ),
                    );
                  }
                : null,
          ),
        );
        return;
      }

      final initialProtocolRoute =
          Platform.isWindows
              ? WindowsProtocolService.extractRouteFromArgs(args)
              : null;
      runApp(
        ProviderScope(
          child: MyApp(initialProtocolRoute: initialProtocolRoute),
        ),
      );
    },
    (error, stack) {
      _writeCrashLog('Unhandled Zone Error: $error', stack);
    },
  ),
  );
}
