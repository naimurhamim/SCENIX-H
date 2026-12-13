import 'media_item.dart';

/// Persisted playback checkpoint tracking per-title or per-episode progress.
class WatchHistoryEntry {
  const WatchHistoryEntry({
    required this.id,
    required this.mediaMatchKey,
    required this.mediaItem,
    required this.streamUrl,
    required this.serverName,
    this.episodeTitle,
    this.seasonNumber,
    this.episodeNumber,
    required this.positionSeconds,
    required this.durationSeconds,
    required this.updatedAt,
    this.playerName,
  });

  final String id;
  final String mediaMatchKey;
  final MediaItem mediaItem;
  final String streamUrl;
  final String serverName;
  final String? episodeTitle;
  final int? seasonNumber;
  final int? episodeNumber;
  final int positionSeconds;
  final int durationSeconds;
  final DateTime updatedAt;
  final String? playerName;

  bool get playedExternally => playerName != null && playerName!.isNotEmpty;

  /// Canonical key grouping an item/episode cleanly across BDIX mirrors.
  static String buildEntryId({
    required String matchKey,
    int? seasonNumber,
    int? episodeNumber,
  }) {
    if (seasonNumber != null || episodeNumber != null) {
      return '${matchKey}_s${seasonNumber ?? 1}e${episodeNumber ?? 1}';
    }
    return matchKey;
  }

  double get progressFraction {
    if (durationSeconds <= 0) return 0.0;
    return (positionSeconds / durationSeconds).clamp(0.0, 1.0);
  }

  /// Considered finished once playback passes 90% of total runtime.
  bool get isCompleted => durationSeconds > 0 && progressFraction >= 0.90;

  /// Shown in Continue Watching once watched for at least 30s and under 90%.
  bool get isInProgress => positionSeconds >= 30 && !isCompleted;

  int get remainingSeconds {
    if (durationSeconds <= 0) return 0;
    return (durationSeconds - positionSeconds).clamp(0, durationSeconds);
  }

  String get episodeBadge {
    if (seasonNumber != null && episodeNumber != null) {
      final s = seasonNumber!.toString().padLeft(2, '0');
      final e = episodeNumber!.toString().padLeft(2, '0');
      return 'S$s E$e';
    }
    if (episodeNumber != null) {
      return 'E${episodeNumber!.toString().padLeft(2, '0')}';
    }
    return '';
  }

  String get remainingLabel {
    final rem = remainingSeconds;
    if (rem <= 0) return '';
    if (rem < 60) return '${rem}s left';
    final mins = (rem / 60).ceil();
    if (mins < 60) return '${mins}m left';
    final h = mins ~/ 60;
    final m = mins % 60;
    return '${h}h ${m}m left';
  }

  WatchHistoryEntry copyWith({
    String? id,
    String? mediaMatchKey,
    MediaItem? mediaItem,
    String? streamUrl,
    String? serverName,
    String? episodeTitle,
    int? seasonNumber,
    int? episodeNumber,
    int? positionSeconds,
    int? durationSeconds,
    DateTime? updatedAt,
    String? playerName,
  }) {
    return WatchHistoryEntry(
      id: id ?? this.id,
      mediaMatchKey: mediaMatchKey ?? this.mediaMatchKey,
      mediaItem: mediaItem ?? this.mediaItem,
      streamUrl: streamUrl ?? this.streamUrl,
      serverName: serverName ?? this.serverName,
      episodeTitle: episodeTitle ?? this.episodeTitle,
      seasonNumber: seasonNumber ?? this.seasonNumber,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      positionSeconds: positionSeconds ?? this.positionSeconds,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      updatedAt: updatedAt ?? this.updatedAt,
      playerName: playerName ?? this.playerName,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'mediaMatchKey': mediaMatchKey,
        'mediaItem': mediaItem.toJson(),
        'streamUrl': streamUrl,
        'serverName': serverName,
        'episodeTitle': episodeTitle,
        'seasonNumber': seasonNumber,
        'episodeNumber': episodeNumber,
        'positionSeconds': positionSeconds,
        'durationSeconds': durationSeconds,
        'updatedAt': updatedAt.toIso8601String(),
        if (playerName != null) 'playerName': playerName,
      };

  factory WatchHistoryEntry.fromJson(Map<String, dynamic> json) {
    final mediaJson = json['mediaItem'];
    return WatchHistoryEntry(
      id: (json['id'] ?? '').toString(),
      mediaMatchKey: (json['mediaMatchKey'] ?? '').toString(),
      mediaItem: mediaJson is Map<String, dynamic>
          ? MediaItem.fromJson(mediaJson)
          : const MediaItem(
              id: '',
              matchKey: '',
              title: 'Untitled',
              kind: MediaKind.movie,
            ),
      streamUrl: (json['streamUrl'] ?? '').toString(),
      serverName: (json['serverName'] ?? 'BDIX Server').toString(),
      episodeTitle: json['episodeTitle']?.toString(),
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
      positionSeconds: (json['positionSeconds'] as num?)?.toInt() ?? 0,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      playerName: json['playerName']?.toString(),
    );
  }
}
