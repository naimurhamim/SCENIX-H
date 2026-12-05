import '../../models/bdix_server.dart';
import '../../models/media_item.dart';
import '../../utils/media_filename_parser.dart';
import '../bdix_transport.dart';

/// Adapter for WordPress DooPlay BDIX portals (e.g. `sunplex.net`).
class WordPressDooPlayAdapter {
  WordPressDooPlayAdapter({required this.transport});

  final BdixTransport transport;

  String _wpBase(BdixServer server) {
    if (server.apiBaseUrl != null && server.apiBaseUrl!.isNotEmpty) {
      return server.apiBaseUrl!;
    }
    final root = server.finalUrl ?? server.baseUrl;
    final uri = Uri.parse(root);
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}/wp-json/wp/v2';
  }

  Future<List<MediaItem>> fetchCatalog(BdixServer server) async {
    final wp = _wpBase(server);
    final results = await Future.wait([
      transport.getJson('$wp/genres?per_page=50', timeoutMs: 8000),
      transport.getJson('$wp/movies?per_page=36&_embed=1', timeoutMs: 10000),
      transport.getJson('$wp/tvshows?per_page=24&_embed=1', timeoutMs: 10000),
    ]);

    final genreMap = <int, String>{};
    if (results[0] is List<dynamic>) {
      for (final g in results[0] as List<dynamic>) {
        if (g is Map<String, dynamic> && g['id'] != null) {
          genreMap[(g['id'] as num).toInt()] = _decodeHtml((g['name'] ?? '').toString());
        }
      }
    }

    return _combineWpLists(
      moviesRaw: results[1],
      showsRaw: results[2],
      server: server,
      genreMap: genreMap,
    );
  }

  /// Fetches an additional WordPress REST page (`page >= 1`) for Load More.
  Future<List<MediaItem>> fetchPage(
    BdixServer server, {
    required int page,
    int perPage = 30,
    MediaKind? kindFilter,
  }) async {
    if (kindFilter == MediaKind.anime) return const [];
    final wp = _wpBase(server);
    if (kindFilter == MediaKind.movie) {
      final moviesRaw = await transport.getJson(
        '$wp/movies?per_page=$perPage&page=$page&_embed=1',
        timeoutMs: 10000,
      );
      return _combineWpLists(
        moviesRaw: moviesRaw,
        showsRaw: null,
        server: server,
        genreMap: const {},
      );
    }
    if (kindFilter == MediaKind.series) {
      final showsRaw = await transport.getJson(
        '$wp/tvshows?per_page=$perPage&page=$page&_embed=1',
        timeoutMs: 10000,
      );
      return _combineWpLists(
        moviesRaw: null,
        showsRaw: showsRaw,
        server: server,
        genreMap: const {},
      );
    }
    final tvPerPage = (perPage ~/ 2).clamp(1, perPage);
    final results = await Future.wait([
      transport.getJson('$wp/movies?per_page=$perPage&page=$page&_embed=1', timeoutMs: 10000),
      transport.getJson('$wp/tvshows?per_page=$tvPerPage&page=$page&_embed=1', timeoutMs: 10000),
    ]);
    return _combineWpLists(
      moviesRaw: results[0],
      showsRaw: results[1],
      server: server,
      genreMap: const {},
    );
  }

  List<MediaItem> _combineWpLists({
    required dynamic moviesRaw,
    required dynamic showsRaw,
    required BdixServer server,
    required Map<int, String> genreMap,
  }) {
    final items = <MediaItem>[];
    if (moviesRaw is List<dynamic>) {
      for (final raw in moviesRaw) {
        if (raw is Map<String, dynamic>) {
          final parsed = _parseWpPost(
            raw,
            server: server,
            kind: MediaKind.movie,
            genreMap: genreMap,
          );
          if (parsed != null) items.add(parsed);
        }
      }
    }
    if (showsRaw is List<dynamic>) {
      for (final raw in showsRaw) {
        if (raw is Map<String, dynamic>) {
          final parsed = _parseWpPost(
            raw,
            server: server,
            kind: MediaKind.series,
            genreMap: genreMap,
          );
          if (parsed != null) items.add(parsed);
        }
      }
    }
    return items;
  }

  /// Searches this WordPress DooPlay portal for movies & series matching [query].
  Future<List<MediaItem>> search(BdixServer server, String query) async {
    final q = Uri.encodeQueryComponent(query.trim());
    if (q.isEmpty) return const [];
    final wp = _wpBase(server);
    final results = await Future.wait([
      transport.getJson('$wp/movies?search=$q&per_page=6&_embed=1', timeoutMs: 5000),
      transport.getJson('$wp/tvshows?search=$q&per_page=6&_embed=1', timeoutMs: 5000),
    ]);

    final items = <MediaItem>[];
    if (results[0] is List<dynamic>) {
      for (final raw in results[0] as List<dynamic>) {
        if (raw is Map<String, dynamic>) {
          final parsed = _parseWpPost(
            raw,
            server: server,
            kind: MediaKind.movie,
            genreMap: const {},
          );
          if (parsed != null) items.add(parsed);
        }
      }
    }
    if (results[1] is List<dynamic>) {
      for (final raw in results[1] as List<dynamic>) {
        if (raw is Map<String, dynamic>) {
          final parsed = _parseWpPost(
            raw,
            server: server,
            kind: MediaKind.series,
            genreMap: const {},
          );
          if (parsed != null) items.add(parsed);
        }
      }
    }
    return items;
  }

  Future<MediaItem> hydrateDetail(BdixServer server, MediaItem item) async {
    final detailUrl = item.remoteDetailUrl;
    if (detailUrl == null || detailUrl.isEmpty) return item;

    final html = await transport.getText(detailUrl, timeoutMs: 9000);
    if (html == null || html.isEmpty) {
      return item.copyWith(detailLoaded: true);
    }

    final directLinks = RegExp(
      r'''https?://[^\s"'<>]+\.(?:mp4|mkv|m3u8|webm)(?:\?[^\s"'<>]*)?''',
      caseSensitive: false,
    )
        .allMatches(html)
        .map((m) => m.group(0)!)
        .toSet()
        .toList();

    if (directLinks.isNotEmpty) {
      final sources = directLinks.map((url) {
        final p = MediaFilenameParser.parse(url);
        return StreamSource(
          serverId: server.id,
          serverName: server.name,
          serverPingMs: server.pingMs,
          streamUrl: url,
          quality: p.quality ?? item.quality,
          audioLanguages: p.audioLanguages.isNotEmpty ? p.audioLanguages : item.audioLanguages,
        );
      }).toList();
      return item.copyWith(sources: sources, detailLoaded: true);
    }

    return item.copyWith(
      sources: [
        StreamSource(
          serverId: server.id,
          serverName: server.name,
          serverPingMs: server.pingMs,
          streamUrl: detailUrl,
          quality: item.quality,
          isPortalOnly: true,
        ),
      ],
      detailLoaded: true,
    );
  }

  MediaItem? _parseWpPost(
    Map<String, dynamic> post, {
    required BdixServer server,
    required MediaKind kind,
    required Map<int, String> genreMap,
  }) {
    final id = post['id']?.toString() ?? '';
    final titleObj = post['title'] as Map<String, dynamic>?;
    final rawTitle = _decodeHtml((titleObj?['rendered'] ?? '').toString()).trim();
    if (id.isEmpty || rawTitle.isEmpty) return null;

    final parsed = MediaFilenameParser.parse(rawTitle);
    final contentObj = post['content'] as Map<String, dynamic>?;
    final overview = _decodeHtml(
      (contentObj?['rendered'] ?? '').toString().replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();

    String? posterUrl;
    final embedded = post['_embedded'] as Map<String, dynamic>?;
    final featured = embedded?['wp:featuredmedia'] as List<dynamic>?;
    if (featured != null && featured.isNotEmpty && featured.first is Map<String, dynamic>) {
      posterUrl = (featured.first as Map<String, dynamic>)['source_url']?.toString();
    }

    final genreIds = (post['genres'] as List<dynamic>? ?? const [])
        .whereType<num>()
        .map((e) => e.toInt());
    final genres = genreIds
        .map((gid) => genreMap[gid])
        .whereType<String>()
        .where((g) => g.isNotEmpty)
        .toList();
    if (genres.any((g) => g.toLowerCase().contains('anime'))) {
      kind = MediaKind.anime;
    }

    final detailUrl = (post['link'] ?? '').toString();
    final dateStr = (post['date'] ?? '').toString();
    final addedAt = DateTime.tryParse(dateStr);
    final year = parsed.year ?? (addedAt != null ? '${addedAt.year}' : null);

    return MediaItem(
      id: 'wp_${server.hostLabel}_$id',
      matchKey: MediaFilenameParser.normalizedMatchKey(parsed.cleanTitle, year),
      title: parsed.cleanTitle,
      rawTitle: rawTitle,
      kind: kind,
      year: year,
      posterUrl: posterUrl,
      backdropUrl: posterUrl,
      overview: overview.isEmpty ? null : overview,
      genres: genres.isEmpty ? [kind.label] : genres,
      audioLanguages: parsed.audioLanguages,
      isDubbed: parsed.isDubbed,
      hasSubtitles: parsed.hasEmbeddedSub,
      quality: parsed.quality,
      addedAt: addedAt,
      isRecent: true,
      sources: [
        StreamSource(
          serverId: server.id,
          serverName: server.name,
          serverPingMs: server.pingMs,
          streamUrl: detailUrl,
          quality: parsed.quality,
          isPortalOnly: true,
        ),
      ],
      remoteServerId: server.id,
      remotePostId: id,
      remoteDetailUrl: detailUrl,
      detailLoaded: false,
    );
  }

  String _decodeHtml(String input) {
    return input
        .replaceAll('&#8217;', '’')
        .replaceAll('&#8216;', '‘')
        .replaceAll('&#8220;', '"')
        .replaceAll('&#8221;', '"')
        .replaceAll('&#038;', '&')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }
}
