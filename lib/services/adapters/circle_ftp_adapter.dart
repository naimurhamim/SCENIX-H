import '../../models/bdix_server.dart';
import '../../models/media_item.dart';
import '../../utils/media_filename_parser.dart';
import '../../utils/subtitle_converter.dart';
import '../bdix_transport.dart';
import 'open_directory_adapter.dart';

/// Adapter for CircleFTP-powered BDIX media servers (e.g. `new.circleftp.net:5000/api`).
class CircleFtpAdapter {
  CircleFtpAdapter({required this.transport, OpenDirectoryAdapter? dirAdapter})
      : _dirAdapter = dirAdapter ?? OpenDirectoryAdapter(transport: transport);

  final BdixTransport transport;
  final OpenDirectoryAdapter _dirAdapter;
  final Map<String, ({DateTime cachedAt, Map<String, dynamic> data})>
      _detailCache = {};
  final Map<String, int> _knownArchiveTotals = {};
  static const Duration _detailCacheTtl = Duration(seconds: 60);

  /// Cached total indexed items reported by CircleFTP `pagination.total`.
  int? knownArchiveTotal(String serverId) => _knownArchiveTotals[serverId];

  static const Set<String> _ignoredCategories = {
    'software',
    'pc & console games',
    'mobile apps & games',
    'comic & magazine books',
    'tutorial & courses',
    'islamic',
    'others',
    'wwe',
    'english and hindi awards shows',
    'english & hindi awards shows',
  };

  String _apiBase(BdixServer server) {
    if (server.apiBaseUrl != null && server.apiBaseUrl!.isNotEmpty) {
      return server.apiBaseUrl!;
    }
    final uri = Uri.parse(server.baseUrl);
    return 'http://${uri.host}:5000/api';
  }

  String _uploadsBase(BdixServer server) {
    final api = _apiBase(server);
    return api.replaceFirst(RegExp(r'/api/?$'), '/uploads');
  }

  /// Fetches homepage trending, latest, and anime/dubbed category items.
  Future<List<MediaItem>> fetchCatalog(BdixServer server) async {
    final api = _apiBase(server);
    final uploads = _uploadsBase(server);

    final results = await Future.wait([
      transport.getJson('$api/home-page/getHomePagePosts', timeoutMs: 10000),
      transport.getJson('$api/posts?category=21&limit=30&order=desc', timeoutMs: 9000),
      transport.getJson('$api/posts?category=20&limit=24&order=desc', timeoutMs: 9000),
      transport.getJson('$api/posts?category=3&limit=24&order=desc', timeoutMs: 9000),
      transport.getJson('$api/posts?limit=60&page=1&order=desc', timeoutMs: 9000),
      transport.getJson('$api/posts?limit=60&page=2&order=desc', timeoutMs: 9000),
      transport.getJson('$api/posts?limit=60&page=3&order=desc', timeoutMs: 9000),
    ]);

    final byId = <String, MediaItem>{};

    void absorbPost(
      Map<String, dynamic> post, {
      String? categoryName,
      bool isTrending = false,
      bool isRecent = false,
      int popularityBoost = 0,
    }) {
      final item = parsePostSummary(
        post,
        server: server,
        uploadsBase: uploads,
        categoryOverride: categoryName,
        isTrending: isTrending,
        isRecent: isRecent,
        popularityBoost: popularityBoost,
      );
      if (item == null) return;
      final existing = byId[item.id];
      byId[item.id] = existing == null ? item : existing.mergeWith(item);
    }

    final home = results[0];
    if (home is Map<String, dynamic>) {
      final mostVisited = home['mostVisitedPosts'] as List<dynamic>? ?? const [];
      for (var i = 0; i < mostVisited.length; i++) {
        final raw = mostVisited[i];
        if (raw is Map<String, dynamic>) {
          absorbPost(
            raw,
            isTrending: true,
            popularityBoost: (mostVisited.length - i) * 50,
          );
        }
      }

      final latest = home['latestPost'] as List<dynamic>? ?? const [];
      for (final raw in latest) {
        if (raw is Map<String, dynamic>) {
          absorbPost(raw, isRecent: true, popularityBoost: 20);
        }
      }

      final catGroups = home['categoryPosts'] as List<dynamic>? ?? const [];
      for (final group in catGroups) {
        if (group is! Map<String, dynamic>) continue;
        final catName = (group['name'] ?? '').toString();
        if (_ignoredCategories.contains(catName.toLowerCase())) continue;
        final posts = group['posts'] as List<dynamic>? ?? const [];
        for (final raw in posts) {
          if (raw is Map<String, dynamic>) {
            absorbPost(raw, categoryName: catName);
          }
        }
      }
    }

    // Extra Anime & Dubbed posts from category queries
    final extraDefs = <(dynamic data, String catName)>[
      (results[1], 'English & Foreign Anime Series'),
      (results[2], 'Animation Dubbed Movies'),
      (results[3], 'South Indian Dubbed Movie'),
    ];
    for (final (data, catName) in extraDefs) {
      if (data is Map<String, dynamic>) {
        final posts = data['posts'] as List<dynamic>? ?? const [];
        for (final raw in posts) {
          if (raw is Map<String, dynamic>) {
            absorbPost(raw, categoryName: catName);
          }
        }
      }
    }

    // Deep paginated latest archive slices (breaks initial ~107 homepage limit)
    for (var idx = 4; idx < results.length; idx++) {
      final pageData = results[idx];
      if (pageData is Map<String, dynamic>) {
        if (idx == 4 && pageData['pagination'] is Map<String, dynamic>) {
          final total =
              (pageData['pagination']['total'] as num?)?.toInt() ?? 0;
          if (total > 0) {
            _knownArchiveTotals[server.id] = total;
          }
        }
        final posts = pageData['posts'] as List<dynamic>? ?? const [];
        for (final raw in posts) {
          if (raw is Map<String, dynamic>) {
            absorbPost(raw, isRecent: true, popularityBoost: 10);
          }
        }
      }
    }

    return byId.values.toList();
  }

