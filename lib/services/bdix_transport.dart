import '../models/bdix_server.dart';
import 'bdix_transport_web.dart'
    if (dart.library.io) 'bdix_transport_io.dart' as platform;

/// Result of checking desktop proxy availability (relevant on Chrome Web).
class ProxyHealthResult {
  const ProxyHealthResult({
    required this.isConnected,
    this.isNativeIo = false,
    this.hasVlc = false,
    this.hasMpv = false,
    this.hasPotPlayer = false,
  });

  final bool isConnected;
  final bool isNativeIo;
  final bool hasVlc;
  final bool hasMpv;
  final bool hasPotPlayer;

  bool get hasAnyDesktopPlayer => hasVlc || hasMpv || hasPotPlayer;
}

/// Result of probing one BDIX server against the user's active ISP.
class ProbeResult {
  const ProbeResult({
    required this.url,
    required this.isAlive,
    required this.type,
    required this.pingMs,
    this.finalUrl,
    this.title,
    this.apiBaseUrl,
  });

  final String url;
  final bool isAlive;
  final BdixServerType type;
  final int pingMs;
  final String? finalUrl;
  final String? title;
  final String? apiBaseUrl;
}

/// Lightweight HTTP HEAD metadata.
class HeadResult {
  const HeadResult({
    required this.statusCode,
    this.contentType = '',
    this.contentLength = -1,
    this.acceptRanges = '',
  });

  final int statusCode;
  final String contentType;
  final int contentLength;
  final String acceptRanges;
}

/// Cross-platform HTTP transport layer.
///
/// Uses direct `dart:io` sockets on Android/Windows/macOS/Linux and transparently
/// bridges BDIX requests through `tools/bdix_proxy.dart` when running in Chrome Web.
class BdixTransport {
  BdixTransport({String proxyBaseUrl = 'http://127.0.0.1:8787'})
      : _proxyBaseUrl = _normalizeProxy(proxyBaseUrl);

  String _proxyBaseUrl;

  String get proxyBaseUrl => _proxyBaseUrl;

  set proxyBaseUrl(String value) {
    _proxyBaseUrl = _normalizeProxy(value);
  }

  static String _normalizeProxy(String url) {
    var trimmed = url.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed.isEmpty ? 'http://127.0.0.1:8787' : trimmed;
  }

  Future<ProxyHealthResult> checkProxyHealth() =>
      platform.checkProxyHealth(_proxyBaseUrl);

  Future<List<String>> fetchBdixUrlList(String sourceUrl) =>
      platform.fetchBdixUrlList(_proxyBaseUrl, sourceUrl);

  Future<List<ProbeResult>> probeBatch(
    List<String> urls, {
    int timeoutMs = 2800,
  }) =>
      platform.probeBatch(_proxyBaseUrl, urls, timeoutMs: timeoutMs);

  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) =>
      platform.getText(
        _proxyBaseUrl,
        url,
        timeoutMs: timeoutMs,
        directIfCorsSupported: directIfCorsSupported,
        maxBytes: maxBytes,
      );

  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) =>
      platform.getJson(
        _proxyBaseUrl,
        url,
        timeoutMs: timeoutMs,
        directIfCorsSupported: directIfCorsSupported,
      );

  Future<dynamic> postJson(
    String url,
    Map<String, dynamic> body, {
    int timeoutMs = 8000,
  }) =>
      platform.postJson(
        _proxyBaseUrl,
        url,
        body,
        timeoutMs: timeoutMs,
      );

  Future<HeadResult?> headInfo(String url, {int timeoutMs = 6000}) =>
      platform.headInfo(_proxyBaseUrl, url, timeoutMs: timeoutMs);

  String? resolveImageUrl(String? rawUrl) =>
      platform.resolveImageUrl(_proxyBaseUrl, rawUrl);

  String resolveStreamUrl(String rawUrl) =>
      platform.resolveStreamUrl(_proxyBaseUrl, rawUrl);

  String resolveSubtitleVttUrl(String rawUrl) =>
      platform.resolveSubtitleVttUrl(_proxyBaseUrl, rawUrl);

  Future<bool> openDesktopPlayer({
    required String url,
    required String player,
    required String title,
    String? subtitleUrl,
  }) =>
      platform.openDesktopPlayer(
        _proxyBaseUrl,
        url: url,
        player: player,
        title: title,
        subtitleUrl: subtitleUrl,
      );
}
