import '../models/media_item.dart';
import '../utils/media_filename_parser.dart';
import 'bdix_transport.dart';
import 'metadata_enricher_service.dart';

/// Official streaming/rental/free platform availability entry from Watchmode.
class WatchProviderLink {
  const WatchProviderLink({
    required this.name,
    required this.type,
    required this.webUrl,
    this.region,
    this.format,
  });

  final String name;
  final String type;
  final String webUrl;
  final String? region;
  final String? format;

  String get shortTypeLabel => switch (type.toLowerCase()) {
        'free' => 'FREE',
        'sub' => 'SUB',
        'tve' => 'TV',
        'rent' => 'RENT',
        'buy' => 'BUY',
        _ => type.toUpperCase(),
      };
}

/// Deep title insights returned by Watchmode `/v1/title/{id}/details/?append_to_response=sources`.
class WatchmodeInsight {
  const WatchmodeInsight({
    required this.watchmodeId,
    this.trailerUrl,
    this.criticScore,
    this.userRating,
    this.sources = const [],
  });

  final int watchmodeId;
  final String? trailerUrl;
  final int? criticScore;
  final double? userRating;
  final List<WatchProviderLink> sources;
}

/// Recommended similar movie or series from TasteDive or TMDB fallback.
class SimilarTitleItem {
  const SimilarTitleItem({
    required this.title,
    required this.kind,
    this.year,
    this.posterUrl,
    this.overview,
    this.rating,
    this.trailerUrl,
    required this.sourceLabel,
  });

  final String title;
  final MediaKind kind;
  final String? year;
  final String? posterUrl;
  final String? overview;
  final double? rating;
  final String? trailerUrl;
  final String sourceLabel;
}

/// Fast autocomplete suggestion entry from local BDIX catalog or TMDB multi-search.
class SearchSuggestion {
  const SearchSuggestion({
    required this.title,
    required this.kind,
    this.year,
    this.posterUrl,
    this.rating,
    this.overview,
    this.localItem,
  });

  final String title;
  final MediaKind kind;
  final String? year;
  final String? posterUrl;
  final double? rating;
  final String? overview;
  final MediaItem? localItem;

  bool get isOnBdix => localItem != null;
}

/// Coordinates global discovery feeds (TMDB Trending & Watchmode Releases),
/// Watchmode streaming availability + trailers, and TasteDive/TMDB recommendations.
class DiscoveryService {
  DiscoveryService({required this.transport});

  final BdixTransport transport;
  final Map<String, WatchmodeInsight?> _watchmodeCache = {};
  final Map<String, List<SimilarTitleItem>> _similarCache = {};
  final Map<String, List<SearchSuggestion>> _suggestCache = {};

  static const String _watchmodeBase = 'https://api.watchmode.com/v1';
  static const String _tasteDiveBase = 'https://tastedive.com/api/similar';

  /// Clears cached Watchmode, recommendation & autocomplete lookups (e.g., when keys change).
  void clearCaches() {
    _watchmodeCache.clear();
    _similarCache.clear();
    _suggestCache.clear();
  }

  static const Map<int, String> _tmdbGenreNames = {
    28: 'Action',
    12: 'Adventure',
    16: 'Animation',
    35: 'Comedy',
    80: 'Crime',
    99: 'Documentary',
    18: 'Drama',
    10751: 'Family',
    14: 'Fantasy',
    36: 'History',
    27: 'Horror',
    10402: 'Music',
    9648: 'Mystery',
    10749: 'Romance',
    878: 'Sci-Fi',
    10770: 'TV Movie',
    53: 'Thriller',
    10752: 'War',
    37: 'Western',
    10759: 'Action & Adventure',
    10762: 'Kids',
    10765: 'Sci-Fi & Fantasy',
    10768: 'War & Politics',
  };

