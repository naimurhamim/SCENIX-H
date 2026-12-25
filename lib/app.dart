import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'models/app_settings.dart';
import 'providers/catalog_provider.dart';
import 'providers/download_provider.dart';
import 'providers/library_provider.dart';
import 'providers/live_tv_provider.dart';
import 'providers/server_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/update_provider.dart';
import 'screens/home_shell.dart';
import 'screens/splash_screen.dart';
import 'services/bdix_scanner_service.dart';
import 'services/bdix_transport.dart';
import 'services/catalog_aggregator_service.dart';
import 'services/external_player_service.dart';
import 'services/m3u_tv_service.dart';
import 'services/online_subtitle_service.dart';
import 'services/storage_service.dart';
import 'theme/scenix_theme.dart';

/// Enables mouse drag scrolling across Netflix-style horizontal carousels in Chrome.
class ScenixScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}

/// Root widget wiring SCENIX-H providers, theme, and splash transition.
class ScenixApp extends StatefulWidget {
  const ScenixApp({
    super.key,
    required this.storage,
    required this.transport,
    this.skipSplash = false,
    this.autoCheckUpdates,
    this.updateHttpClient,
  });

  final StorageService storage;
  final BdixTransport transport;
  final bool skipSplash;
  final bool? autoCheckUpdates;
  final http.Client? updateHttpClient;

  @override
  State<ScenixApp> createState() => _ScenixAppState();
}

class _ScenixAppState extends State<ScenixApp> {
  late bool _showSplash;
  late final SettingsProvider _settingsProvider;
  late final ServerProvider _serverProvider;
  late final CatalogProvider _catalogProvider;
  late final LibraryProvider _libraryProvider;
  late final DownloadProvider _downloadProvider;
  late final LiveTvProvider _liveTvProvider;
  late final UpdateProvider _updateProvider;
  late final ExternalPlayerService _externalPlayerService;
  late final OnlineSubtitleService _onlineSubtitleService;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _showSplash = !widget.skipSplash;
    final scanner = BdixScannerService(transport: widget.transport);
    final aggregator = CatalogAggregatorService(transport: widget.transport);
    final tvService = M3uTvService(transport: widget.transport);
    _externalPlayerService = ExternalPlayerService(transport: widget.transport);
    _onlineSubtitleService = OnlineSubtitleService(transport: widget.transport);

    _settingsProvider = SettingsProvider(
      storage: widget.storage,
      transport: widget.transport,
    );
    _serverProvider = ServerProvider(
      scanner: scanner,
      storage: widget.storage,
      transport: widget.transport,
    );
    _catalogProvider = CatalogProvider(
      aggregator: aggregator,
      storage: widget.storage,
    );
    _libraryProvider = LibraryProvider(storage: widget.storage);
    _downloadProvider = DownloadProvider(storage: widget.storage);
    _liveTvProvider = LiveTvProvider(
      service: tvService,
      storage: widget.storage,
    );
    _updateProvider = UpdateProvider(
      storage: widget.storage,
      httpClient: widget.updateHttpClient,
    );
    _initAll();
  }

  Future<void> _initAll() async {
    try {
      await _settingsProvider.init();
      await _serverProvider.init();
      await _catalogProvider.init();
      await _libraryProvider.init();
      await _downloadProvider.init();
      await _liveTvProvider.init();
    } finally {
      if (mounted) {
        setState(() => _initialized = true);
        unawaited(_initUpdater());
      }
    }
  }

  Future<void> _initUpdater() async {
    await _updateProvider.init();
    if (mounted && (widget.autoCheckUpdates ?? !widget.skipSplash)) {
      await _updateProvider.checkSilently();
    }
  }

  @override
  void dispose() {
    _settingsProvider.dispose();
    _serverProvider.dispose();
    _catalogProvider.dispose();
    _libraryProvider.dispose();
    _downloadProvider.dispose();
    _liveTvProvider.dispose();
    _updateProvider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<StorageService>.value(value: widget.storage),
        Provider<BdixTransport>.value(value: widget.transport),
        Provider<ExternalPlayerService>.value(value: _externalPlayerService),
        Provider<OnlineSubtitleService>.value(value: _onlineSubtitleService),
        ChangeNotifierProvider<SettingsProvider>.value(
          value: _settingsProvider,
        ),
        ChangeNotifierProvider<ServerProvider>.value(value: _serverProvider),
        ChangeNotifierProvider<CatalogProvider>.value(value: _catalogProvider),
        ChangeNotifierProvider<LibraryProvider>.value(value: _libraryProvider),
        ChangeNotifierProvider<DownloadProvider>.value(
          value: _downloadProvider,
        ),
        ChangeNotifierProvider<LiveTvProvider>.value(value: _liveTvProvider),
        ChangeNotifierProvider<UpdateProvider>.value(value: _updateProvider),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settingsProv, _) {
          return MaterialApp(
            title: 'SCENIX-H',
            debugShowCheckedModeBanner: false,
            theme: ScenixTheme.light(),
            darkTheme: ScenixTheme.dark(),
            themeMode: _toFlutterThemeMode(settingsProv.settings.themeMode),
            scrollBehavior: ScenixScrollBehavior(),
            home: (_showSplash || !_initialized)
                ? SplashScreen(
                    onFinished: () {
                      if (mounted) setState(() => _showSplash = false);
                    },
                  )
                : const HomeShell(),
          );
        },
      ),
    );
  }

  ThemeMode _toFlutterThemeMode(AppThemeMode mode) => switch (mode) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.dark => ThemeMode.dark,
        AppThemeMode.light => ThemeMode.light,
      };
}
