import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/download_task.dart';
import 'download_engine.dart';

final HttpClient _dlClient = HttpClient()
  ..connectionTimeout = const Duration(seconds: 12)
  ..idleTimeout = const Duration(seconds: 15)
  ..maxConnectionsPerHost = 10
  ..badCertificateCallback = (_, _, _) => true;

class _RangeNotSupportedException implements Exception {}

class _ActiveDownloadControl {
  bool paused = false;
  bool canceled = false;
  bool rangeRejected = false;
  final List<HttpClientRequest> activeRequests = [];

  void abortAll() {
    for (final req in activeRequests) {
      try {
        req.abort();
      } catch (_) {}
    }
    activeRequests.clear();
  }
}

final Map<String, _ActiveDownloadControl> _controls = {};

bool get isSupported => true;

Future<String> getDownloadRootPath() async {
  Directory? baseDir;
  try {
    baseDir = await getDownloadsDirectory();
  } catch (_) {}
  if (baseDir == null) {
    try {
      baseDir = await getApplicationDocumentsDirectory();
    } catch (_) {}
  }
  baseDir ??= Directory.systemTemp;
  final root = Directory(p.join(baseDir.path, 'SCENIX-H'));
  if (!await root.exists()) {
    await root.create(recursive: true);
  }
  return root.path;
}

Future<bool> fileExists(String? path) async {
  if (path == null || path.isEmpty) return false;
  return File(path).exists();
}

Future<String> _resolveTargetPath(DownloadTask task) async {
  final root = await getDownloadRootPath();
  final parts =
      task.relativePath.split('/').where((s) => s.trim().isNotEmpty).toList();
  return p.joinAll([root, ...parts]);
}

Future<String> _segmentDirPath(String taskId) async {
  final root = await getDownloadRootPath();
  final dir = Directory(p.join(root, '.scenix_tmp', taskId));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir.path;
}

void pause(String taskId) {
  final ctrl = _controls[taskId];
  if (ctrl != null) {
    ctrl.paused = true;
    ctrl.abortAll();
  }
}

Future<void> cancelAndDelete(DownloadTask task) async {
  final ctrl = _controls[task.id];
  if (ctrl != null) {
    ctrl.canceled = true;
    ctrl.abortAll();
  }
  final targetPath = task.localFilePath ?? await _resolveTargetPath(task);
  for (final candidate in [File(targetPath), File('$targetPath.part')]) {
    try {
      if (await candidate.exists()) await candidate.delete();
    } catch (_) {}
  }
  try {
    final root = await getDownloadRootPath();
    final tmpDir = Directory(p.join(root, '.scenix_tmp', task.id));
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  } catch (_) {}
}

