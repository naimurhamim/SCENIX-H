import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/bdix_server.dart';
import '../services/bdix_scanner_service.dart';
import '../services/bdix_transport.dart';
import '../services/storage_service.dart';

/// Manages BDIX server discovery, ISP reachability scanning, custom servers, and proxy health.
class ServerProvider extends ChangeNotifier {
  ServerProvider({
    required this.scanner,
    required this.storage,
    required this.transport,
  });

  final BdixScannerService scanner;
  final StorageService storage;
  final BdixTransport transport;

  List<BdixServer> _servers = const [];
  List<String> _customUrls = const [];
  ProxyHealthResult _proxyHealth =
      const ProxyHealthResult(isConnected: !kIsWeb, isNativeIo: !kIsWeb);
  DateTime? _lastScanAt;

  bool _isScanning = false;
  bool _networkHintActive = false;
  int _scannedCount = 0;
  int _totalCount = 0;
  int _aliveCount = 0;
  int _mediaCount = 0;
  String? _scanError;

  static const List<String> _quickSeed = [
    'http://new.circleftp.net',
    'http://146.196.48.10',
    'http://media.ctgfun.com',
    'https://sunplex.net',
    'http://172.16.50.7/DHAKA-FLIX-7',
    'http://172.16.50.14/DHAKA-FLIX-14',
    'http://10.99.99.99',
    'http://172.20.5.50',
    'http://172.16.50.2',
    'http://146.196.48.9',
    'http://www.ctgstream.com',
    'http://ftpbd.net',
    'http://discoveryftp.net',
    'http://dflix.discoveryftp.net',
    'http://movie.sambd.net:8096',
    'http://emby.circleftp.net:8096',
    'http://flixhub.net',
    'http://mathanosto.top',
    'http://ctgmovies.com',
    'http://nowhdtime.com.bd',
    'http://downloads.geniousnet.com',
    'https://www.citechco.net',
    'http://www.stargatebd.net',
  ];

  List<BdixServer> get servers => _servers;
  List<String> get customUrls => _customUrls;
  ProxyHealthResult get proxyHealth => _proxyHealth;
  DateTime? get lastScanAt => _lastScanAt;

  bool get isScanning => _isScanning;
  bool get networkHintActive => _networkHintActive;
  int get scannedCount => _scannedCount;
  int get totalCount => _totalCount;
  int get aliveCount => _aliveCount;
  int get mediaCount => _mediaCount;
  double get scanProgress => _totalCount == 0 ? 0 : _scannedCount / _totalCount;
  String? get scanError => _scanError;

  List<BdixServer> get aliveServers =>
      _servers.where((s) => s.isAlive).toList()
        ..sort((a, b) => a.pingMs.compareTo(b.pingMs));

  List<BdixServer> get activeMediaServers => _servers
      .where((s) => s.isAlive && s.type.isMediaServer)
      .toList()
    ..sort((a, b) => a.pingMs.compareTo(b.pingMs));

  List<BdixServer> get enabledCatalogServers => _servers
      .where((s) => s.isAlive && s.isEnabled && s.type.isStreamCatalogSupported)
      .toList()
    ..sort((a, b) => a.pingMs.compareTo(b.pingMs));

  Future<void> init() async {
    _servers = await storage.loadServers();
    _customUrls = await storage.loadCustomUrls();
    _lastScanAt = await storage.loadLastScanAt();
    _recomputeCounters();
    await refreshProxyHealth();
    notifyListeners();
  }

  Future<ProxyHealthResult> refreshProxyHealth() async {
    _proxyHealth = await transport.checkProxyHealth();
    notifyListeners();
    return _proxyHealth;
  }

  /// Fast initial probe of high-yield BDIX media servers on first launch.
  Future<bool> quickDiscoverIfEmpty({int timeoutMs = 2800}) async {
    if (_servers.isNotEmpty || _isScanning) return false;
    return quickRescan(timeoutMs: timeoutMs);
  }

  /// Re-probes high-yield + custom BDIX seeds cleanly (used on ISP switch or fresh discovery).
  Future<bool> quickRescan({int timeoutMs = 2800}) async {
    if (_isScanning) return false;
    _networkHintActive = false;
    await refreshProxyHealth();
    if (kIsWeb && !_proxyHealth.isConnected) return false;
    await scanner.ensureSeedMetadataLoaded();

    await _runScanList(
      [..._customUrls, ..._quickSeed],
      timeoutMs: timeoutMs,
      batchSize: 24,
    );
    return enabledCatalogServers.isNotEmpty;
  }

  /// Pings up to 3 fastest cached BDIX media servers on startup to detect Wi-Fi / ISP changes.
  Future<void> verifyCachedNetworkReachability({int timeoutMs = 1800}) async {
    if (_isScanning) return;
    final sample = enabledCatalogServers.take(3).map((s) => s.baseUrl).toList();
    if (sample.isEmpty) return;

    try {
      final results = await transport.probeBatch(sample, timeoutMs: timeoutMs);
      final anyReachable = results.any((r) => r.isAlive);
      if (!anyReachable) {
        _networkHintActive = true;
        notifyListeners();
      } else if (_networkHintActive) {
        _networkHintActive = false;
        notifyListeners();
      }
    } catch (_) {}
  }

  void dismissNetworkHint() {
    if (!_networkHintActive) return;
    _networkHintActive = false;
    notifyListeners();
  }

