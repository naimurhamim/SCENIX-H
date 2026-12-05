import 'tv_playlist_cache_web.dart'
    if (dart.library.io) 'tv_playlist_cache_io.dart' as platform;

/// Cross-platform 24h file cache and local `.m3u`/`.m3u8` file reader
/// enforcing the 15 MB safety ceiling.
abstract final class TvPlaylistCache {
  static Future<String?> readFreshRemoteCache(
    String url, {
    Duration ttl = const Duration(hours: 24),
  }) =>
      platform.readFreshRemoteCache(url, ttl: ttl);

  static Future<void> writeRemoteCache(String url, String content) =>
      platform.writeRemoteCache(url, content);

  static Future<void> deleteRemoteCache(String url) =>
      platform.deleteRemoteCache(url);

  static Future<String> readLocalPlaylist(
    String rawPath, {
    required int maxBytes,
  }) =>
      platform.readLocalPlaylist(rawPath, maxBytes: maxBytes);
}
