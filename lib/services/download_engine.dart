import '../models/download_task.dart';
import 'download_engine_web.dart'
    if (dart.library.io) 'download_engine_io.dart' as platform;

typedef DownloadProgressCallback = void Function({
  required int downloadedBytes,
  required int totalBytes,
  required double speedBytesPerSec,
  required int segmentCount,
  DownloadStatus? status,
  String? localFilePath,
  String? errorMessage,
});

/// Cross-platform BDIX download execution facade (multi-segment HTTP Range IO
/// on Windows/Android/Linux/macOS, clean fallback on Chrome Web).
class DownloadEngine {
  bool get isSupported => platform.isSupported;

  Future<String> getDownloadRootPath() => platform.getDownloadRootPath();

  Future<bool> fileExists(String? path) => platform.fileExists(path);

  Future<void> startOrResume(
    DownloadTask task, {
    required DownloadProgressCallback onProgress,
  }) =>
      platform.startOrResume(task, onProgress: onProgress);

  void pause(String taskId) => platform.pause(taskId);

  Future<void> cancelAndDelete(DownloadTask task) =>
      platform.cancelAndDelete(task);

  Future<bool> openContainingFolder(String? localFilePath) =>
      platform.openContainingFolder(localFilePath);
}
