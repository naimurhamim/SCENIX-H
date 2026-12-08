import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
import '../models/bdix_server.dart';
import '../models/download_task.dart';
import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../models/watch_history_entry.dart';

/// Persists scanned BDIX servers, user settings, watchlist, and search history locally.
class StorageService {
  static const String _serversKey = 'scenix_servers_v1';
  static const String _customUrlsKey = 'scenix_custom_urls_v1';
  static const String _settingsKey = 'scenix_settings_v1';
  static const String _watchlistKey = 'scenix_watchlist_v1';
  static const String _recentSearchesKey = 'scenix_recent_searches_v1';
  static const String _lastScanKey = 'scenix_last_scan_v1';
  static const String _playbackPositionsKey = 'scenix_playback_positions_v1';
  static const String _catalogCacheKey = 'scenix_catalog_cache_v1';
  static const String _catalogCachedAtKey = 'scenix_catalog_cached_at_v1';
  static const String _watchHistoryKey = 'scenix_watch_history_v1';
  static const String _downloadTasksKey = 'scenix_download_tasks_v1';
  static const String _tvPlaylistsKey = 'scenix_tv_playlists_v1';
  static const String _favoriteTvChannelsKey = 'scenix_tv_favorites_v1';
  static const String _liveTvStateKey = 'scenix_tv_state_v1';
  static const String _skippedUpdateVersionKey = 'scenix_skipped_update_version_v1';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<AppSettings> loadSettings() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await _prefs;
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<List<BdixServer>> loadServers() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_serversKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(BdixServer.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveServers(List<BdixServer> servers) async {
    final prefs = await _prefs;
    await prefs.setString(
      _serversKey,
      jsonEncode(servers.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<String>> loadCustomUrls() async {
    final prefs = await _prefs;
    return prefs.getStringList(_customUrlsKey) ?? const [];
  }

  Future<void> saveCustomUrls(List<String> urls) async {
    final prefs = await _prefs;
    await prefs.setStringList(_customUrlsKey, urls);
  }

  Future<DateTime?> loadLastScanAt() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_lastScanKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<void> saveLastScanAt(DateTime time) async {
    final prefs = await _prefs;
    await prefs.setString(_lastScanKey, time.toIso8601String());
  }

  Future<List<MediaItem>> loadWatchlist() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_watchlistKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(MediaItem.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveWatchlist(List<MediaItem> items) async {
    final prefs = await _prefs;
    await prefs.setString(
      _watchlistKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<String>> loadRecentSearches() async {
    final prefs = await _prefs;
    return prefs.getStringList(_recentSearchesKey) ?? const [];
  }

  Future<void> saveRecentSearches(List<String> queries) async {
    final prefs = await _prefs;
    await prefs.setStringList(_recentSearchesKey, queries.take(12).toList());
  }

  /// Loads saved playback resume timestamp in seconds for a stream URL or key.
  Future<int> loadPlaybackPositionSec(String mediaKey) async {
    final prefs = await _prefs;
    final raw = prefs.getString(_playbackPositionsKey);
    if (raw == null || raw.isEmpty) return 0;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return (map[mediaKey] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Saves playback resume timestamp in seconds, capping history to 60 recent items.
  Future<void> savePlaybackPositionSec(String mediaKey, int seconds) async {
    if (mediaKey.isEmpty) return;
    final prefs = await _prefs;
    final raw = prefs.getString(_playbackPositionsKey);
    final map = <String, int>{};
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          final v = (entry.value as num?)?.toInt();
          if (v != null) map[entry.key] = v;
        }
      } catch (_) {}
    }
    map.remove(mediaKey);
    if (seconds > 5) {
      map[mediaKey] = seconds;
    }
    while (map.length > 60) {
      map.remove(map.keys.first);
    }
    await prefs.setString(_playbackPositionsKey, jsonEncode(map));
  }

  /// Loads cached catalog items and their last sync timestamp.
  Future<({List<MediaItem> items, DateTime? cachedAt})> loadCachedCatalog() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_catalogCacheKey);
    final tsRaw = prefs.getString(_catalogCachedAtKey);
    final cachedAt = tsRaw == null ? null : DateTime.tryParse(tsRaw);
    if (raw == null || raw.isEmpty) {
      return (items: const <MediaItem>[], cachedAt: cachedAt);
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      final items = list
          .whereType<Map<String, dynamic>>()
          .map(MediaItem.fromJson)
          .toList();
      return (items: items, cachedAt: cachedAt);
    } catch (_) {
      return (items: const <MediaItem>[], cachedAt: null);
    }
  }

  /// Persists up to 600 aggregated catalog items so restarts load instantaneously.
  Future<void> saveCachedCatalog(List<MediaItem> items) async {
    final prefs = await _prefs;
    final trimmed = items.take(600).map((e) => e.toJson()).toList();
    await prefs.setString(_catalogCacheKey, jsonEncode(trimmed));
    await prefs.setString(
      _catalogCachedAtKey,
      DateTime.now().toIso8601String(),
    );
  }

  Future<void> clearCachedCatalog() async {
    final prefs = await _prefs;
    await prefs.remove(_catalogCacheKey);
    await prefs.remove(_catalogCachedAtKey);
  }

  Future<List<WatchHistoryEntry>> loadWatchHistory() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_watchHistoryKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(WatchHistoryEntry.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveWatchHistory(List<WatchHistoryEntry> entries) async {
    final prefs = await _prefs;
    final capped = entries.take(100).map((e) => e.toJson()).toList();
    await prefs.setString(_watchHistoryKey, jsonEncode(capped));
  }

  Future<List<DownloadTask>> loadDownloadTasks() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_downloadTasksKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(DownloadTask.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveDownloadTasks(List<DownloadTask> tasks) async {
    final prefs = await _prefs;
    await prefs.setString(
      _downloadTasksKey,
      jsonEncode(tasks.take(150).map((e) => e.toJson()).toList()),
    );
  }

  Future<List<TvPlaylistSource>?> loadTvPlaylists() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_tvPlaylistsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(TvPlaylistSource.fromJson)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveTvPlaylists(List<TvPlaylistSource> playlists) async {
    final prefs = await _prefs;
    await prefs.setString(
      _tvPlaylistsKey,
      jsonEncode(playlists.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<String>> loadFavoriteTvChannelIds() async {
    final prefs = await _prefs;
    return prefs.getStringList(_favoriteTvChannelsKey) ?? const [];
  }

  Future<void> saveFavoriteTvChannelIds(List<String> ids) async {
    final prefs = await _prefs;
    await prefs.setStringList(_favoriteTvChannelsKey, ids);
  }

  Future<({String? lastGroup, String? lastChannelKey})> loadLiveTvState() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_liveTvStateKey);
    if (raw == null || raw.isEmpty) {
      return (lastGroup: null, lastChannelKey: null);
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return (
        lastGroup: map['lastGroup']?.toString(),
        lastChannelKey: map['lastChannelKey']?.toString(),
      );
    } catch (_) {
      return (lastGroup: null, lastChannelKey: null);
    }
  }

  Future<void> saveLiveTvState({
    String? lastGroup,
    String? lastChannelKey,
  }) async {
    final prefs = await _prefs;
    await prefs.setString(
      _liveTvStateKey,
      jsonEncode({
        'lastGroup': lastGroup,
        'lastChannelKey': lastChannelKey,
      }),
    );
  }

  Future<String?> loadSkippedUpdateVersion() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_skippedUpdateVersionKey)?.trim();
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  Future<void> saveSkippedUpdateVersion(String? version) async {
    final prefs = await _prefs;
    final clean = version?.trim() ?? '';
    if (clean.isEmpty) {
      await prefs.remove(_skippedUpdateVersionKey);
    } else {
      await prefs.setString(_skippedUpdateVersionKey, clean);
    }
  }
}
