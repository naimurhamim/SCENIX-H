/// Configured M3U / M3U8 Live TV playlist source (remote URL or local file).
class TvPlaylistSource {
  const TvPlaylistSource({
    required this.id,
    required this.name,
    required this.source,
    this.isLocalFile = false,
    this.isEnabled = true,
    this.channelCount = 0,
    this.lastSyncedAt,
  });

  final String id;
  final String name;
  final String source;
  final bool isLocalFile;
  final bool isEnabled;
  final int channelCount;
  final DateTime? lastSyncedAt;

  TvPlaylistSource copyWith({
    String? id,
    String? name,
    String? source,
    bool? isLocalFile,
    bool? isEnabled,
    int? channelCount,
    DateTime? lastSyncedAt,
  }) {
    return TvPlaylistSource(
      id: id ?? this.id,
      name: name ?? this.name,
      source: source ?? this.source,
      isLocalFile: isLocalFile ?? this.isLocalFile,
      isEnabled: isEnabled ?? this.isEnabled,
      channelCount: channelCount ?? this.channelCount,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'source': source,
        'isLocalFile': isLocalFile,
        'isEnabled': isEnabled,
        'channelCount': channelCount,
        'lastSyncedAt': lastSyncedAt?.toIso8601String(),
      };

  factory TvPlaylistSource.fromJson(Map<String, dynamic> json) =>
      TvPlaylistSource(
        id: (json['id'] ?? json['source'] ?? '').toString(),
        name: (json['name'] ?? 'TV Playlist').toString(),
        source: (json['source'] ?? '').toString(),
        isLocalFile: json['isLocalFile'] == true,
        isEnabled: json['isEnabled'] != false,
        channelCount: (json['channelCount'] as num?)?.toInt() ?? 0,
        lastSyncedAt: json['lastSyncedAt'] != null
            ? DateTime.tryParse(json['lastSyncedAt'].toString())
            : null,
      );
}

/// Parsed Live TV / IPTV channel parsed from an M3U playlist or BDIX TV panel.
class TvChannel {
  const TvChannel({
    required this.id,
    required this.name,
    required this.streamUrl,
    this.logoUrl = '',
    this.group = 'General',
    this.playlistId = '',
    this.userAgent,
    this.referrer,
    this.panelApiUrl,
    this.remoteChannelId,
  });

  final String id;
  final String name;
  final String streamUrl;
  final String logoUrl;
  final String group;
  final String playlistId;
  final String? userAgent;
  final String? referrer;
  final String? panelApiUrl;
  final String? remoteChannelId;

  bool get isBdixPanel => panelApiUrl != null && panelApiUrl!.isNotEmpty;

  /// Canonical deduplication key preserving ASCII alphanumeric + Bengali letters
  /// (`U+0980..U+09FF`) so `"Jamuna TV HD"` and `"JAMUNA TV"` merge into one card.
  static String canonicalChannelKey(String rawName) {
    final cleaned = rawName
        .toLowerCase()
        .replaceAll(RegExp(r'\b(fhd|uhd|hd|sd|4k)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\u0980-\u09FF]+'), '');
    return cleaned.isNotEmpty ? cleaned : rawName.trim().toLowerCase();
  }

  Map<String, String> get httpHeaders => {
        if (userAgent != null && userAgent!.isNotEmpty)
          'User-Agent': userAgent!,
        if (referrer != null && referrer!.isNotEmpty) 'Referer': referrer!,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'streamUrl': streamUrl,
        'logoUrl': logoUrl,
        'group': group,
        'playlistId': playlistId,
        'userAgent': userAgent,
        'referrer': referrer,
        'panelApiUrl': panelApiUrl,
        'remoteChannelId': remoteChannelId,
      };

  factory TvChannel.fromJson(Map<String, dynamic> json) => TvChannel(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? 'Live Channel').toString(),
        streamUrl: (json['streamUrl'] ?? '').toString(),
        logoUrl: (json['logoUrl'] ?? '').toString(),
        group: (json['group'] ?? 'General').toString(),
        playlistId: (json['playlistId'] ?? '').toString(),
        userAgent: json['userAgent']?.toString(),
        referrer: json['referrer']?.toString(),
        panelApiUrl: json['panelApiUrl']?.toString(),
        remoteChannelId: json['remoteChannelId']?.toString(),
      );
}
