import 'package:flutter/foundation.dart';

import '../models/media_item.dart';
import '../models/watch_history_entry.dart';
import '../services/storage_service.dart';
import '../utils/media_filename_parser.dart';

/// Manages Watch History, Continue Watching checkpoints (30s–90% rule),
/// and cross-server completed status matching.
class LibraryProvider extends ChangeNotifier {
  LibraryProvider({required this.storage});

  final StorageService storage;

  List<WatchHistoryEntry> _history = const [];

  List<WatchHistoryEntry> get history => _history;

  /// In-progress items (watched >= 30s and < 90%) sorted most recent first.
  List<WatchHistoryEntry> get continueWatching =>
      _history.where((e) => e.isInProgress).take(15).toList();

  /// Completed items (>= 90%) sorted most recent first.
  List<WatchHistoryEntry> get completedItems =>
      _history.where((e) => e.isCompleted).toList();

  Future<void> init() async {
    final loaded = await storage.loadWatchHistory();
    _history = List<WatchHistoryEntry>.from(loaded)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
  }

  String _canonicalMediaKey(MediaItem item) {
    if (item.matchKey.isNotEmpty) return item.matchKey;
    return MediaFilenameParser.normalizedMatchKey(item.title, item.year);
  }

  /// Records or updates playback progress for [mediaItem] (or an episode of it).
  Future<void> recordPlayback({
    required MediaItem mediaItem,
    required String streamUrl,
    required String serverName,
    required int positionSeconds,
    required int durationSeconds,
    String? episodeTitle,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    if (positionSeconds < 5) return;
    final matchKey = _canonicalMediaKey(mediaItem);
    final id = WatchHistoryEntry.buildEntryId(
      matchKey: matchKey,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
    );

    final entry = WatchHistoryEntry(
      id: id,
      mediaMatchKey: matchKey,
      mediaItem: mediaItem,
      streamUrl: streamUrl,
      serverName: serverName,
      episodeTitle: episodeTitle,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      positionSeconds: positionSeconds,
      durationSeconds: durationSeconds,
      updatedAt: DateTime.now(),
    );

    final next = [
      entry,
      ..._history.where((e) => e.id != id),
    ].take(100).toList();
    _history = next;
    notifyListeners();
    await storage.saveWatchHistory(next);
  }

  /// Records external player playback (VLC, MX Player, MPV, PotPlayer, Nova, Web)
  /// into Watch History immediately upon launch, preserving any prior timestamp.
  Future<void> recordExternalLaunch({
    required MediaItem mediaItem,
    required String streamUrl,
    required String serverName,
    required String playerName,
    String? episodeTitle,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final matchKey = _canonicalMediaKey(mediaItem);
    final id = WatchHistoryEntry.buildEntryId(
      matchKey: matchKey,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
    );

    WatchHistoryEntry? existing;
    for (final e in _history) {
      if (e.id == id) {
        existing = e;
        break;
      }
    }

    final entry = WatchHistoryEntry(
      id: id,
      mediaMatchKey: matchKey,
      mediaItem: mediaItem,
      streamUrl: streamUrl,
      serverName: serverName,
      episodeTitle: episodeTitle ?? existing?.episodeTitle,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      positionSeconds: existing?.positionSeconds ?? 0,
      durationSeconds: existing?.durationSeconds ?? 0,
      updatedAt: DateTime.now(),
      playerName: playerName,
    );

    final next = [
      entry,
      ..._history.where((e) => e.id != id),
    ].take(100).toList();
    _history = next;
    notifyListeners();
    await storage.saveWatchHistory(next);
  }

  /// Returns the latest playback checkpoint matching [item] across servers.
  WatchHistoryEntry? latestForMedia(MediaItem item) {
    final targetKey = _canonicalMediaKey(item);
    final fuzzyTarget = MediaFilenameParser.fuzzyBaseTitleKey(item.title);
    for (final entry in _history) {
      if (entry.mediaMatchKey == targetKey || entry.mediaItem.id == item.id) {
        return entry;
      }
      if (fuzzyTarget.isNotEmpty &&
          MediaFilenameParser.fuzzyBaseTitleKey(entry.mediaItem.title) ==
              fuzzyTarget &&
          MediaFilenameParser.areYearsCompatible(
            entry.mediaItem.year,
            item.year,
          )) {
        return entry;
      }
    }
    return null;
  }

  bool isEpisodeWatched(MediaItem item, int season, int ep) {
    final targetKey = _canonicalMediaKey(item);
    final id = WatchHistoryEntry.buildEntryId(
      matchKey: targetKey,
      seasonNumber: season,
      episodeNumber: ep,
    );
    return _history.any((e) => e.id == id && e.isCompleted);
  }

  Future<void> removeEntry(String entryId) async {
    _history = _history.where((e) => e.id != entryId).toList();
    notifyListeners();
    await storage.saveWatchHistory(_history);
  }

  Future<void> clearHistory() async {
    _history = const [];
    notifyListeners();
    await storage.saveWatchHistory(const []);
  }
}
