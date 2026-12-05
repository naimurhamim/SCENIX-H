/// Detected server backend protocol / type.
enum BdixServerType {
  circleFtp,
  h5aiIndex,
  openDirectory,
  wordPressDooPlay,
  embyJellyfin,
  liveTvPanel,
  mediaPortal,
  ispHomepage,
  unknown,
  offline;

  String get label => switch (this) {
        BdixServerType.circleFtp => 'CircleFTP API',
        BdixServerType.h5aiIndex => 'H5AI Index API',
        BdixServerType.openDirectory => 'Open Directory',
        BdixServerType.wordPressDooPlay => 'WP Cinema API',
        BdixServerType.embyJellyfin => 'Emby / Jellyfin',
        BdixServerType.liveTvPanel => 'BDIX Live TV',
        BdixServerType.mediaPortal => 'Media Portal',
        BdixServerType.ispHomepage => 'ISP Site',
        BdixServerType.unknown => 'Web Server',
        BdixServerType.offline => 'Offline',
      };

  bool get isLiveTvPanel => this == BdixServerType.liveTvPanel;

  bool get isStreamCatalogSupported => switch (this) {
        BdixServerType.circleFtp ||
        BdixServerType.h5aiIndex ||
        BdixServerType.openDirectory ||
        BdixServerType.wordPressDooPlay ||
        BdixServerType.embyJellyfin =>
          true,
        _ => false,
      };

  bool get isMediaServer => switch (this) {
        BdixServerType.circleFtp ||
        BdixServerType.h5aiIndex ||
        BdixServerType.openDirectory ||
        BdixServerType.wordPressDooPlay ||
        BdixServerType.embyJellyfin ||
        BdixServerType.liveTvPanel ||
        BdixServerType.mediaPortal =>
          true,
        _ => false,
      };
}

/// Represents a BDIX server entry probed against the user's current ISP connection.
class BdixServer {
  const BdixServer({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.type,
    required this.isAlive,
    required this.pingMs,
    this.finalUrl,
    this.apiBaseUrl,
    this.isEnabled = true,
    this.isCustom = false,
    this.lastCheckedAt,
    this.catalogCount = 0,
  });

  final String id;
  final String name;
  final String baseUrl;
  final BdixServerType type;
  final bool isAlive;
  final int pingMs;
  final String? finalUrl;
  final String? apiBaseUrl;
  final bool isEnabled;
  final bool isCustom;
  final DateTime? lastCheckedAt;
  final int catalogCount;

  String get hostLabel {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) return baseUrl;
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  BdixServer copyWith({
    String? id,
    String? name,
    String? baseUrl,
    BdixServerType? type,
    bool? isAlive,
    int? pingMs,
    String? finalUrl,
    String? apiBaseUrl,
    bool? isEnabled,
    bool? isCustom,
    DateTime? lastCheckedAt,
    int? catalogCount,
  }) {
    return BdixServer(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      type: type ?? this.type,
      isAlive: isAlive ?? this.isAlive,
      pingMs: pingMs ?? this.pingMs,
      finalUrl: finalUrl ?? this.finalUrl,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      isEnabled: isEnabled ?? this.isEnabled,
      isCustom: isCustom ?? this.isCustom,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      catalogCount: catalogCount ?? this.catalogCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'type': type.name,
        'isAlive': isAlive,
        'pingMs': pingMs,
        'finalUrl': finalUrl,
        'apiBaseUrl': apiBaseUrl,
        'isEnabled': isEnabled,
        'isCustom': isCustom,
        'lastCheckedAt': lastCheckedAt?.toIso8601String(),
        'catalogCount': catalogCount,
      };

  factory BdixServer.fromJson(Map<String, dynamic> json) {
    final typeName = (json['type'] ?? 'unknown').toString();
    final parsedType = BdixServerType.values.firstWhere(
      (e) => e.name == typeName,
      orElse: () => BdixServerType.unknown,
    );
    return BdixServer(
      id: (json['id'] ?? json['baseUrl'] ?? '').toString(),
      name: (json['name'] ?? 'BDIX Server').toString(),
      baseUrl: (json['baseUrl'] ?? '').toString(),
      type: parsedType,
      isAlive: json['isAlive'] == true,
      pingMs: (json['pingMs'] as num?)?.toInt() ?? 9999,
      finalUrl: json['finalUrl']?.toString(),
      apiBaseUrl: json['apiBaseUrl']?.toString(),
      isEnabled: json['isEnabled'] != false,
      isCustom: json['isCustom'] == true,
      lastCheckedAt: json['lastCheckedAt'] != null
          ? DateTime.tryParse(json['lastCheckedAt'].toString())
          : null,
      catalogCount: (json['catalogCount'] as num?)?.toInt() ?? 0,
    );
  }
}
