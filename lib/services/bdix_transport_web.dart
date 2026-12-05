import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/bdix_server.dart';
import 'bdix_transport.dart';

Future<ProxyHealthResult> checkProxyHealth(String proxyBaseUrl) async {
  try {
    final resp = await http
        .get(Uri.parse('$proxyBaseUrl/health'))
        .timeout(const Duration(seconds: 3));
    if (resp.statusCode != 200) {
      return const ProxyHealthResult(isConnected: false);
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final players = data['players'] as Map<String, dynamic>? ?? const {};
    return ProxyHealthResult(
      isConnected: data['ok'] == true,
      isNativeIo: false,
      hasVlc: players['vlc'] == true,
      hasMpv: players['mpv'] == true,
      hasPotPlayer: players['potplayer'] == true,
    );
  } catch (_) {
    return const ProxyHealthResult(isConnected: false);
  }
}

Future<List<String>> fetchBdixUrlList(
  String proxyBaseUrl,
  String sourceUrl,
) async {
  try {
    final uri = Uri.parse('$proxyBaseUrl/api/bdix-list').replace(
      queryParameters: {'url': sourceUrl},
    );
    final resp = await http.get(uri).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return const [];
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return (data['urls'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
  } catch (_) {
    return const [];
  }
}

Future<List<ProbeResult>> probeBatch(
  String proxyBaseUrl,
  List<String> urls, {
  int timeoutMs = 2800,
}) async {
  try {
    final resp = await http
        .post(
          Uri.parse('$proxyBaseUrl/api/probe-batch'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'urls': urls,
            'timeoutMs': timeoutMs,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) return const [];
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = data['results'] as List<dynamic>? ?? [];
    return items.whereType<Map<String, dynamic>>().map((item) {
      final typeName = (item['type'] ?? 'unknown').toString();
      final parsedType = BdixServerType.values.firstWhere(
        (e) => e.name == typeName,
        orElse: () => BdixServerType.unknown,
      );
      return ProbeResult(
        url: (item['url'] ?? '').toString(),
        isAlive: item['alive'] == true,
        type: parsedType,
        pingMs: (item['pingMs'] as num?)?.toInt() ?? 9999,
        finalUrl: item['finalUrl']?.toString(),
        title: item['title']?.toString(),
        apiBaseUrl: item['apiBaseUrl']?.toString(),
      );
    }).toList();
  } catch (_) {
    return const [];
  }
}

Future<String?> getText(
  String proxyBaseUrl,
  String url, {
  int timeoutMs = 10000,
  bool directIfCorsSupported = false,
  int maxBytes = 1024 * 1024,
}) async {
  try {
    final targetUri = directIfCorsSupported
        ? Uri.parse(url)
        : Uri.parse('$proxyBaseUrl/api/fetch').replace(
            queryParameters: {'url': url},
          );
    final resp =
        await http.get(targetUri).timeout(Duration(milliseconds: timeoutMs));
    if (resp.statusCode >= 400) return null;
    if (maxBytes > 0 && resp.bodyBytes.length > maxBytes) {
      if (maxBytes >= 8 * 1024 * 1024) return null;
      return utf8.decode(
        resp.bodyBytes.sublist(0, maxBytes),
        allowMalformed: true,
      );
    }
    return utf8.decode(resp.bodyBytes, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

Future<dynamic> getJson(
  String proxyBaseUrl,
  String url, {
  int timeoutMs = 10000,
  bool directIfCorsSupported = false,
}) async {
  final text = await getText(
    proxyBaseUrl,
    url,
    timeoutMs: timeoutMs,
    directIfCorsSupported: directIfCorsSupported,
  );
  if (text == null || text.isEmpty) return null;
  try {
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

Future<dynamic> postJson(
  String proxyBaseUrl,
  String url,
  Map<String, dynamic> body, {
  int timeoutMs = 8000,
}) async {
  try {
    final resp = await http
        .post(
          Uri.parse(url),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(Duration(milliseconds: timeoutMs));
    if (resp.statusCode >= 400 || resp.body.isEmpty) return null;
    return jsonDecode(resp.body);
  } catch (_) {
    return null;
  }
}

Future<HeadResult?> headInfo(
  String proxyBaseUrl,
  String url, {
  int timeoutMs = 6000,
}) async {
  try {
    final uri = Uri.parse('$proxyBaseUrl/api/head').replace(
      queryParameters: {'url': url},
    );
    final resp =
        await http.get(uri).timeout(Duration(milliseconds: timeoutMs));
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return HeadResult(
      statusCode: (data['statusCode'] as num?)?.toInt() ?? 200,
      contentType: (data['contentType'] ?? '').toString(),
      contentLength: (data['contentLength'] as num?)?.toInt() ?? -1,
      acceptRanges: (data['acceptRanges'] ?? '').toString(),
    );
  } catch (_) {
    return null;
  }
}

String? resolveImageUrl(String proxyBaseUrl, String? rawUrl) {
  if (rawUrl == null || rawUrl.isEmpty) return null;
  if (rawUrl.startsWith(proxyBaseUrl)) return rawUrl;
  // CORS-friendly HTTPS public image CDNs can load directly
  if (rawUrl.startsWith('https://image.tmdb.org/') ||
      rawUrl.startsWith('https://cdn.myanimelist.net/')) {
    return rawUrl;
  }
  return Uri.parse('$proxyBaseUrl/api/proxy')
      .replace(queryParameters: {'url': rawUrl})
      .toString();
}

String resolveStreamUrl(String proxyBaseUrl, String rawUrl) {
  if (rawUrl.isEmpty) return rawUrl;
  return Uri.parse('$proxyBaseUrl/api/stream')
      .replace(queryParameters: {'url': rawUrl})
      .toString();
}

String resolveSubtitleVttUrl(String proxyBaseUrl, String rawUrl) {
  if (rawUrl.isEmpty) return rawUrl;
  return Uri.parse('$proxyBaseUrl/api/subtitle-vtt')
      .replace(queryParameters: {'url': rawUrl})
      .toString();
}

Future<bool> openDesktopPlayer(
  String proxyBaseUrl, {
  required String url,
  required String player,
  required String title,
  String? subtitleUrl,
}) async {
  try {
    final resp = await http
        .post(
          Uri.parse('$proxyBaseUrl/api/open-player'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'url': url,
            'player': player,
            'title': title,
            'subtitleUrl': subtitleUrl,
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (resp.statusCode != 200) return false;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return data['ok'] == true;
  } catch (_) {
    return false;
  }
}