Future<bool> openContainingFolder(String? localFilePath) async {
  if (localFilePath == null || localFilePath.isEmpty) {
    final root = await getDownloadRootPath();
    if (Platform.isWindows) {
      await Process.start('explorer.exe', [root], mode: ProcessStartMode.detached);
      return true;
    }
    return false;
  }
  final abs = File(localFilePath).absolute.path;
  if (Platform.isWindows) {
    if (await File(abs).exists()) {
      await Process.start(
        'explorer.exe',
        ['/select,$abs'],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
    final parent = File(abs).parent.path;
    if (await Directory(parent).exists()) {
      await Process.start(
        'explorer.exe',
        [parent],
        mode: ProcessStartMode.detached,
      );
      return true;
    }
  }
  return false;
}

Future<void> startOrResume(
  DownloadTask task, {
  required DownloadProgressCallback onProgress,
}) async {
  if (_controls.containsKey(task.id)) return;
  final ctrl = _ActiveDownloadControl();
  _controls[task.id] = ctrl;

  var latestDownloadedBytes = task.downloadedBytes;
  var latestTotalBytes = task.totalBytes;

  void emitProgress({
    required int downloadedBytes,
    required int totalBytes,
    required double speedBytesPerSec,
    required int segmentCount,
    DownloadStatus? status,
    String? localFilePath,
    String? errorMessage,
  }) {
    if (downloadedBytes > 0 || status == DownloadStatus.canceled) {
      latestDownloadedBytes = downloadedBytes;
    }
    if (totalBytes > 0) {
      latestTotalBytes = totalBytes;
    }
    onProgress(
      downloadedBytes: downloadedBytes,
      totalBytes: totalBytes,
      speedBytesPerSec: speedBytesPerSec,
      segmentCount: segmentCount,
      status: status,
      localFilePath: localFilePath,
      errorMessage: errorMessage,
    );
  }

  try {
    emitProgress(
      downloadedBytes: task.downloadedBytes,
      totalBytes: task.totalBytes,
      speedBytesPerSec: 0,
      segmentCount: task.segmentCount,
      status: DownloadStatus.probing,
    );

    final uri = Uri.tryParse(task.streamUrl);
    if (uri == null || !uri.hasScheme) {
      throw const FormatException('Invalid BDIX download URL');
    }

    final targetPath = task.localFilePath ?? await _resolveTargetPath(task);
    final destFile = File(targetPath);
    await destFile.parent.create(recursive: true);

    if (await destFile.exists() && task.totalBytes > 0) {
      final existingLen = await destFile.length();
      if (existingLen >= task.totalBytes) {
        await _downloadSidecarSubtitle(task.subtitleUrl, targetPath);
        emitProgress(
          downloadedBytes: existingLen,
          totalBytes: existingLen,
          speedBytesPerSec: 0,
          segmentCount: 1,
          status: DownloadStatus.completed,
          localFilePath: targetPath,
        );
        return;
      }
    }

    // Probe HEAD for total Content-Length & HTTP Range support
    final probe = await _probeHead(uri);
    if (ctrl.canceled || ctrl.paused) {
      emitProgress(
        downloadedBytes: latestDownloadedBytes,
        totalBytes: latestTotalBytes,
        speedBytesPerSec: 0,
        segmentCount: 1,
        status: ctrl.canceled ? DownloadStatus.canceled : DownloadStatus.paused,
      );
      return;
    }

    final totalBytes =
        probe.contentLength > 0 ? probe.contentLength : task.totalBytes;
    final supportsRange =
        probe.acceptRanges.toLowerCase().contains('bytes') && totalBytes > 0;
    final segments = supportsRange
        ? planDownloadSegments(totalBytes: totalBytes)
        : const <({int start, int end})>[];

    var usedSegmentCount = segments.length > 1 ? segments.length : 1;
    if (segments.length > 1) {
      try {
        await _downloadSegmented(
          taskId: task.id,
          uri: uri,
          targetPath: targetPath,
          totalBytes: totalBytes,
          segments: segments,
          ctrl: ctrl,
          onProgress: emitProgress,
        );
      } on _RangeNotSupportedException {
        usedSegmentCount = 1;
        ctrl.activeRequests.clear();
        try {
          final segDir = await _segmentDirPath(task.id);
          final dir = Directory(segDir);
          if (await dir.exists()) await dir.delete(recursive: true);
        } catch (_) {}
        await _downloadSingleStream(
          uri: uri,
          targetPath: targetPath,
          totalBytes: totalBytes,
          supportsRange: false,
          ctrl: ctrl,
          onProgress: emitProgress,
        );
      } catch (e) {
        if (!ctrl.rangeRejected || ctrl.paused || ctrl.canceled) {
          rethrow;
        }
        usedSegmentCount = 1;
        ctrl.activeRequests.clear();
        try {
          final segDir = await _segmentDirPath(task.id);
          final dir = Directory(segDir);
          if (await dir.exists()) await dir.delete(recursive: true);
        } catch (_) {}
        await _downloadSingleStream(
          uri: uri,
          targetPath: targetPath,
          totalBytes: totalBytes,
          supportsRange: false,
          ctrl: ctrl,
          onProgress: emitProgress,
        );
      }
    } else {
      await _downloadSingleStream(
        uri: uri,
        targetPath: targetPath,
        totalBytes: totalBytes,
        supportsRange: supportsRange,
        ctrl: ctrl,
        onProgress: emitProgress,
      );
    }

    if (ctrl.canceled) {
      emitProgress(
        downloadedBytes: 0,
        totalBytes: totalBytes,
        speedBytesPerSec: 0,
        segmentCount: usedSegmentCount,
        status: DownloadStatus.canceled,
      );
      return;
    }
    if (ctrl.paused) {
      return;
    }

    await _downloadSidecarSubtitle(task.subtitleUrl, targetPath);
    final finalSize =
        await destFile.exists() ? await destFile.length() : totalBytes;
    emitProgress(
      downloadedBytes: finalSize,
      totalBytes: finalSize > 0 ? finalSize : totalBytes,
      speedBytesPerSec: 0,
      segmentCount: usedSegmentCount,
      status: DownloadStatus.completed,
      localFilePath: targetPath,
    );
  } catch (e) {
    if (ctrl.paused) {
      emitProgress(
        downloadedBytes: latestDownloadedBytes,
        totalBytes: latestTotalBytes,
        speedBytesPerSec: 0,
        segmentCount: task.segmentCount,
        status: DownloadStatus.paused,
      );
      return;
    }
    if (ctrl.canceled) {
      emitProgress(
        downloadedBytes: 0,
        totalBytes: latestTotalBytes,
        speedBytesPerSec: 0,
        segmentCount: 1,
        status: DownloadStatus.canceled,
      );
      return;
    }
    emitProgress(
      downloadedBytes: latestDownloadedBytes,
      totalBytes: latestTotalBytes,
      speedBytesPerSec: 0,
      segmentCount: task.segmentCount,
      status: DownloadStatus.failed,
      errorMessage: e.toString(),
    );
  } finally {
    _controls.remove(task.id);
  }
}

Future<({int contentLength, String acceptRanges})> _probeHead(Uri uri) async {
  try {
    final req = await _dlClient.headUrl(uri).timeout(const Duration(seconds: 6));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    req.followRedirects = true;
    final resp = await req.close().timeout(const Duration(seconds: 6));
    await resp.drain<void>();
    return (
      contentLength: resp.contentLength,
      acceptRanges: resp.headers.value('accept-ranges') ?? '',
    );
  } catch (_) {
    return (contentLength: -1, acceptRanges: '');
  }
}

Future<void> _downloadSegmented({
  required String taskId,
  required Uri uri,
  required String targetPath,
  required int totalBytes,
  required List<({int start, int end})> segments,
  required _ActiveDownloadControl ctrl,
  required DownloadProgressCallback onProgress,
}) async {
  final segDir = await _segmentDirPath(taskId);
  final segPaths = <String>[];
  final segWritten = List<int>.filled(segments.length, 0);

  // Recover already-downloaded byte counts from segment files on disk
  for (var i = 0; i < segments.length; i++) {
    final segFile = File(p.join(segDir, 'part_$i.seg'));
    segPaths.add(segFile.path);
    final expectedLen = segments[i].end - segments[i].start + 1;
    if (await segFile.exists()) {
      final len = await segFile.length();
      segWritten[i] = len <= expectedLen ? len : expectedLen;
    }
  }

  var lastTick = DateTime.now();
  var lastBytes = segWritten.fold<int>(0, (a, b) => a + b);
  var smoothedSpeed = 0.0;

  void emitThrottled({bool force = false, DownloadStatus status = DownloadStatus.downloading}) {
    final now = DateTime.now();
    final elapsedMs = now.difference(lastTick).inMilliseconds;
    if (!force && elapsedMs < 250) return;

    final totalDone = segWritten.fold<int>(0, (a, b) => a + b);
    if (elapsedMs > 0) {
      final instSpeed = ((totalDone - lastBytes) * 1000.0) / elapsedMs;
      if (instSpeed >= 0) {
        smoothedSpeed =
            smoothedSpeed <= 0 ? instSpeed : (smoothedSpeed * 0.6 + instSpeed * 0.4);
      }
    }
    lastTick = now;
    lastBytes = totalDone;
    onProgress(
      downloadedBytes: totalDone,
      totalBytes: totalBytes,
      speedBytesPerSec: smoothedSpeed,
      segmentCount: segments.length,
      status: status,
      localFilePath: targetPath,
    );
  }

  emitThrottled(force: true);

  // Execute parallel segment workers
  await Future.wait(
    List.generate(segments.length, (i) async {
      final seg = segments[i];
      final expectedLen = seg.end - seg.start + 1;
      if (segWritten[i] >= expectedLen) return;

      final rangeStart = seg.start + segWritten[i];
      final req = await _dlClient.getUrl(uri).timeout(const Duration(seconds: 12));
      ctrl.activeRequests.add(req);
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$rangeStart-${seg.end}');
      req.followRedirects = true;

      final resp = await req.close().timeout(const Duration(seconds: 12));
      if (resp.statusCode != HttpStatus.partialContent) {
        await resp.drain<void>();
        if (resp.statusCode == HttpStatus.ok) {
          ctrl.rangeRejected = true;
          ctrl.abortAll();
          throw _RangeNotSupportedException();
        }
        throw HttpException('HTTP ${resp.statusCode} for segment $i', uri: uri);
      }

      final appendMode = segWritten[i] > 0;

      final segFile = File(segPaths[i]);
      final sink = segFile.openWrite(
        mode: appendMode ? FileMode.append : FileMode.write,
      );
      try {
        await for (final chunk in resp) {
          if (ctrl.paused || ctrl.canceled) break;
          sink.add(chunk);
          segWritten[i] += chunk.length;
          emitThrottled();
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    }),
  );

  if (ctrl.paused || ctrl.canceled) {
    emitThrottled(
      force: true,
      status: ctrl.canceled ? DownloadStatus.canceled : DownloadStatus.paused,
    );
    return;
  }

  // Merge segments atomically into .part then rename to targetPath
  final partOut = File('$targetPath.part');
  final outSink = partOut.openWrite(mode: FileMode.write);
  try {
    for (final segPath in segPaths) {
      await outSink.addStream(File(segPath).openRead());
    }
    await outSink.flush();
  } finally {
    await outSink.close();
  }

  final destFile = File(targetPath);
  if (await destFile.exists()) {
    await destFile.delete();
  }
  await partOut.rename(targetPath);

  try {
    final dir = Directory(segDir);
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {}
}

Future<void> _downloadSingleStream({
  required Uri uri,
  required String targetPath,
  required int totalBytes,
  required bool supportsRange,
  required _ActiveDownloadControl ctrl,
  required DownloadProgressCallback onProgress,
}) async {
  final partFile = File('$targetPath.part');
  var existingBytes =
      (supportsRange && await partFile.exists()) ? await partFile.length() : 0;

  final req = await _dlClient.getUrl(uri).timeout(const Duration(seconds: 12));
  ctrl.activeRequests.add(req);
  req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
  if (existingBytes > 0) {
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
  }
  req.followRedirects = true;

  final resp = await req.close().timeout(const Duration(seconds: 12));
  if (resp.statusCode >= 400) {
    await resp.drain<void>();
    throw HttpException('HTTP ${resp.statusCode}', uri: uri);
  }

  final resuming = resp.statusCode == HttpStatus.partialContent && existingBytes > 0;
  if (!resuming) {
    existingBytes = 0;
  }
  final resolvedTotal = totalBytes > 0
      ? totalBytes
      : (resp.contentLength > 0 ? resp.contentLength + existingBytes : 0);

  var downloaded = existingBytes;
  var lastTick = DateTime.now();
  var lastBytes = downloaded;
  var smoothedSpeed = 0.0;

  final sink = partFile.openWrite(
    mode: resuming ? FileMode.append : FileMode.write,
  );
  try {
    await for (final chunk in resp) {
      if (ctrl.paused || ctrl.canceled) break;
      sink.add(chunk);
      downloaded += chunk.length;
      final now = DateTime.now();
      final ms = now.difference(lastTick).inMilliseconds;
      if (ms >= 250) {
        final instSpeed = ((downloaded - lastBytes) * 1000.0) / ms;
        if (instSpeed >= 0) {
          smoothedSpeed =
              smoothedSpeed <= 0 ? instSpeed : (smoothedSpeed * 0.6 + instSpeed * 0.4);
        }
        lastTick = now;
        lastBytes = downloaded;
        onProgress(
          downloadedBytes: downloaded,
          totalBytes: resolvedTotal,
          speedBytesPerSec: smoothedSpeed,
          segmentCount: 1,
          status: DownloadStatus.downloading,
          localFilePath: targetPath,
        );
      }
    }
    await sink.flush();
  } finally {
    await sink.close();
  }

  if (ctrl.paused || ctrl.canceled) {
    onProgress(
      downloadedBytes: downloaded,
      totalBytes: resolvedTotal,
      speedBytesPerSec: 0,
      segmentCount: 1,
      status: ctrl.canceled ? DownloadStatus.canceled : DownloadStatus.paused,
      localFilePath: targetPath,
    );
    return;
  }

  final destFile = File(targetPath);
  if (await destFile.exists()) {
    await destFile.delete();
  }
  await partFile.rename(targetPath);
}

Future<void> _downloadSidecarSubtitle(
  String? subtitleUrl,
  String videoFilePath,
) async {
  if (subtitleUrl == null || subtitleUrl.trim().isEmpty) return;
  final uri = Uri.tryParse(subtitleUrl.trim());
  if (uri == null || !uri.hasScheme) return;
  try {
    final req = await _dlClient.getUrl(uri).timeout(const Duration(seconds: 6));
    req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 SCENIX-H/1.0');
    final resp = await req.close().timeout(const Duration(seconds: 6));
    if (resp.statusCode >= 400) {
      await resp.drain<void>();
      return;
    }
    final bytes = <int>[];
    await for (final chunk in resp) {
      bytes.addAll(chunk);
      if (bytes.length > 2 * 1024 * 1024) break;
    }
    final text = utf8.decode(bytes, allowMalformed: true);
    if (text.trim().isEmpty) return;
    final subExt = subtitleUrl.toLowerCase().contains('.vtt')
        ? '.vtt'
        : (subtitleUrl.toLowerCase().contains('.ass') ? '.ass' : '.srt');
    final stem = videoFilePath.replaceFirst(RegExp(r'\.[^.]+$'), '');
    await File('$stem$subExt').writeAsString(text);
  } catch (_) {}
}
