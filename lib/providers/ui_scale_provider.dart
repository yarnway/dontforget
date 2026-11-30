import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database_helper.dart';
import 'providers.dart';

/// Device-local UI zoom scale (`0.80` – `1.50`, default `1.00`).
/// Stored independently per device so desktop 4K monitors and mobile screens
/// can maintain their own comfortable zoom level without polluting business backups.
class UiScaleNotifier extends StateNotifier<double> {
  UiScaleNotifier(this._dbHelper) : super(1.0) {
    ready = _load();
  }

  static const double minScale = 0.80;
  static const double maxScale = 1.50;
  static const List<double> presets = [0.85, 0.90, 1.00, 1.10, 1.25, 1.40];
  static const List<double> _stops = [
    0.80,
    0.85,
    0.90,
    1.00,
    1.10,
    1.25,
    1.40,
    1.50,
  ];

  final DatabaseHelper _dbHelper;
  late final Future<void> ready;
  bool _loadedFromDisk = false;
  int _writeRevision = 0;

  static double normalize(double raw) {
    if (!raw.isFinite) return 1.0;
    return ((raw.clamp(minScale, maxScale) * 20).round() / 20.0);
  }

  Future<void> _load() async {
    final syncSaved = _dbHelper.tryReadUiScaleSync();
    if (syncSaved != null) {
      _loadedFromDisk = true;
      if (mounted && _writeRevision == 0) {
        state = normalize(syncSaved);
      }
    }
  }

  Future<void> ensureLoaded() async {
    if (_loadedFromDisk) return;
    final syncSaved = _dbHelper.tryReadUiScaleSync();
    if (syncSaved != null) {
      _loadedFromDisk = true;
      if (mounted && _writeRevision == 0) {
        state = normalize(syncSaved);
      }
      return;
    }
    try {
      final saved = await _dbHelper.withDeviceWindowPreferences(
        (store) => store.readUiScale(),
      );
      _loadedFromDisk = true;
      if (mounted && _writeRevision == 0) {
        state = normalize(saved);
      }
    } catch (_) {}
  }

  Future<void> setScale(double next) async {
    final normalized = normalize(next);
    if ((state - normalized).abs() < 0.001) return;
    final rev = ++_writeRevision;
    state = normalized;
    if (_dbHelper.tryWriteUiScaleSync(normalized)) return;
    if (!_dbHelper.hasAcquiredOwnership) return;
    try {
      await _dbHelper.withDeviceWindowPreferences((store) async {
        if (rev == _writeRevision) {
          await store.writeUiScale(normalized);
        }
      });
    } catch (_) {}
  }

  Future<double> step(int deltaSteps) async {
    if (deltaSteps == 0) return state;
    if (deltaSteps > 0) {
      for (final stop in _stops) {
        if (stop > state + 0.005) {
          await setScale(stop);
          return state;
        }
      }
      await setScale(maxScale);
      return state;
    }
    for (var i = _stops.length - 1; i >= 0; i--) {
      if (_stops[i] < state - 0.005) {
        await setScale(_stops[i]);
        return state;
      }
    }
    await setScale(minScale);
    return state;
  }

  Future<double> reset() async {
    await setScale(1.0);
    return state;
  }
}

final uiScaleProvider = StateNotifierProvider<UiScaleNotifier, double>((ref) {
  final db = ref.watch(databaseHelperProvider);
  return UiScaleNotifier(db);
});
