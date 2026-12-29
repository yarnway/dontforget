import 'dart:async';

import 'package:flutter/widgets.dart';

/// Single shared minute-aligned clock for foreground UI views.
///
/// Replaces independent drifting [Timer.periodic] instances across workspace
/// overview, board, and search views. Starts only while listeners are attached,
/// aligns ticks to wall-clock minute boundaries (`:00.050`), and suspends
/// automatically while the app is not in the foreground.
class SharedMinuteClock extends ValueNotifier<DateTime>
    with WidgetsBindingObserver {
  SharedMinuteClock({
    DateTime Function()? now,
    this.observeLifecycle = true,
    this.alignToWallClockMinute = false,
  }) : _now = now ?? DateTime.now,
       super((now ?? DateTime.now)()) {
    if (observeLifecycle) {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  final DateTime Function() _now;
  final bool observeLifecycle;
  final bool alignToWallClockMinute;
  Timer? _timer;
  bool _disposed = false;

  bool get _isForeground {
    if (!observeLifecycle) return true;
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  @visibleForTesting
  bool get isScheduled => _timer?.isActive ?? false;

  /// Computes delay to the next wall-clock minute boundary with a small buffer
  /// so minute-bucket comparisons (`ms ~/ 60000`) always advance cleanly.
  static Duration delayUntilNextMinute(DateTime current) {
    final nextMinute = DateTime(
      current.year,
      current.month,
      current.day,
      current.hour,
      current.minute + 1,
    );
    final diff = nextMinute.difference(current);
    if (diff <= Duration.zero || diff > const Duration(minutes: 1)) {
      return const Duration(minutes: 1);
    }
    return diff + const Duration(milliseconds: 50);
  }

  void _emit(DateTime current) {
    if (current != value) {
      value = current;
    } else {
      notifyListeners();
    }
  }

  /// Forces a fresh wall-clock sample (e.g. on resume or manual refresh).
  void tickNow() {
    if (_disposed) return;
    final current = _now();
    _emit(current);
    if (hasListeners && _isForeground) {
      _scheduleNext(current);
    }
  }

  void _scheduleNext(DateTime current) {
    _timer?.cancel();
    if (_disposed || !hasListeners || !_isForeground) return;
    final delay = alignToWallClockMinute
        ? delayUntilNextMinute(current)
        : const Duration(minutes: 1);
    _timer = Timer(delay, () {
      if (_disposed || !hasListeners || !_isForeground) return;
      final refreshed = _now();
      _emit(refreshed);
      _scheduleNext(refreshed);
    });
  }

  @override
  void addListener(VoidCallback listener) {
    final hadListeners = hasListeners;
    super.addListener(listener);
    if (!hadListeners && hasListeners && !_disposed && _isForeground) {
      final current = _now();
      if (current.millisecondsSinceEpoch ~/ 60000 !=
          value.millisecondsSinceEpoch ~/ 60000) {
        value = current;
      }
      _scheduleNext(current);
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      if (hasListeners) tickNow();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    if (observeLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }
}
