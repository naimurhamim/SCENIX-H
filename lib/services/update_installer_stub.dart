import 'update_installer_types.dart';

Future<List<String>> getSupportedAndroidAbis() async => const [];

Future<String?> downloadUpdateFile({
  required String url,
  required String fileName,
  required UpdateProgressCallback onProgress,
  required bool Function() isCancelled,
}) async =>
    null;

Future<UpdateInstallOutcome> installDownloadedUpdate(String filePath) async =>
    UpdateInstallOutcome.unsupported;
