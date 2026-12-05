/// Primary media category for catalog filtering and OTT tabs.
enum MediaKind {
  movie,
  series,
  anime;

  String get label => switch (this) {
        MediaKind.movie => 'Movie',
        MediaKind.series => 'Series',
        MediaKind.anime => 'Anime',
      };
}

/// External or sidecar subtitle file (`.srt` / `.vtt`) associated with a stream.
class SubtitleTrack {
  const SubtitleTrack({
    required this.label,
    required this.url,
    this.languageCode = 'en',
  });

  final String label;
  final String url;
  final String languageCode;

  Map<String, dynamic> toJson() => {
        'label': label,
        'url': url,
        'languageCode': languageCode,
      };

  factory SubtitleTrack.fromJson(Map<String, dynamic> json) => SubtitleTrack(
        label: (json['label'] ?? 'Subtitle').toString(),
        url: (json['url'] ?? '').toString(),
        languageCode: (json['languageCode'] ?? 'en').toString(),
      );
}

/// A playable video stream hosted on a specific live BDIX server.
class StreamSource {
  const StreamSource({
    required this.serverId,
    required this.serverName,
    required this.serverPingMs,
    required this.streamUrl,
    this.quality,
    this.codec,
    this.releasePrint,
    this.fileSizeLabel,
    this.audioLanguages = const [],
    this.subtitles = const [],
    this.isPortalOnly = false,
  });

  final String serverId;
  final String serverName;
  final int serverPingMs;
  final String streamUrl;
  final String? quality;
  final String? codec;
  final String? releasePrint;
  final String? fileSizeLabel;
  final List<String> audioLanguages;
  final List<SubtitleTrack> subtitles;
  final bool isPortalOnly;

  Map<String, dynamic> toJson() => {
        'serverId': serverId,
        'serverName': serverName,
        'serverPingMs': serverPingMs,
        'streamUrl': streamUrl,
        'quality': quality,
        'codec': codec,
        'releasePrint': releasePrint,
        'fileSizeLabel': fileSizeLabel,
        'audioLanguages': audioLanguages,
        'subtitles': subtitles.map((e) => e.toJson()).toList(),
        'isPortalOnly': isPortalOnly,
      };

