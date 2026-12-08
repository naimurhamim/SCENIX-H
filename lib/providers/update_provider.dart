import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../services/storage_service.dart';
import '../services/update_installer.dart';
import '../services/update_service.dart';

typedef UpdateDownloadHook = Future<String?> Function({
  required String url,
  required String fileName,
  required UpdateProgressCallback onProgress,
  required bool Function() isCancelled,
});

typedef UpdateInstallHook = Future<UpdateInstallOutcome> Function(
  String filePath,
);

/// Coordinates background GitHub Release checks, skipped-version persistence,
/// live in-app binary downloads with speed/progress, and auto-reinstall triggers.
class UpdateProvider extends ChangeNotifier {
  UpdateProvider({
    StorageService? storage,
    http.Client? httpClient,
    String? currentVersionOverride,
    UpdateDownloadHook? downloadHook,
    UpdateInstallHook? installHook,
  })  : _storage = storage,
        _httpClient = httpClient,
        _currentVersionOverride = currentVersionOverride,
        _downloadHook = downloadHook,
        _installHook = installHook,
        _currentVersion =
            currentVersionOverride ?? UpdateService.fallbackVersion;

  final StorageService? _storage;
  final http.Client? _httpClient;
  final String? _currentVersionOverride;
  final UpdateDownloadHook? _downloadHook;
  final UpdateInstallHook? _installHook;

  String _currentVersion;
  AppUpdateInfo? _availableUpdate;
  String? _skippedVersion;
  bool _launchPopupShown = false;
  bool _checking = false;
  bool _hasChecked = false;
  bool _disposed = false;

  bool _isDownloading = false;
  bool _isInstalling = false;
  bool _cancelRequested = false;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  double _downloadSpeedBytesPerSec = 0;
  String? _downloadError;
  String? _statusMessage;
  String? _downloadedFilePath;

  String get currentVersion => _currentVersion;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  String? get skippedVersion => _skippedVersion;
  bool get hasUpdate => _availableUpdate != null;
  bool get shouldShowLaunchPopup =>
      _availableUpdate != null && !_launchPopupShown;
  bool get isChecking => _checking;

  bool get isDownloading => _isDownloading;
  bool get isInstalling => _isInstalling;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  double get downloadProgress => _totalBytes > 0
      ? (_downloadedBytes / _totalBytes).clamp(0.0, 1.0)
      : 0.0;
  double get downloadSpeedBytesPerSec => _downloadSpeedBytesPerSec;
  String? get downloadError => _downloadError;
  String? get statusMessage => _statusMessage;
  String? get downloadedFilePath => _downloadedFilePath;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Resolves the installed semantic version and previously skipped release tag.
  Future<void> init() async {
    try {
      _skippedVersion = await _storage?.loadSkippedUpdateVersion();
    } catch (_) {}

    if (_currentVersionOverride == null) {
      final resolved = await UpdateService.getCurrentVersion();
      if (_disposed) return;
      _currentVersion = resolved;
    }
    _safeNotify();
  }

  /// Silently checks GitHub Releases without blocking startup.
  Future<void> checkSilently({bool force = false}) async {
    if (_checking || (_hasChecked && !force) || _disposed) return;
    _checking = true;
    _hasChecked = true;

    try {
      final info = await UpdateService.fetchLatestUpdate(
        client: _httpClient,
        currentVersionOverride: _currentVersionOverride ?? _currentVersion,
      );
      if (_disposed) return;

      if (info == null) {
        final hadUpdate = _availableUpdate != null;
        _availableUpdate = null;
        if (hadUpdate) _safeNotify();
        return;
      }

      final previousVersion = _availableUpdate?.latestVersion;
      _availableUpdate = info;
      if (info.latestVersion == _skippedVersion) {
        _launchPopupShown = true;
      } else if (previousVersion != info.latestVersion) {
        _launchPopupShown = false;
      }
      _safeNotify();
    } finally {
      _checking = false;
    }
  }

  /// Records an update discovered via manual check in Settings.
  void setAvailableUpdate(AppUpdateInfo info) {
    final prev = _availableUpdate?.latestVersion;
    _availableUpdate = info;
    if (prev != info.latestVersion) {
      _launchPopupShown = true;
    }
    _safeNotify();
  }

  void markLaunchPopupShown() {
    if (_launchPopupShown) return;
    _launchPopupShown = true;
    _safeNotify();
  }

  /// Persists the skipped version so launch popups remain silent until a newer tag ships.
  Future<void> skipVersion(String version) async {
    _skippedVersion = version;
    _launchPopupShown = true;
    _safeNotify();
    try {
      await _storage?.saveSkippedUpdateVersion(version);
    } catch (_) {}
  }

  void markUpToDate() {
    if (_availableUpdate == null && _downloadedFilePath == null) return;
    _availableUpdate = null;
    _downloadedFilePath = null;
    _downloadError = null;
    _statusMessage = null;
    _safeNotify();
  }

