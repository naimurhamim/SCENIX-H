import 'm3u_exporter_stub.dart'
    if (dart.library.io) 'm3u_exporter_io.dart'
    if (dart.library.js_interop) 'm3u_exporter_web.dart' as impl;

/// Exports an M3U playlist file (`.m3u`) so VLC / PotPlayer / MX Player opens it directly.
Future<bool> exportM3uPlaylist({
  required String filename,
  required String title,
  required String streamUrl,
  String? subtitleUrl,
}) {
  final buffer = StringBuffer()
    ..writeln('#EXTM3U')
    ..writeln('#EXTINF:-1,$title');
  if (subtitleUrl != null && subtitleUrl.isNotEmpty) {
    buffer.writeln('#EXTVLCOPT:sub-file=$subtitleUrl');
  }
  buffer.writeln(streamUrl);
  return impl.downloadM3u(filename, buffer.toString());
}