  factory StreamSource.fromJson(Map<String, dynamic> json) => StreamSource(
        serverId: (json['serverId'] ?? '').toString(),
        serverName: (json['serverName'] ?? 'BDIX Server').toString(),
        serverPingMs: (json['serverPingMs'] as num?)?.toInt() ?? 0,
        streamUrl: (json['streamUrl'] ?? '').toString(),
        quality: json['quality']?.toString(),
        codec: json['codec']?.toString(),
        releasePrint: json['releasePrint']?.toString(),
        fileSizeLabel: json['fileSizeLabel']?.toString(),
        audioLanguages: (json['audioLanguages'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        subtitles: (json['subtitles'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SubtitleTrack.fromJson)
            .toList(),
        isPortalOnly: json['isPortalOnly'] == true,
      );
}

/// A single episode inside a season, potentially served by multiple BDIX servers.
class EpisodeItem {
  const EpisodeItem({
    required this.episodeNumber,
    required this.title,
    this.sources = const [],
  });

  final int episodeNumber;
  final String title;
  final List<StreamSource> sources;

  Map<String, dynamic> toJson() => {
        'episodeNumber': episodeNumber,
        'title': title,
        'sources': sources.map((e) => e.toJson()).toList(),
      };

  factory EpisodeItem.fromJson(Map<String, dynamic> json) => EpisodeItem(
        episodeNumber: (json['episodeNumber'] as num?)?.toInt() ?? 1,
        title: (json['title'] ?? 'Episode').toString(),
        sources: (json['sources'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(StreamSource.fromJson)
            .toList(),
      );
}

/// A season grouping episodes for TV series and anime.
class SeasonItem {
  const SeasonItem({
    required this.seasonNumber,
    required this.title,
    this.episodes = const [],
  });

  final int seasonNumber;
  final String title;
  final List<EpisodeItem> episodes;

  Map<String, dynamic> toJson() => {
        'seasonNumber': seasonNumber,
        'title': title,
        'episodes': episodes.map((e) => e.toJson()).toList(),
      };

  factory SeasonItem.fromJson(Map<String, dynamic> json) => SeasonItem(
        seasonNumber: (json['seasonNumber'] as num?)?.toInt() ?? 1,
        title: (json['title'] ?? 'Season 1').toString(),
        episodes: (json['episodes'] as List<dynamic>? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(EpisodeItem.fromJson)
            .toList(),
      );
}

/// Reference to a remote server post/detail entry so merged multi-server items
/// can lazily hydrate streams and episodes from all matching BDIX servers.
class RemoteMediaRef {
  const RemoteMediaRef({
    required this.serverId,
    this.postId,
    this.detailUrl,
  });

  final String serverId;
  final String? postId;
  final String? detailUrl;

  String get identityKey => '$serverId|${postId ?? ''}|${detailUrl ?? ''}';

  Map<String, dynamic> toJson() => {
        'serverId': serverId,
        'postId': postId,
        'detailUrl': detailUrl,
      };

  factory RemoteMediaRef.fromJson(Map<String, dynamic> json) => RemoteMediaRef(
        serverId: (json['serverId'] ?? '').toString(),
        postId: json['postId']?.toString(),
        detailUrl: json['detailUrl']?.toString(),
      );
}

/// Unified OTT catalog entity aggregated across one or more active BDIX servers.
class MediaItem {
  const MediaItem({
    required this.id,
    required this.matchKey,
    required this.title,
    required this.kind,
    this.rawTitle,
    this.year,
    this.posterUrl,
    this.backdropUrl,
    this.overview,
    this.genres = const [],
    this.audioLanguages = const [],
    this.isDubbed = false,
    this.hasSubtitles = false,
    this.quality,
    this.watchTime,
    this.rating,
    this.imdbId,
    this.cast = const [],
    this.directors = const [],
    this.popularityScore = 0,
    this.addedAt,
    this.isTrending = false,
    this.isRecent = false,
    this.sources = const [],
    this.seasons = const [],
    this.remoteServerId,
    this.remotePostId,
    this.remoteDetailUrl,
    this.remoteRefs = const [],
    this.detailLoaded = false,
  });

  final String id;
  final String matchKey;
  final String title;
  final MediaKind kind;
  final String? rawTitle;
  final String? year;
  final String? posterUrl;
  final String? backdropUrl;
  final String? overview;
  final List<String> genres;
  final List<String> audioLanguages;
  final bool isDubbed;
  final bool hasSubtitles;
  final String? quality;
  final String? watchTime;
  final double? rating;
  final String? imdbId;
  final List<String> cast;
  final List<String> directors;
  final int popularityScore;
  final DateTime? addedAt;
  final bool isTrending;
  final bool isRecent;
  final List<StreamSource> sources;
  final List<SeasonItem> seasons;
  final String? remoteServerId;
  final String? remotePostId;
  final String? remoteDetailUrl;
  final List<RemoteMediaRef> remoteRefs;
  final bool detailLoaded;

  List<RemoteMediaRef> get allRemoteRefs {
    final map = <String, RemoteMediaRef>{};
    if (remoteServerId != null && remoteServerId!.isNotEmpty) {
      final legacy = RemoteMediaRef(
        serverId: remoteServerId!,
        postId: remotePostId,
        detailUrl: remoteDetailUrl,
      );
      map[legacy.identityKey] = legacy;
    }
    for (final r in remoteRefs) {
      if (r.serverId.isNotEmpty) {
        map[r.identityKey] = r;
      }
    }
    return map.values.toList();
  }

  List<String> get serverNames {
    final names = <String>{};
    for (final s in sources) {
      names.add(s.serverName);
    }
    for (final season in seasons) {
      for (final ep in season.episodes) {
        for (final s in ep.sources) {
          names.add(s.serverName);
        }
      }
    }
    return names.toList();
  }

  MediaItem copyWith({
    String? id,
    String? matchKey,
    String? title,
    MediaKind? kind,
    String? rawTitle,
    String? year,
    String? posterUrl,
    String? backdropUrl,
    String? overview,
    List<String>? genres,
    List<String>? audioLanguages,
    bool? isDubbed,
    bool? hasSubtitles,
    String? quality,
    String? watchTime,
    double? rating,
    String? imdbId,
    List<String>? cast,
    List<String>? directors,
    int? popularityScore,
    DateTime? addedAt,
    bool? isTrending,
    bool? isRecent,
    List<StreamSource>? sources,
    List<SeasonItem>? seasons,
    String? remoteServerId,
    String? remotePostId,
    String? remoteDetailUrl,
    List<RemoteMediaRef>? remoteRefs,
    bool? detailLoaded,
  }) {
    return MediaItem(
      id: id ?? this.id,
      matchKey: matchKey ?? this.matchKey,
      title: title ?? this.title,
      kind: kind ?? this.kind,
      rawTitle: rawTitle ?? this.rawTitle,
      year: year ?? this.year,
      posterUrl: posterUrl ?? this.posterUrl,
      backdropUrl: backdropUrl ?? this.backdropUrl,
      overview: overview ?? this.overview,
      genres: genres ?? this.genres,
      audioLanguages: audioLanguages ?? this.audioLanguages,
      isDubbed: isDubbed ?? this.isDubbed,
      hasSubtitles: hasSubtitles ?? this.hasSubtitles,
      quality: quality ?? this.quality,
      watchTime: watchTime ?? this.watchTime,
      rating: rating ?? this.rating,
      imdbId: imdbId ?? this.imdbId,
      cast: cast ?? this.cast,
      directors: directors ?? this.directors,
      popularityScore: popularityScore ?? this.popularityScore,
      addedAt: addedAt ?? this.addedAt,
      isTrending: isTrending ?? this.isTrending,
      isRecent: isRecent ?? this.isRecent,
      sources: sources ?? this.sources,
      seasons: seasons ?? this.seasons,
      remoteServerId: remoteServerId ?? this.remoteServerId,
      remotePostId: remotePostId ?? this.remotePostId,
      remoteDetailUrl: remoteDetailUrl ?? this.remoteDetailUrl,
      remoteRefs: remoteRefs ?? this.remoteRefs,
      detailLoaded: detailLoaded ?? this.detailLoaded,
    );
  }

  /// Merges another server's [MediaItem] matching the same title into this item,
  /// deduplicating stream sources, combining multi-server episodes, and keeping remote refs.
  MediaItem mergeWith(MediaItem other) {
    final mergedGenres = <String>{...genres, ...other.genres}.toList();
    final mergedAudio = <String>{...audioLanguages, ...other.audioLanguages}.toList();
    final mergedCast = <String>{...cast, ...other.cast}.toList();
    final mergedDirectors = <String>{...directors, ...other.directors}.toList();
    final mergedSources = _mergeStreamSourceList([...sources, ...other.sources]);
    final mergedSeasons = _mergeSeasons(seasons, other.seasons);

    final refMap = <String, RemoteMediaRef>{};
    for (final r in [...allRemoteRefs, ...other.allRemoteRefs]) {
      refMap[r.identityKey] = r;
    }

    return copyWith(
      year: (year != null && year!.isNotEmpty) ? year : other.year,
      posterUrl: posterUrl ?? other.posterUrl,
      backdropUrl: backdropUrl ?? other.backdropUrl,
      overview: (overview != null && overview!.isNotEmpty) ? overview : other.overview,
      genres: mergedGenres,
      audioLanguages: mergedAudio,
      isDubbed: isDubbed || other.isDubbed,
      hasSubtitles: hasSubtitles || other.hasSubtitles,
      quality: quality ?? other.quality,
      watchTime: watchTime ?? other.watchTime,
      rating: rating ?? other.rating,
      imdbId: (imdbId != null && imdbId!.isNotEmpty) ? imdbId : other.imdbId,
      cast: mergedCast,
      directors: mergedDirectors,
      popularityScore:
          popularityScore > other.popularityScore ? popularityScore : other.popularityScore,
      isTrending: isTrending || other.isTrending,
      isRecent: isRecent || other.isRecent,
      sources: mergedSources,
      seasons: mergedSeasons,
      remoteRefs: refMap.values.toList(),
      detailLoaded: detailLoaded || other.detailLoaded,
    );
  }

  static List<StreamSource> _mergeStreamSourceList(List<StreamSource> input) {
    final realServerIds = <String>{
      for (final s in input)
        if (s.streamUrl.isNotEmpty) s.serverId,
    };
    final out = <StreamSource>[];
    for (final s in input) {
      if (s.streamUrl.isEmpty && realServerIds.contains(s.serverId)) {
        continue;
      }
      final duplicate = out.any(
        (e) => s.streamUrl.isNotEmpty
            ? e.streamUrl == s.streamUrl
            : e.serverId == s.serverId && e.streamUrl.isEmpty,
      );
      if (!duplicate) {
        out.add(s);
      }
    }
    out.sort((a, b) => a.serverPingMs.compareTo(b.serverPingMs));
    return out;
  }

  static List<SeasonItem> _mergeSeasons(
    List<SeasonItem> first,
    List<SeasonItem> second,
  ) {
    if (first.isEmpty) return second;
    if (second.isEmpty) return first;

    final seasonMap = <int, SeasonItem>{
      for (final s in first) s.seasonNumber: s,
    };

    for (final incomingSeason in second) {
      final existingSeason = seasonMap[incomingSeason.seasonNumber];
      if (existingSeason == null) {
        seasonMap[incomingSeason.seasonNumber] = incomingSeason;
        continue;
      }

      final epMap = <int, EpisodeItem>{
        for (final ep in existingSeason.episodes) ep.episodeNumber: ep,
      };
      for (final incomingEp in incomingSeason.episodes) {
        final existingEp = epMap[incomingEp.episodeNumber];
        if (existingEp == null) {
          epMap[incomingEp.episodeNumber] = incomingEp;
        } else {
          epMap[incomingEp.episodeNumber] = EpisodeItem(
            episodeNumber: existingEp.episodeNumber,
            title: existingEp.title.isNotEmpty ? existingEp.title : incomingEp.title,
            sources: _mergeStreamSourceList([
              ...existingEp.sources,
              ...incomingEp.sources,
            ]),
          );
        }
      }

      final sortedEps = epMap.values.toList()
        ..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));
      seasonMap[incomingSeason.seasonNumber] = SeasonItem(
        seasonNumber: existingSeason.seasonNumber,
        title: existingSeason.title,
        episodes: sortedEps,
      );
    }

    final sortedSeasons = seasonMap.values.toList()
      ..sort((a, b) => a.seasonNumber.compareTo(b.seasonNumber));
    return sortedSeasons;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'matchKey': matchKey,
        'title': title,
        'kind': kind.name,
        'rawTitle': rawTitle,
        'year': year,
        'posterUrl': posterUrl,
        'backdropUrl': backdropUrl,
        'overview': overview,
        'genres': genres,
        'audioLanguages': audioLanguages,
        'isDubbed': isDubbed,
        'hasSubtitles': hasSubtitles,
        'quality': quality,
        'watchTime': watchTime,
        'rating': rating,
        'imdbId': imdbId,
        'cast': cast,
        'directors': directors,
        'popularityScore': popularityScore,
        'addedAt': addedAt?.toIso8601String(),
        'isTrending': isTrending,
        'isRecent': isRecent,
        'sources': sources.map((e) => e.toJson()).toList(),
        'seasons': seasons.map((e) => e.toJson()).toList(),
        'remoteServerId': remoteServerId,
        'remotePostId': remotePostId,
        'remoteDetailUrl': remoteDetailUrl,
        'remoteRefs': remoteRefs.map((e) => e.toJson()).toList(),
        'detailLoaded': detailLoaded,
      };

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    final kindStr = (json['kind'] ?? 'movie').toString();
    final parsedKind = MediaKind.values.firstWhere(
      (e) => e.name == kindStr,
      orElse: () => MediaKind.movie,
    );
    return MediaItem(
      id: (json['id'] ?? '').toString(),
      matchKey: (json['matchKey'] ?? '').toString(),
      title: (json['title'] ?? 'Untitled').toString(),
      kind: parsedKind,
      rawTitle: json['rawTitle']?.toString(),
      year: json['year']?.toString(),
      posterUrl: json['posterUrl']?.toString(),
      backdropUrl: json['backdropUrl']?.toString(),
      overview: json['overview']?.toString(),
      genres: (json['genres'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      audioLanguages:
          (json['audioLanguages'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      isDubbed: json['isDubbed'] == true,
      hasSubtitles: json['hasSubtitles'] == true,
      quality: json['quality']?.toString(),
      watchTime: json['watchTime']?.toString(),
      rating: (json['rating'] as num?)?.toDouble(),
      imdbId: json['imdbId']?.toString(),
      cast: (json['cast'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      directors:
          (json['directors'] as List<dynamic>? ?? []).map((e) => e.toString()).toList(),
      popularityScore: (json['popularityScore'] as num?)?.toInt() ?? 0,
      addedAt: json['addedAt'] != null ? DateTime.tryParse(json['addedAt'].toString()) : null,
      isTrending: json['isTrending'] == true,
      isRecent: json['isRecent'] == true,
      sources: (json['sources'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(StreamSource.fromJson)
          .toList(),
      seasons: (json['seasons'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(SeasonItem.fromJson)
          .toList(),
      remoteServerId: json['remoteServerId']?.toString(),
      remotePostId: json['remotePostId']?.toString(),
      remoteDetailUrl: json['remoteDetailUrl']?.toString(),
      remoteRefs: (json['remoteRefs'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(RemoteMediaRef.fromJson)
          .toList(),
      detailLoaded: json['detailLoaded'] == true,
    );
  }
}
