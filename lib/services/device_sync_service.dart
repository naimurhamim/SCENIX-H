import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'device_sync_stub.dart' if (dart.library.io) 'device_sync_io.dart'
    as impl;

/// User-facing exception surfaced when LAN sync authentication or network fails.
class DeviceSyncException implements Exception {
  const DeviceSyncException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Parsed connection details decoded from a SCENIX-H QR payload.
@immutable
class ParsedSyncTarget {
  const ParsedSyncTarget({
    required this.host,
    required this.port,
    required this.code,
    this.deviceName,
  });

  final String host;
  final int port;
  final String code;
  final String? deviceName;
}

/// Metadata describing another SCENIX-H instance discovered on the same Wi-Fi.
@immutable
class DiscoveredSyncDevice {
  const DiscoveredSyncDevice({
    required this.host,
    required this.port,
    required this.deviceName,
    required this.codeHint,
    required this.lastSeenAt,
  });

  final String host;
  final int port;
  final String deviceName;
  final String codeHint;
  final DateTime lastSeenAt;

  String get endpoint => '$host:$port';
}

/// Abstract host session interface implemented natively by `device_sync_io.dart`.
abstract class DeviceSyncHostSession {
  String get code;
  String get activeHost;
  List<String> get availableHosts;
  int get port;
  String get deviceName;
  int get remainingSeconds;
  DateTime? get lastSyncedAt;
  bool get isStopped;
  Stream<void> get changes;

  String get syncUri;

  void setActiveHost(String host);
  void regenerateCode();
  Future<void> stop();
}

/// Abstract UDP LAN discovery listener implemented natively by `device_sync_io.dart`.
abstract class DeviceSyncDiscovery {
  Stream<List<DiscoveredSyncDevice>> get devicesStream;
  List<DiscoveredSyncDevice> get currentDevices;
  Future<void> dispose();
}

/// Pure-Dart helpers for generating, formatting, and parsing SCENIX-H sync URIs/codes.
abstract final class DeviceSyncUri {
  static const int discoveryPort = 45873;
  static final Random _secureRng = Random.secure();

  /// Generates a random 6-digit numeric pairing code (`000000`–`999999`).
  static String generateSixDigitCode() =>
      _secureRng.nextInt(1000000).toString().padLeft(6, '0');

  /// Formats `'482915'` as `'482 - 915'` for clean visual entry.
  static String formatCode(String code) {
    final clean = normalizeCode(code);
    if (clean.length != 6) return code;
    return '${clean.substring(0, 3)} - ${clean.substring(3)}';
  }

  /// Strips spaces/dashes and returns digits (must be 6 digits when valid).
  static String normalizeCode(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9]'), '');

  /// Builds `scenix-sync://v1?...` URI encoded into the Share QR code.
  static String buildSyncUri({
    required String host,
    required int port,
    required String code,
    String? deviceName,
  }) {
    final normalized = normalizeCode(code);
    return Uri(
      scheme: 'scenix-sync',
      host: 'v1',
      queryParameters: {
        'host': host.trim(),
        'port': port.toString(),
        'code': normalized,
        if (deviceName != null && deviceName.trim().isNotEmpty)
          'name': deviceName.trim(),
      },
    ).toString();
  }

  /// Parses `scenix-sync://v1?host=...&port=...&code=...` or
  /// `http://<host>:<port>/sync?code=...` payloads cleanly.
  static ParsedSyncTarget? parseSyncQr(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    if (uri.scheme.toLowerCase() == 'scenix-sync') {
      final host = (uri.queryParameters['host'] ?? '').trim();
      final port = int.tryParse((uri.queryParameters['port'] ?? '').trim());
      final code = normalizeCode(uri.queryParameters['code'] ?? '');
      if (host.isEmpty ||
          port == null ||
          port < 1 ||
          port > 65535 ||
          code.length != 6) {
        return null;
      }
      final name = uri.queryParameters['name']?.trim();
      return ParsedSyncTarget(
        host: host,
        port: port,
        code: code,
        deviceName: (name != null && name.isNotEmpty) ? name : null,
      );
    }

    if ((uri.scheme.toLowerCase() == 'http' ||
            uri.scheme.toLowerCase() == 'https') &&
        uri.host.isNotEmpty &&
        uri.hasPort) {
      final code = normalizeCode(uri.queryParameters['code'] ?? '');
      if (uri.port < 1 || uri.port > 65535 || code.length != 6) {
        return null;
      }
      final name = uri.queryParameters['name']?.trim();
      return ParsedSyncTarget(
        host: uri.host,
        port: uri.port,
        code: code,
        deviceName: (name != null && name.isNotEmpty) ? name : null,
      );
    }

    return null;
  }

  /// Parses manual `host:port` (or `http://host:port`) input.
  static ({String host, int port})? parseEndpoint(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final withScheme =
        trimmed.contains('://') ? trimmed : 'http://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null || uri.host.isEmpty || !uri.hasPort) return null;
    if (uri.port < 1 || uri.port > 65535) return null;
    return (host: uri.host, port: uri.port);
  }
}

/// Facade for local Wi-Fi device-to-device QR & 6-digit code sync.
abstract final class DeviceSyncService {
  static bool get isSupported => impl.isSupported;

  static bool get isQrCameraSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static Future<List<String>> listLocalIpv4Addresses() =>
      impl.listLocalIpv4Addresses();

  static Future<DeviceSyncHostSession> startHost({
    required Future<String> Function() payloadBuilder,
    String? deviceName,
    String? bindHost,
  }) =>
      impl.startHost(
        payloadBuilder: payloadBuilder,
        deviceName: deviceName,
        bindHost: bindHost,
      );

  static Future<DeviceSyncDiscovery> startDiscovery() => impl.startDiscovery();

  static Future<String> fetchSyncPayload({
    required String host,
    required int port,
    required String code,
  }) =>
      impl.fetchSyncPayload(host: host, port: port, code: code);
}
