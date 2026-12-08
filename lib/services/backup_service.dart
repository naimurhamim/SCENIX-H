import 'dart:convert';

import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../models/watch_history_entry.dart';
import 'backup_stub.dart' if (dart.library.io) 'backup_io.dart' as io;
import 'storage_service.dart';
import 'update_service.dart';

typedef BackupImportSummary = ({
  int watchlistCount,
  int historyCount,
  int customUrlsCount,
  int playlistsCount,
});

/// Portable `.json` backup/restore service for settings, watchlist, watch history,
/// custom BDIX servers, and Live TV favorites/playlists — excluding API keys by default.
abstract final class BackupService {
  static const int currentSchemaVersion = 1;

  static Future<void> writeDesktopBackupFile(String path, String contents) =>
      io.writeBackupString(path, contents);

  static Future<String?> readBackupFile(String path) =>
      io.readBackupString(path);

  /// Exports user data as pretty JSON. Keeps saved API keys redacted unless [includeApiKeys] is true.
  static Future<String> exportBackupJson(
    StorageService storage, {
    bool includeApiKeys = false,
    String? appVersion,
  }) async {
    final settings = await storage.loadSettings();
    final safeSettings = includeApiKeys
        ? settings
        : settings.copyWith(
            tmdbApiKey: '',
            omdbApiKey: '',
            tasteDiveApiKey: '',
            watchmodeApiKey: '',
          );

    final watchlist = await storage.loadWatchlist();
    final history = await storage.loadWatchHistory();
    final customUrls = await storage.loadCustomUrls();
    final playlists = await storage.loadTvPlaylists();
    final favTvIds = await storage.loadFavoriteTvChannelIds();
    final tvState = await storage.loadLiveTvState();

    final payload = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'app': 'SCENIX-H',
      'appVersion': appVersion ?? UpdateService.fallbackVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'includesApiKeys': includeApiKeys,
      'settings': safeSettings.toJson(),
      'watchlist': watchlist.map((e) => e.toJson()).toList(),
      'watchHistory': history.map((e) => e.toJson()).toList(),
      'customUrls': customUrls,
      'tvPlaylists': playlists?.map((e) => e.toJson()).toList(),
      'favoriteTvChannelIds': favTvIds,
      'liveTvState': {
        'lastGroup': tvState.lastGroup,
        'lastChannelKey': tvState.lastChannelKey,
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Validates and restores a SCENIX-H JSON backup, preserving existing local API keys
  /// if the imported file omits or redacts them.
  static Future<BackupImportSummary> importBackupJson(
    StorageService storage,
    String rawJson,
  ) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid backup JSON root object.');
    }

    const recognizedKeys = {
      'schemaVersion',
      'settings',
      'watchlist',
      'watchHistory',
      'customUrls',
      'tvPlaylists',
      'favoriteTvChannelIds',
      'liveTvState',
    };
    if (!decoded.keys.any(recognizedKeys.contains)) {
      throw const FormatException(
        'Selected file is not a valid SCENIX-H backup.',
      );
    }

    if (decoded['settings'] is Map) {
      final current = await storage.loadSettings();
      final incoming = AppSettings.fromJson(
        Map<String, dynamic>.from(decoded['settings'] as Map),
      );
      final merged = incoming.copyWith(
        tmdbApiKey: incoming.tmdbApiKey.trim().isNotEmpty
            ? incoming.tmdbApiKey
            : current.tmdbApiKey,
        omdbApiKey: incoming.omdbApiKey.trim().isNotEmpty
            ? incoming.omdbApiKey
            : current.omdbApiKey,
        tasteDiveApiKey: incoming.tasteDiveApiKey.trim().isNotEmpty
            ? incoming.tasteDiveApiKey
            : current.tasteDiveApiKey,
        watchmodeApiKey: incoming.watchmodeApiKey.trim().isNotEmpty
            ? incoming.watchmodeApiKey
            : current.watchmodeApiKey,
      );
      await storage.saveSettings(merged);
    }

    var watchlistCount = 0;
    if (decoded['watchlist'] is List) {
      final items = (decoded['watchlist'] as List)
          .whereType<Map>()
          .map((m) => MediaItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      watchlistCount = items.length;
      await storage.saveWatchlist(items);
    }

    var historyCount = 0;
    if (decoded['watchHistory'] is List) {
      final entries = (decoded['watchHistory'] as List)
          .whereType<Map>()
          .map((m) => WatchHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      historyCount = entries.length;
      await storage.saveWatchHistory(entries);
    }

    var customUrlsCount = 0;
    if (decoded['customUrls'] is List) {
      final urls = (decoded['customUrls'] as List)
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      customUrlsCount = urls.length;
      await storage.saveCustomUrls(urls);
    }

    var playlistsCount = 0;
    if (decoded['tvPlaylists'] is List) {
      final lists = (decoded['tvPlaylists'] as List)
          .whereType<Map>()
          .map((m) => TvPlaylistSource.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      playlistsCount = lists.length;
      await storage.saveTvPlaylists(lists);
    }

    if (decoded['favoriteTvChannelIds'] is List) {
      final favs = (decoded['favoriteTvChannelIds'] as List)
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      await storage.saveFavoriteTvChannelIds(favs);
    }

    if (decoded['liveTvState'] is Map) {
      final st = Map<String, dynamic>.from(decoded['liveTvState'] as Map);
      await storage.saveLiveTvState(
        lastGroup: st['lastGroup']?.toString(),
        lastChannelKey: st['lastChannelKey']?.toString(),
      );
    }

    return (
      watchlistCount: watchlistCount,
      historyCount: historyCount,
      customUrlsCount: customUrlsCount,
      playlistsCount: playlistsCount,
    );
  }
}
