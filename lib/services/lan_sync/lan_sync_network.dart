import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'lan_sync_models.dart';

/// Pure network-address discovery and peer address parsing for LAN sync.
abstract final class LanSyncNetwork {
  static final _virtualInterfacePattern = RegExp(
    r'vethernet|wsl|hyper-v|docker|vmware|virtualbox|vbox|loopback|teredo|isatap|tailscale|zerotier|utun|hamachi|wireguard|tun\d|tap\d|br-|virbr',
    caseSensitive: false,
  );
  static final _cjkDots = RegExp('[。．]');
  static final _invalidHostChars = RegExp(r'\s|[/\\?#@%]');
  static final _validHost = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]*$');
  static final _portSuffix = RegExp(r':([0-9]+)$');

  static bool _isRfc1918Private172(String address) {
    if (!address.startsWith('172.')) return false;
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final second = int.tryParse(parts[1]);
    return second != null && second >= 16 && second <= 31;
  }

  /// Prefer physical LAN interfaces (192.168.x > 10.x > 172.16-31.x) over
  /// virtual/container/VPN adapters so peers receive a reachable Wi-Fi IP.
  static String selectPreferredLocalIp(
    Iterable<({String name, String address})> candidates,
  ) {
    String? bestAddress;
    var bestScore = -1;
    for (final candidate in candidates) {
      final address = candidate.address.trim();
      final parsed = InternetAddress.tryParse(address);
      if (parsed == null ||
          parsed.type != InternetAddressType.IPv4 ||
          parsed.isLoopback ||
          address.startsWith('169.254.')) {
        continue;
      }
      final virtual = _virtualInterfacePattern.hasMatch(candidate.name);
      final rangeScore = address.startsWith('192.168.')
          ? 30
          : address.startsWith('10.')
          ? 20
          : _isRfc1918Private172(address)
          ? 10
          : 5;
      final score = (virtual ? 0 : 100) + rangeScore;
      if (score > bestScore) {
        bestScore = score;
        bestAddress = address;
      }
    }
    return bestAddress ?? '127.0.0.1';
  }

  static Future<String> getLocalIpAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final candidates = <({String name, String address})>[
        for (final iface in interfaces)
          for (final addr in iface.addresses)
            (name: iface.name, address: addr.address),
      ];
      return selectPreferredLocalIp(candidates);
    } catch (e) {
      debugPrint('Error getting local IP: $e');
    }
    return '127.0.0.1';
  }

  static LanSyncPeerAddress? parsePeerAddress(
    String input, {
    required int defaultPort,
  }) {
    final value = input
        .trim()
        .replaceAll(_cjkDots, '.')
        .replaceAll('：', ':');
    final numeric = InternetAddress.tryParse(value);
    if (numeric != null) return (host: numeric.address, port: defaultPort);
    if (value.isEmpty ||
        value.endsWith(':') ||
        _invalidHostChars.hasMatch(value)) {
      return null;
    }
    final uri = Uri.tryParse('http://$value');
    if (uri == null || uri.host.isEmpty) return null;
    final host = uri.host;
    if (InternetAddress.tryParse(host) == null && !_validHost.hasMatch(host)) {
      return null;
    }
    final suffix = _portSuffix.firstMatch(value)?.group(1);
    final port = suffix == null ? defaultPort : int.tryParse(suffix);
    return port != null && port > 0 && port <= 65535
        ? (host: host, port: port)
        : null;
  }
}

/// Manages session PIN rotation, constant-time verification, and exponential lockout.
class LanSyncPinGuard {
  LanSyncPinGuard({required this.failuresBeforeLockout});

  final int failuresBeforeLockout;
  String _currentPin = '';
  String _lastPin = '';
  int _failures = 0;
  int _lockouts = 0;
  DateTime? _lockedUntil;

  String get pin => _currentPin;

  bool get isLocked {
    final until = _lockedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  String rotate() {
    final rand = Random.secure();
    do {
      _currentPin = (100000 + rand.nextInt(900000)).toString();
    } while (_currentPin == _lastPin);
    _lastPin = _currentPin;
    _failures = 0;
    _lockouts = 0;
    _lockedUntil = null;
    return _currentPin;
  }

  void clear() {
    _currentPin = '';
  }

  void resetFailures() {
    _failures = 0;
    _lockouts = 0;
  }

  /// Compare without an early exit so response timing does not reveal digits.
  bool matches(Object? value) {
    final expected = _currentPin;
    if (value is! String || expected.isEmpty) return false;
    var difference = value.length ^ expected.length;
    for (var i = 0; i < expected.length; i++) {
      difference |=
          expected.codeUnitAt(i) ^ (i < value.length ? value.codeUnitAt(i) : 0);
    }
    return difference == 0;
  }

  /// A six-digit PIN cannot withstand unlimited guesses from the network.
  /// Repeated failures close sync admission for an increasing period.
  void recordFailure() {
    if (++_failures < failuresBeforeLockout) return;
    _failures = 0;
    final seconds = 30 * (1 << min(_lockouts, 6));
    _lockouts++;
    _lockedUntil = DateTime.now().add(Duration(seconds: seconds));
  }
}
