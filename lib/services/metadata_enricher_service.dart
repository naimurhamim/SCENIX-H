import 'dart:convert';

import '../models/media_item.dart';
import 'bdix_transport.dart';

class _CachedMeta {
  const _CachedMeta({
    this.imdbId,
    this.poster,
    this.backdrop,
    this.overview,
    this.rating,
    this.runtime,
    this.genres = const [],
    this.cast = const [],
    this.directors = const [],
    this.hasOfficialImdbRating = false,
  });

  final String? imdbId;
  final String? poster;
  final String? backdrop;
  final String? overview;
  final double? rating;
  final String? runtime;
  final List<String> genres;
  final List<String> cast;
  final List<String> directors;
  final bool hasOfficialImdbRating;
}

/// Enriches catalog items with IMDb IDs, ratings, high-res posters/backdrops,
/// cast, directors, and runtime on top of BDIX server feeds.
///
/// Waterfall: Jikan (Anime) & TMDB (when key set) -> keyless Cinemeta -> OMDb
/// fallback / official IMDb rating refinement. Local BDIX posters remain untouched.
class MetadataEnricherService {
  MetadataEnricherService({required this.transport});

  final BdixTransport transport;
  final Map<String, _CachedMeta?> _cache = {};

  static const String _cinemetaBase = 'https://v3-cinemeta.strem.io';
  static const String _omdbBase = 'https://www.omdbapi.com';

  /// Clears cached metadata hits and negative misses (for example after saving
  /// new TMDB/OMDb API keys in Settings).
  void clearCache() => _cache.clear();

