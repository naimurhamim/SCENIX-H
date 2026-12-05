import '../models/bdix_server.dart';
import '../models/media_item.dart';
import '../utils/media_filename_parser.dart';
import 'adapters/circle_ftp_adapter.dart';
import 'adapters/emby_jellyfin_adapter.dart';
import 'adapters/h5ai_adapter.dart';
import 'adapters/open_directory_adapter.dart';
import 'adapters/wordpress_dooplay_adapter.dart';
import 'bdix_transport.dart';
import 'metadata_enricher_service.dart';
import 'server_health_guard.dart';

/// Aggregated catalog result with curated Netflix-style shelves & per-server counts.
class AggregatedCatalog {
  const AggregatedCatalog({
    required this.allItems,
    required this.serverCounts,
    required this.availableGenres,
  });

  final List<MediaItem> allItems;
  final Map<String, int> serverCounts;
  final List<String> availableGenres;
}

/// Coordinates all enabled active BDIX servers, merges cross-server duplicates,
/// resolves streams on demand, and executes unified multi-server search.
class CatalogAggregatorService {
  CatalogAggregatorService({required this.transport})
      : healthGuard = ServerHealthGuard(),
        circleFtp = CircleFtpAdapter(transport: transport),
        openDir = OpenDirectoryAdapter(transport: transport),
        wordPress = WordPressDooPlayAdapter(transport: transport),
        emby = EmbyJellyfinAdapter(transport: transport),
        enricher = MetadataEnricherService(transport: transport) {
    h5ai = H5aiAdapter(transport: transport, healthGuard: healthGuard);
  }

  final BdixTransport transport;
  final ServerHealthGuard healthGuard;
  final CircleFtpAdapter circleFtp;
  final OpenDirectoryAdapter openDir;
  final WordPressDooPlayAdapter wordPress;
  final EmbyJellyfinAdapter emby;
  final MetadataEnricherService enricher;
  late final H5aiAdapter h5ai;

