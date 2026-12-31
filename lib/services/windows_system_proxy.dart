import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Parsed snapshot of Windows WinINET (`Internet Settings`) proxy configuration.
class WindowsProxyConfig {
  const WindowsProxyConfig({
    required this.enabled,
    this.proxyServer = '',
    this.proxyOverride = '',
  });

  final bool enabled;
  final String proxyServer;
  final String proxyOverride;
}

typedef _GetProcessHeapNative = ffi.Pointer<ffi.Void> Function();
typedef _GetProcessHeapDart = ffi.Pointer<ffi.Void> Function();

typedef _HeapAllocNative =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Void> hHeap,
      ffi.Uint32 dwFlags,
      ffi.IntPtr dwBytes,
    );
typedef _HeapAllocDart =
    ffi.Pointer<ffi.Void> Function(
      ffi.Pointer<ffi.Void> hHeap,
      int dwFlags,
      int dwBytes,
    );

typedef _HeapFreeNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Void> hHeap,
      ffi.Uint32 dwFlags,
      ffi.Pointer<ffi.Void> lpMem,
    );
typedef _HeapFreeDart =
    int Function(
      ffi.Pointer<ffi.Void> hHeap,
      int dwFlags,
      ffi.Pointer<ffi.Void> lpMem,
    );

typedef _RegGetValueWNative =
    ffi.Int32 Function(
      ffi.IntPtr hkey,
      ffi.Pointer<ffi.Uint16> lpSubKey,
      ffi.Pointer<ffi.Uint16> lpValue,
      ffi.Uint32 dwFlags,
      ffi.Pointer<ffi.Uint32> pdwType,
      ffi.Pointer<ffi.Void> pvData,
      ffi.Pointer<ffi.Uint32> pcbData,
    );
typedef _RegGetValueWDart =
    int Function(
      int hkey,
      ffi.Pointer<ffi.Uint16> lpSubKey,
      ffi.Pointer<ffi.Uint16> lpValue,
      int dwFlags,
      ffi.Pointer<ffi.Uint32> pdwType,
      ffi.Pointer<ffi.Void> pvData,
      ffi.Pointer<ffi.Uint32> pcbData,
    );

/// Resolves Windows WinINET system proxy settings for Dart [HttpClient] / [Dio]
/// while always bypassing loopback, private RFC1918 LAN addresses, `.local`
/// hosts, and configured `ProxyOverride` entries.
class WindowsSystemProxy {
  WindowsSystemProxy._();

  // Win32 sign-extended HKEY_CURRENT_USER ((HKEY)(LONG_PTR)(LONG)0x80000001).
  static const int _hkeyCurrentUser = -2147483647;
  static const int _rrfRtRegSz = 0x00000002;
  static const int _rrfRtRegDword = 0x00000010;
  static const int _errorSuccess = 0;
  static const int _heapZeroMemory = 0x00000008;
  static const String _internetSettingsSubKey =
      r'Software\Microsoft\Windows\CurrentVersion\Internet Settings';
  static const Duration _cacheTtl = Duration(seconds: 5);

  static WindowsProxyConfig? _cachedConfig;
  static DateTime? _cachedAt;

  static _GetProcessHeapDart? _getProcessHeap;
  static _HeapAllocDart? _heapAlloc;
  static _HeapFreeDart? _heapFree;
  static _RegGetValueWDart? _regGetValueW;
  static bool _ffiLoaded = false;

  /// Installs [WindowsSystemProxyHttpOverrides] as [HttpOverrides.global] on
  /// Windows when no custom override is already active.
  static void installIfNeeded() {
    if (!Platform.isWindows) return;
    if (HttpOverrides.current != null) return;
    HttpOverrides.global = WindowsSystemProxyHttpOverrides();
  }

  /// Resolves the `findProxy` directive (`DIRECT` or `PROXY host:port`) for
  /// [uri], checking standard environment variables first, then Windows
  /// WinINET settings.
  static String findProxy(
    Uri uri, {
    Map<String, String>? environment,
    WindowsProxyConfig? configOverride,
  }) {
    if (isAlwaysDirectHost(uri.host)) {
      return 'DIRECT';
    }
    final envProxy = HttpClient.findProxyFromEnvironment(
      uri,
      environment: environment ?? Platform.environment,
    );
    if (envProxy != 'DIRECT') {
      return envProxy;
    }
    final config = configOverride ?? readSystemProxyConfig();
    if (config == null || !config.enabled) {
      return 'DIRECT';
    }
    return resolveDirective(uri, config);
  }

