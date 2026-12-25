import 'dart:async';

import 'device_sync_service.dart';

bool get isSupported => false;

Future<List<String>> listLocalIpv4Addresses() async => const [];

Future<DeviceSyncHostSession> startHost({
  required Future<String> Function() payloadBuilder,
  String? deviceName,
  String? bindHost,
}) {
  throw const DeviceSyncException(
    'Local Wi-Fi Sync is available on Android and Windows apps. Use JSON export/import on Web.',
  );
}

Future<DeviceSyncDiscovery> startDiscovery() async => _StubDiscovery();

Future<String> fetchSyncPayload({
  required String host,
  required int port,
  required String code,
}) {
  throw const DeviceSyncException(
    'Local Wi-Fi Sync is unavailable in Web builds.',
  );
}

class _StubDiscovery implements DeviceSyncDiscovery {
  final StreamController<List<DiscoveredSyncDevice>> _ctrl =
      StreamController<List<DiscoveredSyncDevice>>.broadcast();

  @override
  List<DiscoveredSyncDevice> get currentDevices => const [];

  @override
  Stream<List<DiscoveredSyncDevice>> get devicesStream => _ctrl.stream;

  @override
  Future<void> dispose() async {
    await _ctrl.close();
  }
}
