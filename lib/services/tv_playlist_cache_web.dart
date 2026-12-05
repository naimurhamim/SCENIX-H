Future<String?> readFreshRemoteCache(
  String url, {
  Duration ttl = const Duration(hours: 24),
}) async =>
    null;

Future<void> writeRemoteCache(String url, String content) async {}

Future<void> deleteRemoteCache(String url) async {}

Future<String> readLocalPlaylist(
  String rawPath, {
  required int maxBytes,
}) async {
  throw UnsupportedError('Use FilePicker bytes or remote URL on Web');
}
