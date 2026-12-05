import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Local zero-CORS companion HTTP proxy for SCENIX-H Chrome web testing.
///
/// Run on Windows (or macOS/Linux) using:
///   dart run tools/bdix_proxy.dart
///
/// Bridges browser requests to BDIX LAN/ISP HTTP servers on the user's real
/// network without CORS blocks, supports Range video streaming, SRT -> WebVTT
/// subtitle conversion, and launching desktop VLC / MPV / PotPlayer.
Future<void> main(List<String> args) async {
  var port = 8787;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--port' && i + 1 < args.length) {
      port = int.tryParse(args[i + 1]) ?? 8787;
    }
  }

  final proxy = _BdixProxyServer(port: port);
  await proxy.start();
}

class _BdixProxyServer {
  _BdixProxyServer({required this.port});

  final int port;
  late final HttpClient _client;

  static final RegExp _socialIgnore = RegExp(
    r'google\.com|gstatic\.com|sites\.google|facebook\.com|youtube\.com|twitter\.com|x\.com|t\.me|instagram\.com|linkedin\.com|w3\.org|schema\.org',
    caseSensitive: false,
  );

  static final RegExp _ispPromoRegex = RegExp(
    r'broadband|internet service provider|fiber internet|packages|mbps|btrc|bill pay|coverage area|ftth|dedicated internet',
    caseSensitive: false,
  );

  static final RegExp _mediaHintRegex = RegExp(
    r'index of|movies|tv series|anime|emby|jellyfin|circleftp|dflix|ftpbd|sunplex|watch movies|cinema|series|hollywood|bollywood|dual audio|watch online|ftp server|download center|flix|web series',
    caseSensitive: false,
  );

  Future<void> start() async {
    _client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..badCertificateCallback = (_, _, _) => true;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    final players = _detectWindowsPlayers();
    stdout.writeln(
      '[SCENIX-H Proxy] Listening on http://127.0.0.1:$port '
      '(players: vlc=${players['vlc'] != null}, mpv=${players['mpv'] != null}, potplayer=${players['potplayer'] != null})',
    );

    await for (final request in server) {
      unawaited(_handleRequest(request));
    }
  }

