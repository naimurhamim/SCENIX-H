import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/bdix_server.dart';
import '../models/media_item.dart';
import '../services/catalog_aggregator_service.dart';
import '../services/discovery_service.dart';
import '../services/storage_service.dart';
import '../utils/media_filename_parser.dart';

/// Quick audio/subtitle/type pill filter for Home & Catalog views.
enum QuickFilterMode {
  all('All'),
  dubbed('Dubbed / Dual Audio'),
  subbed('With Subtitles'),
  movies('Movies'),
  series('Series'),
  anime('Anime');

  const QuickFilterMode(this.label);
  final String label;
}

/// Manages unified catalog rows, genre slices, cross-server search, watchlist,
/// and on-demand stream/episode hydration.
class CatalogProvider extends ChangeNotifier {
  CatalogProvider({
    required this.aggregator,
    required this.storage,
  });

  final CatalogAggregatorService aggregator;
  final StorageService storage;
  late final DiscoveryService discovery =
      DiscoveryService(transport: aggregator.transport);

  List<MediaItem> _items = const [];
  List<MediaItem> _tmdbTrending = const [];
  List<MediaItem> _watchmodeReleases = const [];
  List<String> _genres = const [];
  List<MediaItem> _watchlist = const [];
  List<String> _recentSearches = const [];
  QuickFilterMode _quickFilter = QuickFilterMode.all;

  bool _isLoading = false;
  bool _isLoadingMore = false;
  bool _isSearching = false;
  bool _isEnrichingCatalog = false;
  int _searchSeq = 0;
  String? _error;
  List<MediaItem> _searchResults = const [];
  String _lastSearchQuery = '';
  DateTime? _lastSyncedAt;

  final Map<String, List<int>> _bucketIndex = {};
  final Map<String, int> _nextPageByScope = {};
  final Map<String, int> _remoteTotalByScope = {};
  final Set<String> _exhaustedScopes = {};

  final Set<String> _lazyRequestedKeys = {};
  final List<({MediaItem item, String tmdbKey, String omdbKey})> _lazyQueue =
      [];
  int _lazyActiveWorkers = 0;
  Timer? _lazyPersistTimer;

  List<MediaItem> get items => _items;
  List<MediaItem> get tmdbTrending => _tmdbTrending;
  List<MediaItem> get watchmodeReleases => _watchmodeReleases;
  List<String> get genres => _genres;
  List<MediaItem> get watchlist => _watchlist;
  List<String> get recentSearches => _recentSearches;
  QuickFilterMode get quickFilter => _quickFilter;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  bool get isSearching => _isSearching;
  bool get isEnrichingCatalog => _isEnrichingCatalog;
  int get nextBdixPage => nextPageFor();
  String? get error => _error;
  List<MediaItem> get searchResults => _searchResults;
  String get lastSearchQuery => _lastSearchQuery;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  bool get isCacheStale =>
      _lastSyncedAt == null ||
      DateTime.now().difference(_lastSyncedAt!) > const Duration(hours: 6);

  List<MediaItem> get filteredItems {
    switch (_quickFilter) {
      case QuickFilterMode.all:
        return _items;
      case QuickFilterMode.dubbed:
        return _items.where((e) => e.isDubbed).toList();
      case QuickFilterMode.subbed:
        return _items.where((e) => e.hasSubtitles).toList();
      case QuickFilterMode.movies:
        return _items.where((e) => e.kind == MediaKind.movie).toList();
      case QuickFilterMode.series:
        return _items.where((e) => e.kind == MediaKind.series).toList();
      case QuickFilterMode.anime:
        return _items.where((e) => e.kind == MediaKind.anime).toList();
    }
  }

  List<MediaItem> get heroItems {
    bool isCamPrint(MediaItem item) {
      final raw = '${item.rawTitle ?? ''} ${item.quality ?? ''}'.toUpperCase();
      return RegExp(r'\b(HDCAM|CAMRIP|CAM|TELESYNC)\b').hasMatch(raw);
    }

    final clean = filteredItems
        .where((e) => e.posterUrl != null && !isCamPrint(e))
        .toList();
    final base = clean.isNotEmpty
        ? clean
        : filteredItems.where((e) => e.posterUrl != null).toList();
    base.sort((a, b) => b.popularityScore.compareTo(a.popularityScore));
    if (base.isNotEmpty) return base.take(5).toList();
    return filteredItems.take(5).toList();
  }

