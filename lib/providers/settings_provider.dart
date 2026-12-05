import 'package:flutter/foundation.dart';

import '../models/app_settings.dart';
import '../services/bdix_transport.dart';
import '../services/storage_service.dart';

/// Manages persistent application configuration & proxy/player preferences.
class SettingsProvider extends ChangeNotifier {
  SettingsProvider({
    required this.storage,
    required this.transport,
  });

  final StorageService storage;
  final BdixTransport transport;

  AppSettings _settings = const AppSettings();
  bool _loaded = false;

  AppSettings get settings => _settings;
  bool get loaded => _loaded;

  Future<void> init() async {
    _settings = await storage.loadSettings();
    transport.proxyBaseUrl = _settings.proxyBaseUrl;
    _loaded = true;
    notifyListeners();
  }

  Future<void> updateSettings(AppSettings next) async {
    _settings = next;
    transport.proxyBaseUrl = next.proxyBaseUrl;
    notifyListeners();
    await storage.saveSettings(next);
  }

  Future<void> setPreferredPlayer(PreferredPlayer player) =>
      updateSettings(_settings.copyWith(preferredPlayer: player));

  Future<void> setProxyBaseUrl(String url) =>
      updateSettings(_settings.copyWith(proxyBaseUrl: url.trim()));

  Future<void> setBdixListUrl(String url) =>
      updateSettings(_settings.copyWith(bdixListUrl: url.trim()));

  Future<void> setTmdbApiKey(String key) =>
      updateSettings(_settings.copyWith(tmdbApiKey: key.trim()));

  Future<void> setOmdbApiKey(String key) =>
      updateSettings(_settings.copyWith(omdbApiKey: key.trim()));

  Future<void> setTasteDiveApiKey(String key) =>
      updateSettings(_settings.copyWith(tasteDiveApiKey: key.trim()));

  Future<void> setWatchmodeApiKey(String key) =>
      updateSettings(_settings.copyWith(watchmodeApiKey: key.trim()));

  Future<void> setScanTimeoutMs(int timeoutMs) =>
      updateSettings(_settings.copyWith(scanTimeoutMs: timeoutMs));

  Future<void> setEnrichMetadata(bool value) =>
      updateSettings(_settings.copyWith(enrichMetadata: value));

  Future<void> setPreferredSubtitleLang(String lang) =>
      updateSettings(_settings.copyWith(preferredSubtitleLang: lang));

  Future<void> setUiLanguage(String lang) =>
      updateSettings(_settings.copyWith(uiLanguage: lang));

  Future<void> setThemeMode(AppThemeMode mode) =>
      updateSettings(_settings.copyWith(themeMode: mode));

  Future<void> cycleThemeMode() {
    final next = switch (_settings.themeMode) {
      AppThemeMode.system => AppThemeMode.light,
      AppThemeMode.light => AppThemeMode.dark,
      AppThemeMode.dark => AppThemeMode.system,
    };
    return setThemeMode(next);
  }
}
