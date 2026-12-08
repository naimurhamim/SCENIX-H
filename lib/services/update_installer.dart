import 'update_installer_stub.dart'
    if (dart.library.io) 'update_installer_io.dart' as impl;
import 'update_installer_types.dart';

export 'update_installer_types.dart';

/// Cross-platform bridge for downloading release binaries with live progress,
/// querying Android CPU ABIs, and invoking OS-native silent/package installers.
abstract final class UpdateInstaller {
  static Future<List<String>> getSupportedAndroidAbis() =>
      impl.getSupportedAndroidAbis();

  static Future<String?> downloadUpdateFile({
    required String url,
    required String fileName,
    required UpdateProgressCallback onProgress,
    required bool Function() isCancelled,
  }) =>
      impl.downloadUpdateFile(
        url: url,
        fileName: fileName,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );

  static Future<UpdateInstallOutcome> installDownloadedUpdate(String filePath) =>
      impl.installDownloadedUpdate(filePath);
}
