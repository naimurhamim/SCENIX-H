import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/download_task.dart';
import '../models/media_item.dart';
import '../services/download_engine.dart';
import '../services/storage_service.dart';

/// Manages the multi-segment BDIX offline download queue, persistence,
/// pause/resume/cancel lifecycle, and organized destination folders.
class DownloadProvider extends ChangeNotifier {
  DownloadProvider({
    required this.storage,
    DownloadEngine? engine,
  }) : _engine = engine ?? DownloadEngine();

  final StorageService storage;
  final DownloadEngine _engine;

  List<DownloadTask> _tasks = const [];
  String _downloadRootPath = '';
  DateTime _lastPersistAt = DateTime.fromMillisecondsSinceEpoch(0);

  List<DownloadTask> get tasks => _tasks;
  bool get isSupported => _engine.isSupported;
  String get downloadRootPath => _downloadRootPath;
  int get activeCount => _tasks.where((t) => t.isActive).length;

  Future<void> init() async {
    final loaded = await storage.loadDownloadTasks();
    // Any task left mid-transfer when the app closed starts safely paused so user can resume.
    _tasks = loaded.map((t) {
      if (t.isActive) {
        return t.copyWith(status: DownloadStatus.paused, speedBytesPerSec: 0);
      }
      return t;
    }).toList();
    notifyListeners();
    if (_engine.isSupported) {
      unawaited(_resolveRootPathLazy());
    }
  }

  Future<void> _resolveRootPathLazy() async {
    try {
      _downloadRootPath = await _engine.getDownloadRootPath();
      notifyListeners();
    } catch (_) {}
  }

  /// Enqueues a BDIX video stream (and optional sidecar subtitle) for download.
  Future<DownloadTask> enqueueDownload({
    required String title,
    required String streamUrl,
    required String serverName,
    MediaKind mediaKind = MediaKind.movie,
    String? subtitleUrl,
    String? posterUrl,
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final existingIdx = _tasks.indexWhere(
      (t) =>
          t.streamUrl == streamUrl &&
          (t.isActive || t.status == DownloadStatus.paused),
    );
    if (existingIdx != -1) {
      final existing = _tasks[existingIdx];
      if (existing.status == DownloadStatus.paused) {
        unawaited(resumeTask(existing.id));
      }
      return existing;
    }

    final now = DateTime.now();
    final relPath = buildOrganizedRelativePath(
      title: title,
      kind: mediaKind,
      streamUrl: streamUrl,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
    );
    final task = DownloadTask(
      id: 'dl_${now.microsecondsSinceEpoch}',
      title: title,
      mediaKind: mediaKind,
      streamUrl: streamUrl,
      serverName: serverName,
      relativePath: relPath,
      subtitleUrl: subtitleUrl,
      posterUrl: posterUrl,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      status: DownloadStatus.queued,
      createdAt: now,
      updatedAt: now,
    );

    _tasks = [task, ..._tasks];
    notifyListeners();
    await storage.saveDownloadTasks(_tasks);
    unawaited(_runTask(task));
    return task;
  }

  Future<void> _runTask(DownloadTask task) async {
    await _engine.startOrResume(
      task,
      onProgress: ({
        required int downloadedBytes,
        required int totalBytes,
        required double speedBytesPerSec,
        required int segmentCount,
        DownloadStatus? status,
        String? localFilePath,
        String? errorMessage,
      }) {
        final idx = _tasks.indexWhere((t) => t.id == task.id);
        if (idx == -1) return;
        final current = _tasks[idx];
        final nextStatus = status ?? current.status;
        final updated = current.copyWith(
          downloadedBytes: downloadedBytes,
          totalBytes: totalBytes > 0 ? totalBytes : current.totalBytes,
          speedBytesPerSec: speedBytesPerSec,
          segmentCount: segmentCount,
          status: nextStatus,
          localFilePath: localFilePath ?? current.localFilePath,
          errorMessage: errorMessage,
          clearError: errorMessage == null,
          updatedAt: DateTime.now(),
        );
        final nextList = [..._tasks];
        nextList[idx] = updated;
        _tasks = nextList;
        notifyListeners();

        final now = DateTime.now();
        final terminalOrPause = nextStatus == DownloadStatus.completed ||
            nextStatus == DownloadStatus.paused ||
            nextStatus == DownloadStatus.failed ||
            nextStatus == DownloadStatus.canceled;
        if (terminalOrPause ||
            now.difference(_lastPersistAt) >= const Duration(seconds: 2)) {
          _lastPersistAt = now;
          unawaited(storage.saveDownloadTasks(_tasks));
        }
      },
    );
  }

  Future<void> pauseTask(String taskId) async {
    _engine.pause(taskId);
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx != -1) {
      final next = [..._tasks];
      next[idx] = next[idx].copyWith(
        status: DownloadStatus.paused,
        speedBytesPerSec: 0,
        updatedAt: DateTime.now(),
      );
      _tasks = next;
      notifyListeners();
      await storage.saveDownloadTasks(_tasks);
    }
  }

  Future<void> resumeTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final task = _tasks[idx].copyWith(
      status: DownloadStatus.queued,
      clearError: true,
      updatedAt: DateTime.now(),
    );
    final next = [..._tasks];
    next[idx] = task;
    _tasks = next;
    notifyListeners();
    await storage.saveDownloadTasks(_tasks);
    unawaited(_runTask(task));
  }

  Future<void> cancelAndRemove(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final task = _tasks[idx];
    await _engine.cancelAndDelete(task);
    _tasks = _tasks.where((t) => t.id != taskId).toList();
    notifyListeners();
    await storage.saveDownloadTasks(_tasks);
  }

  Future<bool> verifyLocalFileExists(DownloadTask task) =>
      _engine.fileExists(task.localFilePath);

  Future<bool> openFolder(DownloadTask task) =>
      _engine.openContainingFolder(task.localFilePath);
}