  /// Tests whether [rawKey] (v3 API key or JWT Read Access Token) successfully
  /// authenticates against TMDB `/3/configuration`.
  Future<({bool ok, String message})> verifyTmdbKey(String rawKey) async {
    final trimmed = rawKey.trim();
    if (trimmed.isEmpty) {
      return (
        ok: false,
        message: 'Please paste a TMDB v3 API Key or Read Access Token.',
      );
    }
    final apiKey = normalizeTmdbApiKey(trimmed);
    try {
      final data = await transport.getJson(
        'https://api.themoviedb.org/3/configuration?api_key=${Uri.encodeQueryComponent(apiKey)}',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (data is Map<String, dynamic> && data['images'] is Map) {
        return (
          ok: true,
          message: trimmed.startsWith('eyJ')
              ? 'Read Access Token decoded & connected to TMDB'
              : 'Connected to TMDB API v3',
        );
      }
      if (data is Map<String, dynamic> && data['status_message'] != null) {
        return (ok: false, message: data['status_message'].toString());
      }
      return (
        ok: false,
        message: 'TMDB rejected this key (401) or network unreachable.',
      );
    } catch (e) {
      return (ok: false, message: 'TMDB connection failed: $e');
    }
  }

  /// Tests whether [rawKey] successfully authenticates against OMDb using a
  /// public IMDb title lookup (`tt1375666`).
  Future<({bool ok, String message})> verifyOmdbKey(String rawKey) async {
    final apiKey = rawKey.trim();
    if (apiKey.isEmpty) {
      return (ok: false, message: 'Please paste your OMDb API Key.');
    }
    try {
      final data = await transport.getJson(
        '$_omdbBase/?i=tt1375666&apikey=${Uri.encodeQueryComponent(apiKey)}',
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (data is Map<String, dynamic> && data['Response'] == 'True') {
        return (ok: true, message: 'Connected to OMDb API');
      }
      if (data is Map<String, dynamic> && data['Error'] != null) {
        return (ok: false, message: data['Error'].toString());
      }
      return (
        ok: false,
        message: 'OMDb rejected this key (401) or network unreachable.',
      );
    } catch (e) {
      return (ok: false, message: 'OMDb connection failed: $e');
    }
  }

  /// Accepts either a plain 32-char TMDB v3 API key or a JWT Read Access Token
  /// (`eyJ...`) and extracts its `aud` v3 key seamlessly.
  static String normalizeTmdbApiKey(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('eyJ')) {
      final parts = trimmed.split('.');
      if (parts.length == 3) {
        try {
          final payload = utf8.decode(
            base64Url.decode(base64Url.normalize(parts[1])),
          );
          final decoded = jsonDecode(payload);
          if (decoded is Map<String, dynamic>) {
            final aud = decoded['aud']?.toString().trim() ?? '';
            if (aud.isNotEmpty) return aud;
          }
        } catch (_) {}
      }
    }
    return trimmed;
  }

  static String _normalizeForScore(String s) {
    return s
        .toLowerCase()
        .replaceAll('&', ' and ')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  static int? _extractCandidateYear(Map<String, dynamic> meta) {
    final raw = (meta['releaseInfo'] ?? meta['year'] ?? '').toString();
    final match = RegExp(r'\b(19\d\d|20\d\d)\b').firstMatch(raw);
    return match != null ? int.tryParse(match.group(1)!) : null;
  }

  static double _wordOverlap(String a, String b) {
    final wordsA = a.split(' ').where((w) => w.isNotEmpty).toSet();
    final wordsB = b.split(' ').where((w) => w.isNotEmpty).toSet();
    if (wordsA.isEmpty || wordsB.isEmpty) return 0.0;
    var shared = 0;
    for (final w in wordsA) {
      if (wordsB.contains(w)) shared++;
    }
    final maxLen = wordsA.length > wordsB.length ? wordsA.length : wordsB.length;
    return shared / maxLen;
  }

  /// Selects the strongest Cinemeta candidate using title word overlap and
  /// release year proximity so matching a year alone never picks a wrong movie.
  static Map<String, dynamic>? pickBestCinemetaMatch(
    List<Map<String, dynamic>> candidates,
    String title, {
    String? year,
  }) {
    final normQuery = _normalizeForScore(title);
    if (normQuery.isEmpty || candidates.isEmpty) return null;
    final targetYear = year != null ? int.tryParse(year.trim()) : null;

    Map<String, dynamic>? best;
    var bestScore = -1;

    for (final cand in candidates.take(12)) {
      final candName = (cand['name'] ?? '').toString();
      final normCand = _normalizeForScore(candName);
      if (normCand.isEmpty) continue;

      final overlap = _wordOverlap(normCand, normQuery);
      var nameScore = 0;
      if (normCand == normQuery) {
        nameScore = 10;
      } else if ((normCand.startsWith('$normQuery ') ||
              normQuery.startsWith('$normCand ')) &&
          overlap >= 0.5) {
        nameScore = 5;
      } else if (overlap >= 0.75) {
        nameScore = 4;
      }
      if (nameScore == 0) continue;

      var totalScore = nameScore;
      final candYear = _extractCandidateYear(cand);
      if (targetYear != null && candYear != null) {
        final diff = (candYear - targetYear).abs();
        totalScore += diff == 0 ? 6 : (diff == 1 ? 3 : -8);
      }

      if (totalScore > bestScore) {
        best = cand;
        bestScore = totalScore;
      }
    }

    return bestScore >= 4 ? best : null;
  }

  String? _upgradeHttps(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://')) {
      return 'https://${trimmed.substring(7)}';
    }
    return trimmed;
  }

  Future<MediaItem> enrichIfNeeded(
    MediaItem item, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    bool ensureImdbMetadata = false,
    bool refineImdbRating = false,
    bool upgradeExistingMetadata = false,
  }) async {
    final cleanTmdb = normalizeTmdbApiKey(tmdbApiKey);
    final cleanOmdb = omdbApiKey.trim();

    bool needsMore(MediaItem m) {
      final hasPoster = m.posterUrl != null && m.posterUrl!.isNotEmpty;
      if (!hasPoster) return true;
      if (upgradeExistingMetadata) {
        final hasWidescreenBackdrop = m.backdropUrl != null &&
            m.backdropUrl!.isNotEmpty &&
            m.backdropUrl != m.posterUrl;
        final hasImdb = m.imdbId != null && m.imdbId!.isNotEmpty;
        final hasOverview = m.overview != null && m.overview!.trim().isNotEmpty;
        if (!hasWidescreenBackdrop ||
            !hasImdb ||
            m.rating == null ||
            !hasOverview ||
            m.cast.isEmpty) {
          return true;
        }
      }
      if (!ensureImdbMetadata) return false;
      final hasImdb = m.imdbId != null && m.imdbId!.isNotEmpty;
      return !hasImdb || m.rating == null;
    }

    var current = item;
    final cacheKey = '${item.kind.name}:${item.matchKey}';
    if (_cache.containsKey(cacheKey)) {
      final cached = _cache[cacheKey];
      if (cached == null) {
        if (cleanTmdb.isEmpty && cleanOmdb.isEmpty) return item;
      } else {
        current = _applyCached(
          current,
          cached,
          preferCachedRating: refineImdbRating && cached.hasOfficialImdbRating,
        );
        final stillNeedsRefine = refineImdbRating &&
            cleanOmdb.isNotEmpty &&
            current.imdbId != null &&
            current.imdbId!.isNotEmpty &&
            !cached.hasOfficialImdbRating;
        if (!needsMore(current) && !stillNeedsRefine) {
          return current;
        }
      }
    }

    if (!needsMore(current) &&
        !(refineImdbRating &&
            cleanOmdb.isNotEmpty &&
            current.imdbId != null &&
            current.imdbId!.isNotEmpty)) {
      return current;
    }

    // 1. Anime: Jikan first, then Cinemeta -> TMDB -> OMDb
    if (current.kind == MediaKind.anime) {
      final jikan = await _enrichViaJikan(current);
      if (jikan != null) current = jikan;
      if (needsMore(current)) {
        final cine = await _enrichViaCinemeta(current);
        if (cine != null) current = cine;
      }
      if (needsMore(current) && cleanTmdb.isNotEmpty) {
        final tmdb = await _enrichViaTmdb(current, cleanTmdb);
        if (tmdb != null) current = tmdb;
      }
      final wantOmdbForAnime = cleanOmdb.isNotEmpty &&
          (needsMore(current) ||
              (refineImdbRating &&
                  current.imdbId != null &&
                  current.imdbId!.isNotEmpty &&
                  _cache[cacheKey]?.hasOfficialImdbRating != true));
      if (wantOmdbForAnime) {
        final omdb = await _enrichViaOmdb(
          current,
          cleanOmdb,
          imdbId: current.imdbId,
          preferOmdbRating: refineImdbRating,
        );
        if (omdb != null) current = omdb;
      }
      if (identical(current, item) && !_cache.containsKey(cacheKey)) {
        _cache[cacheKey] = null;
      }
      return current;
    }

    // 2. Movies / Series: TMDB (when key set) -> keyless Cinemeta -> OMDb
    if (cleanTmdb.isNotEmpty) {
      final tmdb = await _enrichViaTmdb(current, cleanTmdb);
      if (tmdb != null) current = tmdb;
    }
    if (needsMore(current)) {
      final cine = await _enrichViaCinemeta(current);
      if (cine != null) current = cine;
    }
    final wantOmdb = cleanOmdb.isNotEmpty &&
        (needsMore(current) ||
            (refineImdbRating &&
                current.imdbId != null &&
                current.imdbId!.isNotEmpty &&
                _cache[cacheKey]?.hasOfficialImdbRating != true));
    if (wantOmdb) {
      final omdb = await _enrichViaOmdb(
        current,
        cleanOmdb,
        imdbId: current.imdbId,
        preferOmdbRating: refineImdbRating,
      );
      if (omdb != null) current = omdb;
    }

    if (!needsMore(current) || current.posterUrl != item.posterUrl) {
      return current;
    }
    _cache.putIfAbsent(cacheKey, () => null);
    return current;
  }

