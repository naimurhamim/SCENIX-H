import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:scenix_h/app.dart';
import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/models/tv_channel.dart';
import 'package:scenix_h/models/watch_history_entry.dart';
import 'package:scenix_h/providers/server_provider.dart';
import 'package:scenix_h/screens/search_screen.dart';
import 'package:scenix_h/services/backup_service.dart';
import 'package:scenix_h/services/bdix_scanner_service.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/storage_service.dart';

class _OfflineStubTransport extends BdixTransport {
  @override
  Future<ProxyHealthResult> checkProxyHealth() async => const ProxyHealthResult(
        isConnected: true,
        isNativeIo: true,
        hasVlc: true,
      );

  @override
  Future<List<ProbeResult>> probeBatch(
    List<String> urls, {
    int timeoutMs = 2800,
  }) async =>
      urls
          .map(
            (u) => ProbeResult(
              url: u,
              isAlive: false,
              type: BdixServerType.offline,
              pingMs: 9999,
            ),
          )
          .toList();

  @override
  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) async =>
      null;

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async =>
      null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('BackupService redacts API keys by default and restores data while preserving local keys',
      () async {
    final sourceStorage = StorageService();
    await sourceStorage.saveSettings(
      const AppSettings(
        uiLanguage: 'bn',
        themeMode: AppThemeMode.dark,
        tmdbApiKey: 'secret-tmdb-key',
        omdbApiKey: 'secret-omdb-key',
        tasteDiveApiKey: 'secret-td-key',
        watchmodeApiKey: 'secret-wm-key',
      ),
    );
    const sampleItem = MediaItem(
      id: 'm1',
      title: 'Station Eleven',
      matchKey: 'station eleven',
      kind: MediaKind.series,
    );
    await sourceStorage.saveWatchlist([sampleItem]);
    await sourceStorage.saveWatchHistory([
      WatchHistoryEntry(
        id: 'm1::1::1',
        mediaMatchKey: 'station eleven',
        mediaItem: sampleItem,
        streamUrl: 'http://new.circleftp.net/ep1.mkv',
        serverName: 'Circle FTP',
        positionSeconds: 120,
        durationSeconds: 2400,
        updatedAt: DateTime(2026, 12, 1),
      ),
    ]);
    await sourceStorage.saveCustomUrls(['http://my.local.ftp']);
    await sourceStorage.saveFavoriteTvChannelIds(['tv1']);
    await sourceStorage.saveTvPlaylists([
      const TvPlaylistSource(
        id: 'p1',
        name: 'Custom TV',
        source: 'http://10.0.0.1/tv.m3u',
      ),
    ]);

    final redactedJson = await BackupService.exportBackupJson(sourceStorage);
    expect(redactedJson.contains('secret-tmdb-key'), isFalse);
    expect(redactedJson.contains('secret-wm-key'), isFalse);

    final withKeysJson = await BackupService.exportBackupJson(
      sourceStorage,
      includeApiKeys: true,
    );
    expect(withKeysJson.contains('secret-tmdb-key'), isTrue);

    // Import redacted backup onto a fresh device with its own TMDB key.
    SharedPreferences.setMockInitialValues({});
    final targetStorage = StorageService();
    await targetStorage.saveSettings(
      const AppSettings(tmdbApiKey: 'device-local-tmdb'),
    );

    final summary = await BackupService.importBackupJson(
      targetStorage,
      redactedJson,
    );
    expect(summary.watchlistCount, 1);
    expect(summary.historyCount, 1);
    expect(summary.customUrlsCount, 1);
    expect(summary.playlistsCount, 1);

    final restoredSettings = await targetStorage.loadSettings();
    expect(restoredSettings.uiLanguage, 'bn');
    expect(restoredSettings.tmdbApiKey, 'device-local-tmdb');
    expect((await targetStorage.loadWatchlist()).single.title, 'Station Eleven');
    expect(await targetStorage.loadCustomUrls(), ['http://my.local.ftp']);
    expect(await targetStorage.loadFavoriteTvChannelIds(), ['tv1']);
  });

  test('ServerProvider.verifyCachedNetworkReachability flags offline ISP & clears on quickRescan/dismiss',
      () async {
    final storage = StorageService();
    await storage.saveServers([
      const BdixServer(
        id: 's1',
        name: 'Circle FTP',
        baseUrl: 'http://new.circleftp.net',
        type: BdixServerType.circleFtp,
        isAlive: true,
        isEnabled: true,
        pingMs: 12,
      ),
    ]);

    final transport = _OfflineStubTransport();
    final prov = ServerProvider(
      scanner: BdixScannerService(transport: transport),
      storage: storage,
      transport: transport,
    );
    await prov.init();
    expect(prov.networkHintActive, isFalse);

    await prov.verifyCachedNetworkReachability(timeoutMs: 500);
    expect(prov.networkHintActive, isTrue);

    prov.dismissNetworkHint();
    expect(prov.networkHintActive, isFalse);

    await prov.verifyCachedNetworkReachability(timeoutMs: 500);
    expect(prov.networkHintActive, isTrue);
    await prov.quickRescan(timeoutMs: 300);
    expect(prov.networkHintActive, isFalse);
  });

  testWidgets('HomeShell desktop global shortcuts switch tabs (Ctrl+2) & open Search (Ctrl+K)',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ScenixApp(
        storage: StorageService(),
        transport: _OfflineStubTransport(),
        skipSplash: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.text('All Genres'), findsAtLeastNWidgets(1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsOneWidget);
  });
}