  void cancelDownload() {
    if (!_isDownloading) return;
    _cancelRequested = true;
    _statusMessage = 'Cancelling download…';
    _safeNotify();
  }

  /// Downloads the OS-matched installer/APK with live progress and launches auto-reinstall.
  Future<UpdateInstallOutcome> startInAppUpdate() async {
    final info = _availableUpdate;
    if (info == null) return UpdateInstallOutcome.failed;
    if (_isDownloading || _isInstalling) return UpdateInstallOutcome.failed;

    if (info.assetName.isEmpty || info.downloadUrl == info.releasePageUrl) {
      final uri = Uri.tryParse(info.downloadUrl);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return UpdateInstallOutcome.unsupported;
    }

    _isDownloading = true;
    _cancelRequested = false;
    _downloadedBytes = 0;
    _totalBytes = info.assetSizeBytes ?? 0;
    _downloadSpeedBytesPerSec = 0;
    _downloadError = null;
    _statusMessage = 'Downloading ${info.assetName}…';
    _downloadedFilePath = null;
    _safeNotify();

    final watch = Stopwatch()..start();
    var lastNotifyMs = 0;
    var lastBytes = 0;

    final fileName = info.assetName.trim().isNotEmpty
        ? info.assetName.trim()
        : 'SCENIX-H-v${info.latestVersion}';

    final savedPath = await (_downloadHook ?? UpdateInstaller.downloadUpdateFile)(
      url: info.downloadUrl,
      fileName: fileName,
      isCancelled: () => _cancelRequested || _disposed,
      onProgress: (received, total) {
        if (_disposed) return;
        _downloadedBytes = received;
        if (total > 0) {
          _totalBytes = total;
        }
        final nowMs = watch.elapsedMilliseconds;
        final deltaMs = nowMs - lastNotifyMs;
        if (deltaMs >= 120 || (total > 0 && received >= total)) {
          final deltaBytes = received - lastBytes;
          if (deltaMs > 0 && deltaBytes >= 0) {
            _downloadSpeedBytesPerSec = deltaBytes / (deltaMs / 1000.0);
          }
          lastNotifyMs = nowMs;
          lastBytes = received;
          _safeNotify();
        }
      },
    );

    watch.stop();
    if (_disposed) return UpdateInstallOutcome.failed;
    _isDownloading = false;

    if (_cancelRequested) {
      _downloadedBytes = 0;
      _downloadSpeedBytesPerSec = 0;
      _statusMessage = 'Download cancelled.';
      _safeNotify();
      return UpdateInstallOutcome.failed;
    }

    if (savedPath == null || savedPath.isEmpty) {
      _downloadError =
          'Download failed. Check your connection or open GitHub Releases in browser.';
      _statusMessage = null;
      _safeNotify();
      return UpdateInstallOutcome.failed;
    }

    _downloadedFilePath = savedPath;
    if (_totalBytes <= 0 && _downloadedBytes > 0) {
      _totalBytes = _downloadedBytes;
    }
    return _triggerInstaller(savedPath);
  }

  /// Re-invokes the native installer on an already downloaded APK/Setup file.
  Future<UpdateInstallOutcome> retryInstallDownloaded() async {
    final path = _downloadedFilePath;
    if (path == null || path.isEmpty) return UpdateInstallOutcome.failed;
    return _triggerInstaller(path);
  }

  Future<UpdateInstallOutcome> _triggerInstaller(String filePath) async {
    _isInstalling = true;
    _downloadError = null;
    _statusMessage = 'Launching installer…';
    _safeNotify();

    final outcome = await (_installHook ?? UpdateInstaller.installDownloadedUpdate)(
      filePath,
    );
    if (_disposed) return outcome;
    _isInstalling = false;

    switch (outcome) {
      case UpdateInstallOutcome.launched:
        _statusMessage =
            'Installer launched — follow prompts on Android, or wait for Windows auto-reinstall.';
      case UpdateInstallOutcome.permissionRequired:
        _downloadError = null;
        _statusMessage =
            'Allow "Install unknown apps" in Android Settings, then tap Install Update Now.';
      case UpdateInstallOutcome.openedFolder:
        _statusMessage = 'Opened downloaded update package in Explorer.';
      case UpdateInstallOutcome.unsupported:
        _statusMessage =
            'In-app installation is not supported here — opened release in browser.';
        final url = _availableUpdate?.downloadUrl;
        final uri = url == null ? null : Uri.tryParse(url);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      case UpdateInstallOutcome.failed:
        _downloadError =
            'Could not launch the downloaded installer automatically. Tap Open in Browser as fallback.';
        _statusMessage = null;
    }
    _safeNotify();
    return outcome;
  }

  @override
  void dispose() {
    _cancelRequested = true;
    _disposed = true;
    super.dispose();
  }
}