  /// Pure cross-platform directive resolver for unit testing and runtime lookup.
  @visibleForTesting
  static String resolveDirective(Uri uri, WindowsProxyConfig config) {
    if (!config.enabled || isAlwaysDirectHost(uri.host)) {
      return 'DIRECT';
    }
    if (_matchesOverride(uri.host, config.proxyOverride)) {
      return 'DIRECT';
    }
    final target = _selectServerForScheme(
      config.proxyServer,
      uri.scheme.toLowerCase(),
    );
    if (target == null || target.isEmpty) {
      return 'DIRECT';
    }
    return 'PROXY $target';
  }

  /// Never proxy loopback, RFC1918 LAN sync peers, or mDNS `.local` hosts.
  @visibleForTesting
  static bool isAlwaysDirectHost(String rawHost) {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty ||
        host == 'localhost' ||
        host == '::1' ||
        host == '[::1]' ||
        host.endsWith('.local') ||
        host.endsWith('.localhost')) {
      return true;
    }
    final addr = InternetAddress.tryParse(host);
    if (addr == null) return false;
    if (addr.isLoopback || addr.isLinkLocal) return true;
    if (addr.type == InternetAddressType.IPv4) {
      final b = addr.rawAddress;
      if (b[0] == 10) return true; // 10.0.0.0/8
      if (b[0] == 127) return true; // 127.0.0.0/8
      if (b[0] == 192 && b[1] == 168) return true; // 192.168.0.0/16
      if (b[0] == 172 && b[1] >= 16 && b[1] <= 31) return true; // 172.16/12
      if (b[0] == 169 && b[1] == 254) return true; // 169.254/16 link-local
    }
    return false;
  }

  static bool _matchesOverride(String rawHost, String proxyOverride) {
    final host = rawHost.trim().toLowerCase();
    if (host.isEmpty || proxyOverride.trim().isEmpty) return false;
    final entries = proxyOverride.split(RegExp(r'[;,\s]+'));
    for (final rawEntry in entries) {
      final entry = rawEntry.trim().toLowerCase();
      if (entry.isEmpty) continue;
      if (entry == '<local>') {
        if (!host.contains('.')) return true;
        continue;
      }
      if (entry == host) return true;
      if (entry.contains('*')) {
        final escaped = RegExp.escape(entry).replaceAll(r'\*', '.*');
        if (RegExp('^$escaped\$').hasMatch(host)) return true;
      } else if (entry.startsWith('.') && host.endsWith(entry)) {
        return true;
      }
    }
    return false;
  }

  static String? _selectServerForScheme(String rawServer, String scheme) {
    final trimmed = rawServer.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('=')) {
      return _normalizeHostPort(trimmed);
    }
    final byScheme = <String, String>{};
    for (final part in trimmed.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0 || eq >= part.length - 1) continue;
      final key = part.substring(0, eq).trim().toLowerCase();
      final val = part.substring(eq + 1).trim();
      if (key.isNotEmpty && val.isNotEmpty) {
        byScheme[key] = val;
      }
    }
    final chosen = byScheme[scheme] ?? byScheme['http'];
    if (chosen == null) return null;
    return _normalizeHostPort(chosen);
  }

  static String? _normalizeHostPort(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return null;
    final lower = value.toLowerCase();
    if (lower.startsWith('socks://') ||
        lower.startsWith('socks4://') ||
        lower.startsWith('socks5://')) {
      // Dart HttpClient findProxy supports HTTP CONNECT proxies, not SOCKS.
      return null;
    }
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      final uri = Uri.tryParse(value);
      if (uri == null || uri.host.isEmpty) return null;
      final port = uri.hasPort
          ? uri.port
          : (uri.scheme == 'https' ? 443 : 80);
      value = '${uri.host}:$port';
    }
    // Strip any stray trailing slashes or path segments.
    final slash = value.indexOf('/');
    if (slash > 0) value = value.substring(0, slash);
    if (value.contains(RegExp(r'[\r\n\s;]'))) return null;
    return value.isEmpty ? null : value;
  }

  /// Reads current user WinINET proxy settings via `advapi32.dll!RegGetValueW`
  /// with a short 5-second TTL cache. Returns null on non-Windows platforms.
  static WindowsProxyConfig? readSystemProxyConfig({bool forceRefresh = false}) {
    if (!Platform.isWindows) return null;
    final now = DateTime.now();
    if (!forceRefresh &&
        _cachedAt != null &&
        now.difference(_cachedAt!) < _cacheTtl) {
      return _cachedConfig;
    }
    try {
      if (!_ensureFfi()) return null;
      final enable = _readRegDword(_internetSettingsSubKey, 'ProxyEnable');
      final server = _readRegString(_internetSettingsSubKey, 'ProxyServer');
      final override = _readRegString(_internetSettingsSubKey, 'ProxyOverride');
      final config = WindowsProxyConfig(
        enabled: enable == 1 && (server != null && server.trim().isNotEmpty),
        proxyServer: server ?? '',
        proxyOverride: override ?? '',
      );
      _cachedConfig = config;
      _cachedAt = now;
      return config;
    } catch (_) {
      return null;
    }
  }

  static bool _ensureFfi() {
    if (_ffiLoaded) {
      return _getProcessHeap != null &&
          _heapAlloc != null &&
          _heapFree != null &&
          _regGetValueW != null;
    }
    _ffiLoaded = true;
    try {
      final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
      final advapi32 = ffi.DynamicLibrary.open('advapi32.dll');
      _getProcessHeap = kernel32
          .lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
            'GetProcessHeap',
          );
      _heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
        'HeapAlloc',
      );
      _heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>(
        'HeapFree',
      );
      _regGetValueW = advapi32
          .lookupFunction<_RegGetValueWNative, _RegGetValueWDart>(
            'RegGetValueW',
          );
      return true;
    } catch (_) {
      return false;
    }
  }

  static ffi.Pointer<ffi.Uint16> _allocUtf16(
    ffi.Pointer<ffi.Void> heap,
    String text,
  ) {
    final units = text.codeUnits;
    final ptr = _heapAlloc!(
      heap,
      _heapZeroMemory,
      (units.length + 1) * 2,
    ).cast<ffi.Uint16>();
    for (var i = 0; i < units.length; i++) {
      ptr[i] = units[i];
    }
    ptr[units.length] = 0;
    return ptr;
  }

  static int? _readRegDword(String subKey, String valueName) {
    final heap = _getProcessHeap!();
    final subKeyPtr = _allocUtf16(heap, subKey);
    final valuePtr = _allocUtf16(heap, valueName);
    final dataPtr = _heapAlloc!(heap, _heapZeroMemory, 4).cast<ffi.Uint32>();
    final sizePtr = _heapAlloc!(heap, _heapZeroMemory, 4).cast<ffi.Uint32>();
    sizePtr.value = 4;
    try {
      final rc = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valuePtr,
        _rrfRtRegDword,
        ffi.nullptr,
        dataPtr.cast<ffi.Void>(),
        sizePtr,
      );
      return rc == _errorSuccess ? dataPtr.value : null;
    } finally {
      _heapFree!(heap, 0, subKeyPtr.cast<ffi.Void>());
      _heapFree!(heap, 0, valuePtr.cast<ffi.Void>());
      _heapFree!(heap, 0, dataPtr.cast<ffi.Void>());
      _heapFree!(heap, 0, sizePtr.cast<ffi.Void>());
    }
  }

  static String? _readRegString(String subKey, String valueName) {
    final heap = _getProcessHeap!();
    final subKeyPtr = _allocUtf16(heap, subKey);
    final valuePtr = _allocUtf16(heap, valueName);
    final sizePtr = _heapAlloc!(heap, _heapZeroMemory, 4).cast<ffi.Uint32>();
    ffi.Pointer<ffi.Uint16>? bufPtr;
    try {
      final probe = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valuePtr,
        _rrfRtRegSz,
        ffi.nullptr,
        ffi.nullptr,
        sizePtr,
      );
      final byteLen = sizePtr.value;
      if (probe != _errorSuccess || byteLen <= 2 || byteLen > 16384) {
        return null;
      }
      bufPtr = _heapAlloc!(heap, _heapZeroMemory, byteLen).cast<ffi.Uint16>();
      final rc = _regGetValueW!(
        _hkeyCurrentUser,
        subKeyPtr,
        valuePtr,
        _rrfRtRegSz,
        ffi.nullptr,
        bufPtr.cast<ffi.Void>(),
        sizePtr,
      );
      if (rc != _errorSuccess) return null;
      final units = <int>[];
      final maxUnits = sizePtr.value ~/ 2;
      for (var i = 0; i < maxUnits; i++) {
        final cu = bufPtr[i];
        if (cu == 0) break;
        units.add(cu);
      }
      return String.fromCharCodes(units);
    } finally {
      _heapFree!(heap, 0, subKeyPtr.cast<ffi.Void>());
      _heapFree!(heap, 0, valuePtr.cast<ffi.Void>());
      _heapFree!(heap, 0, sizePtr.cast<ffi.Void>());
      if (bufPtr != null) {
        _heapFree!(heap, 0, bufPtr.cast<ffi.Void>());
      }
    }
  }
}

class WindowsSystemProxyHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.findProxy = WindowsSystemProxy.findProxy;
    return client;
  }
}