  MediaItem _storeAndApplyCache(
    MediaItem item,
    _CachedMeta incoming, {
    bool preferIncomingRating = false,
  }) {
    final cacheKey = '${item.kind.name}:${item.matchKey}';
    final prev = _cache[cacheKey];
    final prevIsWidescreenBackdrop = prev != null &&
        prev.backdrop != null &&
        prev.backdrop!.isNotEmpty &&
        prev.backdrop != prev.poster;
    final incomingIsWidescreenBackdrop = incoming.backdrop != null &&
        incoming.backdrop!.isNotEmpty &&
        incoming.backdrop != incoming.poster;
    final mergedBackdrop = prevIsWidescreenBackdrop
        ? prev.backdrop
        : (incomingIsWidescreenBackdrop
            ? incoming.backdrop
            : (prev?.backdrop ?? incoming.backdrop));
    final merged = prev == null
        ? incoming
        : _CachedMeta(
            imdbId: incoming.imdbId ?? prev.imdbId,
            poster: prev.poster ?? incoming.poster,
            backdrop: mergedBackdrop,
            overview: (prev.overview != null && prev.overview!.isNotEmpty)
                ? prev.overview
                : incoming.overview,
            rating: preferIncomingRating
                ? (incoming.rating ?? prev.rating)
                : (prev.rating ?? incoming.rating),
            runtime: (prev.runtime != null && prev.runtime!.isNotEmpty)
                ? prev.runtime
                : incoming.runtime,
            genres: {...prev.genres, ...incoming.genres}.toList(),
            cast: prev.cast.isNotEmpty ? prev.cast : incoming.cast,
            directors:
                prev.directors.isNotEmpty ? prev.directors : incoming.directors,
            hasOfficialImdbRating:
                prev.hasOfficialImdbRating || incoming.hasOfficialImdbRating,
          );
    _cache[cacheKey] = merged;
    return _applyCached(
      item,
      merged,
      preferCachedRating: preferIncomingRating,
    );
  }

