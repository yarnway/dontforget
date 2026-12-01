part of 'app.dart';

/// Desktop window bounds persistence, system tray integration, Windows
/// graceful upgrade exit, clean shutdown, and zoom input shortcuts.
extension _MyAppDesktopLifecycle on _MyAppState {
  DesktopUpgradeExit _createDesktopUpgradeExit() {
    return DesktopUpgradeExit(
      canExit: () =>
          mounted &&
          !_recovery.state.working &&
          !_actionRuntimeGate.paused &&
          !ref.read(homeControllerProvider).isProcessingInBackground &&
          !UnsavedEditorScope.hasBlockingEditor &&
          !_hasModalDialogOpen() &&
          !ref.read(homeControllerProvider).isRecording &&
          !ref.read(homeControllerProvider).isPreparingRecording,
      prepare: () async {
        var capturePaused = false;
        RuntimeRecoveryToken? runtimeToken;
        var lanPaused = false;
        var notificationsPaused = false;
        try {
          if (_globalCapture != null) {
            await _globalCapture!.pause();
            capturePaused = true;
          }
          final drafts = ref.read(workspaceDraftsProvider.notifier);
          await drafts.ready;
          // Flush before invalidating producer tokens: recovery pause rejects
          // old queued writes, which must not discard the last typed draft.
          await drainDesktopWrites(() => drafts.flushed, () => drafts.failed);
          final lanSync = ref.read(lanSyncServiceProvider);
          await Future.wait<void>([
            _actionRuntimeGate.pause().then((token) {
              runtimeToken = token;
            }),
            lanSync.pauseForRecovery().then((_) {
              lanPaused = true;
            }),
            _notifications.pauseForMaintenance().then((_) {
              notificationsPaused = true;
            }),
          ]);
          await drafts.flushed;
          if (drafts.failed) {
            throw StateError('Pending drafts could not be saved');
          }
          await DesktopWindowService.flush(_database);
        } catch (_) {
          if (notificationsPaused) {
            try {
              await _notifications.resumeFromReminders(
                ref.read(remindersProvider),
              );
            } catch (e) {
              debugPrint('Upgrade rollback: notification resume failed: $e');
            }
          }
          if (lanPaused) {
            try {
              ref.read(lanSyncServiceProvider).resumeAfterRecovery();
            } catch (e) {
              debugPrint('Upgrade rollback: LAN sync resume failed: $e');
            }
          }
          final token = runtimeToken;
          if (token != null) {
            try {
              _actionRuntimeGate.resume(token);
            } catch (e) {
              debugPrint('Upgrade rollback: runtime gate resume failed: $e');
            }
          }
          if (capturePaused && _globalCapture != null) {
            unawaited(
              _globalCapture!
                  .start(_activateGlobalCapture)
                  .catchError((Object _) {}),
            );
          }
          rethrow;
        }
      },
      exitApp: _closeStorageAndExit,
      onError: (_, __) => debugPrint('Upgrade exit preparation failed'),
    );
  }

