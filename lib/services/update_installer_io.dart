import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'update_installer_types.dart';

const MethodChannel _updaterChannel = MethodChannel(
  'com.scenixh.app/app_updater',
);

Future<List<String>> getSupportedAndroidAbis() async {
  if (!Platform.isAndroid) return const [];
  try {
    final raw = await _updaterChannel.invokeMethod<List<dynamic>>(
      'getSupportedAbis',
    );
    if (raw == null) return const [];
    return raw
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

Future<Directory> _resolveUpdatesDir() async {
  Directory base;
  try {
    base = await getTemporaryDirectory();
  } catch (_) {
    base = Directory.systemTemp;
  }
  final dir = Directory(p.join(base.path, 'scenix_updates'));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<String?> downloadUpdateFile({
  required String url,
  required String fileName,
  required UpdateProgressCallback onProgress,
  required bool Function() isCancelled,
}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.isAbsolute) return null;

  final updatesDir = await _resolveUpdatesDir();
  // Keep cache tidy by purging older release packages before downloading a new one.
  try {
    await for (final entity in updatesDir.list()) {
      if (entity is File) {
        await entity.delete();
      }
    }
  } catch (_) {}

  final sanitizedName = fileName
      .trim()
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final safeName =
      sanitizedName.isEmpty ? 'scenix_h_update.bin' : sanitizedName;
  final finalPath = p.join(updatesDir.path, safeName);
  final partFile = File('$finalPath.part');
  if (await partFile.exists()) {
    await partFile.delete();
  }

  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..autoUncompress = false;

  IOSink? sink;
  try {
    final req = await client.getUrl(uri);
    req.followRedirects = true;
    req.maxRedirects = 8;
    req.headers.set(HttpHeaders.userAgentHeader, 'SCENIX-H-Updater');
    final resp = await req.close();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return null;
    }

    final totalBytes = resp.contentLength > 0 ? resp.contentLength : 0;
    var receivedBytes = 0;
    final fileSink = partFile.openWrite();
    sink = fileSink;

    await for (final chunk in resp) {
      if (isCancelled()) {
        await fileSink.flush();
        await fileSink.close();
        sink = null;
        if (await partFile.exists()) {
          await partFile.delete();
        }
        return null;
      }
      fileSink.add(chunk);
      receivedBytes += chunk.length;
      onProgress(receivedBytes, totalBytes);
    }

    await fileSink.flush();
    await fileSink.close();
    sink = null;

    if (isCancelled()) {
      if (await partFile.exists()) await partFile.delete();
      return null;
    }

    final destFile = File(finalPath);
    if (await destFile.exists()) {
      await destFile.delete();
    }
    await partFile.rename(finalPath);
    return finalPath;
  } catch (_) {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (await partFile.exists()) await partFile.delete();
    } catch (_) {}
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<UpdateInstallOutcome> installDownloadedUpdate(String filePath) async {
  final file = File(filePath);
  if (!await file.exists()) return UpdateInstallOutcome.failed;

  if (Platform.isWindows) {
    final lower = filePath.toLowerCase();
    try {
      if (lower.endsWith('.exe')) {
        await Process.start(
          filePath,
          const ['/SILENT', '/CLOSEAPPLICATIONS'],
          mode: ProcessStartMode.detached,
        );
        // Exit shortly after launching the Inno Setup updater so binaries unlock cleanly.
        unawaited(
          Future<void>.delayed(
            const Duration(milliseconds: 350),
            () => exit(0),
          ),
        );
        return UpdateInstallOutcome.launched;
      }
      if (lower.endsWith('.zip')) {
        await Process.start(
          'explorer.exe',
          ['/select,$filePath'],
          mode: ProcessStartMode.detached,
        );
        return UpdateInstallOutcome.openedFolder;
      }
      await Process.start(
        'cmd.exe',
        ['/c', 'start', '', filePath],
        mode: ProcessStartMode.detached,
      );
      return UpdateInstallOutcome.launched;
    } catch (_) {
      return UpdateInstallOutcome.failed;
    }
  }

  if (Platform.isAndroid) {
    try {
      final outcome = await _updaterChannel.invokeMethod<String>(
        'installApk',
        {'path': filePath},
      );
      return switch (outcome) {
        'launched' => UpdateInstallOutcome.launched,
        'permission_required' => UpdateInstallOutcome.permissionRequired,
        _ => UpdateInstallOutcome.failed,
      };
    } catch (_) {
      return UpdateInstallOutcome.failed;
    }
  }

  return UpdateInstallOutcome.unsupported;
}
