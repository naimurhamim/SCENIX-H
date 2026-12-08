import 'dart:io';

Future<void> writeBackupString(String path, String contents) async {
  // Desktop FilePicker.saveFile returns the path without writing bytes.
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await File(path).writeAsString(contents);
  }
}

Future<String?> readBackupString(String path) async {
  try {
    final f = File(path);
    if (!await f.exists()) return null;
    return await f.readAsString();
  } catch (_) {
    return null;
  }
}