  MediaItem _applyCached(
    MediaItem item,
    _CachedMeta m, {
    bool preferCachedRating = false,
  }) {
    final existingPoster =
        (item.posterUrl != null && item.posterUrl!.isNotEmpty)
            ? item.posterUrl
            : null;
    final existingBackdrop =
        (item.backdropUrl != null && item.backdropUrl!.isNotEmpty)
            ? item.backdropUrl
            : null;
    final cachedHasWidescreenBackdrop =
        m.backdrop != null && m.backdrop!.isNotEmpty && m.backdrop != m.poster;
    final itemHasWidescreenBackdrop =
        existingBackdrop != null && existingBackdrop != existingPoster;
    final chosenBackdrop = itemHasWidescreenBackdrop
        ? existingBackdrop
        : (cachedHasWidescreenBackdrop
            ? m.backdrop
            : (m.backdrop ?? existingBackdrop ?? m.poster));
    return item.copyWith(
      imdbId: (item.imdbId != null && item.imdbId!.isNotEmpty)
          ? item.imdbId
          : m.imdbId,
      posterUrl: existingPoster ?? m.poster,
      backdropUrl: chosenBackdrop,
      overview: (item.overview == null || item.overview!.isEmpty)
          ? m.overview
          : item.overview,
      rating: preferCachedRating
          ? (m.rating ?? item.rating)
          : (item.rating ?? m.rating),
      watchTime: (item.watchTime == null || item.watchTime!.isEmpty)
          ? m.runtime
          : item.watchTime,
      genres: m.genres.isNotEmpty
          ? {...item.genres, ...m.genres}.toList()
          : item.genres,
      cast: m.cast.isNotEmpty ? m.cast : item.cast,
      directors: m.directors.isNotEmpty ? m.directors : item.directors,
    );
  }

