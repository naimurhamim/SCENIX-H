import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:scenix_h/app.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/providers/catalog_provider.dart';
import 'package:scenix_h/providers/download_provider.dart';
import 'package:scenix_h/providers/library_provider.dart';
import 'package:scenix_h/providers/live_tv_provider.dart';
import 'package:scenix_h/providers/server_provider.dart';
import 'package:scenix_h/providers/settings_provider.dart';
import 'package:scenix_h/screens/media_detail_screen.dart';
import 'package:scenix_h/screens/search_screen.dart';
import 'package:scenix_h/services/bdix_scanner_service.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/external_player_service.dart';
import 'package:scenix_h/services/m3u_tv_service.dart';
import 'package:scenix_h/services/online_subtitle_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:scenix_h/theme/scenix_theme.dart';

class _TestTransport extends BdixTransport {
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
  }) async {
    return urls
        .map(
          (u) => ProbeResult(
            url: u,
            isAlive: false,
            type: BdixServerType.offline,
            pingMs: 9999,
          ),
        )
        .toList();
  }
}

const MediaItem _sampleMovie = MediaItem(
  id: 'test_movie',
  matchKey: 'test_movie_2026',
  title: 'Inception',
  kind: MediaKind.movie,
  year: '2010',
  quality: '1080p',
  isDubbed: true,
  hasSubtitles: true,
  audioLanguages: ['Dual Audio', 'Hindi', 'English'],
  genres: ['Sci-Fi', 'Thriller'],
  detailLoaded: true,
  sources: [
    StreamSource(
      serverId: 'http://new.circleftp.net',
      serverName: 'Circle FTP',
      serverPingMs: 28,
      streamUrl: 'http://index.circleftp.net/FILE/Inception.mkv',
      quality: '1080p',
      audioLanguages: ['Dual Audio', 'Hindi', 'English'],
      subtitles: [
        SubtitleTrack(
          label: 'English',
          url: 'http://index.circleftp.net/FILE/Inception.en.srt',
        ),
      ],
    ),
  ],
);

