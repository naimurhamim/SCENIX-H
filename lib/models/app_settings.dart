/// Preferred target media player when launching streams.
enum PreferredPlayer {
  inAppMx('SCENIX In-App Player (MX Style)', 'in_app_mx'),
  askEveryTime('Ask Every Time', 'chooser'),
  mxFree('MX Player', 'mx_free'),
  mxPro('MX Player Pro', 'mx_pro'),
  vlc('VLC Media Player', 'vlc'),
  mpv('MPV Player', 'mpv'),
  potPlayer('PotPlayer', 'potplayer'),
  builtInWeb('Built-in Web Player', 'web');

  const PreferredPlayer(this.label, this.channelKey);
  final String label;
  final String channelKey;
}

/// Preferred theme appearance mode for SCENIX-H.
enum AppThemeMode {
  system('System (Auto)'),
  dark('Dark (Black & Crimson)'),
  light('Light (White & Crimson)');

  const AppThemeMode(this.label);
  final String label;
}

/// Persistent user configuration for SCENIX-H.
class AppSettings {
  const AppSettings({
    this.bdixListUrl =
        'https://sites.google.com/view/bdixftpserverlist/media-ftp-servers',
    this.proxyBaseUrl = 'http://127.0.0.1:8787',
    this.preferredPlayer = PreferredPlayer.askEveryTime,
    this.tmdbApiKey = '',
    this.omdbApiKey = '',
    this.tasteDiveApiKey = '',
    this.watchmodeApiKey = '',
    this.scanTimeoutMs = 2800,
    this.enrichMetadata = true,
    this.preferredSubtitleLang = 'auto',
    this.uiLanguage = 'en',
    this.themeMode = AppThemeMode.system,
  });

  final String bdixListUrl;
  final String proxyBaseUrl;
  final PreferredPlayer preferredPlayer;
  final String tmdbApiKey;
  final String omdbApiKey;
  final String tasteDiveApiKey;
  final String watchmodeApiKey;
  final int scanTimeoutMs;
  final bool enrichMetadata;
  final String preferredSubtitleLang;
  final String uiLanguage;
  final AppThemeMode themeMode;

  AppSettings copyWith({
    String? bdixListUrl,
    String? proxyBaseUrl,
    PreferredPlayer? preferredPlayer,
    String? tmdbApiKey,
    String? omdbApiKey,
    String? tasteDiveApiKey,
    String? watchmodeApiKey,
    int? scanTimeoutMs,
    bool? enrichMetadata,
    String? preferredSubtitleLang,
    String? uiLanguage,
    AppThemeMode? themeMode,
  }) {
    return AppSettings(
      bdixListUrl: bdixListUrl ?? this.bdixListUrl,
      proxyBaseUrl: proxyBaseUrl ?? this.proxyBaseUrl,
      preferredPlayer: preferredPlayer ?? this.preferredPlayer,
      tmdbApiKey: tmdbApiKey ?? this.tmdbApiKey,
      omdbApiKey: omdbApiKey ?? this.omdbApiKey,
      tasteDiveApiKey: tasteDiveApiKey ?? this.tasteDiveApiKey,
      watchmodeApiKey: watchmodeApiKey ?? this.watchmodeApiKey,
      scanTimeoutMs: scanTimeoutMs ?? this.scanTimeoutMs,
      enrichMetadata: enrichMetadata ?? this.enrichMetadata,
      preferredSubtitleLang:
          preferredSubtitleLang ?? this.preferredSubtitleLang,
      uiLanguage: uiLanguage ?? this.uiLanguage,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'bdixListUrl': bdixListUrl,
        'proxyBaseUrl': proxyBaseUrl,
        'preferredPlayer': preferredPlayer.name,
        'tmdbApiKey': tmdbApiKey,
        'omdbApiKey': omdbApiKey,
        'tasteDiveApiKey': tasteDiveApiKey,
        'watchmodeApiKey': watchmodeApiKey,
        'scanTimeoutMs': scanTimeoutMs,
        'enrichMetadata': enrichMetadata,
        'preferredSubtitleLang': preferredSubtitleLang,
        'uiLanguage': uiLanguage,
        'themeMode': themeMode.name,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final playerName = (json['preferredPlayer'] ?? 'askEveryTime').toString();
    final player = PreferredPlayer.values.firstWhere(
      (e) => e.name == playerName,
      orElse: () => PreferredPlayer.askEveryTime,
    );
    final themeName = (json['themeMode'] ?? 'system').toString();
    final themeMode = AppThemeMode.values.firstWhere(
      (e) => e.name == themeName,
      orElse: () => AppThemeMode.system,
    );
    return AppSettings(
      bdixListUrl: (json['bdixListUrl'] ??
              'https://sites.google.com/view/bdixftpserverlist/media-ftp-servers')
          .toString(),
      proxyBaseUrl: (json['proxyBaseUrl'] ?? 'http://127.0.0.1:8787').toString(),
      preferredPlayer: player,
      tmdbApiKey: (json['tmdbApiKey'] ?? '').toString(),
      omdbApiKey: (json['omdbApiKey'] ?? '').toString(),
      tasteDiveApiKey: (json['tasteDiveApiKey'] ?? '').toString(),
      watchmodeApiKey: (json['watchmodeApiKey'] ?? '').toString(),
      scanTimeoutMs: (json['scanTimeoutMs'] as num?)?.toInt() ?? 2800,
      enrichMetadata: json['enrichMetadata'] != false,
      preferredSubtitleLang:
          (json['preferredSubtitleLang'] ?? 'auto').toString(),
      uiLanguage: (json['uiLanguage'] ?? 'en').toString(),
      themeMode: themeMode,
    );
  }
}