  /// Scans all servers from the BDIX list URL + custom servers.
  Future<void> runFullIspScan({
    required String sourceUrl,
    int timeoutMs = 2800,
  }) async {
    if (_isScanning) return;
    _scanError = null;
    await refreshProxyHealth();
    if (kIsWeb && !_proxyHealth.isConnected) {
      _scanError =
          'Local BDIX Proxy is offline. Start "dart run tools/bdix_proxy.dart" first.';
      notifyListeners();
      return;
    }

    _isScanning = true;
    _scannedCount = 0;
    _totalCount = 0;
    _aliveCount = 0;
    _mediaCount = 0;
    notifyListeners();

    try {
      final urls = await scanner.loadCandidateUrls(
        sourceUrl: sourceUrl,
        customUrls: _customUrls,
      );
      if (urls.isEmpty) {
        _scanError = 'Could not load BDIX server list.';
        _isScanning = false;
        notifyListeners();
        return;
      }
      await _runScanList(urls, timeoutMs: timeoutMs, batchSize: 40);
    } catch (e) {
      _scanError = e.toString();
      _isScanning = false;
      notifyListeners();
    }
  }

  Future<void> _runScanList(
    List<String> urls, {
    required int timeoutMs,
    required int batchSize,
  }) async {
    _isScanning = true;
    _networkHintActive = false;
    _scannedCount = 0;
    _totalCount = urls.length;
    _aliveCount = 0;
    _mediaCount = 0;
    _scanError = null;
    notifyListeners();

    final prevEnabled = {for (final s in _servers) s.baseUrl: s.isEnabled};
    final byUrl = <String, BdixServer>{for (final s in _servers) s.baseUrl: s};

    try {
      await for (final progress in scanner.scanServers(
        urls,
        timeoutMs: timeoutMs,
        batchSize: batchSize,
        customUrlSet: _customUrls.toSet(),
        previousEnabledMap: prevEnabled,
      )) {
        for (final srv in progress.latestBatch) {
          byUrl[srv.baseUrl] = srv;
        }
        _servers = byUrl.values.toList()..sort(_sortServers);
        _scannedCount = progress.scannedCount;
        _totalCount = progress.totalCount;
        _recomputeCounters();
        notifyListeners();
      }

      _lastScanAt = DateTime.now();
      await storage.saveServers(_servers);
      await storage.saveLastScanAt(_lastScanAt!);
    } finally {
      _isScanning = false;
      notifyListeners();
    }
  }

  /// Adds and probes a user-supplied BDIX server URL, auto-expanding partner
  /// server links if the added URL turns out to be a portal hub page.
  Future<BdixServer> addCustomServer(String rawUrl, {int timeoutMs = 3500}) async {
    final probed = await scanner.probeSingleCustomServer(
      rawUrl,
      timeoutMs: timeoutMs,
    );
    if (!_customUrls.contains(probed.baseUrl)) {
      _customUrls = [probed.baseUrl, ..._customUrls];
      await storage.saveCustomUrls(_customUrls);
    }
    final next = _servers.where((s) => s.baseUrl != probed.baseUrl).toList();
    next.insert(0, probed);
    next.sort(_sortServers);
    _servers = next;
    _recomputeCounters();
    await storage.saveServers(_servers);
    notifyListeners();

    if (probed.isAlive && probed.type == BdixServerType.mediaPortal) {
      unawaited(_expandPortalPartners(probed.baseUrl, timeoutMs: timeoutMs));
    }
    return probed;
  }

  Future<void> _expandPortalPartners(
    String portalUrl, {
    required int timeoutMs,
  }) async {
    if (_isScanning) return;
    final partners = await scanner.extractPortalPartnerUrls(portalUrl);
    final known = _servers.map((s) => s.baseUrl).toSet();
    final newOnes = partners.where((u) => !known.contains(u)).toList();
    if (newOnes.isEmpty || _isScanning) return;
    await _runScanList(newOnes, timeoutMs: timeoutMs, batchSize: 6);
  }

  Future<void> toggleServerEnabled(String serverId, bool enabled) async {
    _servers = _servers
        .map((s) => s.id == serverId ? s.copyWith(isEnabled: enabled) : s)
        .toList();
    await storage.saveServers(_servers);
    notifyListeners();
  }

  Future<void> updateServerCounts(Map<String, int> counts) async {
    var changed = false;
    _servers = _servers.map((s) {
      final count = counts[s.id];
      if (count != null && count != s.catalogCount) {
        changed = true;
        return s.copyWith(catalogCount: count);
      }
      return s;
    }).toList();
    if (changed) {
      await storage.saveServers(_servers);
      notifyListeners();
    }
  }

  Future<void> clearCachedServers() async {
    _servers = const [];
    _lastScanAt = null;
    _networkHintActive = false;
    _recomputeCounters();
    await storage.saveServers(const []);
    notifyListeners();
  }

  void _recomputeCounters() {
    _aliveCount = _servers.where((s) => s.isAlive).length;
    _mediaCount = _servers.where((s) => s.isAlive && s.type.isMediaServer).length;
  }

  int _sortServers(BdixServer a, BdixServer b) {
    if (a.isAlive != b.isAlive) return a.isAlive ? -1 : 1;
    final aSup = a.type.isStreamCatalogSupported ? 0 : (a.type.isMediaServer ? 1 : 2);
    final bSup = b.type.isStreamCatalogSupported ? 0 : (b.type.isMediaServer ? 1 : 2);
    if (aSup != bSup) return aSup.compareTo(bSup);
    return a.pingMs.compareTo(b.pingMs);
  }
}