  List<MediaItem> get topTrending {
    final list = filteredItems
        .where((e) => e.isTrending || e.popularityScore > 0)
        .toList()
      ..sort((a, b) => b.popularityScore.compareTo(a.popularityScore));
    if (list.isNotEmpty) return list.take(10).toList();
    return filteredItems.take(10).toList();
  }

  List<MediaItem> get recentlyAdded {
    final list = filteredItems.where((e) => e.isRecent).toList()
      ..sort((a, b) {
        final aHasDate = a.addedAt != null;
        final bHasDate = b.addedAt != null;
        if (aHasDate != bHasDate) return aHasDate ? -1 : 1;
        if (aHasDate && bHasDate) {
          final cmp = b.addedAt!.compareTo(a.addedAt!);
          if (cmp != 0) return cmp;
        }
        final aHasPoster = a.posterUrl != null && a.posterUrl!.isNotEmpty;
        final bHasPoster = b.posterUrl != null && b.posterUrl!.isNotEmpty;
        if (aHasPoster != bHasPoster) return aHasPoster ? -1 : 1;
        return (b.year ?? '').compareTo(a.year ?? '');
      });
    if (list.isNotEmpty) return list.take(20).toList();
    return filteredItems.take(20).toList();
  }

  List<MediaItem> get dubbedHighlights =>
      filteredItems.where((e) => e.isDubbed).take(24).toList();

  List<MediaItem> get moviesList =>
      _items.where((e) => e.kind == MediaKind.movie).toList();

  List<MediaItem> get seriesList =>
      _items.where((e) => e.kind == MediaKind.series).toList();

  List<MediaItem> get animeList =>
      _items.where((e) => e.kind == MediaKind.anime).toList();

  List<MediaItem> byGenre(String genre) => filteredItems
      .where((e) => e.genres.any((g) => g.toLowerCase() == genre.toLowerCase()))
      .take(20)
      .toList();

  Future<void> init() async {
    _watchlist = await storage.loadWatchlist();
    _recentSearches = await storage.loadRecentSearches();
    final cached = await storage.loadCachedCatalog();
    if (cached.items.isNotEmpty) {
      _items = cached.items;
      _genres = _computeSortedGenres(cached.items);
      _lastSyncedAt = cached.cachedAt;
      _rebuildBucketIndex();
    }
    notifyListeners();
  }

  String _bucketKeyFor(MediaItem item) {
    final fuzzy = MediaFilenameParser.fuzzyBaseTitleKey(item.title);
    return fuzzy.isEmpty
        ? (item.matchKey.isEmpty ? item.id : '${item.kind.name}:${item.matchKey}')
        : '${item.kind.name}:$fuzzy';
  }

  void _rebuildBucketIndex() {
    _bucketIndex.clear();
    for (var i = 0; i < _items.length; i++) {
      _bucketIndex.putIfAbsent(_bucketKeyFor(_items[i]), () => <int>[]).add(i);
    }
  }

  int _appendIncremental(List<MediaItem> incoming) {
    if (incoming.isEmpty) return 0;
    if (_bucketIndex.isEmpty && _items.isNotEmpty) {
      _rebuildBucketIndex();
    }
    final next = List<MediaItem>.from(_items);
    var added = 0;

    for (final item in incoming) {
      final key = _bucketKeyFor(item);
      final indices = _bucketIndex[key];
      var mergedIntoExisting = false;
      if (indices != null) {
        for (final idx in indices) {
          if (idx < next.length &&
              MediaFilenameParser.areYearsCompatible(next[idx].year, item.year)) {
            next[idx] = next[idx].mergeWith(item);
            mergedIntoExisting = true;
            break;
          }
        }
      }
      if (!mergedIntoExisting) {
        final newIdx = next.length;
        next.add(item);
        _bucketIndex.putIfAbsent(key, () => <int>[]).add(newIdx);
        added++;
      }
    }

    _items = next;
    _genres = _computeSortedGenres(next);
    return added;
  }

