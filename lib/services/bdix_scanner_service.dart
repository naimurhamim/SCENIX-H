import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../models/bdix_server.dart';
import 'bdix_transport.dart';

/// Live progress snapshot emitted during an ISP-wide BDIX server scan.
class ScanProgress {
  const ScanProgress({
    required this.scannedCount,
    required this.totalCount,
    required this.aliveCount,
    required this.mediaCount,
    required this.latestBatch,
  });

  final int scannedCount;
  final int totalCount;
  final int aliveCount;
  final int mediaCount;
  final List<BdixServer> latestBatch;

  double get fraction => totalCount == 0 ? 0 : scannedCount / totalCount;
}

/// Discovers, probes, and classifies BDIX servers reachable from the user's current ISP.
class BdixScannerService {
  BdixScannerService({required this.transport});

  final BdixTransport transport;

  static const String defaultSourceUrl =
      'https://sites.google.com/view/bdixftpserverlist/media-ftp-servers';
  static const String defaultLiveTvSourceUrl =
      'https://sites.google.com/view/bdixftpserverlist/live-tv-servers';

  Map<String, String> _curatedNames = const {};
  Set<String> _curatedTvUrls = const {};

  Map<String, String> get curatedNames => _curatedNames;
  Set<String> get curatedTvUrls => _curatedTvUrls;

