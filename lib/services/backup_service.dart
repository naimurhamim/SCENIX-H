import 'dart:convert';

import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../models/watch_history_entry.dart';
import 'backup_stub.dart' if (dart.library.io) 'backup_io.dart' as io;
import 'storage_service.dart';
import 'update_service.dart';

enum BackupImportMode { merge, replace }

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
  /// if the imported file omits or redacts them. Supports both [BackupImportMode.replace]
  /// and [BackupImportMode.merge] for cross-device syncing without losing progress.
  static Future<BackupImportSummary> importBackupJson(
    StorageService storage,
    String rawJson, {
    BackupImportMode mode = BackupImportMode.replace,
  }) async {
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
      final incomingItems = (decoded['watchlist'] as List)
          .whereType<Map>()
          .map((m) => MediaItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final finalItems = mode == BackupImportMode.merge
          ? _mergeWatchlist(await storage.loadWatchlist(), incomingItems)
          : incomingItems;
      watchlistCount = finalItems.length;
      await storage.saveWatchlist(finalItems);
    }

    var historyCount = 0;
    if (decoded['watchHistory'] is List) {
      final incomingEntries = (decoded['watchHistory'] as List)
          .whereType<Map>()
          .map((m) => WatchHistoryEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final finalEntries = mode == BackupImportMode.merge
          ? _mergeHistory(await storage.loadWatchHistory(), incomingEntries)
          : incomingEntries;
      historyCount = finalEntries.length;
      await storage.saveWatchHistory(finalEntries);

      for (final entry in finalEntries) {
        if (entry.positionSeconds > 10 && entry.streamUrl.isNotEmpty) {
          final existingPos =
              await storage.loadPlaybackPositionSec(entry.streamUrl);
          if (entry.positionSeconds > existingPos) {
            await storage.savePlaybackPositionSec(
              entry.streamUrl,
              entry.positionSeconds,
            );
          }
        }
      }
    }

    var customUrlsCount = 0;
    if (decoded['customUrls'] is List) {
      final incomingUrls = (decoded['customUrls'] as List)
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final finalUrls = mode == BackupImportMode.merge
          ? <String>{
              ...incomingUrls,
              ...(await storage.loadCustomUrls()),
            }.toList()
          : incomingUrls;
      customUrlsCount = finalUrls.length;
      await storage.saveCustomUrls(finalUrls);
    }

    var playlistsCount = 0;
    if (decoded['tvPlaylists'] is List) {
      final incomingLists = (decoded['tvPlaylists'] as List)
          .whereType<Map>()
          .map((m) => TvPlaylistSource.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      final finalLists = mode == BackupImportMode.merge
          ? _mergePlaylists(await storage.loadTvPlaylists(), incomingLists)
          : incomingLists;
      playlistsCount = finalLists.length;
      await storage.saveTvPlaylists(finalLists);
    }

    if (decoded['favoriteTvChannelIds'] is List) {
      final incomingFavs = (decoded['favoriteTvChannelIds'] as List)
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      final finalFavs = mode == BackupImportMode.merge
          ? <String>{
              ...incomingFavs,
              ...(await storage.loadFavoriteTvChannelIds()),
            }.toList()
          : incomingFavs;
      await storage.saveFavoriteTvChannelIds(finalFavs);
    }

    if (decoded['liveTvState'] is Map) {
      final st = Map<String, dynamic>.from(decoded['liveTvState'] as Map);
      final incomingGroup = st['lastGroup']?.toString();
      final incomingChannel = st['lastChannelKey']?.toString();
      if (mode == BackupImportMode.replace ||
          (incomingChannel != null && incomingChannel.isNotEmpty)) {
        await storage.saveLiveTvState(
          lastGroup: incomingGroup,
          lastChannelKey: incomingChannel,
        );
      }
    }

    return (
      watchlistCount: watchlistCount,
      historyCount: historyCount,
      customUrlsCount: customUrlsCount,
      playlistsCount: playlistsCount,
    );
  }

  static List<MediaItem> _mergeWatchlist(
    List<MediaItem> existing,
    List<MediaItem> incoming,
  ) {
    final merged = <MediaItem>[];
    final byId = <String, int>{};
    final byMatchKey = <String, int>{};

    void addOrMerge(MediaItem item) {
      final cleanKey = item.matchKey.trim().toLowerCase();
      final mkScope = cleanKey.isNotEmpty ? '${item.kind.name}:$cleanKey' : '';
      var idx = byId[item.id];
      if (idx == null && mkScope.isNotEmpty) {
        idx = byMatchKey[mkScope];
      }
      if (idx != null) {
        merged[idx] = merged[idx].mergeWith(item);
        byId[item.id] = idx;
        if (mkScope.isNotEmpty) byMatchKey[mkScope] = idx;
        return;
      }
      final nextIdx = merged.length;
      merged.add(item);
      byId[item.id] = nextIdx;
      if (mkScope.isNotEmpty) byMatchKey[mkScope] = nextIdx;
    }

    for (final item in incoming) {
      addOrMerge(item);
    }
    for (final item in existing) {
      addOrMerge(item);
    }
    return merged;
  }

  static List<WatchHistoryEntry> _mergeHistory(
    List<WatchHistoryEntry> existing,
    List<WatchHistoryEntry> incoming,
  ) {
    final byId = <String, WatchHistoryEntry>{};

    void mergeEntry(WatchHistoryEntry candidate) {
      final cur = byId[candidate.id];
      if (cur == null) {
        byId[candidate.id] = candidate;
        return;
      }

      final mergedMedia = cur.mediaItem.mergeWith(candidate.mediaItem);
      final curHasPos = cur.positionSeconds > 0;
      final candHasPos = candidate.positionSeconds > 0;

      late final WatchHistoryEntry chosen;
      if (curHasPos != candHasPos) {
        final withPos = candHasPos ? candidate : cur;
        final withoutPos = candHasPos ? cur : candidate;
        final newestAt = withPos.updatedAt.isAfter(withoutPos.updatedAt)
            ? withPos.updatedAt
            : withoutPos.updatedAt;
        chosen = withPos.copyWith(
          mediaItem: mergedMedia,
          updatedAt: newestAt,
          playerName: withoutPos.updatedAt.isAfter(withPos.updatedAt)
              ? withoutPos.playerName
              : withPos.playerName,
        );
      } else {
        final candNewer = candidate.updatedAt.isAfter(cur.updatedAt);
        final sameTimeFurther =
            candidate.updatedAt.isAtSameMomentAs(cur.updatedAt) &&
            candidate.positionSeconds > cur.positionSeconds;
        final primary = (candNewer || sameTimeFurther) ? candidate : cur;
        chosen = primary.copyWith(mediaItem: mergedMedia);
      }

      byId[candidate.id] = chosen;
    }

    for (final e in existing) {
      mergeEntry(e);
    }
    for (final e in incoming) {
      mergeEntry(e);
    }

    final sorted = byId.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return sorted.take(100).toList();
  }

  static List<TvPlaylistSource> _mergePlaylists(
    List<TvPlaylistSource>? existing,
    List<TvPlaylistSource> incoming,
  ) {
    final result = <TvPlaylistSource>[];
    final seenIds = <String>{};
    final seenSources = <String>{};

    void addIfNew(TvPlaylistSource pl) {
      final normSrc = pl.source.trim().toLowerCase();
      if (seenIds.contains(pl.id) ||
          (normSrc.isNotEmpty && seenSources.contains(normSrc))) {
        return;
      }
      seenIds.add(pl.id);
      if (normSrc.isNotEmpty) seenSources.add(normSrc);
      result.add(pl);
    }

    for (final pl in incoming) {
      addIfNew(pl);
    }
    for (final pl in existing ?? const <TvPlaylistSource>[]) {
      addIfNew(pl);
    }
    return result;
  }
}