  String _scopeKey(MediaKind? kind, String? genre) {
    final g = genre?.trim().toLowerCase() ?? '';
    if (kind == null && g.isEmpty) return 'all';
    if (kind != null && g.isNotEmpty) return '${kind.name}:$g';
    if (kind != null) return kind.name;
    return 'genre:$g';
  }

  /// Next archive page number for the given [kind] and/or [genre] scope.
  int nextPageFor({MediaKind? kind, String? genre}) {
    final key = _scopeKey(kind, genre);
    final existing = _nextPageByScope[key];
    if (existing != null) return existing;
    if (key == 'all') return 4;
    if (key == 'anime') return 2;
    return 1;
  }

  /// Remote archive item count reported by BDIX servers for the given scope.
  int? remoteTotalFor({MediaKind? kind, String? genre}) {
    final key = _scopeKey(kind, genre);
    return _remoteTotalByScope[key] ??
        (kind == null && (genre == null || genre.trim().isEmpty)
            ? _remoteTotalByScope['all']
            : null);
  }

  /// Whether all remote pages in the given [kind] / [genre] scope have loaded.
  bool isScopeExhausted({MediaKind? kind, String? genre}) =>
      _exhaustedScopes.contains(_scopeKey(kind, genre));

  List<String> _computeSortedGenres(List<MediaItem> list) {
    final counts = <String, int>{};
    for (final item in list) {
      for (final g in item.genres) {
        counts[g] = (counts[g] ?? 0) + 1;
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return keys;
  }

  Future<void> clearCachedCatalog() async {
    _items = const [];
    _tmdbTrending = const [];
    _watchmodeReleases = const [];
    _genres = const [];
    _lastSyncedAt = null;
    _bucketIndex.clear();
    _nextPageByScope.clear();
    _remoteTotalByScope.clear();
    _exhaustedScopes.clear();
    _lazyRequestedKeys.clear();
    _lazyQueue.clear();
    discovery.clearCaches();
    await storage.clearCachedCatalog();
    notifyListeners();
  }

  /// Looks up whether [title] already exists in the scanned BDIX catalog.
  MediaItem? findLocalBdixMatch(
    String title, {
    MediaKind? kind,
    String? year,
  }) {
    final targetKey = MediaFilenameParser.fuzzyBaseTitleKey(title);
    if (targetKey.isEmpty) return null;
    for (final item in _items) {
      if (kind != null && item.kind != kind) continue;
      if (MediaFilenameParser.fuzzyBaseTitleKey(item.title) == targetKey &&
          MediaFilenameParser.areYearsCompatible(item.year, year)) {
        return item;
      }
    }
    return null;
  }

  List<MediaItem> _overlayBdixMatches(List<MediaItem> external) {
    if (external.isEmpty || _items.isEmpty) return external;
    return external.map((ext) {
      final local = findLocalBdixMatch(
        ext.title,
        kind: ext.kind,
        year: ext.year,
      );
      if (local == null) return ext;
      return _applyEnrichedMetadata(local, ext);
    }).toList();
  }

  /// Fetches TMDB Trending Worldwide & Watchmode New Releases shelves and
  /// overlays any matching playable BDIX server sources onto matching cards.
  Future<void> refreshDiscovery({
    String tmdbApiKey = '',
    String watchmodeApiKey = '',
  }) async {
    final cleanTmdb = tmdbApiKey.trim();
    final cleanWm = watchmodeApiKey.trim();
    if (cleanTmdb.isEmpty && cleanWm.isEmpty) {
      if (_tmdbTrending.isNotEmpty || _watchmodeReleases.isNotEmpty) {
        _tmdbTrending = const [];
        _watchmodeReleases = const [];
        notifyListeners();
      }
      return;
    }

    final results = await Future.wait([
      cleanTmdb.isNotEmpty
          ? discovery.fetchTmdbTrending(cleanTmdb)
          : Future.value(const <MediaItem>[]),
      cleanWm.isNotEmpty
          ? discovery.fetchWatchmodeReleases(cleanWm)
          : Future.value(const <MediaItem>[]),
    ]);

    _tmdbTrending = cleanTmdb.isNotEmpty
        ? _overlayBdixMatches(results[0])
        : const [];
    _watchmodeReleases = cleanWm.isNotEmpty
        ? _overlayBdixMatches(results[1])
        : const [];
    notifyListeners();
  }

  /// Fetches the next archive page from paginated BDIX servers (optionally
  /// scoped to [kindFilter] / [genreHint]), streaming fast server batches
  /// immediately via O(1) incremental merge with zero blocking poster awaits.
  Future<int> loadMoreFromServers(
    List<BdixServer> servers, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    bool enrichMissingPosters = true,
    MediaKind? kindFilter,
    String? genreHint,
  }) async {
    final scope = _scopeKey(kindFilter, genreHint);
    if (_isLoadingMore || _isLoading || _exhaustedScopes.contains(scope)) {
      return 0;
    }
    _isLoadingMore = true;
    notifyListeners();

    try {
      final page = nextPageFor(kind: kindFilter, genre: genreHint);
      var addedTotal = 0;
      var streamedAny = false;

      final res = await aggregator.fetchNextPageWithMeta(
        servers,
        page: page,
        kindFilter: kindFilter,
        genreHint: genreHint,
        onServerBatch: (batch) {
          if (batch.isEmpty) return;
          streamedAny = true;
          final batchAdded = _appendIncremental(batch);
          addedTotal += batchAdded;
          if (batchAdded > 0) {
            notifyListeners();
          }
        },
      );

      if (res.totalAvailable != null && res.totalAvailable! > 0) {
        _remoteTotalByScope[scope] = res.totalAvailable!;
      }
      if (!streamedAny && res.items.isEmpty) {
        if (!res.hasMore) {
          _exhaustedScopes.add(scope);
          notifyListeners();
        }
        return 0;
      }

      if (res.items.isNotEmpty) {
        addedTotal += _appendIncremental(res.items);
      }

      _nextPageByScope[scope] = page + 1;
      if (!res.hasMore) {
        _exhaustedScopes.add(scope);
      }
      _lastSyncedAt = DateTime.now();
      if (_tmdbTrending.isNotEmpty) {
        _tmdbTrending = _overlayBdixMatches(_tmdbTrending);
      }
      if (_watchmodeReleases.isNotEmpty) {
        _watchmodeReleases = _overlayBdixMatches(_watchmodeReleases);
      }
      if (_items.length <= 600) {
        await storage.saveCachedCatalog(_items);
      }
      notifyListeners();
      return addedTotal;
    } finally {
      _isLoadingMore = false;
      notifyListeners();
    }
  }

  /// Lazily enriches an on-screen poster-less item in the background (max 5
  /// concurrent requests) and persists updates to the local catalog cache.
  void requestLazyEnrich(
    MediaItem item, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    bool enabled = true,
  }) {
    if (!enabled) return;
    if (item.posterUrl != null && item.posterUrl!.isNotEmpty) return;
    final dedupKey = '${item.kind.name}:${item.matchKey.isNotEmpty ? item.matchKey : item.id}';
    if (!_lazyRequestedKeys.add(dedupKey)) return;

    _lazyQueue.add((item: item, tmdbKey: tmdbApiKey, omdbKey: omdbApiKey));
    _pumpLazyQueue();
  }

