import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'device_sync_service.dart';

bool get isSupported => true;

int _adapterPriority(String name, String ip) {
  final lowerName = name.toLowerCase();
  final isVirtual = lowerName.contains('vethernet') ||
      lowerName.contains('wsl') ||
      lowerName.contains('hyper-v') ||
      lowerName.contains('virtual') ||
      lowerName.contains('vmware') ||
      lowerName.contains('vbox') ||
      lowerName.contains('docker') ||
      lowerName.contains('tailscale') ||
      lowerName.contains('zerotier');
  final virtualPenalty = isVirtual ? 10 : 0;

  if (ip.startsWith('192.168.')) return 0 + virtualPenalty;
  if (ip.startsWith('10.')) return 1 + virtualPenalty;
  if (ip.startsWith('172.')) return 2 + virtualPenalty;
  return 3 + virtualPenalty;
}

Future<List<String>> listLocalIpv4Addresses() async {
  final candidates = <({String ip, int score})>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
        candidates.add((ip: ip, score: _adapterPriority(iface.name, ip)));
      }
    }
  } catch (_) {}

  candidates.sort((a, b) => a.score.compareTo(b.score));
  final seen = <String>{};
  final out = <String>[];
  for (final c in candidates) {
    if (seen.add(c.ip)) out.add(c.ip);
  }
  return out;
}

List<String> _broadcastTargetsFor(List<String> localIps) {
  final targets = <String>{'255.255.255.255'};
  for (final ip in localIps) {
    final parts = ip.split('.');
    if (parts.length == 4) {
      targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    }
  }
  return targets.toList();
}

String _resolveDeviceName() {
  try {
    final host = Platform.localHostname.trim();
    if (host.isNotEmpty) return host;
  } catch (_) {}
  if (Platform.isAndroid) return 'Android Device';
  if (Platform.isWindows) return 'Windows PC';
  return 'SCENIX-H Device';
}

Future<DeviceSyncHostSession> startHost({
  required Future<String> Function() payloadBuilder,
  String? deviceName,
  String? bindHost,
}) async {
  final ips = await listLocalIpv4Addresses();
  final resolvedHost = bindHost?.trim().isNotEmpty == true
      ? bindHost!.trim()
      : (ips.isNotEmpty ? ips.first : '127.0.0.1');
  final hosts = ips.contains(resolvedHost) ? ips : [resolvedHost, ...ips];

  final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
  RawDatagramSocket? udpSocket;
  try {
    udpSocket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      0,
      reuseAddress: true,
    );
    udpSocket.broadcastEnabled = true;
  } catch (_) {
    udpSocket = null;
  }

  return _IoDeviceSyncHostSession(
    server: server,
    udpSocket: udpSocket,
    initialHost: resolvedHost,
    availableHosts: hosts,
    deviceName: (deviceName != null && deviceName.trim().isNotEmpty)
        ? deviceName.trim()
        : _resolveDeviceName(),
    payloadBuilder: payloadBuilder,
  );
}

class _IoDeviceSyncHostSession implements DeviceSyncHostSession {
  _IoDeviceSyncHostSession({
    required HttpServer server,
    required RawDatagramSocket? udpSocket,
    required String initialHost,
    required List<String> availableHosts,
    required String deviceName,
    required Future<String> Function() payloadBuilder,
  }) : _server = server,
       _udpSocket = udpSocket,
       _activeHost = initialHost,
       _availableHosts = availableHosts,
       _deviceName = deviceName,
       _payloadBuilder = payloadBuilder,
       _code = DeviceSyncUri.generateSixDigitCode() {
    _server.listen(_handleRequest);
    _startTimers();
    _broadcastBeacon();
  }

  final HttpServer _server;
  final RawDatagramSocket? _udpSocket;
  final List<String> _availableHosts;
  final String _deviceName;
  final Future<String> Function() _payloadBuilder;
  final StreamController<void> _changes = StreamController<void>.broadcast();

  String _activeHost;
  String _code;
  int _remainingSeconds = 300;
  int _badAttempts = 0;
  DateTime? _lastSyncedAt;
  bool _stopped = false;
  Timer? _beaconTimer;
  Timer? _expiryTimer;

