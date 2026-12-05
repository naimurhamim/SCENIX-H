import '../../models/bdix_server.dart';
import '../../models/directory_entry.dart';
import '../../models/media_item.dart';
import '../../utils/media_filename_parser.dart';
import '../../utils/subtitle_converter.dart';
import '../bdix_transport.dart';
import '../server_health_guard.dart';

class _H5aiNode {
  const _H5aiNode({
    required this.href,
    required this.name,
    required this.isDir,
    this.sizeBytes = 0,
    this.modifiedAt,
  });

  final String href;
  final String name;
  final bool isDir;
  final int sizeBytes;
  final DateTime? modifiedAt;
}

/// Idiomatic Flutter/Dart adapter for BDIX servers powered by the PHP `_h5ai`
/// JSON index API (e.g., DhakaFlix nodes and compatible `_h5ai` mirrors).
class H5aiAdapter {
  H5aiAdapter({
    required this.transport,
    this.healthGuard,
  });

  final BdixTransport transport;
  final ServerHealthGuard? healthGuard;

  static final RegExp _ignoredFolderPattern = RegExp(
    r'^(?:_h5ai|software|games?|pc[\s._-]*games|books?|tutorials?|music|audio|drivers?|system|temp|tmp)$',
    caseSensitive: false,
  );

  static final RegExp _seasonFolderPattern = RegExp(
    r'^(?:season|s)[\s._-]*(\d{1,2})$',
    caseSensitive: false,
  );

  static final RegExp _imageExtPattern = RegExp(
    r'\.(jpe?g|png|webp)$',
    caseSensitive: false,
  );

  ({String origin, String rootHref, String endpoint}) _resolveEndpoint(
    BdixServer server,
  ) {
    final raw = server.apiBaseUrl ?? server.finalUrl ?? server.baseUrl;
    final uri = Uri.parse(raw);
    final origin =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    var rootHref = uri.path.isEmpty ? '/' : uri.path;
    if (!rootHref.endsWith('/')) rootHref = '$rootHref/';
    return (
      origin: origin,
      rootHref: rootHref,
      endpoint: '$origin$rootHref',
    );
  }

  String _absoluteUrl(String origin, String href) {
    if (href.startsWith('http://') || href.startsWith('https://')) return href;
    final cleanHref = href.startsWith('/') ? href : '/$href';
    // Encode spaces cleanly without double-encoding existing %XX escapes.
    final safePath = cleanHref.replaceAll(' ', '%20');
    return '$origin$safePath';
  }

  String _decodedSegment(String href) {
    final trimmed =
        href.split('/').where((seg) => seg.trim().isNotEmpty).toList();
    if (trimmed.isEmpty) return '';
    final raw = trimmed.last;
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }

  /// Resolves the canonical show/movie folder name and folder href for a search hit.
  ({String titleHint, String folderHref, MediaKind kindHint}) _classifyHit(
    String rawHref,
  ) {
    final isDir = rawHref.endsWith('/');
    final parts =
        rawHref.split('/').where((seg) => seg.trim().isNotEmpty).toList();
    if (parts.isEmpty) {
      return (titleHint: '', folderHref: rawHref, kindHint: MediaKind.movie);
    }

    final workParts = List<String>.from(parts);
    if (!isDir && workParts.length > 1) {
      workParts.removeLast();
    }
    final folderHref = '/${workParts.join('/')}/';

    var rawName = _decodedSegment('/${workParts.join('/')}/');
    var kind = _inferKindFromPath(rawHref);

    // If the immediate folder is just "Season 1", use its parent folder name.
    if (_seasonFolderPattern.hasMatch(rawName) && workParts.length >= 2) {
      rawName = _decodedSegment('/${workParts[workParts.length - 2]}/');
      kind = MediaKind.series;
    }

    return (
      titleHint: rawName,
      folderHref: isDir || parts.length > 1 ? folderHref : rawHref,
      kindHint: kind,
    );
  }

  MediaKind _inferKindFromPath(String pathText) {
    final lower = pathText.toLowerCase();
    if (lower.contains('anime')) return MediaKind.anime;
    if (lower.contains('series') ||
        lower.contains('tv show') ||
        lower.contains('season') ||
        RegExp(r'\bS\d{1,2}E\d{1,3}\b', caseSensitive: false)
            .hasMatch(lower)) {
      return MediaKind.series;
    }
    return MediaKind.movie;
  }

