import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../services/update_service.dart';

/// Coordinates automatic launch update checks against GitHub Releases
/// and exposes update availability state to HomeShell & SettingsScreen.
class UpdateProvider extends ChangeNotifier {
  UpdateProvider({
    http.Client? httpClient,
    String? currentVersionOverride,
  })  : _httpClient = httpClient,
        _currentVersionOverride = currentVersionOverride,
        _currentVersion =
            currentVersionOverride ?? UpdateService.fallbackVersion;

  final http.Client? _httpClient;
  final String? _currentVersionOverride;

  String _currentVersion;
  AppUpdateInfo? _availableUpdate;
  bool _launchPopupShown = false;
  bool _checking = false;
  bool _hasChecked = false;
  bool _disposed = false;

  String get currentVersion => _currentVersion;
  AppUpdateInfo? get availableUpdate => _availableUpdate;
  bool get hasUpdate => _availableUpdate != null;
  bool get shouldShowLaunchPopup =>
      _availableUpdate != null && !_launchPopupShown;
  bool get isChecking => _checking;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Resolves the installed semantic version string cleanly.
  Future<void> init() async {
    if (_currentVersionOverride != null) return;
    final resolved = await UpdateService.getCurrentVersion();
    if (_disposed) return;
    if (resolved != _currentVersion) {
      _currentVersion = resolved;
      _safeNotify();
    }
  }

  /// Silently checks GitHub Releases and triggers launch popup state when newer.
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
      if (previousVersion != info.latestVersion) {
        _launchPopupShown = false;
      }
      _safeNotify();
    } finally {
      _checking = false;
    }
  }

  /// Records an update discovered through a manual Settings check.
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

  void markUpToDate() {
    if (_availableUpdate == null) return;
    _availableUpdate = null;
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