  @override
  String get code => _code;

  @override
  String get activeHost => _activeHost;

  @override
  List<String> get availableHosts => List.unmodifiable(_availableHosts);

  @override
  int get port => _server.port;

  @override
  String get deviceName => _deviceName;

  @override
  int get remainingSeconds => _remainingSeconds;

  @override
  DateTime? get lastSyncedAt => _lastSyncedAt;

  @override
  bool get isStopped => _stopped;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  String get syncUri => DeviceSyncUri.buildSyncUri(
        host: _activeHost,
        port: port,
        code: _code,
        deviceName: _deviceName,
      );

  void _emitChange() {
    if (!_changes.isClosed) {
      _changes.add(null);
    }
  }

  @override
  void setActiveHost(String host) {
    if (_stopped || !_availableHosts.contains(host) || host == _activeHost) {
      return;
    }
    _activeHost = host;
    _broadcastBeacon();
    _emitChange();
  }

  @override
  void regenerateCode() {
    if (_stopped) return;
    _code = DeviceSyncUri.generateSixDigitCode();
    _remainingSeconds = 300;
    _badAttempts = 0;
    _broadcastBeacon();
    _emitChange();
  }

  void _startTimers() {
    _beaconTimer = Timer.periodic(const Duration(milliseconds: 1500), (_) {
      _broadcastBeacon();
    });
    _expiryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_stopped) return;
      _remainingSeconds--;
      if (_remainingSeconds <= 0) {
        unawaited(stop());
      } else {
        _emitChange();
      }
    });
  }

  void _broadcastBeacon() {
    final sock = _udpSocket;
    if (_stopped || sock == null) return;
    final payload = jsonEncode({
      'scenixSync': 1,
      'host': _activeHost,
      'port': port,
      'device': _deviceName,
      'hint': '${_code.substring(0, 2)}••••',
    });
    final bytes = utf8.encode(payload);
    for (final target in _broadcastTargetsFor(_availableHosts)) {
      try {
        sock.send(bytes, InternetAddress(target), DeviceSyncUri.discoveryPort);
      } catch (_) {}
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/ping') {
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'app': 'SCENIX-H',
            'device': _deviceName,
            'port': port,
          }),
        );
        await req.response.close();
        return;
      }

      if (path == '/sync') {
        if (_badAttempts >= 10) {
          req.response.statusCode = HttpStatus.tooManyRequests;
          req.response.headers.contentType = ContentType.json;
          req.response.write(
            jsonEncode({'error': 'Too many wrong attempts — regenerate code'}),
          );
          await req.response.close();
          return;
        }

        final incomingCode = DeviceSyncUri.normalizeCode(
          req.uri.queryParameters['code'] ?? '',
        );
        if (incomingCode != _code) {
          _badAttempts++;
          req.response.statusCode = HttpStatus.forbidden;
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'error': 'Invalid sync code'}));
          await req.response.close();
          return;
        }

        final body = await _payloadBuilder();
        _badAttempts = 0;
        _lastSyncedAt = DateTime.now();
        req.response.statusCode = HttpStatus.ok;
        req.response.headers.contentType = ContentType.json;
        req.response.write(body);
        await req.response.close();
        _emitChange();
        return;
      }

      req.response.statusCode = HttpStatus.ok;
      req.response.headers.contentType = ContentType.html;
      req.response.write(
        '<!doctype html><html><body style="font-family:sans-serif;background:#0a0b10;color:#fff;padding:24px">'
        '<h2>SCENIX-H Local Device Sync</h2>'
        '<p>Open <b>SCENIX-H &rarr; Settings &rarr; Device Sync &rarr; Receive Sync</b> on your other device and scan the QR code or enter the 6-digit code.</p>'
        '</body></html>',
      );
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  @override
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _beaconTimer?.cancel();
    _expiryTimer?.cancel();
    try {
      _udpSocket?.close();
    } catch (_) {}
    try {
      await _server.close(force: true);
    } catch (_) {}
    _emitChange();
    await _changes.close();
  }
}