  Future<List<_H5aiNode>?> _fetchItems(
    BdixServer server,
    String endpoint,
    String href, {
    int timeoutMs = 5500,
  }) async {
    if (healthGuard != null && !healthGuard!.isAvailable(server.id)) {
      return null;
    }
    final resp = await transport.postJson(
      endpoint,
      {
        'action': 'get',
        'items': {'href': href, 'what': 1},
      },
      timeoutMs: timeoutMs,
    );
    if (resp is! Map<String, dynamic>) {
      healthGuard?.recordFailure(server.id);
      return null;
    }
    final rawItems = resp['items'];
    if (rawItems is! List<dynamic>) {
      return const [];
    }
    healthGuard?.recordSuccess(server.id);
    return _parseNodes(rawItems, parentHref: href);
  }

  List<_H5aiNode> _parseNodes(
    List<dynamic> rawItems, {
    String? parentHref,
  }) {
    final out = <_H5aiNode>[];
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final href = (raw['href'] ?? '').toString();
      if (href.isEmpty || href == parentHref) continue;
      final isDir = href.endsWith('/');
      final name = _decodedSegment(href);
      if (name.isEmpty) continue;
      final sizeBytes = (raw['size'] as num?)?.toInt() ?? 0;
      final timeMs = (raw['time'] as num?)?.toInt();
      final modifiedAt = (timeMs != null && timeMs > 0)
          ? DateTime.fromMillisecondsSinceEpoch(
              timeMs > 1000000000000 ? timeMs : timeMs * 1000,
            )
          : null;

      out.add(
        _H5aiNode(
          href: href,
          name: name,
          isDir: isDir,
          sizeBytes: sizeBytes,
          modifiedAt: modifiedAt,
        ),
      );
    }
    return out;
  }

  /// Fetches an initial quick sample of movies, series & anime from an `_h5ai` index.
  Future<List<MediaItem>> fetchCatalog(
    BdixServer server, {
    int maxItems = 64,
  }) async {
    final ep = _resolveEndpoint(server);
    final rootNodes = await _fetchItems(server, ep.endpoint, ep.rootHref);
    if (rootNodes == null || rootNodes.isEmpty) return const [];

    final collected = <MediaItem>[];
    final seenIds = <String>{};

    void absorbDirectVideos(List<_H5aiNode> nodes, {String? folderHint}) {
      final subEntries = nodes
          .where((n) => !n.isDir && MediaFilenameParser.isSubtitleFile(n.name))
          .map(
            (n) => DirectoryEntry(
              name: n.name,
              url: _absoluteUrl(ep.origin, n.href),
              isDirectory: false,
            ),
          )
          .toList();
      final posterUrl = _pickPosterUrl(ep.origin, nodes);

      for (final node in nodes) {
        if (collected.length >= maxItems) break;
        if (node.isDir || !MediaFilenameParser.isVideoFile(node.name)) continue;
        final meta = MediaFilenameParser.parse(node.name, categoryHint: folderHint);
        final kind = _inferKindFromPath('${folderHint ?? ''} ${node.href}');
        final subs = subEntries.isEmpty
            ? const <SubtitleTrack>[]
            : SubtitleConverter.matchSubtitlesForVideo(node.name, subEntries)
                .map(
                  (e) => SubtitleTrack(
                    label: SubtitleConverter.guessLanguageLabel(e.name),
                    url: e.url,
                  ),
                )
                .toList();
        final id = 'h5_${server.hostLabel}_${meta.matchKey}';
        if (!seenIds.add(id)) continue;

        collected.add(
          MediaItem(
            id: id,
            matchKey: meta.matchKey,
            title: meta.cleanTitle,
            rawTitle: node.name,
            kind: kind,
            year: meta.year,
            posterUrl: posterUrl,
            backdropUrl: posterUrl,
            genres: [kind == MediaKind.anime ? 'Anime' : (kind == MediaKind.series ? 'TV Series' : 'Cinema')],
            audioLanguages: meta.audioLanguages,
            isDubbed: meta.isDubbed,
            hasSubtitles: meta.hasEmbeddedSub || subs.isNotEmpty,
            quality: meta.quality,
            addedAt: node.modifiedAt,
            isRecent: true,
            sources: [
              StreamSource(
                serverId: server.id,
                serverName: server.name,
                serverPingMs: server.pingMs,
                streamUrl: _absoluteUrl(ep.origin, node.href),
                quality: meta.quality,
                codec: meta.codec,
                releasePrint: meta.releasePrint,
                fileSizeLabel: MediaFilenameParser.formatByteSize(node.sizeBytes),
                audioLanguages: meta.audioLanguages,
                subtitles: subs,
              ),
            ],
            remoteServerId: server.id,
            remoteDetailUrl: node.href,
            detailLoaded: true,
          ),
        );
      }
    }

    absorbDirectVideos(rootNodes);

    final candidateDirs = rootNodes
        .where((n) => n.isDir && !_ignoredFolderPattern.hasMatch(n.name))
        .take(7)
        .toList();

    for (final dir in candidateDirs) {
      if (collected.length >= maxItems) break;
      final subNodes = await _fetchItems(server, ep.endpoint, dir.href, timeoutMs: 3200);
      if (subNodes == null || subNodes.isEmpty) continue;
      absorbDirectVideos(subNodes, folderHint: dir.name);

      // Step one level deeper into recent year/title folders if no direct videos appeared.
      final childDirs = subNodes
          .where((n) => n.isDir && !_ignoredFolderPattern.hasMatch(n.name))
          .take(6)
          .toList();
      for (final leaf in childDirs) {
        if (collected.length >= maxItems) break;
        final leafNodes =
            await _fetchItems(server, ep.endpoint, leaf.href, timeoutMs: 2600);
        if (leafNodes == null) continue;
        final before = collected.length;
        absorbDirectVideos(leafNodes, folderHint: '${dir.name} ${leaf.name}');

        // If leaf is a TV Show folder containing Season subdirs, index the show shell cleanly.
        if (collected.length == before &&
            leafNodes.any((n) => n.isDir && _seasonFolderPattern.hasMatch(n.name))) {
          final meta = MediaFilenameParser.parse(leaf.name, categoryHint: dir.name);
          final posterUrl = _pickPosterUrl(ep.origin, leafNodes);
          final id = 'h5_${server.hostLabel}_${meta.matchKey}';
          if (seenIds.add(id)) {
            collected.add(
              MediaItem(
                id: id,
                matchKey: meta.matchKey,
                title: meta.cleanTitle,
                rawTitle: leaf.name,
                kind: _inferKindFromPath('${dir.name} ${leaf.name}') == MediaKind.anime
                    ? MediaKind.anime
                    : MediaKind.series,
                year: meta.year,
                posterUrl: posterUrl,
                backdropUrl: posterUrl,
                genres: const ['TV Series'],
                audioLanguages: meta.audioLanguages,
                isDubbed: meta.isDubbed,
                quality: meta.quality,
                isRecent: true,
                remoteServerId: server.id,
                remoteDetailUrl: leaf.href,
                detailLoaded: false,
              ),
            );
          }
        }
      }
    }

    collected.sort(
      (a, b) => (b.addedAt ?? DateTime(2000))
          .compareTo(a.addedAt ?? DateTime(2000)),
    );
    return collected;
  }

  /// Performs a fast server-side `_h5ai` JSON search (`action: get -> search`).
  Future<List<MediaItem>> search(BdixServer server, String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    if (healthGuard != null && !healthGuard!.isAvailable(server.id)) {
      return const [];
    }

    final ep = _resolveEndpoint(server);
    final resp = await transport.postJson(
      ep.endpoint,
      {
        'action': 'get',
        'search': {
          'href': ep.rootHref,
          'pattern': trimmed,
          'ignorecase': true,
        },
      },
      timeoutMs: 5500,
    );

    if (resp is! Map<String, dynamic>) {
      healthGuard?.recordFailure(server.id);
      return const [];
    }
    healthGuard?.recordSuccess(server.id);

    final searchArr = resp['search'] as List<dynamic>? ?? const [];
    final bestByKey = <String, ({MediaItem item, int qualityRank})>{};

    for (final raw in searchArr) {
      if (raw is! Map<String, dynamic>) continue;
      final rawHref = (raw['href'] ?? '').toString();
      if (rawHref.isEmpty) continue;
      final hit = _classifyHit(rawHref);
      if (hit.titleHint.isEmpty || _ignoredFolderPattern.hasMatch(hit.titleHint)) {
        continue;
      }

      final meta = MediaFilenameParser.parse(hit.titleHint);
      final qRank = MediaFilenameParser.qualityRank(meta.quality ?? hit.titleHint);
      final key = '${MediaFilenameParser.fuzzyBaseTitleKey(meta.cleanTitle)}|${meta.year ?? ''}';
      final existing = bestByKey[key];
      if (existing != null && existing.qualityRank >= qRank) {
        continue;
      }

      bestByKey[key] = (
        qualityRank: qRank,
        item: MediaItem(
          id: 'h5_${server.hostLabel}_${meta.matchKey}',
          matchKey: meta.matchKey,
          title: meta.cleanTitle,
          rawTitle: hit.titleHint,
          kind: hit.kindHint,
          year: meta.year,
          genres: [
            hit.kindHint == MediaKind.anime
                ? 'Anime'
                : (hit.kindHint == MediaKind.series ? 'TV Series' : 'Cinema'),
          ],
          audioLanguages: meta.audioLanguages,
          isDubbed: meta.isDubbed,
          hasSubtitles: meta.hasEmbeddedSub,
          quality: meta.quality,
          popularityScore: qRank * 10,
          remoteServerId: server.id,
          remoteDetailUrl: hit.folderHref,
          detailLoaded: false,
        ),
      );
    }

    final results = bestByKey.values.map((e) => e.item).take(24).toList();
    if (results.isEmpty) return const [];

    // Fetch posters & streams for top results concurrently so search cards shine immediately.
    final previewCount = results.length < 8 ? results.length : 8;
    final enrichedHead = await Future.wait(
      results.take(previewCount).map(
            (item) => hydrateDetail(server, item).catchError((_) => item),
          ),
    );
    return [
      ...enrichedHead,
      ...results.skip(previewCount),
    ];
  }

  /// Hydrates full video links, file sizes, codecs, subtitles, posters & seasons
  /// for a directory or file referenced by [item.remoteDetailUrl].
  Future<MediaItem> hydrateDetail(BdixServer server, MediaItem item) async {
    final detailHref = item.remoteDetailUrl ?? item.remotePostId;
    if (detailHref == null || detailHref.isEmpty) return item;

    final ep = _resolveEndpoint(server);
    if (!detailHref.endsWith('/') && MediaFilenameParser.isVideoFile(detailHref)) {
      final streamUrl = _absoluteUrl(ep.origin, detailHref);
      final meta = MediaFilenameParser.parse(detailHref);
      return item.copyWith(
        sources: [
          StreamSource(
            serverId: server.id,
            serverName: server.name,
            serverPingMs: server.pingMs,
            streamUrl: streamUrl,
            quality: meta.quality ?? item.quality,
            codec: meta.codec,
            releasePrint: meta.releasePrint,
            audioLanguages:
                meta.audioLanguages.isNotEmpty ? meta.audioLanguages : item.audioLanguages,
          ),
        ],
        detailLoaded: true,
      );
    }

    final nodes = await _fetchItems(server, ep.endpoint, detailHref, timeoutMs: 5000);
    if (nodes == null || nodes.isEmpty) {
      return item.copyWith(detailLoaded: true);
    }

    final posterUrl = item.posterUrl ?? _pickPosterUrl(ep.origin, nodes);
    final subEntries = nodes
        .where((n) => !n.isDir && MediaFilenameParser.isSubtitleFile(n.name))
        .map(
          (n) => DirectoryEntry(
            name: n.name,
            url: _absoluteUrl(ep.origin, n.href),
            isDirectory: false,
          ),
        )
        .toList();

    final directVideos =
        nodes.where((n) => !n.isDir && MediaFilenameParser.isVideoFile(n.name)).toList();

    final movieSources = <StreamSource>[];
    final seasonBuckets = <int, List<EpisodeItem>>{};

    void absorbVideoNode(_H5aiNode vid, List<DirectoryEntry> subsPool, {int? forcedSeason}) {
      final parsed = MediaFilenameParser.parse(vid.name);
      final streamUrl = _absoluteUrl(ep.origin, vid.href);
      final matchedSubs = subsPool.isEmpty
          ? const <SubtitleTrack>[]
          : SubtitleConverter.matchSubtitlesForVideo(vid.name, subsPool)
              .map(
                (e) => SubtitleTrack(
                  label: SubtitleConverter.guessLanguageLabel(e.name),
                  url: e.url,
                ),
              )
              .toList();
      final src = StreamSource(
        serverId: server.id,
        serverName: server.name,
        serverPingMs: server.pingMs,
        streamUrl: streamUrl,
        quality: parsed.quality ?? item.quality,
        codec: parsed.codec,
        releasePrint: parsed.releasePrint,
        fileSizeLabel: MediaFilenameParser.formatByteSize(vid.sizeBytes),
        audioLanguages:
            parsed.audioLanguages.isNotEmpty ? parsed.audioLanguages : item.audioLanguages,
        subtitles: matchedSubs,
      );

      final seasonNum = forcedSeason ?? parsed.season;
      final epNum = parsed.episode;
      if (seasonNum != null || epNum != null) {
        final sNum = seasonNum ?? 1;
        final bucket = seasonBuckets.putIfAbsent(sNum, () => <EpisodeItem>[]);
        bucket.add(
          EpisodeItem(
            episodeNumber: epNum ?? (bucket.length + 1),
            title: parsed.cleanTitle.isEmpty ? vid.name : parsed.cleanTitle,
            sources: [src],
          ),
        );
      } else {
        movieSources.add(src);
      }
    }

    for (final v in directVideos) {
      absorbVideoNode(v, subEntries);
    }

    // Check Season X subfolders when dealing with a series directory.
    final seasonDirs = nodes
        .where((n) => n.isDir && _seasonFolderPattern.hasMatch(n.name))
        .take(10)
        .toList();
    if (seasonDirs.isNotEmpty) {
      final seasonLists = await Future.wait(
        seasonDirs.map((sDir) async {
          final match = _seasonFolderPattern.firstMatch(sDir.name);
          final sNum = int.tryParse(match?.group(1) ?? '1') ?? 1;
          final sNodes =
              await _fetchItems(server, ep.endpoint, sDir.href, timeoutMs: 3500);
          return (seasonNum: sNum, nodes: sNodes ?? const <_H5aiNode>[]);
        }),
      );
      for (final sEntry in seasonLists) {
        final sSubs = sEntry.nodes
            .where((n) => !n.isDir && MediaFilenameParser.isSubtitleFile(n.name))
            .map(
              (n) => DirectoryEntry(
                name: n.name,
                url: _absoluteUrl(ep.origin, n.href),
                isDirectory: false,
              ),
            )
            .toList();
        for (final v in sEntry.nodes
            .where((n) => !n.isDir && MediaFilenameParser.isVideoFile(n.name))) {
          absorbVideoNode(v, sSubs, forcedSeason: sEntry.seasonNum);
        }
      }
    }

    final seasons = seasonBuckets.entries.map((e) {
      final eps = e.value..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
      return SeasonItem(
        seasonNumber: e.key,
        title: 'Season ${e.key}',
        episodes: eps,
      );
    }).toList()
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));

    return item.copyWith(
      kind: seasons.isNotEmpty && item.kind == MediaKind.movie
          ? MediaKind.series
          : item.kind,
      posterUrl: posterUrl,
      backdropUrl: item.backdropUrl ?? posterUrl,
      hasSubtitles: item.hasSubtitles ||
          subEntries.isNotEmpty ||
          movieSources.any((s) => s.subtitles.isNotEmpty),
      sources: movieSources.isNotEmpty ? movieSources : item.sources,
      seasons: seasons.isNotEmpty ? seasons : item.seasons,
      detailLoaded: true,
    );
  }

  String? _pickPosterUrl(String origin, List<_H5aiNode> nodes) {
    final images =
        nodes.where((n) => !n.isDir && _imageExtPattern.hasMatch(n.name)).toList();
    if (images.isEmpty) return null;
    for (final img in images) {
      final lower = img.name.toLowerCase();
      if (lower.startsWith('a_al_') ||
          lower.contains('poster') ||
          lower.contains('cover') ||
          lower.contains('folder')) {
        return _absoluteUrl(origin, img.href);
      }
    }
    return _absoluteUrl(origin, images.first.href);
  }
}