  void _addCors(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, HEAD, OPTIONS');
    res.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, Range, Accept, Origin, X-Requested-With',
    );
    res.headers.set(
      'Access-Control-Expose-Headers',
      'Content-Length, Content-Range, Accept-Ranges, Content-Type',
    );
  }

  Future<void> _sendJson(
    HttpResponse res,
    int statusCode,
    Object data,
  ) async {
    _addCors(res);
    res.statusCode = statusCode;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(data));
    await res.close();
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      if (req.method == 'OPTIONS') {
        _addCors(req.response);
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        return;
      }

      final path = req.uri.path;
      switch (path) {
        case '/health':
          await _handleHealth(req);
        case '/api/bdix-list':
          await _handleBdixList(req);
        case '/api/probe-batch':
          await _handleProbeBatch(req);
        case '/api/fetch':
          await _handleFetch(req);
        case '/api/head':
          await _handleHead(req);
        case '/api/proxy':
          await _handleBinaryProxy(req);
        case '/api/stream':
          await _handleStream(req);
        case '/api/subtitle-vtt':
          await _handleSubtitleVtt(req);
        case '/api/open-player':
          await _handleOpenPlayer(req);
        default:
          await _sendJson(req.response, 404, {'error': 'Not found: $path'});
      }
    } catch (e) {
      try {
        await _sendJson(req.response, 500, {'error': e.toString()});
      } catch (_) {}
    }
  }

  Future<void> _handleHealth(HttpRequest req) async {
    final players = _detectWindowsPlayers();
    await _sendJson(req.response, 200, {
      'ok': true,
      'service': 'scenix-h-bdix-proxy',
      'port': port,
      'players': {
        'vlc': players['vlc'] != null,
        'mpv': players['mpv'] != null,
        'potplayer': players['potplayer'] != null,
      },
    });
  }

  Future<void> _handleBdixList(HttpRequest req) async {
    final rawUrl = req.uri.queryParameters['url'] ??
        'https://sites.google.com/view/bdixftpserverlist/media-ftp-servers';
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || !uri.hasScheme) {
      await _sendJson(req.response, 400, {'error': 'Invalid url parameter'});
      return;
    }

    final body = await _fetchTextWithTimeout(uri, timeoutMs: 12000, maxBytes: 3 * 1024 * 1024);
    if (body == null) {
      await _sendJson(req.response, 502, {'error': 'Failed to fetch BDIX list'});
      return;
    }

    final urls = _extractBdixUrlsFromHtml(body);
    await _sendJson(req.response, 200, {
      'source': rawUrl,
      'count': urls.length,
      'urls': urls,
    });
  }

  List<String> _extractBdixUrlsFromHtml(String html) {
    final anchorRegex = RegExp(
      r'<a[^>]+href="([^"]+)"[^>]*>',
      caseSensitive: false,
    );
    final qParamRegex = RegExp(r'[?&]q=([^&]+)');
    final seen = <String>{};
    final result = <String>[];

    for (final match in anchorRegex.allMatches(html)) {
      var href = match.group(1) ?? '';
      final qMatch = qParamRegex.firstMatch(href);
      if (qMatch != null) {
        href = Uri.decodeComponent(qMatch.group(1) ?? href);
      }
      href = href.replaceAll('&amp;', '&').trim();
      while (href.endsWith('/')) {
        href = href.substring(0, href.length - 1);
      }
      if (!href.startsWith('http://') && !href.startsWith('https://')) {
        continue;
      }
      if (_socialIgnore.hasMatch(href)) {
        continue;
      }
      if (seen.add(href)) {
        result.add(href);
      }
    }

    // Fallback plain URL extraction if page is not Google Sites markup
    if (result.isEmpty) {
      final plainRegex = RegExp(r'https?://[^\s"<>]+');
      for (final match in plainRegex.allMatches(html)) {
        var u = match.group(0)!.trim();
        while (u.endsWith('/')) {
          u = u.substring(0, u.length - 1);
        }
        if (!_socialIgnore.hasMatch(u) && seen.add(u)) {
          result.add(u);
        }
      }
    }

    return result;
  }

  Future<void> _handleProbeBatch(HttpRequest req) async {
    final rawBody = await utf8.decoder.bind(req).join();
    final decoded = jsonDecode(rawBody) as Map<String, dynamic>;
    final urls = (decoded['urls'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .toList();
    final timeoutMs = (decoded['timeoutMs'] as num?)?.toInt() ?? 2800;

    final results = List<Map<String, dynamic>?>.filled(urls.length, null);
    var nextIndex = 0;
    const concurrency = 28;

    Future<void> worker() async {
      while (true) {
        final idx = nextIndex++;
        if (idx >= urls.length) break;
        results[idx] = await _probeSingle(urls[idx], timeoutMs);
      }
    }

    await Future.wait(
      List.generate(urls.length < concurrency ? urls.length : concurrency, (_) => worker()),
    );

    await _sendJson(req.response, 200, {
      'results': results.whereType<Map<String, dynamic>>().toList(),
    });
  }

  Future<Map<String, dynamic>> _probeSingle(String rawUrl, int timeoutMs) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) {
      return {
        'url': rawUrl,
        'alive': false,
        'type': 'offline',
        'pingMs': 9999,
      };
    }

    final sw = Stopwatch()..start();
    try {
      final request = await _client
          .getUrl(uri)
          .timeout(Duration(milliseconds: timeoutMs));
      request.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      request.followRedirects = true;
      request.maxRedirects = 4;

      final response = await request.close().timeout(Duration(milliseconds: timeoutMs));
      final ms = sw.elapsedMilliseconds;
      final status = response.statusCode;

      if (status >= 400) {
        await response.drain<void>();
        return {
          'url': rawUrl,
          'alive': false,
          'statusCode': status,
          'type': 'offline',
          'pingMs': ms,
        };
      }

      final bytes = <int>[];
      await for (final chunk in response.timeout(Duration(milliseconds: timeoutMs))) {
        bytes.addAll(chunk);
        if (bytes.length >= 20480) break;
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

      var type = 'unknown';
      String? apiBaseUrl;

      if (lower.contains('index of') ||
          lower.contains('parent directory') ||
          lower.contains('_h5ai') ||
          lower.contains('<pre><a href=')) {
        type = 'openDirectory';
      } else if (rawUrl.contains(':8096') ||
          lower.contains('emby') ||
          lower.contains('jellyfin') ||
          finalUrl.contains('/web/index.html')) {
        type = 'embyJellyfin';
        final embyRoot = '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
        final info = await _fetchTextWithTimeout(
          Uri.parse('$embyRoot/System/Info/Public'),
          timeoutMs: 1800,
          maxBytes: 4096,
        );
        if (info != null && info.contains('ServerName')) {
          apiBaseUrl = embyRoot;
        }
      } else if (rawUrl.contains('circleftp') || lower.contains('circleftp')) {
        final candidateApi = 'http://${uri.host}:5000/api';
        final catCheck = await _fetchTextWithTimeout(
          Uri.parse('$candidateApi/categories'),
          timeoutMs: 2200,
          maxBytes: 8192,
        );
        if (catCheck != null && catCheck.trimLeft().startsWith('[')) {
          type = 'circleFtp';
          apiBaseUrl = candidateApi;
        } else {
          type = 'mediaPortal';
        }
      } else if (lower.contains('wp-content') ||
          lower.contains('dooplay') ||
          rawUrl.contains('sunplex')) {
        final wpRoot = Uri.parse(finalUrl);
        final wpBase =
            '${wpRoot.scheme}://${wpRoot.host}${wpRoot.hasPort ? ':${wpRoot.port}' : ''}';
        final typesCheck = await _fetchTextWithTimeout(
          Uri.parse('$wpBase/wp-json/wp/v2/types'),
          timeoutMs: 2000,
          maxBytes: 8192,
        );
        if (typesCheck != null &&
            (typesCheck.contains('"movies"') || typesCheck.contains('"tvshows"'))) {
          type = 'wordPressDooPlay';
          apiBaseUrl = '$wpBase/wp-json/wp/v2';
        } else {
          type = _ispPromoRegex.hasMatch(lower) && !_mediaHintRegex.hasMatch(lower)
              ? 'ispHomepage'
              : 'mediaPortal';
        }
      } else if (_mediaHintRegex.hasMatch(lower) || _mediaHintRegex.hasMatch(title)) {
        final isIspPromo =
            _ispPromoRegex.hasMatch(lower) &&
            !RegExp(
              r'index of|movies|tv series|anime|emby|jellyfin|watch movies|cinema|flix|ftp server|download center',
              caseSensitive: false,
            ).hasMatch(lower);
        type = isIspPromo ? 'ispHomepage' : 'mediaPortal';
      } else {
        type = _ispPromoRegex.hasMatch(lower) ? 'ispHomepage' : 'unknown';
      }

      return {
        'url': rawUrl,
        'finalUrl': finalUrl,
        'alive': true,
        'statusCode': status,
        'type': type,
        'pingMs': ms,
        'title': title,
        'apiBaseUrl': apiBaseUrl,
      };
    } catch (_) {
      return {
        'url': rawUrl,
        'alive': false,
        'type': 'offline',
        'pingMs': 9999,
      };
    }
  }

  Future<String?> _fetchTextWithTimeout(
    Uri uri, {
    required int timeoutMs,
    int maxBytes = 1024 * 1024,
  }) async {
    try {
      final req = await _client.getUrl(uri).timeout(Duration(milliseconds: timeoutMs));
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      req.followRedirects = true;
      req.maxRedirects = 5;
      final resp = await req.close().timeout(Duration(milliseconds: timeoutMs));
      if (resp.statusCode >= 400) {
        await resp.drain<void>();
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in resp.timeout(Duration(milliseconds: timeoutMs))) {
        bytes.addAll(chunk);
        if (bytes.length >= maxBytes) break;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleFetch(HttpRequest req) async {
    final target = req.uri.queryParameters['url'];
    if (target == null || target.isEmpty) {
      await _sendJson(req.response, 400, {'error': 'Missing url parameter'});
      return;
    }
    final uri = Uri.tryParse(target);
    if (uri == null || !uri.hasScheme) {
      await _sendJson(req.response, 400, {'error': 'Invalid url parameter'});
      return;
    }

    try {
      final remoteReq = await _client.getUrl(uri).timeout(const Duration(seconds: 12));
      remoteReq.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      remoteReq.followRedirects = true;
      remoteReq.maxRedirects = 5;
      final remoteResp = await remoteReq.close().timeout(const Duration(seconds: 12));

      _addCors(req.response);
      req.response.statusCode = remoteResp.statusCode;
      if (remoteResp.headers.contentType != null) {
        req.response.headers.contentType = remoteResp.headers.contentType;
      }
      await remoteResp.pipe(req.response);
    } catch (e) {
      await _sendJson(req.response, 502, {'error': 'Fetch failed: $e'});
    }
  }

  Future<void> _handleHead(HttpRequest req) async {
    final target = req.uri.queryParameters['url'];
    final uri = target == null ? null : Uri.tryParse(target);
    if (uri == null || !uri.hasScheme) {
      await _sendJson(req.response, 400, {'error': 'Invalid url parameter'});
      return;
    }
    try {
      final remoteReq = await _client.headUrl(uri).timeout(const Duration(seconds: 6));
      remoteReq.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      remoteReq.followRedirects = true;
      final remoteResp = await remoteReq.close().timeout(const Duration(seconds: 6));
      await remoteResp.drain<void>();

      await _sendJson(req.response, 200, {
        'statusCode': remoteResp.statusCode,
        'contentType': remoteResp.headers.contentType?.mimeType ?? '',
        'contentLength': remoteResp.contentLength,
        'acceptRanges': remoteResp.headers.value('accept-ranges') ?? '',
      });
    } catch (e) {
      await _sendJson(req.response, 502, {'error': 'HEAD failed: $e'});
    }
  }

  Future<void> _handleBinaryProxy(HttpRequest req) async {
    final target = req.uri.queryParameters['url'];
    final uri = target == null ? null : Uri.tryParse(target);
    if (uri == null || !uri.hasScheme) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    try {
      final remoteReq = await _client.getUrl(uri).timeout(const Duration(seconds: 10));
      remoteReq.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      remoteReq.followRedirects = true;
      final remoteResp = await remoteReq.close().timeout(const Duration(seconds: 10));

      _addCors(req.response);
      req.response.statusCode = remoteResp.statusCode;
      if (remoteResp.headers.contentType != null) {
        req.response.headers.contentType = remoteResp.headers.contentType;
      }
      req.response.headers.set('Cache-Control', 'public, max-age=3600');
      await remoteResp.pipe(req.response);
    } catch (_) {
      _addCors(req.response);
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
    }
  }

  Future<void> _handleStream(HttpRequest req) async {
    final target = req.uri.queryParameters['url'];
    final uri = target == null ? null : Uri.tryParse(target);
    if (uri == null || !uri.hasScheme) {
      req.response.statusCode = HttpStatus.badRequest;
      await req.response.close();
      return;
    }

    try {
      final remoteReq = await _client.getUrl(uri).timeout(const Duration(seconds: 15));
      remoteReq.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      remoteReq.followRedirects = true;
      remoteReq.maxRedirects = 5;

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader != null && rangeHeader.isNotEmpty) {
        remoteReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
      }

      final remoteResp = await remoteReq.close().timeout(const Duration(seconds: 15));

      _addCors(req.response);
      req.response.statusCode = remoteResp.statusCode;

      final contentType = remoteResp.headers.value(HttpHeaders.contentTypeHeader) ??
          _guessVideoMimeType(uri.path);
      req.response.headers.set(HttpHeaders.contentTypeHeader, contentType);

      final contentRange = remoteResp.headers.value(HttpHeaders.contentRangeHeader);
      if (contentRange != null) {
        req.response.headers.set(HttpHeaders.contentRangeHeader, contentRange);
      }
      final acceptRanges = remoteResp.headers.value(HttpHeaders.acceptRangesHeader);
      req.response.headers.set(
        HttpHeaders.acceptRangesHeader,
        acceptRanges ?? 'bytes',
      );
      if (remoteResp.contentLength >= 0) {
        req.response.headers.set(
          HttpHeaders.contentLengthHeader,
          remoteResp.contentLength.toString(),
        );
      }

      await req.response.addStream(remoteResp);
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  String _guessVideoMimeType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.mp4') || lower.endsWith('.m4v')) return 'video/mp4';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.avi')) return 'video/x-msvideo';
    if (lower.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    return 'application/octet-stream';
  }

  Future<void> _handleSubtitleVtt(HttpRequest req) async {
    final target = req.uri.queryParameters['url'];
    final uri = target == null ? null : Uri.tryParse(target);
    if (uri == null || !uri.hasScheme) {
      await _sendJson(req.response, 400, {'error': 'Invalid url parameter'});
      return;
    }

    final text = await _fetchTextWithTimeout(
      uri,
      timeoutMs: 10000,
      maxBytes: 2 * 1024 * 1024,
    );
    if (text == null) {
      _addCors(req.response);
      req.response.statusCode = HttpStatus.badGateway;
      await req.response.close();
      return;
    }

    final vtt = _srtToWebVtt(text);
    _addCors(req.response);
    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType('text', 'vtt', charset: 'utf-8');
    req.response.write(vtt);
    await req.response.close();
  }

  String _srtToWebVtt(String raw) {
    final clean = raw.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n').trim();
    if (clean.startsWith('WEBVTT')) return '$clean\n';
    final timePattern = RegExp(
      r'^(\d{1,2}:\d{2}:\d{2}),(\d{3})\s*-->\s*(\d{1,2}:\d{2}:\d{2}),(\d{3})(.*)$',
    );
    final out = StringBuffer('WEBVTT\n\n');
    for (final line in clean.split('\n')) {
      final m = timePattern.firstMatch(line.trim());
      if (m != null) {
        out.writeln(
          '${m.group(1)}.${m.group(2)} --> ${m.group(3)}.${m.group(4)}${m.group(5) ?? ''}',
        );
      } else {
        out.writeln(line);
      }
    }
    return out.toString();
  }

  Map<String, String?> _detectWindowsPlayers() {
    String? findFirst(List<String> candidates) {
      for (final p in candidates) {
        if (File(p).existsSync()) return p;
      }
      return null;
    }

    final pf = Platform.environment['ProgramFiles'] ?? r'C:\Program Files';
    final pf86 = Platform.environment['ProgramFiles(x86)'] ?? r'C:\Program Files (x86)';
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

  Future<void> _handleOpenPlayer(HttpRequest req) async {
    final rawBody = await utf8.decoder.bind(req).join();
    final body = jsonDecode(rawBody) as Map<String, dynamic>;
    final url = (body['url'] ?? '').toString();
    final playerKey = (body['player'] ?? 'vlc').toString().toLowerCase();
    final title = (body['title'] ?? 'SCENIX-H').toString();
    final subtitleUrl = body['subtitleUrl']?.toString();

    if (url.isEmpty) {
      await _sendJson(req.response, 400, {'error': 'Stream url is required'});
      return;
    }

    final detected = _detectWindowsPlayers();
    final exe = detected[playerKey] ??
        detected['vlc'] ??
        detected['mpv'] ??
        detected['potplayer'];

    if (exe == null) {
      await _sendJson(req.response, 404, {
        'ok': false,
        'error': 'No desktop player (VLC / MPV / PotPlayer) found on Windows.',
      });
      return;
    }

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

    await Process.start(exe, args, mode: ProcessStartMode.detached);
    await _sendJson(req.response, 200, {
      'ok': true,
      'launched': exe,
    });
  }
}
