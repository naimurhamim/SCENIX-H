import 'dart:io';

Future<bool> downloadM3u(String filename, String content) async {
  try {
    final safeName = filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
    final fileName = safeName.endsWith('.m3u') ? safeName : 'scenix_$safeName.m3u';
    final file = File('${Directory.systemTemp.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(content, flush: true);

    if (Platform.isWindows) {
      await Process.start(
        'cmd',
        ['/c', 'start', '', file.path],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}
