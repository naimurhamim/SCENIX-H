import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/bdix_server.dart';
import 'bdix_transport.dart';

final HttpClient _ioClient = HttpClient()
  ..connectionTimeout = const Duration(seconds: 6)
  ..badCertificateCallback = (_, _, _) => true;

final RegExp _socialIgnore = RegExp(
  r'google\.com|gstatic\.com|sites\.google|facebook\.com|youtube\.com|twitter\.com|x\.com|t\.me|instagram\.com|linkedin\.com|w3\.org|schema\.org|cutercounter|freevisitorcounters|safevalues|crichd\.',
  caseSensitive: false,
);

final RegExp _ispPromoRegex = RegExp(
  r'broadband|internet service provider|fiber internet|packages|mbps|btrc|bill pay|coverage area|ftth|dedicated internet',
  caseSensitive: false,
);

final RegExp _mediaHintRegex = RegExp(
  r'index of|movies|tv series|anime|emby|jellyfin|circleftp|dflix|ftpbd|sunplex|watch movies|cinema|series|hollywood|bollywood|dual audio|watch online|ftp server|download center|flix|web series',
  caseSensitive: false,
);

const Map<String, String> _dhakaFlixRoots = {
  '172.16.50.7': '/DHAKA-FLIX-7/',
  '172.16.50.14': '/DHAKA-FLIX-14/',
  '172.16.50.12': '/DHAKA-FLIX-12/',
  '172.16.50.9': '/DHAKA-FLIX-9/',
};

const Set<String> _knownLiveTvHosts = {
  '10.99.99.99',
  '172.20.5.50',
  '172.16.50.2',
  '172.17.50.112',
  '172.16.29.250',
};

Future<String?> _probeLiveTvPanelEndpoint(String finalUrl, Uri origUri) async {
  final parsedFinal = Uri.tryParse(finalUrl) ?? origUri;
  final origin =
      '${parsedFinal.scheme}://${parsedFinal.host}${parsedFinal.hasPort ? ':${parsedFinal.port}' : ''}';

  bool looksLikeChannelList(dynamic body) {
    final List<dynamic> list;
    if (body is List) {
      list = body;
    } else if (body is Map && body['channels'] is List) {
      list = body['channels'] as List;
    } else if (body is Map && body['data'] is List) {
      list = body['data'] as List;
    } else {
      return false;
    }
    return list.isNotEmpty &&
        list.first is Map &&
        ((list.first as Map).containsKey('url') ||
            (list.first as Map).containsKey('stream'));
  }

  for (final path in const ['/api/channels', '/channels.json', '/api/tv/channels']) {
    final endpoint = '$origin$path';
    final body = await getJson('', endpoint, timeoutMs: 1400);
    if (looksLikeChannelList(body)) {
      return endpoint;
    }
  }

  for (final path in const ['/playlist.m3u', '/playlist.m3u8', '/channels.m3u']) {
    final endpoint = '$origin$path';
    final text = await getText(
      '',
      endpoint,
      timeoutMs: 1400,
      maxBytes: 131072,
    );
    if (text != null &&
        (text.contains('#EXTM3U') || text.contains('#EXTINF:'))) {
      return endpoint;
    }
  }

  return null;
}

Future<String?> _probeH5aiEndpoint(String finalUrl, Uri origUri) async {
  final parsedFinal = Uri.tryParse(finalUrl) ?? origUri;
  final baseOrigin =
      '${parsedFinal.scheme}://${parsedFinal.host}${parsedFinal.hasPort ? ':${parsedFinal.port}' : ''}';
  final candidates = <String>{};

  var finalPath = parsedFinal.path.isEmpty ? '/' : parsedFinal.path;
  if (!finalPath.endsWith('/')) finalPath = '$finalPath/';
  candidates.add(finalPath);

  final knownRoot =
      _dhakaFlixRoots[parsedFinal.host] ?? _dhakaFlixRoots[origUri.host];
  if (knownRoot != null) {
    candidates.add(knownRoot);
  }

  for (final href in candidates) {
    final endpoint = '$baseOrigin$href';
    final resp = await postJson(
      '',
      endpoint,
      {
        'action': 'get',
        'items': {'href': href, 'what': 1},
      },
      timeoutMs: 1800,
    );
    if (resp is Map<String, dynamic> && resp['items'] is List) {
      return endpoint;
    }
  }
  return null;
}