Widget _buildDetailHarness({
  required StorageService storage,
  required _TestTransport transport,
  required SettingsProvider settingsProv,
  required ServerProvider serverProv,
  required CatalogProvider catalogProv,
  required LibraryProvider libraryProv,
  required DownloadProvider downloadProv,
  required LiveTvProvider liveTvProv,
  Widget? home,
}) {
  return MultiProvider(
    providers: [
      Provider<StorageService>.value(value: storage),
      Provider<BdixTransport>.value(value: transport),
      Provider<ExternalPlayerService>.value(
        value: ExternalPlayerService(transport: transport),
      ),
      Provider<OnlineSubtitleService>.value(
        value: OnlineSubtitleService(transport: transport),
      ),
      ChangeNotifierProvider<SettingsProvider>.value(value: settingsProv),
      ChangeNotifierProvider<ServerProvider>.value(value: serverProv),
      ChangeNotifierProvider<CatalogProvider>.value(value: catalogProv),
      ChangeNotifierProvider<LibraryProvider>.value(value: libraryProv),
      ChangeNotifierProvider<DownloadProvider>.value(value: downloadProv),
      ChangeNotifierProvider<LiveTvProvider>.value(value: liveTvProv),
    ],
    child: MaterialApp(
      theme: ScenixTheme.dark(),
      home: home ?? const MediaDetailScreen(item: _sampleMovie),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('ScenixApp renders HomeShell cleanly on desktop viewport',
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
        transport: _TestTransport(),
        skipSplash: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Movies'), findsWidgets);
    expect(find.text('Series'), findsWidgets);
    expect(find.text('Anime'), findsWidgets);
    expect(find.text('Live TV'), findsOneWidget);
    expect(find.text('Library'), findsOneWidget);
    expect(find.text('Servers'), findsOneWidget);

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    expect(find.text('My Library & Downloads'), findsOneWidget);

    await tester.tap(find.text('Live TV'));
    await tester.pump();
    expect(find.text('Live TV & IPTV Hub'), findsOneWidget);

    await tester.ensureVisible(find.text('Servers'));
    await tester.tap(find.text('Servers'));
    await tester.pumpAndSettle();
    expect(find.text('BDIX ISP Server Scanner'), findsOneWidget);
  });

  testWidgets('MediaDetailScreen opens PlayerPickerSheet with In-App MX + Android players',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = StorageService();
    final transport = _TestTransport();
    final settingsProv = SettingsProvider(storage: storage, transport: transport);
    final serverProv = ServerProvider(
      scanner: BdixScannerService(transport: transport),
      storage: storage,
      transport: transport,
    );
    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    final libraryProv = LibraryProvider(storage: storage);
    final downloadProv = DownloadProvider(storage: storage);
    final liveTvProv = LiveTvProvider(
      service: M3uTvService(transport: transport),
      storage: storage,
    );

    await tester.pumpWidget(
      _buildDetailHarness(
        storage: storage,
        transport: transport,
        settingsProv: settingsProv,
        serverProv: serverProv,
        catalogProv: catalogProv,
        libraryProv: libraryProv,
        downloadProv: downloadProv,
        liveTvProv: liveTvProv,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inception'), findsWidgets);
    expect(find.text('Circle FTP'), findsOneWidget);

    await tester.tap(find.text('Play / Choose BDIX Server'));
    await tester.pumpAndSettle();

    expect(find.text('Select BDIX Server & Player'), findsOneWidget);
    expect(find.text('Play in SCENIX Player (MX Style)'), findsOneWidget);
    expect(find.text('MX Player'), findsOneWidget);
    expect(find.text('MX Player Pro'), findsOneWidget);
    expect(find.text('VLC Media Player'), findsOneWidget);
  });

  testWidgets('Windows PlayerPickerSheet displays SCENIX In-App Player, VLC, MPV & PotPlayer',
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
      (tester) async {
    tester.view.physicalSize = const Size(1360, 820);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = StorageService();
    final transport = _TestTransport();
    final settingsProv = SettingsProvider(storage: storage, transport: transport);
    final serverProv = ServerProvider(
      scanner: BdixScannerService(transport: transport),
      storage: storage,
      transport: transport,
    );
    await serverProv.refreshProxyHealth();
    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    final libraryProv = LibraryProvider(storage: storage);
    final downloadProv = DownloadProvider(storage: storage);
    final liveTvProv = LiveTvProvider(
      service: M3uTvService(transport: transport),
      storage: storage,
    );

    await tester.pumpWidget(
      _buildDetailHarness(
        storage: storage,
        transport: transport,
        settingsProv: settingsProv,
        serverProv: serverProv,
        catalogProv: catalogProv,
        libraryProv: libraryProv,
        downloadProv: downloadProv,
        liveTvProv: liveTvProv,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Play / Choose BDIX Server'));
    await tester.pumpAndSettle();

    expect(find.text('Play in SCENIX Player (MX Style)'), findsOneWidget);
    expect(find.textContaining('VLC Media Player'), findsOneWidget);
    expect(find.text('MPV Player'), findsOneWidget);
    expect(find.text('PotPlayer'), findsOneWidget);
    expect(find.text('Open .m3u Playlist'), findsOneWidget);
  });

  testWidgets('SearchScreen displays live autocomplete suggestions cleanly when typing 2+ chars',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = StorageService();
    await storage.saveCachedCatalog(const [_sampleMovie]);
    final transport = _TestTransport();
    final settingsProv = SettingsProvider(storage: storage, transport: transport);
    final serverProv = ServerProvider(
      scanner: BdixScannerService(transport: transport),
      storage: storage,
      transport: transport,
    );
    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    await catalogProv.init();
    final libraryProv = LibraryProvider(storage: storage);
    final downloadProv = DownloadProvider(storage: storage);
    final liveTvProv = LiveTvProvider(
      service: M3uTvService(transport: transport),
      storage: storage,
    );

    await tester.pumpWidget(
      _buildDetailHarness(
        storage: storage,
        transport: transport,
        settingsProv: settingsProv,
        serverProv: serverProv,
        catalogProv: catalogProv,
        libraryProv: libraryProv,
        downloadProv: downloadProv,
        liveTvProv: liveTvProv,
        home: const SearchScreen(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'In');
    await tester.pump();

    expect(find.text('Inception'), findsOneWidget);
    expect(find.text('ON BDIX'), findsOneWidget);

    // Flush debounce timers cleanly before widget disposal
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
  });
}