  List<int> _resolveCategoryIds({
    MediaKind? kindFilter,
    String? genreHint,
  }) {
    final g = (genreHint ?? '').trim().toLowerCase();
    if (g.isNotEmpty) {
      if (g.contains('anime')) return const [21];
      if (g.contains('hollywood') || g.contains('english')) {
        return kindFilter == MediaKind.series ? const [9] : const [6];
      }
      if (g.contains('hindi')) {
        return kindFilter == MediaKind.series ? const [5, 22] : const [2, 7];
      }
      if (g.contains('south indian') || g == 'south') return const [4, 3];
      if (g.contains('animation')) return const [1, 20];
      if (g.contains('documentary')) return const [85];
      if (g.contains('dubbed')) return const [7, 3, 22, 20];
      if (g.contains('foreign')) return const [8];
      if (g.contains('tv series') || g.contains('serial')) {
        return const [9, 22];
      }
    }
    return switch (kindFilter) {
      MediaKind.anime => const [21],
      MediaKind.series => const [9, 22],
      MediaKind.movie => const [6, 2, 7],
      null => const [],
    };
  }

  /// Fetches an archive page (`page >= 1`) with optional server-side category
  /// filtering for [kindFilter] or [genreHint], returning pagination totals.
  Future<({List<MediaItem> items, int? totalAvailable, bool hasMore})>
      fetchPageWithMeta(
    BdixServer server, {
    required int page,
    int limit = 60,
    MediaKind? kindFilter,
    String? genreHint,
  }) async {
    final api = _apiBase(server);
    final uploads = _uploadsBase(server);
    final catIds = _resolveCategoryIds(
      kindFilter: kindFilter,
      genreHint: genreHint,
    );

    final List<dynamic> payloads;
    if (catIds.isEmpty) {
      final data = await transport.getJson(
        '$api/posts?limit=$limit&page=$page&order=desc',
        timeoutMs: 9000,
      );
      payloads = [data];
    } else {
      final catLimit = (limit / catIds.length).ceil().clamp(18, limit);
      payloads = await Future.wait(
        catIds.map(
          (catId) => transport.getJson(
            '$api/posts?category=$catId&limit=$catLimit&page=$page&order=desc',
            timeoutMs: 9000,
          ),
        ),
      );
    }

    final byId = <String, MediaItem>{};
    var totalSum = 0;
    var sawTotal = false;
    var sawPagination = false;
    var hasMoreFromPagination = false;

    for (final rawPayload in payloads) {
      if (rawPayload is! Map<String, dynamic>) continue;
      final pag = rawPayload['pagination'];
      if (pag is Map<String, dynamic>) {
        sawPagination = true;
        final t = (pag['total'] as num?)?.toInt();
        if (t != null && t > 0) {
          totalSum += t;
          sawTotal = true;
        }
        final pages = (pag['pages'] as num?)?.toInt();
        if (pages != null && page < pages) {
          hasMoreFromPagination = true;
        }
      }

      final posts = rawPayload['posts'] as List<dynamic>? ?? const [];
      for (final raw in posts) {
        if (raw is! Map<String, dynamic>) continue;
        final item = parsePostSummary(
          raw,
          server: server,
          uploadsBase: uploads,
          isRecent: true,
          popularityBoost: 10,
        );
        if (item == null) continue;
        final prev = byId[item.id];
        byId[item.id] = prev == null ? item : prev.mergeWith(item);
      }
    }

    final items = byId.values.toList();
    if (catIds.isEmpty && sawTotal && totalSum > 0) {
      _knownArchiveTotals[server.id] = totalSum;
    }

    return (
      items: items,
      totalAvailable: sawTotal ? totalSum : null,
      hasMore: sawPagination ? hasMoreFromPagination : items.isNotEmpty,
    );
  }