Future<ProxyHealthResult> checkProxyHealth(String proxyBaseUrl) async {
  final players = _detectWindowsPlayers();
  return ProxyHealthResult(
    isConnected: true,
    isNativeIo: true,
    hasVlc: players['vlc'] != null,
    hasMpv: players['mpv'] != null,
    hasPotPlayer: players['potplayer'] != null,
  );
}

Map<String, String?> _detectWindowsPlayers() {
  if (!Platform.isWindows) return const {};

  String? findFirst(List<String> candidates) {
    for (final p in candidates) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  final pf = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
  final pf86 =
      Platform.environment['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';
  final localApp = Platform.environment['LOCALAPPDATA'] ?? '';

  return {
    'vlc': findFirst([
      '$pf\\VideoLAN\\VLC\\vlc.exe',
      '$pf86\\VideoLAN\\VLC\\vlc.exe',
    ]),
    'mpv': findFirst([
      '$pf\\mpv\\mpv.exe',
      '$localApp\\Programs\\mpv\\mpv.exe',
      r'C:\mpv\mpv.exe',
    ]),
    'potplayer': findFirst([
      '$pf\\DAUM\\PotPlayer\\PotPlayerMini64.exe',
      '$pf86\\DAUM\\PotPlayer\\PotPlayerMini.exe',
    ]),
  };
}

Future<List<String>> fetchBdixUrlList(
  String proxyBaseUrl,
  String sourceUrl,
) async {
  final body = await getText(proxyBaseUrl, sourceUrl, timeoutMs: 12000);
  if (body == null || body.isEmpty) return const [];

  final anchorRegex = RegExp(r'<a[^>]+href="([^"]+)"[^>]*>', caseSensitive: false);
  final qParamRegex = RegExp(r'[?&]q=([^&]+)');
  final seen = <String>{};
  final urls = <String>[];

  for (final match in anchorRegex.allMatches(body)) {
    var href = match.group(1) ?? '';
    final qMatch = qParamRegex.firstMatch(href);
    if (qMatch != null) {
      href = Uri.decodeComponent(qMatch.group(1) ?? href);
    }
    href = href.replaceAll('&amp;', '&').trim();
    while (href.endsWith('/')) {
      href = href.substring(0, href.length - 1);
    }
    if (!href.startsWith('http://') && !href.startsWith('https://')) continue;
    if (_socialIgnore.hasMatch(href)) continue;
    if (seen.add(href)) urls.add(href);
  }
  return urls;
}

Future<List<ProbeResult>> probeBatch(
  String proxyBaseUrl,
  List<String> urls, {
  int timeoutMs = 2800,
}) async {
  final results = List<ProbeResult?>.filled(urls.length, null);
  var nextIndex = 0;
  const concurrency = 28;

  Future<void> worker() async {
    while (true) {
      final idx = nextIndex++;
      if (idx >= urls.length) break;
      results[idx] = await _probeSingleIo(urls[idx], timeoutMs);
    }
  }

  await Future.wait(
    List.generate(urls.length < concurrency ? urls.length : concurrency, (_) => worker()),
  );
  return results.whereType<ProbeResult>().toList();
}

Future<ProbeResult> _probeSingleIo(String rawUrl, int timeoutMs) async {
  final uri = Uri.tryParse(rawUrl);
  if (uri == null) {
    return ProbeResult(
      url: rawUrl,
      isAlive: false,
      type: BdixServerType.offline,
      pingMs: 9999,
    );
  }

  final sw = Stopwatch()..start();
  try {
    final request =
        await _ioClient.getUrl(uri).timeout(Duration(milliseconds: timeoutMs));
    request.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    request.followRedirects = true;
    request.maxRedirects = 4;

    final response =
        await request.close().timeout(Duration(milliseconds: timeoutMs));
    final ms = sw.elapsedMilliseconds;
    if (response.statusCode >= 400) {
      await response.drain<void>();
      return ProbeResult(
        url: rawUrl,
        isAlive: false,
        type: BdixServerType.offline,
        pingMs: ms,
      );
    }

    final bytes = <int>[];
    await for (final chunk in response.timeout(Duration(milliseconds: timeoutMs))) {
      bytes.addAll(chunk);
      if (bytes.length >= 20480 || sw.elapsedMilliseconds >= timeoutMs) break;
    }

    final body = utf8.decode(bytes, allowMalformed: true);
    final lower = body.toLowerCase();
    final finalUrl = response.redirects.isNotEmpty
        ? response.redirects.last.location.toString()
        : rawUrl;
    final titleMatch = RegExp(
      r'<title[^>]*>(.*?)</title>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(body);
    final title = titleMatch != null
        ? titleMatch.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim()
        : '';

    var type = BdixServerType.unknown;
    String? apiBaseUrl;

    if (lower.contains('index of') ||
        lower.contains('parent directory') ||
        lower.contains('_h5ai') ||
        lower.contains('<pre><a href=') ||
        _dhakaFlixRoots.containsKey(uri.host)) {
      final h5aiEndpoint = await _probeH5aiEndpoint(finalUrl, uri);
      if (h5aiEndpoint != null) {
        type = BdixServerType.h5aiIndex;
        apiBaseUrl = h5aiEndpoint;
      } else {
        type = BdixServerType.openDirectory;
      }
    } else if (rawUrl.contains(':8096') ||
        lower.contains('emby') ||
        lower.contains('jellyfin') ||
        finalUrl.contains('/web/index.html')) {
      type = BdixServerType.embyJellyfin;
      final embyRoot =
          '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
      final info = await getText('', '$embyRoot/System/Info/Public', timeoutMs: 1800);
      if (info != null && info.contains('ServerName')) {
        apiBaseUrl = embyRoot;
      }
    } else if (rawUrl.contains('circleftp') || lower.contains('circleftp')) {
      final candidateApi = 'http://${uri.host}:5000/api';
      final catCheck =
          await getText('', '$candidateApi/categories', timeoutMs: 2200);
      if (catCheck != null && catCheck.trimLeft().startsWith('[')) {
        type = BdixServerType.circleFtp;
        apiBaseUrl = candidateApi;
      } else {
        type = BdixServerType.mediaPortal;
      }
    } else if (lower.contains('wp-content') ||
        lower.contains('dooplay') ||
        rawUrl.contains('sunplex')) {
      final wpRoot = Uri.parse(finalUrl);
      final wpBase =
          '${wpRoot.scheme}://${wpRoot.host}${wpRoot.hasPort ? ':${wpRoot.port}' : ''}';
      final typesCheck =
          await getText('', '$wpBase/wp-json/wp/v2/types', timeoutMs: 2000);
      if (typesCheck != null &&
          (typesCheck.contains('"movies"') || typesCheck.contains('"tvshows"'))) {
        type = BdixServerType.wordPressDooPlay;
        apiBaseUrl = '$wpBase/wp-json/wp/v2';
      } else {
        type = _ispPromoRegex.hasMatch(lower) && !_mediaHintRegex.hasMatch(lower)
            ? BdixServerType.ispHomepage
            : BdixServerType.mediaPortal;
      }
    } else if (_knownLiveTvHosts.contains(uri.host) ||
        lower.contains('api/channels') ||
        lower.contains('flussonic') ||
        rawUrl.toLowerCase().contains('tv') ||
        lower.contains('live tv')) {
      final tvEndpoint = await _probeLiveTvPanelEndpoint(finalUrl, uri);
      if (tvEndpoint != null) {
        type = BdixServerType.liveTvPanel;
        apiBaseUrl = tvEndpoint;
      } else if (_mediaHintRegex.hasMatch(lower) || _mediaHintRegex.hasMatch(title)) {
        type = BdixServerType.mediaPortal;
      }
    } else if (_mediaHintRegex.hasMatch(lower) || _mediaHintRegex.hasMatch(title)) {
      final isIspPromo = _ispPromoRegex.hasMatch(lower) &&
          !RegExp(
            r'index of|movies|tv series|anime|emby|jellyfin|watch movies|cinema|flix|ftp server|download center',
            caseSensitive: false,
          ).hasMatch(lower);
      type = isIspPromo ? BdixServerType.ispHomepage : BdixServerType.mediaPortal;
    } else {
      type = _ispPromoRegex.hasMatch(lower)
          ? BdixServerType.ispHomepage
          : BdixServerType.unknown;
    }

    return ProbeResult(
      url: rawUrl,
      isAlive: true,
      type: type,
      pingMs: ms,
      finalUrl: finalUrl,
      title: title,
      apiBaseUrl: apiBaseUrl,
    );
  } catch (_) {
    return ProbeResult(
      url: rawUrl,
      isAlive: false,
      type: BdixServerType.offline,
      pingMs: 9999,
    );
  }
}

Future<String?> getText(
  String proxyBaseUrl,
  String url, {
  int timeoutMs = 10000,
  bool directIfCorsSupported = false,
  int maxBytes = 1024 * 1024,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;
  final sw = Stopwatch()..start();
  try {
    final req =
        await _ioClient.getUrl(uri).timeout(Duration(milliseconds: timeoutMs));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    req.followRedirects = true;
    req.maxRedirects = 5;
    final resp = await req.close().timeout(Duration(milliseconds: timeoutMs));
    if (resp.statusCode >= 400) {
      await resp.drain<void>();
      return null;
    }
    if (resp.contentLength > maxBytes && maxBytes > 0) {
      await resp.drain<void>();
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in resp.timeout(Duration(milliseconds: timeoutMs))) {
      bytes.addAll(chunk);
      if (bytes.length > maxBytes && maxBytes >= 8 * 1024 * 1024) {
        return null;
      }
      if (bytes.length >= maxBytes || sw.elapsedMilliseconds >= timeoutMs) {
        break;
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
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
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;
  final sw = Stopwatch()..start();
  try {
    final req =
        await _ioClient.postUrl(uri).timeout(Duration(milliseconds: timeoutMs));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    req.headers.contentType = ContentType.json;
    req.followRedirects = true;
    req.maxRedirects = 4;
    req.write(jsonEncode(body));
    final resp = await req.close().timeout(Duration(milliseconds: timeoutMs));
    if (resp.statusCode >= 400) {
      await resp.drain<void>();
      return null;
    }
    final bytes = <int>[];
    await for (final chunk in resp.timeout(Duration(milliseconds: timeoutMs))) {
      bytes.addAll(chunk);
      if (bytes.length >= 1024 * 1024 || sw.elapsedMilliseconds >= timeoutMs) {
        break;
      }
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    if (text.isEmpty) return null;
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

Future<HeadResult?> headInfo(
  String proxyBaseUrl,
  String url, {
  int timeoutMs = 6000,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;
  try {
    final req =
        await _ioClient.headUrl(uri).timeout(Duration(milliseconds: timeoutMs));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    req.followRedirects = true;
    final resp = await req.close().timeout(Duration(milliseconds: timeoutMs));
    await resp.drain<void>();
    return HeadResult(
      statusCode: resp.statusCode,
      contentType: resp.headers.contentType?.mimeType ?? '',
      contentLength: resp.contentLength,
      acceptRanges: resp.headers.value('accept-ranges') ?? '',
    );
  } catch (_) {
    return null;
  }
}

String? resolveImageUrl(String proxyBaseUrl, String? rawUrl) => rawUrl;

String resolveStreamUrl(String proxyBaseUrl, String rawUrl) => rawUrl;

String resolveSubtitleVttUrl(String proxyBaseUrl, String rawUrl) => rawUrl;

Future<bool> openDesktopPlayer(
  String proxyBaseUrl, {
  required String url,
  required String player,
  required String title,
  String? subtitleUrl,
}) async {
  if (!Platform.isWindows) return false;
  final detected = _detectWindowsPlayers();
  final key = player.toLowerCase();
  final exe = detected[key] ??
      detected['vlc'] ??
      detected['mpv'] ??
      detected['potplayer'];
  if (exe == null) return false;

  final args = <String>[];
  final lowerExe = exe.toLowerCase();
  if (lowerExe.contains('vlc')) {
    args.add('--meta-title=$title');
    if (subtitleUrl != null && subtitleUrl.isNotEmpty) {
      args.add('--sub-file=$subtitleUrl');
    }
    args.add(url);
  } else if (lowerExe.contains('mpv')) {
    args.add('--force-media-title=$title');
    if (subtitleUrl != null && subtitleUrl.isNotEmpty) {
      args.add('--sub-file=$subtitleUrl');
    }
    args.add(url);
  } else {
    args.add(url);
  }

  try {
    await Process.start(exe, args, mode: ProcessStartMode.detached);
    return true;
  } catch (_) {
    return false;
  }
}