  /// Fetches catalogs from all active, enabled servers in parallel and merges
  /// matching titles across servers so users see all server sources on one card.
  /// When [onPartialUpdate] is provided, fast servers render immediately while
  /// slower servers continue loading.
  Future<AggregatedCatalog> buildCatalog(
    List<BdixServer> servers, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    bool enrichMissingPosters = true,
    void Function(AggregatedCatalog partial)? onPartialUpdate,
  }) async {
    final active = servers
        .where((s) => s.isAlive && s.isEnabled && s.type.isStreamCatalogSupported)
        .toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));

    final serverCounts = <String, int>{};
    final collectedItems = <MediaItem>[];

    // Bounded worker pool (max 6 concurrent servers) prevents saturating sockets
    // when 50+ BDIX servers are alive on an ISP.
    var nextIdx = 0;
    const concurrency = 6;
    final workerCount = active.length < concurrency ? active.length : concurrency;
    await Future.wait(
      List.generate(workerCount, (_) async {
        while (true) {
          final i = nextIdx++;
          if (i >= active.length) break;
          final server = active[i];
          try {
            final items = await _fetchFromSingleServer(server)
                .timeout(const Duration(seconds: 15), onTimeout: () => const []);
            serverCounts[server.id] = items.length;
            if (items.isNotEmpty) {
              collectedItems.addAll(items);
              if (onPartialUpdate != null) {
                onPartialUpdate(_buildSnapshot(collectedItems, serverCounts));
              }
            }
          } catch (_) {
            serverCounts[server.id] = 0;
          }
        }
      }),
    );

    final merged = mergeMediaLists(collectedItems);

    // Two-phase parallel enrichment:
    // Phase A prioritizes poster-less Open Directory / H5AI items first so home cards render posters.
    // Phase B adds IMDb ratings/backdrops to top Hero / Trending candidates.
    if (enrichMissingPosters) {
      final needsPosterIdx = <int>[];
      final needsRatingIdx = <int>[];
      for (var i = 0; i < merged.length; i++) {
        final item = merged[i];
        if (item.posterUrl == null || item.posterUrl!.isEmpty) {
          if (needsPosterIdx.length < 18) needsPosterIdx.add(i);
        } else if (item.rating == null) {
          if (needsRatingIdx.length < 6) needsRatingIdx.add(i);
        }
      }

      Future<void> enrichBatch(List<int> indices) async {
        const batchSize = 6;
        for (var start = 0; start < indices.length; start += batchSize) {
          final slice = indices.sublist(
            start,
            start + batchSize < indices.length ? start + batchSize : indices.length,
          );
          await Future.wait(
            slice.map((idx) async {
              merged[idx] = await enricher.enrichIfNeeded(
                merged[idx],
                tmdbApiKey: tmdbApiKey,
                omdbApiKey: omdbApiKey,
                ensureImdbMetadata: true,
              );
            }),
          );
        }
      }

      await enrichBatch(needsPosterIdx);
      await enrichBatch(needsRatingIdx);
    }

    return _buildSnapshotFromMerged(merged, serverCounts);
  }

  AggregatedCatalog _buildSnapshot(
    List<MediaItem> rawItems,
    Map<String, int> serverCounts,
  ) {
    return _buildSnapshotFromMerged(
      mergeMediaLists(rawItems),
      Map<String, int>.from(serverCounts),
    );
  }

  AggregatedCatalog _buildSnapshotFromMerged(
    List<MediaItem> merged,
    Map<String, int> serverCounts,
  ) {
    final genreCounts = <String, int>{};
    for (final item in merged) {
      for (final g in item.genres) {
        genreCounts[g] = (genreCounts[g] ?? 0) + 1;
      }
    }
    final sortedGenres = genreCounts.keys.toList()
      ..sort((a, b) => (genreCounts[b] ?? 0).compareTo(genreCounts[a] ?? 0));

    return AggregatedCatalog(
      allItems: merged,
      serverCounts: serverCounts,
      availableGenres: sortedGenres,
    );
  }

  Future<List<MediaItem>> _fetchFromSingleServer(BdixServer server) {
    switch (server.type) {
      case BdixServerType.circleFtp:
        return circleFtp.fetchCatalog(server);
      case BdixServerType.h5aiIndex:
        return h5ai.fetchCatalog(server);
      case BdixServerType.openDirectory:
        return openDir.crawlQuickCatalog(server);
      case BdixServerType.wordPressDooPlay:
        return wordPress.fetchCatalog(server);
      case BdixServerType.embyJellyfin:
        return emby.fetchCatalog(server);
      default:
        return Future.value(const []);
    }
  }

  /// Merges [items] using canonical fuzzy title + compatible release year so
  /// identical movies/series across multiple BDIX servers combine into one card
  /// while keeping distinct remakes (e.g. 1984 vs 2021) separate.
  static List<MediaItem> mergeMediaLists(List<MediaItem> items) {
    final buckets = <String, List<MediaItem>>{};
    for (final item in items) {
      final fuzzyKey = MediaFilenameParser.fuzzyBaseTitleKey(item.title);
      final bucketKey = fuzzyKey.isEmpty
          ? (item.matchKey.isEmpty ? item.id : '${item.kind.name}:${item.matchKey}')
          : '${item.kind.name}:$fuzzyKey';
      final bucket = buckets.putIfAbsent(bucketKey, () => <MediaItem>[]);
      var mergedIntoExisting = false;
      for (var i = 0; i < bucket.length; i++) {
        if (MediaFilenameParser.areYearsCompatible(bucket[i].year, item.year)) {
          bucket[i] = bucket[i].mergeWith(item);
          mergedIntoExisting = true;
          break;
        }
      }
      if (!mergedIntoExisting) {
        bucket.add(item);
      }
    }
    return buckets.values.expand((e) => e).toList();
  }

  /// Hydrates stream URLs, series seasons/episodes, and sidecar `.srt` subtitles
  /// across all matching BDIX servers when opening a [MediaItem] detail screen.
  Future<MediaItem> hydrateItem(
    MediaItem item,
    List<BdixServer> servers, {
    String tmdbApiKey = '',
    String omdbApiKey = '',
    bool resolveMirrors = true,
  }) async {
    var updated = item;
    final serverById = {for (final s in servers) s.id: s};

    // 1. Hydrate all known remote server references for this item in parallel
    final refs = item.allRemoteRefs;
    if (refs.isNotEmpty && !item.detailLoaded) {
      final hydratedRefs = await Future.wait(
        refs.map((ref) async {
          final srv = serverById[ref.serverId];
          if (srv == null) return null;
          final refItem = updated.copyWith(
            remoteServerId: ref.serverId,
            remotePostId: ref.postId,
            remoteDetailUrl: ref.detailUrl,
          );
          try {
            switch (srv.type) {
              case BdixServerType.circleFtp:
                return await circleFtp
                    .hydrateDetail(srv, refItem)
                    .timeout(const Duration(seconds: 6));
              case BdixServerType.h5aiIndex:
                return await h5ai
                    .hydrateDetail(srv, refItem)
                    .timeout(const Duration(seconds: 6));
              case BdixServerType.wordPressDooPlay:
                return await wordPress
                    .hydrateDetail(srv, refItem)
                    .timeout(const Duration(seconds: 6));
              default:
                return refItem.copyWith(detailLoaded: true);
            }
          } catch (_) {
            return null;
          }
        }),
      );
      for (final h in hydratedRefs.whereType<MediaItem>()) {
        updated = updated.mergeWith(h);
      }
    }

    // 2. On-Demand Mirror Resolver: search other live BDIX servers not yet linked
    if (resolveMirrors && updated.title.trim().isNotEmpty) {
      final knownServerIds = <String>{
        for (final r in updated.allRemoteRefs) r.serverId,
        for (final s in updated.sources)
          if (s.streamUrl.isNotEmpty) s.serverId,
      };
      final candidateServers = servers.where((s) {
        if (!s.isAlive || !s.isEnabled) return false;
        if (!healthGuard.isAvailable(s.id)) return false;
        if (knownServerIds.contains(s.id)) return false;
        return s.type == BdixServerType.circleFtp ||
            s.type == BdixServerType.h5aiIndex ||
            s.type == BdixServerType.wordPressDooPlay;
      }).toList();

      if (candidateServers.isNotEmpty) {
        final targetFuzzy = MediaFilenameParser.fuzzyBaseTitleKey(updated.title);
        final mirrorLists = await Future.wait(
          candidateServers.map((srv) async {
            try {
              final List<MediaItem> hits;
              switch (srv.type) {
                case BdixServerType.circleFtp:
                  hits = await circleFtp
                      .search(srv, updated.title)
                      .timeout(const Duration(milliseconds: 4500));
                case BdixServerType.h5aiIndex:
                  hits = await h5ai
                      .search(srv, updated.title)
                      .timeout(const Duration(milliseconds: 4500));
                default:
                  hits = await wordPress
                      .search(srv, updated.title)
                      .timeout(const Duration(milliseconds: 4500));
              }
              return hits.where((cand) {
                if (cand.kind != updated.kind) return false;
                if (MediaFilenameParser.fuzzyBaseTitleKey(cand.title) !=
                    targetFuzzy) {
                  return false;
                }
                return MediaFilenameParser.areYearsCompatible(
                  updated.year,
                  cand.year,
                );
              }).toList();
            } catch (_) {
              healthGuard.recordFailure(srv.id);
              return const <MediaItem>[];
            }
          }),
        );

        final matchedMirrors = mirrorLists.expand((e) => e).take(2).toList();
        if (matchedMirrors.isNotEmpty) {
          final hydratedMirrors = await Future.wait(
            matchedMirrors.map((mirror) async {
              final srv = serverById[mirror.remoteServerId ?? ''];
              if (srv == null) return mirror;
              try {
                if (srv.type == BdixServerType.circleFtp) {
                  return await circleFtp
                      .hydrateDetail(srv, mirror)
                      .timeout(const Duration(milliseconds: 4500));
                }
                if (srv.type == BdixServerType.h5aiIndex) {
                  return await h5ai
                      .hydrateDetail(srv, mirror)
                      .timeout(const Duration(milliseconds: 4500));
                }
                if (srv.type == BdixServerType.wordPressDooPlay) {
                  return await wordPress
                      .hydrateDetail(srv, mirror)
                      .timeout(const Duration(milliseconds: 4500));
                }
              } catch (_) {}
              return mirror;
            }),
          );
          for (final hm in hydratedMirrors) {
            updated = updated.mergeWith(hm);
          }
        }
      }
    }

    if (updated.posterUrl == null ||
        updated.imdbId == null ||
        updated.rating == null ||
        updated.backdropUrl == null ||
        omdbApiKey.trim().isNotEmpty) {
      updated = await enricher.enrichIfNeeded(
        updated,
        tmdbApiKey: tmdbApiKey,
        omdbApiKey: omdbApiKey,
        ensureImdbMetadata: true,
        refineImdbRating: true,
      );
    }
    return updated.copyWith(detailLoaded: true);
  }

  /// Runs a unified search across already-loaded catalog items plus live API
  /// search across CircleFTP and WordPress DooPlay BDIX servers.
  Future<List<MediaItem>> searchAcrossServers(
    String query,
    List<BdixServer> servers,
    List<MediaItem> localCatalog,
  ) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final localMatches = localCatalog.where((item) {
      return item.title.toLowerCase().contains(q) ||
          (item.rawTitle?.toLowerCase().contains(q) ?? false) ||
          item.genres.any((g) => g.toLowerCase().contains(q));
    }).toList();

    final searchableServers = servers
        .where(
          (s) =>
              s.isAlive &&
              s.isEnabled &&
              healthGuard.isAvailable(s.id) &&
              (s.type == BdixServerType.circleFtp ||
                  s.type == BdixServerType.h5aiIndex ||
                  s.type == BdixServerType.wordPressDooPlay),
        )
        .toList();

    final remoteLists = await Future.wait(
      searchableServers.map((s) {
        Future<List<MediaItem>> fut;
        switch (s.type) {
          case BdixServerType.wordPressDooPlay:
            fut = wordPress.search(s, query);
          case BdixServerType.h5aiIndex:
            fut = h5ai.search(s, query);
          default:
            fut = circleFtp.search(s, query);
        }
        return fut.catchError((_) {
          healthGuard.recordFailure(s.id);
          return <MediaItem>[];
        });
      }),
    );

    final merged = mergeMediaLists([
      ...localMatches,
      ...remoteLists.expand((e) => e),
    ]);

    merged.sort((a, b) {
      final aExact = a.title.toLowerCase().startsWith(q) ? 1 : 0;
      final bExact = b.title.toLowerCase().startsWith(q) ? 1 : 0;
      if (aExact != bExact) return bExact.compareTo(aExact);
      return b.popularityScore.compareTo(a.popularityScore);
    });

    return merged;
  }

  /// Sums known remote archive totals reported by active CircleFTP servers.
  int? knownArchiveTotal(List<BdixServer> servers) {
    var sum = 0;
    var hasAny = false;
    for (final srv in servers) {
      if (!srv.isAlive ||
          !srv.isEnabled ||
          srv.type != BdixServerType.circleFtp) {
        continue;
      }
      final total = circleFtp.knownArchiveTotal(srv.id);
      if (total != null && total > 0) {
        sum += total;
        hasAny = true;
      }
    }
    return hasAny ? sum : null;
  }

  /// Fetches the next archive page (with category filtering & archive total
  /// metadata) across healthy paginated BDIX servers, streaming fast server
  /// batches immediately via [onServerBatch].
  Future<({List<MediaItem> items, int? totalAvailable, bool hasMore})>
      fetchNextPageWithMeta(
    List<BdixServer> servers, {
    required int page,
    MediaKind? kindFilter,
    String? genreHint,
    void Function(List<MediaItem> batch)? onServerBatch,
  }) async {
    final paginated = servers
        .where(
          (s) =>
              s.isAlive &&
              s.isEnabled &&
              healthGuard.isAvailable(s.id) &&
              (s.type == BdixServerType.circleFtp ||
                  s.type == BdixServerType.wordPressDooPlay),
        )
        .toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));
    if (paginated.isEmpty) {
      return (items: const <MediaItem>[], totalAvailable: null, hasMore: false);
    }

    final results = await Future.wait(
      paginated.map((srv) async {
        var timedOut = false;
        try {
          if (srv.type == BdixServerType.circleFtp) {
            final res = await circleFtp
                .fetchPageWithMeta(
                  srv,
                  page: page,
                  kindFilter: kindFilter,
                  genreHint: genreHint,
                )
                .timeout(
                  const Duration(milliseconds: 3500),
                  onTimeout: () {
                    timedOut = true;
                    healthGuard.recordFailure(srv.id);
                    return (
                      items: const <MediaItem>[],
                      totalAvailable: null,
                      hasMore: false,
                    );
                  },
                );
            if (!timedOut) {
              healthGuard.recordSuccess(srv.id);
              if (res.items.isNotEmpty) {
                onServerBatch?.call(res.items);
              }
            }
            return res;
          }
          final wpItems = await wordPress
              .fetchPage(srv, page: page, kindFilter: kindFilter)
              .timeout(
                const Duration(milliseconds: 3500),
                onTimeout: () {
                  timedOut = true;
                  healthGuard.recordFailure(srv.id);
                  return const <MediaItem>[];
                },
              );
          if (!timedOut) {
            healthGuard.recordSuccess(srv.id);
            if (wpItems.isNotEmpty) {
              onServerBatch?.call(wpItems);
            }
          }
          return (
            items: wpItems,
            totalAvailable: null,
            hasMore: wpItems.isNotEmpty,
          );
        } catch (_) {
          healthGuard.recordFailure(srv.id);
          return (
            items: const <MediaItem>[],
            totalAvailable: null,
            hasMore: false,
          );
        }
      }),
    );

    var totalSum = 0;
    var hasTotal = false;
    var anyHasMore = false;
    final combined = <MediaItem>[];
    for (final res in results) {
      combined.addAll(res.items);
      if (res.totalAvailable != null && res.totalAvailable! > 0) {
        totalSum += res.totalAvailable!;
        hasTotal = true;
      }
      if (res.hasMore) anyHasMore = true;
    }

    return (
      items: mergeMediaLists(combined),
      totalAvailable: hasTotal ? totalSum : null,
      hasMore: anyHasMore,
    );
  }

  /// Fetches the next archive page from paginated BDIX catalog servers
  /// (`circleFtp` and `wordPressDooPlay`) in parallel and merges results.
  Future<List<MediaItem>> fetchNextPage(
    List<BdixServer> servers, {
    required int page,
    MediaKind? kindFilter,
    String? genreHint,
  }) async {
    final res = await fetchNextPageWithMeta(
      servers,
      page: page,
      kindFilter: kindFilter,
      genreHint: genreHint,
    );
    return res.items;
  }
}
