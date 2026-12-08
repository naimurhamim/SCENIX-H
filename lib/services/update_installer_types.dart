enum UpdateInstallOutcome {
  launched,
  permissionRequired,
  openedFolder,
  unsupported,
  failed,
}

typedef UpdateProgressCallback = void Function(int receivedBytes, int totalBytes);