  /// Fetches an additional page (`page >= 1`) of CircleFTP posts for Load More.
  Future<List<MediaItem>> fetchPage(
    BdixServer server, {
    required int page,
    int limit = 60,
    MediaKind? kindFilter,
    String? genreHint,
  }) async {
    final res = await fetchPageWithMeta(
      server,
      page: page,
      limit: limit,
      kindFilter: kindFilter,
      genreHint: genreHint,
    );
    return res.items;
  }

  /// Searches this CircleFTP server directly for [query].
  Future<List<MediaItem>> search(BdixServer server, String query) async {
    final api = _apiBase(server);
    final uploads = _uploadsBase(server);
    final url =
        '$api/posts?searchTerm=${Uri.encodeQueryComponent(query)}&limit=28';
    final data = await transport.getJson(url, timeoutMs: 9000);
    if (data is! Map<String, dynamic>) return const [];
    final posts = data['posts'] as List<dynamic>? ?? const [];
    final list = <MediaItem>[];
    for (final raw in posts) {
      if (raw is Map<String, dynamic>) {
        final item = parsePostSummary(
          raw,
          server: server,
          uploadsBase: uploads,
        );
        if (item != null) list.add(item);
      }
    }
    return list;
  }

  /// Fetches full post detail (`/posts/:id`), resolving singleVideo or seasons/episodes,
  /// probing file byte size via `HEAD`, and finding sibling `.srt` / `.vtt` subtitles.
  Future<MediaItem> hydrateDetail(BdixServer server, MediaItem item) async {
    final postId = item.remotePostId;
    if (postId == null || postId.isEmpty) return item;

    final cacheKey = '${server.id}|$postId';
    Map<String, dynamic>? data;
    final cached = _detailCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) < _detailCacheTtl) {
      data = cached.data;
    } else {
      final api = _apiBase(server);
      final raw = await transport.getJson('$api/posts/$postId', timeoutMs: 10000);
      if (raw is Map<String, dynamic>) {
        data = raw;
        _detailCache[cacheKey] = (cachedAt: DateTime.now(), data: raw);
      }
    }
    if (data == null) return item;

    final type = (data['type'] ?? 'singleVideo').toString();
    final overview = (data['metaData'] ?? item.overview ?? '').toString().trim();
    final views = (data['view'] as num?)?.toInt() ?? item.popularityScore;
    final rawContent = data['content'];

    if (type == 'singleVideo' && rawContent is String && rawContent.isNotEmpty) {
      final results = await Future.wait([
        _probeSidecarSubtitles(rawContent),
        transport.headInfo(rawContent, timeoutMs: 1200),
      ]);
      final sidecarSubs = results[0] as List<SubtitleTrack>;
      final head = results[1] as HeadResult?;
      final parsedUrlMeta = MediaFilenameParser.parse(
        '$rawContent ${item.rawTitle ?? item.title}',
      );
      final sizeLabel =
          MediaFilenameParser.formatByteSize(head?.contentLength ?? -1);

      final source = StreamSource(
        serverId: server.id,
        serverName: server.name,
        serverPingMs: server.pingMs,
        streamUrl: rawContent,
        quality: item.quality ?? parsedUrlMeta.quality,
        codec: parsedUrlMeta.codec,
        releasePrint: parsedUrlMeta.releasePrint,
        fileSizeLabel: sizeLabel,
        audioLanguages: item.audioLanguages,
        subtitles: sidecarSubs,
      );
      return item.copyWith(
        overview: overview.isNotEmpty ? overview : item.overview,
        popularityScore: views > item.popularityScore ? views : item.popularityScore,
        hasSubtitles: item.hasSubtitles || sidecarSubs.isNotEmpty,
        sources: _mergeStreamSources(item.sources, [source]),
        detailLoaded: true,
      );
    }

    if (type == 'series' && rawContent is List<dynamic>) {
      final seasons = <SeasonItem>[];
      for (var sIdx = 0; sIdx < rawContent.length; sIdx++) {
        final seasonMap = rawContent[sIdx];
        if (seasonMap is! Map<String, dynamic>) continue;
        final seasonName =
            (seasonMap['seasonName'] ?? 'Season ${sIdx + 1}').toString();
        final seasonNumMatch = RegExp(r'(\d+)').firstMatch(seasonName);
        final seasonNumber =
            seasonNumMatch != null ? int.parse(seasonNumMatch.group(1)!) : sIdx + 1;
        final rawEps = seasonMap['episodes'] as List<dynamic>? ?? const [];

        final episodes = <EpisodeItem>[];
        for (var eIdx = 0; eIdx < rawEps.length; eIdx++) {
          final epMap = rawEps[eIdx];
          if (epMap is! Map<String, dynamic>) continue;
          final link = (epMap['link'] ?? '').toString();
          if (link.isEmpty) continue;
          final epTitle = (epMap['title'] ?? 'Episode ${eIdx + 1}').toString();
          final epParsed = MediaFilenameParser.parse(link);
          final epNum = epParsed.episode ?? (eIdx + 1);
          episodes.add(
            EpisodeItem(
              episodeNumber: epNum,
              title: epTitle,
              sources: [
                StreamSource(
                  serverId: server.id,
                  serverName: server.name,
                  serverPingMs: server.pingMs,
                  streamUrl: link,
                  quality: epParsed.quality ?? item.quality,
                  codec: epParsed.codec,
                  releasePrint: epParsed.releasePrint,
                  audioLanguages: epParsed.audioLanguages.isNotEmpty
                      ? epParsed.audioLanguages
                      : item.audioLanguages,
                ),
              ],
            ),
          );
        }
        if (episodes.isNotEmpty) {
          seasons.add(
            SeasonItem(
              seasonNumber: seasonNumber,
              title: seasonName,
              episodes: episodes,
            ),
          );
        }
      }

      return item.copyWith(
        kind: item.kind == MediaKind.movie ? MediaKind.series : item.kind,
        overview: overview.isNotEmpty ? overview : item.overview,
        popularityScore: views > item.popularityScore ? views : item.popularityScore,
        seasons: seasons,
        detailLoaded: true,
      );
    }

    return item.copyWith(
      overview: overview.isNotEmpty ? overview : item.overview,
      detailLoaded: true,
    );
  }

  Future<List<SubtitleTrack>> _probeSidecarSubtitles(String videoUrl) async {
    try {
      final uri = Uri.parse(videoUrl);
      final idx = videoUrl.lastIndexOf('/');
      if (idx <= 8) return const [];
      final folderUrl = videoUrl.substring(0, idx + 1);
      final entries = await _dirAdapter.listDirectory(folderUrl, timeoutMs: 2500);
      if (entries.isEmpty) return const [];
      final videoName = uri.pathSegments.isNotEmpty ? uri.pathSegments.last : '';
      final matched = SubtitleConverter.matchSubtitlesForVideo(videoName, entries);
      return matched
          .map(
            (e) => SubtitleTrack(
              label: SubtitleConverter.guessLanguageLabel(e.name),
              url: e.url,
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }

  List<StreamSource> _mergeStreamSources(
    List<StreamSource> a,
    List<StreamSource> b,
  ) {
    final out = <StreamSource>[...a];
    for (final s in b) {
      if (!out.any((e) => e.streamUrl == s.streamUrl)) {
        out.add(s);
      }
    }
    return out;
  }

  /// Parses a single CircleFTP post JSON object into a [MediaItem].
  MediaItem? parsePostSummary(
    Map<String, dynamic> post, {
    required BdixServer server,
    required String uploadsBase,
    String? categoryOverride,
    bool isTrending = false,
    bool isRecent = false,
    int popularityBoost = 0,
  }) {
    final id = post['id']?.toString() ?? '';
    if (id.isEmpty) return null;

    final rawTitle = (post['title'] ?? post['name'] ?? '').toString().trim();
    if (rawTitle.isEmpty) return null;

    final cats = (post['categories'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((c) => (c['name'] ?? '').toString())
        .where((c) => c.isNotEmpty)
        .toList();
    if (categoryOverride != null &&
        categoryOverride.isNotEmpty &&
        !cats.contains(categoryOverride)) {
      cats.add(categoryOverride);
    }

    if (cats.any((c) => _ignoredCategories.contains(c.toLowerCase()))) {
      return null;
    }

    final catHint = cats.join(' ');
    final parsed = MediaFilenameParser.parse(rawTitle, categoryHint: catHint);
    final explicitName = (post['name'] ?? '').toString().trim();
    final title = explicitName.length > 1
        ? explicitName.replaceAll(RegExp(r'\s+'), ' ').trim()
        : parsed.cleanTitle;

    final postType = (post['type'] ?? 'singleVideo').toString().toLowerCase();
    final lowerCats = catHint.toLowerCase();
    final lowerTitle = rawTitle.toLowerCase();

    final MediaKind kind;
    if (lowerCats.contains('anime') ||
        lowerTitle.contains('anime') ||
        lowerCats.contains('animation')) {
      kind = (postType == 'series' || lowerCats.contains('series'))
          ? MediaKind.anime
          : (lowerCats.contains('anime') ? MediaKind.anime : MediaKind.movie);
    } else if (postType == 'series' ||
        lowerCats.contains('series') ||
        lowerCats.contains('tv show') ||
        lowerCats.contains('serial')) {
      kind = MediaKind.series;
    } else {
      kind = MediaKind.movie;
    }

    final genres = _deriveGenres(cats, kind);
    final imageFile = (post['image'] ?? post['imageSm'] ?? '').toString().trim();
    final posterUrl = imageFile.isNotEmpty ? '$uploadsBase/$imageFile' : null;
    final year = (post['year'] ?? parsed.year ?? '').toString().trim();
    final quality = (post['quality'] ?? parsed.quality ?? '').toString().trim();
    final watchTime = (post['watchTime'] ?? '').toString().trim();
    final overview = (post['metaData'] ?? '').toString().trim();

    final matchKey = MediaFilenameParser.normalizedMatchKey(
      title,
      year.isEmpty ? null : year,
    );

    return MediaItem(
      id: 'cftp_${server.hostLabel}_$id',
      matchKey: matchKey,
      title: title,
      rawTitle: rawTitle,
      kind: kind,
      year: year.isEmpty ? null : year,
      posterUrl: posterUrl,
      backdropUrl: posterUrl,
      overview: overview.isEmpty ? null : overview,
      genres: genres,
      audioLanguages: parsed.audioLanguages,
      isDubbed: parsed.isDubbed || lowerCats.contains('dubbed'),
      hasSubtitles: parsed.hasEmbeddedSub || lowerTitle.contains('sub'),
      quality: quality.isEmpty ? null : quality,
      watchTime: watchTime.isEmpty ? null : watchTime,
      popularityScore:
          ((post['view'] as num?)?.toInt() ?? 0) + popularityBoost,
      addedAt: post['updatedAt'] != null
          ? DateTime.tryParse(post['updatedAt'].toString())
          : null,
      isTrending: isTrending,
      isRecent: isRecent,
      sources: [
        StreamSource(
          serverId: server.id,
          serverName: server.name,
          serverPingMs: server.pingMs,
          streamUrl: '',
          quality: quality.isEmpty ? null : quality,
          audioLanguages: parsed.audioLanguages,
        ),
      ],
      remoteServerId: server.id,
      remotePostId: id,
      detailLoaded: false,
    );
  }

  List<String> _deriveGenres(List<String> rawCats, MediaKind kind) {
    final genres = <String>{};
    for (final c in rawCats) {
      final l = c.toLowerCase();
      if (l.contains('english')) genres.add('Hollywood');
      if (l.contains('hindi')) genres.add('Hindi');
      if (l.contains('south indian')) genres.add('South Indian');
      if (l.contains('animation')) genres.add('Animation');
      if (l.contains('anime')) genres.add('Anime');
      if (l.contains('foreign')) genres.add('Foreign');
      if (l.contains('documentary')) genres.add('Documentary');
      if (l.contains('dubbed')) genres.add('Dubbed');
      if (l.contains('bangla')) genres.add('Bangla');
      if (l.contains('tv series') || l.contains('serial')) genres.add('TV Series');
    }
    if (genres.isEmpty) {
      genres.add(kind == MediaKind.anime
          ? 'Anime'
          : (kind == MediaKind.series ? 'TV Series' : 'Cinema'));
    }
    return genres.toList();
  }
}