  void _pumpLazyQueue() {
    const maxWorkers = 5;
    while (_lazyActiveWorkers < maxWorkers && _lazyQueue.isNotEmpty) {
      final job = _lazyQueue.removeAt(0);
      _lazyActiveWorkers++;
      unawaited(
        _runLazyJob(job.item, job.tmdbKey, job.omdbKey).whenComplete(() {
          _lazyActiveWorkers--;
          _pumpLazyQueue();
        }),
      );
    }
  }

  Future<void> _runLazyJob(
    MediaItem item,
    String tmdbApiKey,
    String omdbApiKey,
  ) async {
    try {
      final enriched = await aggregator.enricher.enrichIfNeeded(
        item,
        tmdbApiKey: tmdbApiKey,
        omdbApiKey: omdbApiKey,
        ensureImdbMetadata: true,
      );
      final changed = enriched.posterUrl != item.posterUrl ||
          enriched.rating != item.rating ||
          enriched.imdbId != item.imdbId ||
          enriched.backdropUrl != item.backdropUrl;
      if (!changed) return;

      var updatedAny = false;
      final nextItems = List<MediaItem>.from(_items);
      for (var i = 0; i < nextItems.length; i++) {
        if (nextItems[i].id == item.id ||
            (item.matchKey.isNotEmpty &&
                nextItems[i].matchKey == item.matchKey &&
                nextItems[i].kind == item.kind)) {
          nextItems[i] = nextItems[i].mergeWith(enriched);
          updatedAny = true;
        }
      }
      if (updatedAny) {
        _items = nextItems;
        _scheduleLazyPersist();
      }

      if (_searchResults.isNotEmpty) {
        final nextSearch = List<MediaItem>.from(_searchResults);
        var searchChanged = false;
        for (var i = 0; i < nextSearch.length; i++) {
          if (nextSearch[i].id == item.id ||
              (item.matchKey.isNotEmpty &&
                  nextSearch[i].matchKey == item.matchKey &&
                  nextSearch[i].kind == item.kind)) {
            nextSearch[i] = nextSearch[i].mergeWith(enriched);
            searchChanged = true;
          }
        }
        if (searchChanged) {
          _searchResults = nextSearch;
          updatedAny = true;
        }
      }

      if (updatedAny) {
        notifyListeners();
      }
    } catch (_) {}
  }