  Future<MediaItem?> _enrichViaCinemeta(MediaItem item) async {
    try {
      final type = item.kind == MediaKind.movie ? 'movie' : 'series';
      final searchUrl =
          '$_cinemetaBase/catalog/$type/top/search=${Uri.encodeComponent(item.title)}.json';
      final searchJson = await transport.getJson(
        searchUrl,
        timeoutMs: 6500,
        directIfCorsSupported: true,
      );
      if (searchJson is! Map<String, dynamic>) return null;
      final metas = (searchJson['metas'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      final hit = pickBestCinemetaMatch(metas, item.title, year: item.year);
      if (hit == null) return null;

      final imdbId = (hit['id'] ?? '').toString().trim();
      Map<String, dynamic> full = hit;
      if (imdbId.isNotEmpty) {
        final fullJson = await transport.getJson(
          '$_cinemetaBase/meta/$type/$imdbId.json',
          timeoutMs: 6500,
          directIfCorsSupported: true,
        );
        if (fullJson is Map<String, dynamic> &&
            fullJson['meta'] is Map<String, dynamic>) {
          full = fullJson['meta'] as Map<String, dynamic>;
        }
      }

      final poster = _upgradeHttps(full['poster']?.toString());
      final backdrop = _upgradeHttps(full['background']?.toString());
      final overview = full['description']?.toString().trim();
      final ratingNum = double.tryParse((full['imdbRating'] ?? '').toString());
      final rating = (ratingNum != null && ratingNum > 0)
          ? (ratingNum * 10).roundToDouble() / 10.0
          : null;
      final runtime = full['runtime']?.toString().trim();

      final rawGenres = full['genres'] ?? full['genre'];
      final genres = rawGenres is List<dynamic>
          ? rawGenres.map((g) => g.toString()).where((g) => g.isNotEmpty).toList()
          : const <String>[];

      final rawCast = full['cast'];
      final cast = rawCast is List<dynamic>
          ? rawCast
              .map((c) => c.toString())
              .where((c) => c.isNotEmpty)
              .take(6)
              .toList()
          : const <String>[];

      final rawDirector = full['director'];
      final directors = rawDirector is List<dynamic>
          ? rawDirector
              .map((d) => d.toString())
              .where((d) => d.isNotEmpty)
              .take(2)
              .toList()
          : (rawDirector != null && rawDirector.toString().trim().isNotEmpty
              ? [rawDirector.toString().trim()]
              : const <String>[]);

      final cached = _CachedMeta(
        imdbId: imdbId.isEmpty ? null : imdbId,
        poster: poster,
        backdrop: backdrop,
        overview: (overview == null || overview.isEmpty) ? null : overview,
        rating: rating,
        runtime: (runtime == null || runtime.isEmpty) ? null : runtime,
        genres: genres,
        cast: cast,
        directors: directors,
        hasOfficialImdbRating: rating != null,
      );
      return _storeAndApplyCache(item, cached);
    } catch (_) {
      return null;
    }
  }

  Future<MediaItem?> _enrichViaJikan(MediaItem item) async {
    try {
      final url =
          'https://api.jikan.moe/v4/anime?q=${Uri.encodeQueryComponent(item.title)}&limit=1';
      final data = await transport.getJson(
        url,
        timeoutMs: 5000,
        directIfCorsSupported: true,
      );
      if (data is! Map<String, dynamic>) return null;
      final list = data['data'] as List<dynamic>? ?? const [];
      if (list.isEmpty || list.first is! Map<String, dynamic>) return null;
      final anime = list.first as Map<String, dynamic>;
      final images = anime['images'] as Map<String, dynamic>?;
      final jpg = images?['jpg'] as Map<String, dynamic>?;
      final poster =
          (jpg?['large_image_url'] ?? jpg?['image_url'])?.toString();
      final synopsis = anime['synopsis']?.toString();
      final score = (anime['score'] as num?)?.toDouble();
      final genres = (anime['genres'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((g) => (g['name'] ?? '').toString())
          .where((g) => g.isNotEmpty)
          .toList();

      final cached = _CachedMeta(
        poster: poster,
        backdrop: poster,
        overview: synopsis,
        rating: score,
        genres: genres,
      );
      return _storeAndApplyCache(item, cached);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic>? _pickBestTmdbMatch(
    List<Map<String, dynamic>> candidates,
    String title, {
    String? year,
  }) {
    final normQuery = _normalizeForScore(title);
    if (normQuery.isEmpty || candidates.isEmpty) return null;
    final targetYear = year != null ? int.tryParse(year.trim()) : null;

    Map<String, dynamic>? best;
    var bestScore = -1;

    for (final cand in candidates.take(10)) {
      final candTitle = (cand['title'] ?? cand['name'] ?? '').toString();
      final normCand = _normalizeForScore(candTitle);
      if (normCand.isEmpty) continue;

      final overlap = _wordOverlap(normCand, normQuery);
      var nameScore = 0;
      if (normCand == normQuery) {
        nameScore = 10;
      } else if ((normCand.startsWith('$normQuery ') ||
              normQuery.startsWith('$normCand ')) &&
          overlap >= 0.5) {
        nameScore = 5;
      } else if (overlap >= 0.75) {
        nameScore = 4;
      }
      if (nameScore == 0) continue;

      var totalScore = nameScore;
      final rawDate =
          (cand['release_date'] ?? cand['first_air_date'] ?? '').toString();
      final ym = RegExp(r'\b(19\d\d|20\d\d)\b').firstMatch(rawDate);
      final candYear = ym != null ? int.tryParse(ym.group(1)!) : null;
      if (targetYear != null && candYear != null) {
        final diff = (candYear - targetYear).abs();
        totalScore += diff == 0 ? 6 : (diff == 1 ? 3 : -8);
      }

      if (totalScore > bestScore) {
        best = cand;
        bestScore = totalScore;
      }
    }
    return bestScore >= 4 ? best : null;
  }

  Future<MediaItem?> _enrichViaTmdb(MediaItem item, String apiKey) async {
    try {
      final isSeries = item.kind == MediaKind.series;
      final typePath = isSeries ? 'tv' : 'movie';
      final cleanYear = item.year?.trim();
      final yearParam = (cleanYear != null && cleanYear.isNotEmpty)
          ? (isSeries
              ? '&first_air_date_year=$cleanYear'
              : '&year=$cleanYear')
          : '';
      final baseQuery =
          'https://api.themoviedb.org/3/search/$typePath?api_key=${Uri.encodeQueryComponent(apiKey)}&query=${Uri.encodeComponent(item.title)}';

      Future<List<Map<String, dynamic>>> fetchResults(String url) async {
        final data = await transport.getJson(
          url,
          timeoutMs: 5500,
          directIfCorsSupported: true,
        );
        if (data is! Map<String, dynamic>) return const [];
        return (data['results'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList();
      }

      var results = await fetchResults('$baseQuery$yearParam');
      if (results.isEmpty && yearParam.isNotEmpty) {
        results = await fetchResults(baseQuery);
      }
      final hit = _pickBestTmdbMatch(results, item.title, year: cleanYear);
      if (hit == null) return null;

      final tmdbId = hit['id']?.toString() ?? '';
      Map<String, dynamic> full = hit;
      if (tmdbId.isNotEmpty) {
        final detailJson = await transport.getJson(
          'https://api.themoviedb.org/3/$typePath/$tmdbId?api_key=${Uri.encodeQueryComponent(apiKey)}&append_to_response=external_ids,credits',
          timeoutMs: 5500,
          directIfCorsSupported: true,
        );
        if (detailJson is Map<String, dynamic>) {
          full = detailJson;
        }
      }

      final posterPath = full['poster_path']?.toString();
      final backdropPath = full['backdrop_path']?.toString();
      final poster =
          posterPath != null && posterPath.isNotEmpty
              ? 'https://image.tmdb.org/t/p/w500$posterPath'
              : null;
      final backdrop =
          backdropPath != null && backdropPath.isNotEmpty
              ? 'https://image.tmdb.org/t/p/w1280$backdropPath'
              : poster;
      final overview = full['overview']?.toString().trim();
      final voteAvg = (full['vote_average'] as num?)?.toDouble();
      final rating = (voteAvg != null && voteAvg > 0)
          ? (voteAvg * 10).roundToDouble() / 10.0
          : null;

      final externalIds = full['external_ids'] as Map<String, dynamic>?;
      final imdbRaw = (externalIds?['imdb_id'] ?? full['imdb_id'] ?? '').toString().trim();
      final imdbId = imdbRaw.isEmpty ? null : imdbRaw;

      String? runtime;
      final rawRuntime = full['runtime'] as num?;
      if (rawRuntime != null && rawRuntime > 0) {
        runtime = '${rawRuntime.round()} min';
      } else if (full['episode_run_time'] is List &&
          (full['episode_run_time'] as List).isNotEmpty) {
        final epMin = (full['episode_run_time'] as List).first;
        if (epMin is num && epMin > 0) runtime = '${epMin.round()} min';
      }

      final genres = (full['genres'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((g) => (g['name'] ?? '').toString().trim())
          .where((g) => g.isNotEmpty)
          .toList();

      final credits = full['credits'] as Map<String, dynamic>?;
      final cast = (credits?['cast'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map((c) => (c['name'] ?? '').toString().trim())
          .where((n) => n.isNotEmpty)
          .take(6)
          .toList();

      var directors = (credits?['crew'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .where((c) => c['job']?.toString() == 'Director')
          .map((c) => (c['name'] ?? '').toString().trim())
          .where((n) => n.isNotEmpty)
          .take(2)
          .toList();
      if (directors.isEmpty) {
        directors = (full['created_by'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((c) => (c['name'] ?? '').toString().trim())
            .where((n) => n.isNotEmpty)
            .take(2)
            .toList();
      }

      final cached = _CachedMeta(
        imdbId: imdbId,
        poster: poster,
        backdrop: backdrop,
        overview: (overview == null || overview.isEmpty) ? null : overview,
        rating: rating,
        runtime: runtime,
        genres: genres,
        cast: cast,
        directors: directors,
        hasOfficialImdbRating: false,
      );
      return _storeAndApplyCache(item, cached);
    } catch (_) {
      return null;
    }
  }

  String? _cleanOmdbVal(dynamic raw) {
    if (raw == null) return null;
    final trimmed = raw.toString().trim();
    if (trimmed.isEmpty || trimmed.toUpperCase() == 'N/A') return null;
    return trimmed;
  }

  List<String> _splitOmdbList(dynamic raw, {int? takeCount}) {
    final cleaned = _cleanOmdbVal(raw);
    if (cleaned == null) return const [];
    final parts = cleaned
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e.toUpperCase() != 'N/A');
    return takeCount != null ? parts.take(takeCount).toList() : parts.toList();
  }

  Future<MediaItem?> _enrichViaOmdb(
    MediaItem item,
    String apiKey, {
    String? imdbId,
    bool preferOmdbRating = false,
  }) async {
    try {
      final cleanImdb = imdbId?.trim() ?? '';
      Map<String, dynamic>? payload;

      Future<Map<String, dynamic>?> fetchOmdb(String url) async {
        final data = await transport.getJson(
          url,
          timeoutMs: 5500,
          directIfCorsSupported: true,
        );
        if (data is Map<String, dynamic> && data['Response'] == 'True') {
          return data;
        }
        return null;
      }

      if (cleanImdb.isNotEmpty) {
        payload = await fetchOmdb(
          '$_omdbBase/?i=${Uri.encodeQueryComponent(cleanImdb)}&plot=short&apikey=${Uri.encodeQueryComponent(apiKey)}',
        );
      }
      if (payload == null) {
        final typeParam = item.kind == MediaKind.series ? 'series' : 'movie';
        final baseUrl =
            '$_omdbBase/?t=${Uri.encodeComponent(item.title)}&type=$typeParam&plot=short&apikey=${Uri.encodeQueryComponent(apiKey)}';
        final cleanYear = item.year?.trim();
        if (cleanYear != null && cleanYear.isNotEmpty) {
          payload = await fetchOmdb('$baseUrl&y=${Uri.encodeQueryComponent(cleanYear)}');
        }
        payload ??= await fetchOmdb(baseUrl);
      }
      if (payload == null) return null;

      final resolvedImdb = _cleanOmdbVal(payload['imdbID']);
      final poster = _upgradeHttps(_cleanOmdbVal(payload['Poster']));
      final overview = _cleanOmdbVal(payload['Plot']);
      final ratingNum =
          double.tryParse(_cleanOmdbVal(payload['imdbRating']) ?? '');
      final rating = (ratingNum != null && ratingNum > 0)
          ? (ratingNum * 10).roundToDouble() / 10.0
          : null;
      final runtime = _cleanOmdbVal(payload['Runtime']);
      final genres = _splitOmdbList(payload['Genre']);
      final cast = _splitOmdbList(payload['Actors'], takeCount: 6);
      final directors = _splitOmdbList(payload['Director'], takeCount: 2);

      final cached = _CachedMeta(
        imdbId: resolvedImdb,
        poster: poster,
        backdrop: poster,
        overview: overview,
        rating: rating,
        runtime: runtime,
        genres: genres,
        cast: cast,
        directors: directors,
        hasOfficialImdbRating: rating != null,
      );
      return _storeAndApplyCache(
        item,
        cached,
        preferIncomingRating: preferOmdbRating,
      );
    } catch (_) {
      return null;
    }
  }
}