  Future<void> _showNotificationWindow() async {
    _notifications.setAppActive(true);
    try {
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {
      // Desktop activation can be unavailable while the Flutter route remains
      // usable (including widget tests and a host without a window manager).
    }
  }

  void _activateGlobalCapture() {
    if (!_nativeCommandsReady) return;
    final epoch = _navigationEpoch;
    unawaited(
      _showNotificationWindow().then((_) {
        if (!mounted || !_nativeCommandsReady || epoch != _navigationEpoch) {
          return;
        }
        // Preserve modal editors and their unsaved text. Never pop navigation or
        // insert/submit content merely because a global key was pressed.
        if (_navigatorKey.currentState?.canPop() != false) return;
        ref.read(captureInputCommandProvider).focus?.call();
      }),
    );
  }

  Future<void> _initTray() async {
    if (!_isDesktop) return;
    try {
      // Note: Windows icon must be .ico format and bundled in assets
      await trayManager.setIcon(
        Platform.isWindows
            ? 'assets/app_icon.ico'
            : 'assets/app_icon.png', // Fallback for macOS and Linux
      );
      // The Linux tray backend does not implement tooltips.
      if (!Platform.isLinux) await trayManager.setToolTip('DontForget');
      await _updateTrayMenu();
    } catch (e) {
      debugPrint('Tray initialization error: $e');
    }
  }

  Future<void> _updateTrayMenu() async {
    if (!_isDesktop) return;
    try {
      final language = ref.read(settingsProvider).language;
      final l10n = AppLocalizations(Locale(language));
      final menu = Menu(
        items: [
          MenuItem(key: 'show_window', label: l10n.get('trayShowWindow')),
          MenuItem.separator(),
          MenuItem(key: 'exit_app', label: l10n.get('trayExitApp')),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (e) {
      debugPrint('Tray menu update error: $e');
    }
  }

  void _handleWindowBoundsChanged() {
    try {
      final epoch = ++_windowBoundsEpoch;
      Future.wait<bool>([
            windowManager.isMaximized(),
            windowManager.isMinimized(),
          ])
          .then((states) {
            if (!mounted || epoch != _windowBoundsEpoch) return;
            final isMax = states[0];
            final isMin = states[1];
            if (!isMax && !isMin) {
              windowManager
                  .getBounds()
                  .then((bounds) {
                    if (!mounted || epoch != _windowBoundsEpoch) return;
                    DesktopWindowService.recordBoundsChanged(
                      dbHelper: _database,
                      bounds: bounds,
                    );
                  })
                  .catchError((Object _) {});
            }
          })
          .catchError((Object _) {});
    } catch (_) {}
  }

  void _handleWindowMaximizeChanged(bool isMaximized) {
    try {
      ++_windowBoundsEpoch;
      DesktopWindowService.recordMaximizeChanged(
        dbHelper: _database,
        isMaximized: isMaximized,
      );
    } catch (_) {}
  }

  /// The tray exit is the normal desktop shutdown path. Closing the database
  /// first flushes the mirror backup and the notification journal, so a tray
  /// exit cannot leave a half-written store behind (the previous `exit(0)`
  /// skipped this).
  Future<void> _closeStorageAndExit() => _desktopExit ??= shutdownDesktopApp(
    saveState: () async {
      await _globalCapture?.pause();
      if (!_actionRuntimeGate.paused) {
        final drafts = ref.read(workspaceDraftsProvider.notifier);
        try {
          await drafts.ready;
          await drainDesktopWrites(() => drafts.flushed, () => drafts.failed);
        } catch (_) {}
        await Future.wait<void>([
          _actionRuntimeGate.pause().then((_) {}).catchError((Object _) {}),
          ref
              .read(lanSyncServiceProvider)
              .pauseForRecovery()
              .catchError((Object _) {}),
          _notifications.pauseForMaintenance().catchError((Object _) {}),
        ]);
      }
      await DesktopWindowService.flush(_database);
    },
    closeStorage: () => _database.close(),
    destroyWindow: () => windowManager.destroy(),
    exitProcess: exit,
    onError: (error, _) => debugPrint('Shutdown step failed: $error'),
  );

  KeyEventResult _handleZoomKeyEvent(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final primaryModifier =
        keyboard.isControlPressed ||
        (defaultTargetPlatform == TargetPlatform.macOS &&
            keyboard.isMetaPressed);
    if (!primaryModifier || keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      unawaited(ref.read(uiScaleProvider.notifier).step(1));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      unawaited(ref.read(uiScaleProvider.notifier).step(-1));
      return KeyEventResult.handled;
    }
    if (!keyboard.isShiftPressed &&
        (key == LogicalKeyboardKey.digit0 ||
            key == LogicalKeyboardKey.numpad0)) {
      unawaited(ref.read(uiScaleProvider.notifier).reset());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    final keyboard = HardwareKeyboard.instance;
    final primaryModifier =
        keyboard.isControlPressed ||
        (defaultTargetPlatform == TargetPlatform.macOS &&
            keyboard.isMetaPressed);
    if (!primaryModifier || keyboard.isAltPressed) return;
    unawaited(
      ref
          .read(uiScaleProvider.notifier)
          .step(event.scrollDelta.dy < 0 ? 1 : -1),
    );
  }
}