Future<DeviceSyncDiscovery> startDiscovery() async {
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      DeviceSyncUri.discoveryPort,
      reuseAddress: true,
    );
    socket.broadcastEnabled = true;
  } catch (_) {
    socket = null;
  }
  return _IoDeviceSyncDiscovery(socket);
}

class _IoDeviceSyncDiscovery implements DeviceSyncDiscovery {
  _IoDeviceSyncDiscovery(this._socket) {
    _socket?.listen(_onSocketEvent);
    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) => _prune());
  }

  final RawDatagramSocket? _socket;
  final Map<String, DiscoveredSyncDevice> _devices = {};
  final StreamController<List<DiscoveredSyncDevice>> _ctrl =
      StreamController<List<DiscoveredSyncDevice>>.broadcast();
  Timer? _pruneTimer;
  bool _disposed = false;

  @override
  List<DiscoveredSyncDevice> get currentDevices =>
      _devices.values.toList()
        ..sort((a, b) => a.deviceName.compareTo(b.deviceName));

  @override
  Stream<List<DiscoveredSyncDevice>> get devicesStream => _ctrl.stream;

  void _onSocketEvent(RawSocketEvent event) {
    if (_disposed || event != RawSocketEvent.read) return;
    final dg = _socket?.receive();
    if (dg == null) return;
    try {
      final raw = utf8.decode(dg.data, allowMalformed: true);
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic> || map['scenixSync'] != 1) return;
      final host = (map['host'] ?? dg.address.address).toString().trim();
      final port = (map['port'] as num?)?.toInt();
      if (host.isEmpty || port == null || port < 1 || port > 65535) return;
      final name = (map['device'] ?? 'SCENIX-H').toString().trim();
      final hint = (map['hint'] ?? '').toString().trim();
      final dev = DiscoveredSyncDevice(
        host: host,
        port: port,
        deviceName: name.isEmpty ? 'SCENIX-H' : name,
        codeHint: hint,
        lastSeenAt: DateTime.now(),
      );
      _devices[dev.endpoint] = dev;
      if (!_ctrl.isClosed) _ctrl.add(currentDevices);
    } catch (_) {}
  }

  void _prune() {
    if (_disposed || _devices.isEmpty) return;
    final now = DateTime.now();
    final before = _devices.length;
    _devices.removeWhere(
      (_, d) => now.difference(d.lastSeenAt) > const Duration(seconds: 6),
    );
    if (_devices.length != before && !_ctrl.isClosed) {
      _ctrl.add(currentDevices);
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pruneTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    await _ctrl.close();
  }
}

Future<String> fetchSyncPayload({
  required String host,
  required int port,
  required String code,
}) async {
  final cleanCode = DeviceSyncUri.normalizeCode(code);
  if (cleanCode.length != 6) {
    throw const DeviceSyncException('Enter a valid 6-digit sync code.');
  }

  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..badCertificateCallback = (_, _, _) => true;

  try {
    final uri = Uri(
      scheme: 'http',
      host: host.trim(),
      port: port,
      path: '/sync',
      queryParameters: {'code': cleanCode},
    );
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 8));
    final resp = await req.close().timeout(const Duration(seconds: 8));
    final bytes = <int>[];
    const maxBytes = 16 * 1024 * 1024;
    await for (final chunk in resp.timeout(const Duration(seconds: 8))) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes) {
        throw const DeviceSyncException('Sync payload exceeded 16 MB limit.');
      }
    }
    final body = utf8.decode(bytes, allowMalformed: true);
    if (resp.statusCode == HttpStatus.forbidden) {
      throw const DeviceSyncException('Incorrect 6-digit sync code.');
    }
    if (resp.statusCode == HttpStatus.tooManyRequests) {
      throw const DeviceSyncException(
        'Too many incorrect attempts. Tap Regenerate Code on the sender device.',
      );
    }
    if (resp.statusCode != HttpStatus.ok) {
      throw DeviceSyncException(
        'Sync failed (HTTP ${resp.statusCode}). Try again.',
      );
    }
    return body;
  } on DeviceSyncException {
    rethrow;
  } catch (_) {
    throw DeviceSyncException(
      'Could not connect to $host:$port. Check that both devices are on the same Wi-Fi.',
    );
  } finally {
    client.close(force: true);
  }
}