  Future<List<String>> _loadSeedAsset() async {
    try {
      final seedJson =
          await rootBundle.loadString('assets/data/bdix_servers_seed.json');
      final decoded = jsonDecode(seedJson) as Map<String, dynamic>;
      final rawNames = decoded['names'] as Map<String, dynamic>? ?? const {};
      _curatedNames = rawNames.map(
        (k, v) => MapEntry(k.toString(), v.toString()),
      );
      _curatedTvUrls = (decoded['tvUrls'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      return (decoded['urls'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Ensures curated ISP friendly server names are loaded for quick discovery too.
  Future<void> ensureSeedMetadataLoaded() async {
    if (_curatedNames.isEmpty) {
      await _loadSeedAsset();
    }
  }

  /// Loads candidate server URLs from the live Google Sites directory,
  /// falling back to the bundled offline seed JSON if unreachable.
  Future<List<String>> loadCandidateUrls({
    String sourceUrl = defaultSourceUrl,
    List<String> customUrls = const [],
  }) async {
    final merged = <String>[];
    final seen = <String>{};

    void addUrl(String raw) {
      var u = raw.trim();
      while (u.endsWith('/')) {
        u = u.substring(0, u.length - 1);
      }
      if (u.isEmpty) return;
      if (!u.startsWith('http://') && !u.startsWith('https://')) {
        u = 'http://$u';
      }
      if (seen.add(u)) merged.add(u);
    }

    for (final c in customUrls) {
      addUrl(c);
    }

    // Prioritize known high-yield BDIX hosts + Live TV panels first
    const prioritySeed = [
      'http://new.circleftp.net',
      'http://146.196.48.10',
      'http://media.ctgfun.com',
      'https://sunplex.net',
      'http://172.16.50.7/DHAKA-FLIX-7',
      'http://172.16.50.14/DHAKA-FLIX-14',
      'http://172.16.50.12/DHAKA-FLIX-12',
      'http://172.16.50.9/DHAKA-FLIX-9',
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
    ];
    for (final p in prioritySeed) {
      addUrl(p);
    }

    final seedUrls = await _loadSeedAsset();
    for (final u in seedUrls) {
      addUrl(u);
    }

    final fetchTargets = <String>[
      sourceUrl,
      if (sourceUrl != defaultLiveTvSourceUrl) defaultLiveTvSourceUrl,
    ];
    final fetchedLists = await Future.wait(
      fetchTargets.map((u) => transport.fetchBdixUrlList(u)),
    );
    for (final list in fetchedLists) {
      for (final u in list) {
        addUrl(u);
      }
    }

    return merged;
  }

  /// Scans [urls] in concurrent chunks and streams progressive results.
  Stream<ScanProgress> scanServers(
    List<String> urls, {
    int timeoutMs = 2800,
    int batchSize = 40,
    Set<String> customUrlSet = const {},
    Map<String, bool> previousEnabledMap = const {},
  }) async* {
    final total = urls.length;
    var scanned = 0;
    var aliveCount = 0;
    var mediaCount = 0;
    final now = DateTime.now();

    for (var i = 0; i < total; i += batchSize) {
      final end = (i + batchSize < total) ? i + batchSize : total;
      final slice = urls.sublist(i, end);
      final probes = await transport.probeBatch(slice, timeoutMs: timeoutMs);

      final batchServers = <BdixServer>[];
      for (final p in probes) {
        if (p.isAlive) aliveCount++;
        if (p.isAlive && p.type.isMediaServer) mediaCount++;

        final uri = Uri.tryParse(p.url);
        final fallbackName = uri?.host.isNotEmpty == true ? uri!.host : p.url;
        final rawTitle = (p.title ?? '').trim();
        final friendlyName = _friendlyServerName(
          url: p.url,
          rawTitle: rawTitle,
          fallbackHost: fallbackName,
          type: p.type,
        );

        batchServers.add(
          BdixServer(
            id: p.url,
            name: friendlyName,
            baseUrl: p.url,
            finalUrl: p.finalUrl,
            apiBaseUrl: p.apiBaseUrl,
            type: p.type,
            isAlive: p.isAlive,
            pingMs: p.pingMs,
            isEnabled: previousEnabledMap[p.url] ?? true,
            isCustom: customUrlSet.contains(p.url),
            lastCheckedAt: now,
          ),
        );
      }

      scanned += slice.length;
      yield ScanProgress(
        scannedCount: scanned,
        totalCount: total,
        aliveCount: aliveCount,
        mediaCount: mediaCount,
        latestBatch: batchServers,
      );
    }
  }

  /// Probing helper for adding a single custom BDIX server URL.
  Future<BdixServer> probeSingleCustomServer(
    String rawUrl, {
    int timeoutMs = 3500,
  }) async {
    var normalized = rawUrl.trim();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    if (!normalized.startsWith('http://') && !normalized.startsWith('https://')) {
      normalized = 'http://$normalized';
    }
    final probes = await transport.probeBatch([normalized], timeoutMs: timeoutMs);
    if (probes.isEmpty) {
      final uri = Uri.tryParse(normalized);
      return BdixServer(
        id: normalized,
        name: uri?.host ?? normalized,
        baseUrl: normalized,
        type: BdixServerType.offline,
        isAlive: false,
        pingMs: 9999,
        isCustom: true,
        lastCheckedAt: DateTime.now(),
      );
    }
    final p = probes.first;
    final uri = Uri.tryParse(p.url);
    return BdixServer(
      id: p.url,
      name: _friendlyServerName(
        url: p.url,
        rawTitle: p.title ?? '',
        fallbackHost: uri?.host ?? p.url,
        type: p.type,
      ),
      baseUrl: p.url,
      finalUrl: p.finalUrl,
      apiBaseUrl: p.apiBaseUrl,
      type: p.type,
      isAlive: p.isAlive,
      pingMs: p.pingMs,
      isCustom: true,
      lastCheckedAt: DateTime.now(),
    );
  }

  /// Scans a BDIX media portal page (e.g. DhakaFlix portal or partner hub)
  /// to auto-discover linked internal BDIX server roots.
  Future<List<String>> extractPortalPartnerUrls(String portalUrl) async {
    final html = await transport.getText(portalUrl, timeoutMs: 4500);
    if (html == null || html.isEmpty) return const [];
    final base = Uri.tryParse(portalUrl);
    final hrefRegex = RegExp(
      r'''href\s*=\s*["'](https?://[^"'\s>]+)["']''',
      caseSensitive: false,
    );
    final out = <String>[];
    final seen = <String>{};
    for (final m in hrefRegex.allMatches(html)) {
      var candidate = m.group(1)!.trim();
      while (candidate.endsWith('/')) {
        candidate = candidate.substring(0, candidate.length - 1);
      }
      final uri = Uri.tryParse(candidate);
      if (uri == null || uri.host.isEmpty) continue;
      if (base != null && uri.host == base.host && uri.path.isEmpty) continue;
      final lower = candidate.toLowerCase();
      if (lower.contains('facebook.com') ||
          lower.contains('youtube.com') ||
          lower.contains('google.com') ||
          lower.contains('fonts.') ||
          lower.endsWith('.css') ||
          lower.endsWith('.js')) {
        continue;
      }
      if (seen.add(candidate)) {
        out.add(candidate);
        if (out.length >= 6) break;
      }
    }
    return out;
  }

  String _friendlyServerName({
    required String url,
    required String rawTitle,
    required String fallbackHost,
    required BdixServerType type,
  }) {
    final curated = _curatedNames[url];
    final generic = rawTitle.isEmpty ||
        rawTitle.toLowerCase() == 'index of /' ||
        rawTitle.toLowerCase() == 'loading...' ||
        rawTitle.toLowerCase() == 'server' ||
        rawTitle.toLowerCase().contains('h5ai');
    if (curated != null && curated.isNotEmpty && generic) {
      return curated;
    }
    if (generic) {
      if (type == BdixServerType.openDirectory || type == BdixServerType.h5aiIndex) {
        return '$fallbackHost (FTP Index)';
      }
      if (type == BdixServerType.liveTvPanel) {
        return curated ?? '$fallbackHost (Live TV)';
      }
      return fallbackHost;
    }
    final cleaned = rawTitle.split('|').first.split('—').first.trim();
    if (cleaned.length > 36) {
      return '${cleaned.substring(0, 34).trim()}…';
    }
    return cleaned.isEmpty ? (curated ?? fallbackHost) : cleaned;
  }
}
