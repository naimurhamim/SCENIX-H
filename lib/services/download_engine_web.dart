import '../models/download_task.dart';
import 'download_engine.dart';

bool get isSupported => false;

Future<String> getDownloadRootPath() async => 'Browser Downloads';

Future<bool> fileExists(String? path) async => false;

Future<void> startOrResume(
  DownloadTask task, {
  required DownloadProgressCallback onProgress,
}) async {
  onProgress(
    downloadedBytes: 0,
    totalBytes: task.totalBytes,
    speedBytesPerSec: 0,
    segmentCount: 1,
    status: DownloadStatus.failed,
    errorMessage:
        'Multi-segment BDIX offline download is supported on Windows & Android builds.',
  );
}

void pause(String taskId) {}

Future<void> cancelAndDelete(DownloadTask task) async {}

Future<bool> openContainingFolder(String? localFilePath) async => false;