  void _scheduleLazyPersist() {
    _lazyPersistTimer?.cancel();
    _lazyPersistTimer = Timer(const Duration(seconds: 2), () {
      if (_items.isNotEmpty && _items.length <= 600) {
        unawaited(storage.saveCachedCatalog(_items));
      }
    });
  }

  MediaItem _applyEnrichedMetadata(MediaItem current, MediaItem enriched) {
    final currentPoster =
        (current.posterUrl != null && current.posterUrl!.isNotEmpty)
            ? current.posterUrl
            : null;
    final enrichedPoster =
        (enriched.posterUrl != null && enriched.posterUrl!.isNotEmpty)
            ? enriched.posterUrl
            : null;
    final enrichedBackdrop =
        (enriched.backdropUrl != null && enriched.backdropUrl!.isNotEmpty)
            ? enriched.backdropUrl
            : null;
    final enrichedImdb =
        (enriched.imdbId != null && enriched.imdbId!.isNotEmpty)
            ? enriched.imdbId
            : null;
    final currentOverview =
        (current.overview != null && current.overview!.trim().isNotEmpty)
            ? current.overview
            : null;
    final currentRuntime =
        (current.watchTime != null && current.watchTime!.trim().isNotEmpty)
            ? current.watchTime
            : null;

    return current.copyWith(
      posterUrl: currentPoster ?? enrichedPoster,
      backdropUrl: enrichedBackdrop ?? current.backdropUrl,
      imdbId: enrichedImdb ?? current.imdbId,
      rating: enriched.rating ?? current.rating,
      overview: currentOverview ?? enriched.overview,
      watchTime: currentRuntime ?? enriched.watchTime,
      genres: {...current.genres, ...enriched.genres}.toList(),
      cast: enriched.cast.isNotEmpty ? enriched.cast : current.cast,
      directors:
          enriched.directors.isNotEmpty ? enriched.directors : current.directors,
    );
  }