  /// Verifies a Watchmode API key against public Inception lookup (`tt1375666`).
  Future<({bool ok, String message})> verifyWatchmodeKey(String rawKey) async {
    final apiKey = rawKey.trim();
    if (apiKey.isEmpty) {
      return (ok: false, message: 'Please paste your Watchmode API Key.');
    }
    try {
      final data = await transport.getJson(
        '$_watchmodeBase/search/?apiKey=${Uri.encodeQueryComponent(apiKey)}&search_field=imdb_id&search_value=tt1375666',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (data is Map<String, dynamic> && data['title_results'] is List) {
        return (ok: true, message: 'Connected to Watchmode API');
      }
      if (data is Map<String, dynamic> && data['statusMessage'] != null) {
        return (ok: false, message: data['statusMessage'].toString());
      }
      return (
        ok: false,
        message: 'Watchmode rejected this key or network unreachable.',
      );
    } catch (e) {
      return (ok: false, message: 'Watchmode connection failed: $e');
    }
  }

  /// Verifies a TasteDive API key. Handles Cloudflare 403/blocks honestly.
  Future<({bool ok, String message})> verifyTasteDiveKey(String rawKey) async {
    final apiKey = rawKey.trim();
    if (apiKey.isEmpty) {
      return (ok: false, message: 'Please paste your TasteDive API Key.');
    }
    try {
      final data = await transport.getJson(
        '$_tasteDiveBase?q=Inception&type=movie&info=1&limit=2&k=${Uri.encodeQueryComponent(apiKey)}',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      final results = _extractTasteDiveResults(data);
      if (results != null) {
        return (ok: true, message: 'Connected to TasteDive API');
      }
      if (data is Map<String, dynamic> && data['error'] != null) {
        return (ok: false, message: data['error'].toString());
      }
      return (
        ok: false,
        message:
            'TasteDive returned 403/blocked from this network (Cloudflare or rate-limit). Key saved — TMDB Similar will auto-fallback.',
      );
    } catch (e) {
      return (ok: false, message: 'TasteDive connection failed: $e');
    }
  }

  List<dynamic>? _extractTasteDiveResults(dynamic data) {
    if (data is! Map<String, dynamic>) return null;
    final container = data['Similar'] ?? data['similar'];
    if (container is! Map<String, dynamic>) return null;
    final results = container['Results'] ?? container['results'];
    return results is List<dynamic> ? results : null;
  }

  /// Fetches weekly Trending Movies & TV Shows from TMDB (`w500` poster + `w1280` backdrop).
  Future<List<MediaItem>> fetchTmdbTrending(String rawTmdbKey) async {
    final apiKey = MetadataEnricherService.normalizeTmdbApiKey(rawTmdbKey);
    if (apiKey.isEmpty) return const [];

    try {
      final responses = await Future.wait([
        transport.getJson(
          'https://api.themoviedb.org/3/trending/movie/week?api_key=${Uri.encodeQueryComponent(apiKey)}',
          timeoutMs: 6500,
          directIfCorsSupported: true,
        ),
        transport.getJson(
          'https://api.themoviedb.org/3/trending/tv/week?api_key=${Uri.encodeQueryComponent(apiKey)}',
          timeoutMs: 6500,
          directIfCorsSupported: true,
        ),
      ]);

      final movies = _parseTmdbList(responses[0], MediaKind.movie);
      final shows = _parseTmdbList(responses[1], MediaKind.series);

      final combined = <MediaItem>[];
      final seen = <String>{};
      final maxLen = movies.length > shows.length ? movies.length : shows.length;
      for (var i = 0; i < maxLen && combined.length < 24; i++) {
        if (i < movies.length && seen.add(movies[i].matchKey)) {
          combined.add(movies[i]);
        }
        if (combined.length >= 24) break;
        if (i < shows.length && seen.add(shows[i].matchKey)) {
          combined.add(shows[i]);
        }
      }
      return combined;
    } catch (_) {
      return const [];
    }
  }

  List<MediaItem> _parseTmdbList(dynamic data, MediaKind kind) {
    if (data is! Map<String, dynamic>) return const [];
    final results = data['results'] as List<dynamic>? ?? const [];
    final out = <MediaItem>[];
    for (var i = 0; i < results.length; i++) {
      final raw = results[i];
      if (raw is! Map<String, dynamic>) continue;
      final tmdbId = raw['id']?.toString() ?? '';
      final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
      if (tmdbId.isEmpty || title.isEmpty) continue;

      final dateRaw =
          (raw['release_date'] ?? raw['first_air_date'] ?? '').toString();
      final ym = RegExp(r'^(\d{4})').firstMatch(dateRaw);
      final year = ym?.group(1);

      final posterPath = raw['poster_path']?.toString();
      final backdropPath = raw['backdrop_path']?.toString();
      final poster = posterPath != null && posterPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w500$posterPath'
          : null;
      final backdrop = backdropPath != null && backdropPath.isNotEmpty
          ? 'https://image.tmdb.org/t/p/w1280$backdropPath'
          : poster;

      final voteAvg = (raw['vote_average'] as num?)?.toDouble();
      final rating = (voteAvg != null && voteAvg > 0)
          ? (voteAvg * 10).roundToDouble() / 10.0
          : null;
      final overview = raw['overview']?.toString().trim();
      final genreIds = (raw['genre_ids'] as List<dynamic>? ?? const [])
          .whereType<num>()
          .map((id) => _tmdbGenreNames[id.toInt()])
          .whereType<String>()
          .toList();

      out.add(
        MediaItem(
          id: 'tmdb_${kind == MediaKind.series ? 'tv' : 'movie'}_$tmdbId',
          matchKey: MediaFilenameParser.normalizedMatchKey(title, year),
          title: title,
          kind: kind,
          year: year,
          posterUrl: poster,
          backdropUrl: backdrop,
          overview: (overview == null || overview.isEmpty) ? null : overview,
          genres: genreIds.isNotEmpty ? genreIds : [kind.label],
          rating: rating,
          popularityScore: 24 - i,
          isTrending: true,
          sources: const [],
          detailLoaded: false,
        ),
      );
    }
    return out;
  }

  /// Fetches latest OTT streaming releases from Watchmode `/v1/releases/`.
  Future<List<MediaItem>> fetchWatchmodeReleases(String rawWatchmodeKey) async {
    final apiKey = rawWatchmodeKey.trim();
    if (apiKey.isEmpty) return const [];

    try {
      final data = await transport.getJson(
        '$_watchmodeBase/releases/?apiKey=${Uri.encodeQueryComponent(apiKey)}&limit=24',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (data is! Map<String, dynamic>) return const [];
      final releases = data['releases'] as List<dynamic>? ?? const [];

      final out = <MediaItem>[];
      final seen = <String>{};
      for (var i = 0; i < releases.length && out.length < 20; i++) {
        final raw = releases[i];
        if (raw is! Map<String, dynamic>) continue;
        final wmId = raw['id']?.toString() ?? '';
        final title = (raw['title'] ?? '').toString().trim();
        if (wmId.isEmpty || title.isEmpty) continue;

        final rawType = (raw['type'] ?? '').toString().toLowerCase();
        final kind =
            rawType.contains('tv') ? MediaKind.series : MediaKind.movie;

        final imdbRaw = (raw['imdb_id'] ?? '').toString().trim();
        final imdbId = imdbRaw.isEmpty ? null : imdbRaw;

        final releaseDate = (raw['source_release_date'] ?? '').toString();
        final ym = RegExp(r'^(\d{4})').firstMatch(releaseDate);
        final year = ym?.group(1);

        final matchKey = MediaFilenameParser.normalizedMatchKey(title, year);
        final dedupKey = imdbId ?? '${kind.name}:$matchKey';
        if (!seen.add(dedupKey)) continue;

        final rawPoster = raw['poster_url']?.toString().trim();
        final upgradedPoster = rawPoster != null && rawPoster.isNotEmpty
            ? rawPoster.replaceFirst(
                RegExp(r'/(?:w92|w154|w185|w342)/'),
                '/w500/',
              )
            : null;
        final sourceName = (raw['source_name'] ?? '').toString().trim();

        out.add(
          MediaItem(
            id: 'wm_$wmId',
            matchKey: matchKey,
            title: title,
            kind: kind,
            year: year,
            posterUrl: upgradedPoster,
            backdropUrl: upgradedPoster,
            genres: sourceName.isNotEmpty ? [sourceName] : [kind.label],
            imdbId: imdbId,
            popularityScore: 20 - i,
            isRecent: true,
            sources: const [],
            detailLoaded: false,
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Resolves official Watchmode streaming links, trailer URL & critic score
  /// for a title (cached in-memory per session).
  Future<WatchmodeInsight?> fetchWatchmodeInsight({
    required MediaItem item,
    required String watchmodeApiKey,
  }) async {
    final apiKey = watchmodeApiKey.trim();
    if (apiKey.isEmpty) return null;

    final cacheKey =
        '${item.kind.name}:${item.imdbId ?? item.matchKey}:${item.title.toLowerCase()}';
    if (_watchmodeCache.containsKey(cacheKey)) {
      return _watchmodeCache[cacheKey];
    }

    try {
      int? wmId;
      final cleanImdb = item.imdbId?.trim() ?? '';
      if (cleanImdb.isNotEmpty) {
        wmId = await _searchWatchmodeId(
          apiKey: apiKey,
          searchField: 'imdb_id',
          searchValue: cleanImdb,
          preferredKind: item.kind,
        );
      }
      wmId ??= await _searchWatchmodeId(
        apiKey: apiKey,
        searchField: 'name',
        searchValue: item.title,
        preferredKind: item.kind,
      );
      if (wmId == null) {
        _watchmodeCache[cacheKey] = null;
        return null;
      }

      final detail = await transport.getJson(
        '$_watchmodeBase/title/$wmId/details/?apiKey=${Uri.encodeQueryComponent(apiKey)}&append_to_response=sources',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (detail is! Map<String, dynamic>) {
        _watchmodeCache[cacheKey] = null;
        return null;
      }

      final rawTrailer = detail['trailer']?.toString().trim();
      final trailerUrl = (rawTrailer != null &&
              (rawTrailer.startsWith('http://') ||
                  rawTrailer.startsWith('https://')))
          ? rawTrailer
          : null;
      final criticScore = (detail['critic_score'] as num?)?.round();
      final userRating = (detail['user_rating'] as num?)?.toDouble();

      final rawSources = detail['sources'] as List<dynamic>? ?? const [];
      const typePriority = {'free': 0, 'sub': 1, 'tve': 2, 'rent': 3, 'buy': 4};
      final sorted = rawSources.whereType<Map<String, dynamic>>().toList()
        ..sort((a, b) {
          final pa =
              typePriority[(a['type'] ?? '').toString().toLowerCase()] ?? 9;
          final pb =
              typePriority[(b['type'] ?? '').toString().toLowerCase()] ?? 9;
          return pa.compareTo(pb);
        });

      final links = <WatchProviderLink>[];
      final seenNames = <String>{};
      for (final src in sorted) {
        if (links.length >= 8) break;
        final name = (src['name'] ?? '').toString().trim();
        final type = (src['type'] ?? '').toString().trim();
        final webUrl = (src['web_url'] ?? '').toString().trim();
        if (name.isEmpty ||
            (!webUrl.startsWith('http://') && !webUrl.startsWith('https://'))) {
          continue;
        }
        if (!seenNames.add(name.toLowerCase())) continue;
        links.add(
          WatchProviderLink(
            name: name,
            type: type.isEmpty ? 'sub' : type,
            webUrl: webUrl,
            region: src['region']?.toString(),
            format: src['format']?.toString(),
          ),
        );
      }

      final insight = WatchmodeInsight(
        watchmodeId: wmId,
        trailerUrl: trailerUrl,
        criticScore: criticScore,
        userRating: userRating,
        sources: links,
      );
      _watchmodeCache[cacheKey] = insight;
      return insight;
    } catch (_) {
      return null;
    }
  }

  Future<int?> _searchWatchmodeId({
    required String apiKey,
    required String searchField,
    required String searchValue,
    required MediaKind preferredKind,
  }) async {
    final data = await transport.getJson(
      '$_watchmodeBase/search/?apiKey=${Uri.encodeQueryComponent(apiKey)}&search_field=$searchField&search_value=${Uri.encodeQueryComponent(searchValue)}',
      timeoutMs: 6000,
      directIfCorsSupported: true,
    );
    if (data is! Map<String, dynamic>) return null;
    final list = (data['title_results'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    if (list.isEmpty) return null;

    final wantTv = preferredKind != MediaKind.movie;
    for (final hit in list) {
      final type = (hit['type'] ?? '').toString().toLowerCase();
      final isTv = type.contains('tv');
      if (isTv == wantTv && hit['id'] is num) {
        return (hit['id'] as num).toInt();
      }
    }
    final firstId = list.first['id'];
    return firstId is num ? firstId.toInt() : null;
  }

  /// Fetches similar title recommendations via TasteDive first, falling back
  /// seamlessly to TMDB `/recommendations` when TasteDive is blocked or empty.
  Future<List<SimilarTitleItem>> fetchSimilarTitles({
    required MediaItem item,
    String tasteDiveApiKey = '',
    String tmdbApiKey = '',
  }) async {
    final tdKey = tasteDiveApiKey.trim();
    final tmdbKey = MetadataEnricherService.normalizeTmdbApiKey(tmdbApiKey);
    if (tdKey.isEmpty && tmdbKey.isEmpty) return const [];

    final cacheKey = '${item.kind.name}:${item.matchKey}:${tdKey.isNotEmpty}:${tmdbKey.isNotEmpty}';
    if (_similarCache.containsKey(cacheKey)) {
      return _similarCache[cacheKey]!;
    }

    var results = const <SimilarTitleItem>[];
    if (tdKey.isNotEmpty) {
      results = await _fetchViaTasteDive(item, tdKey);
      if (results.isNotEmpty && tmdbKey.isNotEmpty) {
        results = await _enrichSimilarPostersWithTmdb(results, tmdbKey);
      }
    }
    if (results.isEmpty && tmdbKey.isNotEmpty) {
      results = await _fetchViaTmdbRecommendations(item, tmdbKey);
    }

    _similarCache[cacheKey] = results;
    return results;
  }

  Future<List<SimilarTitleItem>> _enrichSimilarPostersWithTmdb(
    List<SimilarTitleItem> items,
    String apiKey,
  ) async {
    final enriched = await Future.wait(
      items.take(10).map((sim) async {
        if (sim.posterUrl != null && sim.posterUrl!.isNotEmpty) return sim;
        try {
          final typePath = sim.kind == MediaKind.movie ? 'movie' : 'tv';
          final data = await transport.getJson(
            'https://api.themoviedb.org/3/search/$typePath?api_key=${Uri.encodeQueryComponent(apiKey)}&query=${Uri.encodeComponent(sim.title)}',
            timeoutMs: 4000,
            directIfCorsSupported: true,
          );
          if (data is! Map<String, dynamic>) return sim;
          final hits = (data['results'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          if (hits.isEmpty) return sim;

          final lowerTarget = sim.title.trim().toLowerCase();
          var chosen = hits.first;
          for (final h in hits) {
            final name = (h['title'] ?? h['name'] ?? '').toString().trim().toLowerCase();
            if (name == lowerTarget) {
              chosen = h;
              break;
            }
          }

          final posterPath = chosen['poster_path']?.toString();
          final posterUrl = (posterPath != null && posterPath.isNotEmpty)
              ? 'https://image.tmdb.org/t/p/w500$posterPath'
              : sim.posterUrl;
          final dateRaw =
              (chosen['release_date'] ?? chosen['first_air_date'] ?? '')
                  .toString();
          final ym = RegExp(r'^(\d{4})').firstMatch(dateRaw);
          final year = sim.year ?? ym?.group(1);
          final voteAvg = (chosen['vote_average'] as num?)?.toDouble();
          final rating = sim.rating ??
              ((voteAvg != null && voteAvg > 0)
                  ? (voteAvg * 10).roundToDouble() / 10.0
                  : null);
          final ov = chosen['overview']?.toString().trim();

          return SimilarTitleItem(
            title: sim.title,
            kind: sim.kind,
            year: year,
            posterUrl: posterUrl,
            overview: (sim.overview != null && sim.overview!.isNotEmpty)
                ? sim.overview
                : ((ov != null && ov.isNotEmpty) ? ov : null),
            rating: rating,
            trailerUrl: sim.trailerUrl,
            sourceLabel: sim.sourceLabel,
          );
        } catch (_) {
          return sim;
        }
      }),
    );
    return enriched;
  }

  Future<List<SimilarTitleItem>> _fetchViaTasteDive(
    MediaItem item,
    String apiKey,
  ) async {
    try {
      final tdType = item.kind == MediaKind.movie ? 'movie' : 'show';
      final data = await transport.getJson(
        '$_tasteDiveBase?q=${Uri.encodeQueryComponent(item.title)}&type=$tdType&info=1&limit=10&k=${Uri.encodeQueryComponent(apiKey)}',
        timeoutMs: 6000,
        directIfCorsSupported: true,
      );
      final rawList = _extractTasteDiveResults(data);
      if (rawList == null || rawList.isEmpty) return const [];

      final out = <SimilarTitleItem>[];
      for (final raw in rawList) {
        if (raw is! Map<String, dynamic>) continue;
        final name = (raw['Name'] ?? raw['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final rawType = (raw['Type'] ?? raw['type'] ?? tdType).toString().toLowerCase();
        final kind = rawType == 'show' ? MediaKind.series : MediaKind.movie;
        final teaser = (raw['wTeaser'] ?? raw['wteaser'])?.toString().trim();
        final yUrl = (raw['yUrl'] ?? raw['yurl'])?.toString().trim();
        out.add(
          SimilarTitleItem(
            title: name,
            kind: kind,
            overview: (teaser != null && teaser.isNotEmpty) ? teaser : null,
            trailerUrl: (yUrl != null && yUrl.startsWith('http')) ? yUrl : null,
            sourceLabel: 'TasteDive',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  Future<List<SimilarTitleItem>> _fetchViaTmdbRecommendations(
    MediaItem item,
    String apiKey,
  ) async {
    try {
      final typePath = item.kind == MediaKind.movie ? 'movie' : 'tv';
      final searchData = await transport.getJson(
        'https://api.themoviedb.org/3/search/$typePath?api_key=${Uri.encodeQueryComponent(apiKey)}&query=${Uri.encodeComponent(item.title)}',
        timeoutMs: 5500,
        directIfCorsSupported: true,
      );
      if (searchData is! Map<String, dynamic>) return const [];
      final hits = (searchData['results'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (hits.isEmpty) return const [];

      final targetYear = item.year?.trim();
      Map<String, dynamic> chosen = hits.first;
      if (targetYear != null && targetYear.isNotEmpty) {
        for (final h in hits) {
          final date =
              (h['release_date'] ?? h['first_air_date'] ?? '').toString();
          if (date.startsWith(targetYear)) {
            chosen = h;
            break;
          }
        }
      }
      final tmdbId = chosen['id']?.toString() ?? '';
      if (tmdbId.isEmpty) return const [];

      final recData = await transport.getJson(
        'https://api.themoviedb.org/3/$typePath/$tmdbId/recommendations?api_key=${Uri.encodeQueryComponent(apiKey)}',
        timeoutMs: 5500,
        directIfCorsSupported: true,
      );
      if (recData is! Map<String, dynamic>) return const [];
      final recList = recData['results'] as List<dynamic>? ?? const [];

      final out = <SimilarTitleItem>[];
      for (final raw in recList.take(10)) {
        if (raw is! Map<String, dynamic>) continue;
        final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final dateRaw =
            (raw['release_date'] ?? raw['first_air_date'] ?? '').toString();
        final ym = RegExp(r'^(\d{4})').firstMatch(dateRaw);
        final posterPath = raw['poster_path']?.toString();
        final voteAvg = (raw['vote_average'] as num?)?.toDouble();
        final rating = (voteAvg != null && voteAvg > 0)
            ? (voteAvg * 10).roundToDouble() / 10.0
            : null;
        final overview = raw['overview']?.toString().trim();
        out.add(
          SimilarTitleItem(
            title: title,
            kind: item.kind == MediaKind.movie
                ? MediaKind.movie
                : MediaKind.series,
            year: ym?.group(1),
            posterUrl: posterPath != null && posterPath.isNotEmpty
                ? 'https://image.tmdb.org/t/p/w500$posterPath'
                : null,
            overview: (overview != null && overview.isNotEmpty) ? overview : null,
            rating: rating,
            sourceLabel: 'TMDB',
          ),
        );
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// Fetches live autocomplete suggestions from TMDB `/3/search/multi`
  /// (movies & TV shows only, cached in-memory per query).
  Future<List<SearchSuggestion>> fetchTmdbSuggestions(
    String query, {
    required String tmdbApiKey,
    int limit = 8,
  }) async {
    final trimmed = query.trim();
    final apiKey = MetadataEnricherService.normalizeTmdbApiKey(tmdbApiKey);
    if (trimmed.length < 2 || apiKey.isEmpty) return const [];

    final cacheKey = trimmed.toLowerCase();
    final cached = _suggestCache[cacheKey];
    if (cached != null) {
      return cached.take(limit).toList();
    }

    try {
      final data = await transport.getJson(
        'https://api.themoviedb.org/3/search/multi?api_key=${Uri.encodeQueryComponent(apiKey)}&query=${Uri.encodeComponent(trimmed)}&include_adult=false',
        timeoutMs: 4000,
        directIfCorsSupported: true,
      );
      if (data is! Map<String, dynamic>) return const [];
      final rawList = data['results'] as List<dynamic>? ?? const [];

      final out = <SearchSuggestion>[];
      final seen = <String>{};
      for (final raw in rawList) {
        if (out.length >= limit) break;
        if (raw is! Map<String, dynamic>) continue;
        final mediaType = (raw['media_type'] ?? '').toString().toLowerCase();
        if (mediaType != 'movie' && mediaType != 'tv') continue;

        final title = (raw['title'] ?? raw['name'] ?? '').toString().trim();
        if (title.isEmpty) continue;

        final kind =
            mediaType == 'tv' ? MediaKind.series : MediaKind.movie;
        if (!seen.add('${kind.name}:${title.toLowerCase()}')) continue;

        final dateRaw =
            (raw['release_date'] ?? raw['first_air_date'] ?? '').toString();
        final ym = RegExp(r'^(\d{4})').firstMatch(dateRaw);
        final posterPath = raw['poster_path']?.toString();
        final voteAvg = (raw['vote_average'] as num?)?.toDouble();
        final rating = (voteAvg != null && voteAvg > 0)
            ? (voteAvg * 10).roundToDouble() / 10.0
            : null;
        final overview = raw['overview']?.toString().trim();

        out.add(
          SearchSuggestion(
            title: title,
            kind: kind,
            year: ym?.group(1),
            posterUrl: (posterPath != null && posterPath.isNotEmpty)
                ? 'https://image.tmdb.org/t/p/w500$posterPath'
                : null,
            rating: rating,
            overview:
                (overview != null && overview.isNotEmpty) ? overview : null,
          ),
        );
      }

      if (_suggestCache.length >= 60) {
        _suggestCache.remove(_suggestCache.keys.first);
      }
      _suggestCache[cacheKey] = out;
      return out;
    } catch (_) {
      return const [];
    }
  }
}