  /// Clears cached metadata hits/misses and re-enriches prioritized loaded
  /// catalog titles in bounded batches (Hero items, poster-less items, then
  /// items missing ratings/IMDb/widescreen backdrops). Preserves local BDIX posters
  /// and active video stream sources.
  Future<int> reenrichLoadedCatalog({
    String tmdbApiKey = '',
    String omdbApiKey = '',
    int limit = 24,
  }) async {
    if (_isEnrichingCatalog || _items.isEmpty) return 0;

    _isEnrichingCatalog = true;
    notifyListeners();

    var updatedCount = 0;
    try {
      aggregator.enricher.clearCache();
      _lazyRequestedKeys.clear();
      _lazyQueue.clear();

      final targets = <MediaItem>[];
      final seenIds = <String>{};

      void addIfNew(MediaItem item) {
        if (targets.length >= limit) return;
        if (seenIds.add(item.id)) {
          targets.add(item);
        }
      }

      bool needsUpgrade(MediaItem item) {
        final hasPoster = item.posterUrl != null && item.posterUrl!.isNotEmpty;
        final hasWidescreenBackdrop = item.backdropUrl != null &&
            item.backdropUrl!.isNotEmpty &&
            item.backdropUrl != item.posterUrl;
        final hasImdb = item.imdbId != null && item.imdbId!.isNotEmpty;
        final hasOverview =
            item.overview != null && item.overview!.trim().isNotEmpty;
        return !hasPoster ||
            !hasWidescreenBackdrop ||
            !hasImdb ||
            item.rating == null ||
            !hasOverview ||
            item.cast.isEmpty;
      }

      for (final h in heroItems) {
        addIfNew(h);
      }
      for (final item in _items) {
        if (item.posterUrl == null || item.posterUrl!.isEmpty) {
          addIfNew(item);
        }
      }
      for (final item in _items) {
        if (needsUpgrade(item)) {
          addIfNew(item);
        }
      }

      if (targets.isEmpty) return 0;

      final refineRating = omdbApiKey.trim().isNotEmpty;
      for (var i = 0; i < targets.length; i += 6) {
        final chunk = targets.sublist(
          i,
          i + 6 > targets.length ? targets.length : i + 6,
        );
        final batchResults = await Future.wait(
          chunk.map((item) async {
            try {
              final enriched = await aggregator.enricher.enrichIfNeeded(
                item,
                tmdbApiKey: tmdbApiKey,
                omdbApiKey: omdbApiKey,
                ensureImdbMetadata: true,
                refineImdbRating: refineRating,
                upgradeExistingMetadata: true,
              );
              final changed = enriched.posterUrl != item.posterUrl ||
                  enriched.backdropUrl != item.backdropUrl ||
                  enriched.rating != item.rating ||
                  enriched.imdbId != item.imdbId ||
                  enriched.overview != item.overview ||
                  enriched.watchTime != item.watchTime ||
                  enriched.cast.length != item.cast.length ||
                  enriched.directors.length != item.directors.length ||
                  enriched.genres.length != item.genres.length;
              if (!changed) return null;
              return (source: item, enriched: enriched);
            } catch (_) {
              return null;
            }
          }),
        );

        final resolved = batchResults.whereType<({MediaItem source, MediaItem enriched})>().toList();
        if (resolved.isEmpty) continue;

        final nextItems = List<MediaItem>.from(_items);
        final nextSearch = _searchResults.isNotEmpty
            ? List<MediaItem>.from(_searchResults)
            : null;
        var batchUpdated = false;

        for (final entry in resolved) {
          final src = entry.source;
          for (var j = 0; j < nextItems.length; j++) {
            final cur = nextItems[j];
            if (cur.id == src.id ||
                (src.matchKey.isNotEmpty &&
                    cur.matchKey == src.matchKey &&
                    cur.kind == src.kind)) {
              nextItems[j] = _applyEnrichedMetadata(cur, entry.enriched);
              updatedCount++;
              batchUpdated = true;
            }
          }
          if (nextSearch != null) {
            for (var j = 0; j < nextSearch.length; j++) {
              final cur = nextSearch[j];
              if (cur.id == src.id ||
                  (src.matchKey.isNotEmpty &&
                      cur.matchKey == src.matchKey &&
                      cur.kind == src.kind)) {
                nextSearch[j] = _applyEnrichedMetadata(cur, entry.enriched);
                batchUpdated = true;
              }
            }
          }
        }

        if (batchUpdated) {
          _items = nextItems;
          if (nextSearch != null) {
            _searchResults = nextSearch;
          }
          notifyListeners();
        }
      }

      if (updatedCount > 0) {
        _genres = _computeSortedGenres(_items);
        await storage.saveCachedCatalog(_items);
        notifyListeners();
      }

      return updatedCount;
    } finally {
      _isEnrichingCatalog = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _lazyPersistTimer?.cancel();
    super.dispose();
  }

  void setQuickFilter(QuickFilterMode mode) {
    if (_quickFilter == mode) return;
    _quickFilter = mode;
    notifyListeners();
  }

  Future<Map<String, int>> refreshCatalog(
    List<BdixServer> servers, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    String watchmodeApiKey = '',
    bool enrichMissingPosters = true,
  }) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final result = await aggregator.buildCatalog(
        servers,
        tmdbApiKey: tmdbApiKey,
        omdbApiKey: omdbApiKey,
        enrichMissingPosters: enrichMissingPosters,
        onPartialUpdate: (partial) {
          _items = partial.allItems;
          _genres = partial.availableGenres;
          notifyListeners();
        },
      );
      _items = result.allItems;
      _genres = result.availableGenres;
      _lastSyncedAt = DateTime.now();
      _nextPageByScope.clear();
      _remoteTotalByScope.clear();
      _exhaustedScopes.clear();
      _rebuildBucketIndex();
      final knownTotal = aggregator.knownArchiveTotal(servers);
      if (knownTotal != null) {
        _remoteTotalByScope['all'] = knownTotal;
      }
      if (_tmdbTrending.isNotEmpty) {
        _tmdbTrending = _overlayBdixMatches(_tmdbTrending);
      }
      if (_watchmodeReleases.isNotEmpty) {
        _watchmodeReleases = _overlayBdixMatches(_watchmodeReleases);
      }
      await storage.saveCachedCatalog(_items);
      if (tmdbApiKey.trim().isNotEmpty || watchmodeApiKey.trim().isNotEmpty) {
        unawaited(
          refreshDiscovery(
            tmdbApiKey: tmdbApiKey,
            watchmodeApiKey: watchmodeApiKey,
          ),
        );
      }
      return result.serverCounts;
    } catch (e) {
      _error = e.toString();
      return const {};
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Hydrates full detail (video URL, seasons/episodes, `.srt` subtitles) on demand.
  Future<MediaItem> loadItemDetail(
    MediaItem item,
    List<BdixServer> servers, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
  }) async {
    final hydrated = await aggregator.hydrateItem(
      item,
      servers,
      tmdbApiKey: tmdbApiKey,
      omdbApiKey: omdbApiKey,
    );
    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx != -1) {
      final next = [..._items];
      next[idx] = hydrated;
      _items = next;
      notifyListeners();
    }
    return hydrated;
  }

  Future<void> search(String query, List<BdixServer> servers) async {
    final trimmed = query.trim();
    final seq = ++_searchSeq;
    _lastSearchQuery = trimmed;
    if (trimmed.isEmpty) {
      _searchResults = const [];
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    notifyListeners();

    try {
      final results = await aggregator.searchAcrossServers(
        trimmed,
        servers,
        _items,
      );
      if (seq != _searchSeq) return;
      _searchResults = results;
      final nextHistory = [
        trimmed,
        ..._recentSearches.where((q) => q.toLowerCase() != trimmed.toLowerCase()),
      ].take(10).toList();
      _recentSearches = nextHistory;
      await storage.saveRecentSearches(nextHistory);
    } finally {
      if (seq == _searchSeq) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  bool _sameWatchlistEntry(MediaItem a, MediaItem b) =>
      a.id == b.id ||
      (a.matchKey.isNotEmpty &&
          b.matchKey.isNotEmpty &&
          a.matchKey == b.matchKey &&
          a.kind == b.kind);

  bool isInWatchlist(String itemId) {
    final lower = itemId.toLowerCase();
    return _watchlist.any(
      (e) =>
          e.id == itemId ||
          e.matchKey == itemId ||
          e.matchKey.toLowerCase() == lower,
    );
  }

  Future<void> toggleWatchlist(MediaItem item) async {
    final exists = _watchlist.any((e) => _sameWatchlistEntry(e, item));
    if (exists) {
      _watchlist = _watchlist
          .where((e) => !_sameWatchlistEntry(e, item))
          .toList();
    } else {
      _watchlist = [item, ..._watchlist];
    }
    notifyListeners();
    await storage.saveWatchlist(_watchlist);
  }
}
