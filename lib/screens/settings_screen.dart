import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/scenix_strings.dart';
import '../models/app_settings.dart';
import '../providers/catalog_provider.dart';
import '../providers/library_provider.dart';
import '../providers/live_tv_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/update_provider.dart';
import '../services/backup_service.dart';
import '../services/device_sync_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';
import 'device_sync_screen.dart';

/// Settings screen for External Players, BDIX List Source, Chrome Proxy & TMDB.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.focusUpdatesSection = false,
  });

  final bool focusUpdatesSection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _updatesCardKey = GlobalKey();
  late final TextEditingController _proxyCtrl;
  late final TextEditingController _bdixUrlCtrl;
  late final TextEditingController _tmdbCtrl;
  late final TextEditingController _omdbCtrl;
  late final TextEditingController _tasteDiveCtrl;
  late final TextEditingController _watchmodeCtrl;

  bool _testingTmdb = false;
  bool? _tmdbConnected;
  String? _tmdbStatusMsg;
  bool _testingOmdb = false;
  bool? _omdbConnected;
  String? _omdbStatusMsg;
  bool _testingTasteDive = false;
  bool? _tasteDiveConnected;
  String? _tasteDiveStatusMsg;
  bool _testingWatchmode = false;
  bool? _watchmodeConnected;
  String? _watchmodeStatusMsg;
  bool _backupIncludeKeys = false;
  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<SettingsProvider>().settings;
    _proxyCtrl = TextEditingController(text: s.proxyBaseUrl);
    _bdixUrlCtrl = TextEditingController(text: s.bdixListUrl);
    _tmdbCtrl = TextEditingController(text: s.tmdbApiKey);
    _omdbCtrl = TextEditingController(text: s.omdbApiKey);
    _tasteDiveCtrl = TextEditingController(text: s.tasteDiveApiKey);
    _watchmodeCtrl = TextEditingController(text: s.watchmodeApiKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_verifySavedKeysSilently());
      if (widget.focusUpdatesSection) {
        _scrollToUpdatesCard();
      }
    });
  }

  void _scrollToUpdatesCard() {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final ctx = _updatesCardKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.2,
      );
      return;
    }
    _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final retryCtx = _updatesCardKey.currentContext;
      if (retryCtx != null) {
        Scrollable.ensureVisible(
          retryCtx,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          alignment: 0.2,
        );
      }
    });
  }

  void _syncControllersFromSettings() {
    if (!mounted) return;
    final restored = context.read<SettingsProvider>().settings;
    _proxyCtrl.text = restored.proxyBaseUrl;
    _bdixUrlCtrl.text = restored.bdixListUrl;
    _tmdbCtrl.text = restored.tmdbApiKey;
    _omdbCtrl.text = restored.omdbApiKey;
    _tasteDiveCtrl.text = restored.tasteDiveApiKey;
    _watchmodeCtrl.text = restored.watchmodeApiKey;
  }

  Future<void> _openDeviceSync(DeviceSyncTab tab) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceSyncScreen(initialTab: tab),
      ),
    );
    _syncControllersFromSettings();
  }

  Future<void> _exportBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    final storage = context.read<StorageService>();
    final appVer = context.read<UpdateProvider?>()?.currentVersion;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final jsonStr = await BackupService.exportBackupJson(
        storage,
        includeApiKeys: _backupIncludeKeys,
        appVersion: appVer,
      );
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final savedPath = await FilePicker.saveFile(
        dialogTitle: 'Export SCENIX-H Backup',
        fileName: 'scenix-h-backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (savedPath == null || savedPath.isEmpty) return;
      await BackupService.writeDesktopBackupFile(savedPath, jsonStr);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text('SCENIX-H backup exported cleanly as JSON.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Backup export failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    final storage = context.read<StorageService>();
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final libraryProv = context.read<LibraryProvider>();
    final serverProv = context.read<ServerProvider>();
    final liveTvProv = context.read<LiveTvProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.single;
      String? raw;
      if (file.bytes != null) {
        raw = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null && file.path!.isNotEmpty) {
        raw = await BackupService.readBackupFile(file.path!);
      }
      if (raw == null || raw.trim().isEmpty) return;

      final summary = await BackupService.importBackupJson(storage, raw);
      await Future.wait([
        settingsProv.init(),
        catalogProv.init(),
        libraryProv.init(),
        serverProv.init(),
        liveTvProv.init(),
      ]);
      if (!mounted) return;
      final restored = settingsProv.settings;
      _proxyCtrl.text = restored.proxyBaseUrl;
      _bdixUrlCtrl.text = restored.bdixListUrl;
      _tmdbCtrl.text = restored.tmdbApiKey;
      _omdbCtrl.text = restored.omdbApiKey;
      _tasteDiveCtrl.text = restored.tasteDiveApiKey;
      _watchmodeCtrl.text = restored.watchmodeApiKey;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Restored ${summary.watchlistCount} watchlist, ${summary.historyCount} history & ${summary.customUrlsCount} custom servers.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Backup restore failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _proxyCtrl.dispose();
    _bdixUrlCtrl.dispose();
    _tmdbCtrl.dispose();
    _omdbCtrl.dispose();
    _tasteDiveCtrl.dispose();
    _watchmodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _verifySavedKeysSilently() async {
    if (!mounted) return;
    final s = context.read<SettingsProvider>().settings;
    final catalogProv = context.read<CatalogProvider>();
    final enricher = catalogProv.aggregator.enricher;
    final discovery = catalogProv.discovery;
    final tmdbKey = s.tmdbApiKey.trim();
    final omdbKey = s.omdbApiKey.trim();
    final tdKey = s.tasteDiveApiKey.trim();
    final wmKey = s.watchmodeApiKey.trim();
    if (tmdbKey.isEmpty && omdbKey.isEmpty && tdKey.isEmpty && wmKey.isEmpty) {
      return;
    }

    final tasks = <Future<void>>[];
    if (tmdbKey.isNotEmpty) {
      setState(() {
        _testingTmdb = true;
        _tmdbStatusMsg = 'Verifying saved TMDB key...';
      });
      tasks.add(() async {
        final res = await enricher.verifyTmdbKey(tmdbKey);
        if (!mounted) return;
        setState(() {
          _testingTmdb = false;
          _tmdbConnected = res.ok;
          _tmdbStatusMsg = res.message;
        });
      }());
    }
    if (omdbKey.isNotEmpty) {
      setState(() {
        _testingOmdb = true;
        _omdbStatusMsg = 'Verifying saved OMDb key...';
      });
      tasks.add(() async {
        final res = await enricher.verifyOmdbKey(omdbKey);
        if (!mounted) return;
        setState(() {
          _testingOmdb = false;
          _omdbConnected = res.ok;
          _omdbStatusMsg = res.message;
        });
      }());
    }
    if (tdKey.isNotEmpty) {
      setState(() {
        _testingTasteDive = true;
        _tasteDiveStatusMsg = 'Verifying saved TasteDive key...';
      });
      tasks.add(() async {
        final res = await discovery.verifyTasteDiveKey(tdKey);
        if (!mounted) return;
        setState(() {
          _testingTasteDive = false;
          _tasteDiveConnected = res.ok;
          _tasteDiveStatusMsg = res.message;
        });
      }());
    }
    if (wmKey.isNotEmpty) {
      setState(() {
        _testingWatchmode = true;
        _watchmodeStatusMsg = 'Verifying saved Watchmode key...';
      });
      tasks.add(() async {
        final res = await discovery.verifyWatchmodeKey(wmKey);
        if (!mounted) return;
        setState(() {
          _testingWatchmode = false;
          _watchmodeConnected = res.ok;
          _watchmodeStatusMsg = res.message;
        });
      }());
    }
    await Future.wait(tasks);
  }

  Future<void> _saveAndTestTmdb() async {
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final key = _tmdbCtrl.text.trim();

    await settingsProv.setTmdbApiKey(key);
    if (!mounted) return;

    if (key.isEmpty) {
      setState(() {
        _testingTmdb = false;
        _tmdbConnected = null;
        _tmdbStatusMsg = null;
      });
      messenger.showSnackBar(
        const SnackBar(content: Text('TMDB key cleared.')),
      );
      return;
    }

    if (!settingsProv.settings.enrichMetadata) {
      await settingsProv.setEnrichMetadata(true);
      if (!mounted) return;
    }

    setState(() {
      _testingTmdb = true;
      _tmdbConnected = null;
      _tmdbStatusMsg = 'Testing TMDB connection...';
    });

    final res = await catalogProv.aggregator.enricher.verifyTmdbKey(key);
    if (!mounted) return;

    setState(() {
      _testingTmdb = false;
      _tmdbConnected = res.ok;
      _tmdbStatusMsg = res.message;
    });

    if (res.ok) {
      var updated = 0;
      if (catalogProv.items.isNotEmpty) {
        updated = await catalogProv.reenrichLoadedCatalog(
          tmdbApiKey: key,
          omdbApiKey: settingsProv.settings.omdbApiKey,
        );
      }
      await catalogProv.refreshDiscovery(
        tmdbApiKey: key,
        watchmodeApiKey: settingsProv.settings.watchmodeApiKey,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            catalogProv.items.isEmpty
                ? 'TMDB connected & Trending Worldwide loaded! Scan BDIX servers for playable files.'
                : 'TMDB connected! Updated $updated loaded titles & refreshed Trending Worldwide.',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text('TMDB connection failed: ${res.message}')),
      );
    }
  }

  Future<void> _saveAndTestOmdb() async {
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final key = _omdbCtrl.text.trim();

    await settingsProv.setOmdbApiKey(key);
    if (!mounted) return;

    if (key.isEmpty) {
      setState(() {
        _testingOmdb = false;
        _omdbConnected = null;
        _omdbStatusMsg = null;
      });
      messenger.showSnackBar(
        const SnackBar(content: Text('OMDb key cleared.')),
      );
      return;
    }

    if (!settingsProv.settings.enrichMetadata) {
      await settingsProv.setEnrichMetadata(true);
      if (!mounted) return;
    }

    setState(() {
      _testingOmdb = true;
      _omdbConnected = null;
      _omdbStatusMsg = 'Testing OMDb connection...';
    });

    final res = await catalogProv.aggregator.enricher.verifyOmdbKey(key);
    if (!mounted) return;

    setState(() {
      _testingOmdb = false;
      _omdbConnected = res.ok;
      _omdbStatusMsg = res.message;
    });

    if (res.ok) {
      var updated = 0;
      if (catalogProv.items.isNotEmpty) {
        updated = await catalogProv.reenrichLoadedCatalog(
          tmdbApiKey: settingsProv.settings.tmdbApiKey,
          omdbApiKey: key,
        );
      }
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            catalogProv.items.isEmpty
                ? 'OMDb connected! Scan BDIX / Refresh Feed to enrich IMDb ratings.'
                : 'OMDb connected! Updated $updated loaded titles with IMDb ratings & posters.',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text('OMDb connection failed: ${res.message}')),
      );
    }
  }

  Future<void> _saveAndTestTasteDive() async {
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final key = _tasteDiveCtrl.text.trim();

    await settingsProv.setTasteDiveApiKey(key);
    if (!mounted) return;

    if (key.isEmpty) {
      setState(() {
        _testingTasteDive = false;
        _tasteDiveConnected = null;
        _tasteDiveStatusMsg = null;
      });
      messenger.showSnackBar(
        const SnackBar(content: Text('TasteDive key cleared.')),
      );
      return;
    }

    setState(() {
      _testingTasteDive = true;
      _tasteDiveConnected = null;
      _tasteDiveStatusMsg = 'Testing TasteDive connection...';
    });

    catalogProv.discovery.clearCaches();
    final res = await catalogProv.discovery.verifyTasteDiveKey(key);
    if (!mounted) return;

    setState(() {
      _testingTasteDive = false;
      _tasteDiveConnected = res.ok;
      _tasteDiveStatusMsg = res.message;
    });

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          res.ok
              ? 'TasteDive connected for similar movie/show recommendations!'
              : res.message,
        ),
      ),
    );
  }

  Future<void> _saveAndTestWatchmode() async {
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final key = _watchmodeCtrl.text.trim();

    await settingsProv.setWatchmodeApiKey(key);
    if (!mounted) return;

    if (key.isEmpty) {
      setState(() {
        _testingWatchmode = false;
        _watchmodeConnected = null;
        _watchmodeStatusMsg = null;
      });
      await catalogProv.refreshDiscovery(
        tmdbApiKey: settingsProv.settings.tmdbApiKey,
        watchmodeApiKey: '',
      );
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Watchmode key cleared.')),
      );
      return;
    }

    setState(() {
      _testingWatchmode = true;
      _watchmodeConnected = null;
      _watchmodeStatusMsg = 'Testing Watchmode connection...';
    });

    catalogProv.discovery.clearCaches();
    final res = await catalogProv.discovery.verifyWatchmodeKey(key);
    if (!mounted) return;

    setState(() {
      _testingWatchmode = false;
      _watchmodeConnected = res.ok;
      _watchmodeStatusMsg = res.message;
    });

    if (res.ok) {
      await catalogProv.refreshDiscovery(
        tmdbApiKey: settingsProv.settings.tmdbApiKey,
        watchmodeApiKey: key,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Watchmode connected! Loaded ${catalogProv.watchmodeReleases.length} New Streaming Releases & platform insights.',
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(content: Text('Watchmode connection failed: ${res.message}')),
      );
    }
  }

  Future<void> _reenrichCatalogNow() async {
    final s = context.read<SettingsProvider>().settings;
    final catalogProv = context.read<CatalogProvider>();
    final messenger = ScaffoldMessenger.of(context);

    if (catalogProv.items.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No loaded titles yet. Scan BDIX servers first.'),
        ),
      );
      return;
    }

    final updated = await catalogProv.reenrichLoadedCatalog(
      tmdbApiKey: s.tmdbApiKey,
      omdbApiKey: s.omdbApiKey,
    );
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          updated > 0
              ? 'Re-enriched $updated loaded titles with posters, backdrops & IMDb metadata.'
              : 'Checked loaded titles — all are already up to date.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final settingsProv = context.watch<SettingsProvider>();
    final serverProv = context.watch<ServerProvider>();
    final catalogProv = context.watch<CatalogProvider>();
    final updateProv = context.watch<UpdateProvider?>();
    final s = settingsProv.settings;

    return Scaffold(
      body: GlassBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: ListView(
                controller: _scrollCtrl,
                padding: const EdgeInsets.all(ScenixSpacing.lg),
                children: [
                  Row(
                    children: [
                      GlassCircleButton(
                        icon: ScenixIcons.back,
                        tooltip: 'Back',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        tr.settingsTitle,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Appearance & Theme (System / Dark Black+Crimson / Light White+Crimson)
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.appearanceTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Syncs automatically with Windows / Android system theme, or lock Dark (Black & Crimson) / Light (White & Crimson).',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              icon: ScenixIcons.themeSystem,
                              label: tr.themeAutoLabel,
                              selected: s.themeMode == AppThemeMode.system,
                              onTap: () => settingsProv
                                  .setThemeMode(AppThemeMode.system),
                            ),
                            GlassPillButton(
                              icon: ScenixIcons.themeDark,
                              label: tr.themeDarkLabel,
                              selected: s.themeMode == AppThemeMode.dark,
                              onTap: () =>
                                  settingsProv.setThemeMode(AppThemeMode.dark),
                            ),
                            GlassPillButton(
                              icon: ScenixIcons.themeLight,
                              label: tr.themeLightLabel,
                              selected: s.themeMode == AppThemeMode.light,
                              onTap: () =>
                                  settingsProv.setThemeMode(AppThemeMode.light),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Preferred Player
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Preferred Video Player',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'MX Player & VLC support multi-audio dub tracks and embedded/SRT subtitles.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: PreferredPlayer.values.map((p) {
                            return GlassPillButton(
                              label: p.label,
                              selected: s.preferredPlayer == p,
                              onTap: () => settingsProv.setPreferredPlayer(p),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Native Engine / Chrome Companion Proxy
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: !kIsWeb
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Native Direct BDIX Engine (No Proxy Needed)',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  const DubSubBadge(
                                    label: 'DIRECT SOCKET',
                                    isCyan: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Connected directly to your ISP BDIX servers via native sockets. Detected desktop players:',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  DubSubBadge(
                                    label: serverProv.proxyHealth.hasVlc
                                        ? 'VLC DETECTED'
                                        : 'VLC NOT FOUND',
                                    icon: serverProv.proxyHealth.hasVlc
                                        ? ScenixIcons.check
                                        : null,
                                    isCyan: serverProv.proxyHealth.hasVlc,
                                  ),
                                  DubSubBadge(
                                    label: serverProv.proxyHealth.hasMpv
                                        ? 'MPV DETECTED'
                                        : 'MPV NOT FOUND',
                                    icon: serverProv.proxyHealth.hasMpv
                                        ? ScenixIcons.check
                                        : null,
                                    isCyan: serverProv.proxyHealth.hasMpv,
                                  ),
                                  DubSubBadge(
                                    label: serverProv.proxyHealth.hasPotPlayer
                                        ? 'POTPLAYER DETECTED'
                                        : 'POTPLAYER NOT FOUND',
                                    icon: serverProv.proxyHealth.hasPotPlayer
                                        ? ScenixIcons.check
                                        : null,
                                    isCyan: serverProv.proxyHealth.hasPotPlayer,
                                  ),
                                ],
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Chrome Web BDIX Proxy',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  DubSubBadge(
                                    label: serverProv.proxyHealth.isConnected
                                        ? 'CONNECTED'
                                        : 'OFFLINE',
                                    isCyan: serverProv.proxyHealth.isConnected,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _proxyCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Companion Proxy URL',
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton(
                                    onPressed: () async {
                                      await settingsProv
                                          .setProxyBaseUrl(_proxyCtrl.text);
                                      final health =
                                          await serverProv.refreshProxyHealth();
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            health.isConnected
                                                ? 'Proxy connected!'
                                                : 'Proxy not reachable on ${_proxyCtrl.text}',
                                          ),
                                        ),
                                      );
                                    },
                                    child: const Text('Save & Test Proxy'),
                                  ),
                                  GlassPillButton(
                                    icon: ScenixIcons.copy,
                                    label: 'Copy Proxy Command',
                                    onTap: () {
                                      Clipboard.setData(
                                        const ClipboardData(
                                          text: 'dart run tools/bdix_proxy.dart',
                                        ),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Copied: dart run tools/bdix_proxy.dart',
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 14),

                  // BDIX Master List & Timeout
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'BDIX Master List & Probe Timeout',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _bdixUrlCtrl,
                          decoration: const InputDecoration(
                            labelText: 'BDIX Server Directory URL',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Probe Timeout: ${s.scanTimeoutMs}ms',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Slider(
                          value: s.scanTimeoutMs.toDouble(),
                          min: 1500,
                          max: 5000,
                          divisions: 7,
                          activeColor: c.primary,
                          onChanged: (v) =>
                              settingsProv.setScanTimeoutMs(v.round()),
                        ),
                        FilledButton(
                          onPressed: () async {
                            await settingsProv
                                .setBdixListUrl(_bdixUrlCtrl.text);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Source URL saved!')),
                            );
                          },
                          child: const Text('Save Source URL'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Metadata Enrichment
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: s.enrichMetadata,
                          activeThumbColor: c.primary,
                          title: const Text(
                            'Auto-Enrich Posters & IMDb Metadata (TMDB / Cinemeta / OMDb / Jikan)',
                          ),
                          subtitle: const Text(
                            'Fills missing posters, backdrops, cast, IMDb IDs & ratings. API keys stay locally on your device only.',
                          ),
                          onChanged: (v) => settingsProv.setEnrichMetadata(v),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                ScenixIcons.info,
                                size: 14,
                                color: c.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'TMDB & OMDb fetch posters, backdrops, cast & ratings; Watchmode & TasteDive power New Releases, Where to Stream, trailers & More Like This. Playable files come from BDIX servers.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: c.textSecondary),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'TMDB API Key / Read Access Token',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            _ApiStatusBadge(
                              testing: _testingTmdb,
                              connected: _tmdbConnected,
                              hasSavedKey: s.tmdbApiKey.trim().isNotEmpty,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tmdbCtrl,
                          decoration: const InputDecoration(
                            labelText:
                                'Optional TMDB API Key (v3 Key or Read Access Token)',
                            hintText:
                                'Paste 32-char v3 API Key or eyJ... Read Access Token',
                          ),
                        ),
                        if (_tmdbStatusMsg != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _tmdbStatusMsg!,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: _testingTmdb
                                          ? c.warning
                                          : (_tmdbConnected == true
                                              ? c.success
                                              : (_tmdbConnected == false
                                                  ? c.danger
                                                  : c.textSecondary)),
                                      fontWeight: FontWeight.w600,
                                    ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        GlassPillButton(
                          icon: ScenixIcons.checkCircle,
                          label: _testingTmdb
                              ? 'Testing TMDB...'
                              : 'Save & Test TMDB',
                          onTap: _testingTmdb
                              ? () {}
                              : () => unawaited(_saveAndTestTmdb()),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'OMDb API Key (IMDb Ratings & Fallback)',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            _ApiStatusBadge(
                              testing: _testingOmdb,
                              connected: _omdbConnected,
                              hasSavedKey: s.omdbApiKey.trim().isNotEmpty,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _omdbCtrl,
                          decoration: const InputDecoration(
                            labelText: 'OMDb API Key (Optional)',
                            hintText:
                                'Fallback posters & exact IMDb ratings (saved locally)',
                          ),
                        ),
                        if (_omdbStatusMsg != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _omdbStatusMsg!,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: _testingOmdb
                                          ? c.warning
                                          : (_omdbConnected == true
                                              ? c.success
                                              : (_omdbConnected == false
                                                  ? c.danger
                                                  : c.textSecondary)),
                                      fontWeight: FontWeight.w600,
                                    ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              icon: ScenixIcons.checkCircle,
                              label: _testingOmdb
                                  ? 'Testing OMDb...'
                                  : 'Save & Test OMDb',
                              onTap: _testingOmdb
                                  ? () {}
                                  : () => unawaited(_saveAndTestOmdb()),
                            ),
                            GlassPillButton(
                              icon: ScenixIcons.refresh,
                              label: catalogProv.isEnrichingCatalog
                                  ? 'Re-Enriching...'
                                  : 'Re-Enrich Loaded Titles (${catalogProv.items.length})',
                              onTap: catalogProv.isEnrichingCatalog
                                  ? () {}
                                  : () => unawaited(_reenrichCatalogNow()),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'TasteDive API Key (Similar Recommendations)',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            _ApiStatusBadge(
                              testing: _testingTasteDive,
                              connected: _tasteDiveConnected,
                              hasSavedKey: s.tasteDiveApiKey.trim().isNotEmpty,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _tasteDiveCtrl,
                          decoration: const InputDecoration(
                            labelText: 'TasteDive API Key (Optional)',
                            hintText:
                                'Similar movie/show suggestions (auto-falls back to TMDB)',
                          ),
                        ),
                        if (_tasteDiveStatusMsg != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _tasteDiveStatusMsg!,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: _testingTasteDive
                                          ? c.warning
                                          : (_tasteDiveConnected == true
                                              ? c.success
                                              : (_tasteDiveConnected == false
                                                  ? c.danger
                                                  : c.textSecondary)),
                                      fontWeight: FontWeight.w600,
                                    ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        GlassPillButton(
                          icon: ScenixIcons.checkCircle,
                          label: _testingTasteDive
                              ? 'Testing TasteDive...'
                              : 'Save & Test TasteDive',
                          onTap: _testingTasteDive
                              ? () {}
                              : () => unawaited(_saveAndTestTasteDive()),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Watchmode API Key (Releases, Trailers & OTT Links)',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            _ApiStatusBadge(
                              testing: _testingWatchmode,
                              connected: _watchmodeConnected,
                              hasSavedKey: s.watchmodeApiKey.trim().isNotEmpty,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _watchmodeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Watchmode API Key (Optional)',
                            hintText:
                                'New Streaming Releases, trailers, critic score & OTT links',
                          ),
                        ),
                        if (_watchmodeStatusMsg != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _watchmodeStatusMsg!,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: _testingWatchmode
                                          ? c.warning
                                          : (_watchmodeConnected == true
                                              ? c.success
                                              : (_watchmodeConnected == false
                                                  ? c.danger
                                                  : c.textSecondary)),
                                      fontWeight: FontWeight.w600,
                                    ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        GlassPillButton(
                          icon: ScenixIcons.checkCircle,
                          label: _testingWatchmode
                              ? 'Testing Watchmode...'
                              : 'Save & Test Watchmode',
                          onTap: _testingWatchmode
                              ? () {}
                              : () => unawaited(_saveAndTestWatchmode()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // App Language & Auto Subtitle Language
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.appLanguageTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              label: 'English',
                              selected: s.uiLanguage == 'en',
                              onTap: () => settingsProv.setUiLanguage('en'),
                            ),
                            GlassPillButton(
                              label: 'বাংলা (Bengali)',
                              selected: s.uiLanguage == 'bn',
                              accentColor: c.accentCyan,
                              onTap: () => settingsProv.setUiLanguage('bn'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          tr.subtitlePrefTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Auto-fetches free OpenSubtitles (বাংলা, English, Hindi) in player using IMDb ID.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final opt in const [
                              (code: 'auto', label: 'Auto (Smart)'),
                              (code: 'ben', label: 'বাংলা (Bangla)'),
                              (code: 'eng', label: 'English'),
                              (code: 'hin', label: 'Hindi'),
                              (code: 'off', label: 'Off'),
                            ])
                              GlassPillButton(
                                label: opt.label,
                                selected: s.preferredSubtitleLang == opt.code,
                                accentColor: c.accentCyan,
                                onTap: () => settingsProv
                                    .setPreferredSubtitleLang(opt.code),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // App Updates & Version
                  Builder(
                    builder: (context) {
                      final available = updateProv?.availableUpdate;
                      final currentVer = updateProv?.currentVersion ??
                          UpdateService.fallbackVersion;
                      final hasNew = available != null;
                      final downloading = updateProv?.isDownloading ?? false;
                      final installing = updateProv?.isInstalling ?? false;
                      final progress = updateProv?.downloadProgress ?? 0.0;
                      final downloadedMb =
                          (updateProv?.downloadedBytes ?? 0) / (1024 * 1024);
                      final totalMb =
                          (updateProv?.totalBytes ?? 0) / (1024 * 1024);
                      final speedMbps =
                          (updateProv?.downloadSpeedBytesPerSec ?? 0) /
                              (1024 * 1024);
                      final cachedFile = updateProv?.downloadedFilePath;
                      final statusMsg = updateProv?.statusMessage;
                      final errMsg = updateProv?.downloadError;
                      final pct = (progress * 100).round().clamp(0, 100);

                      return GlassContainer(
                        key: _updatesCardKey,
                        borderColor: (widget.focusUpdatesSection || hasNew)
                            ? c.primary.withValues(alpha: 0.65)
                            : null,
                        padding: const EdgeInsets.all(ScenixSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    tr.updatesTitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: hasNew
                                        ? c.primarySoft
                                        : c.glassFillElevated,
                                    borderRadius: BorderRadius.circular(
                                      ScenixRadius.pill,
                                    ),
                                    border: Border.all(
                                      color: hasNew
                                          ? c.primary.withValues(alpha: 0.55)
                                          : c.glassBorder,
                                    ),
                                  ),
                                  child: Text(
                                    hasNew
                                        ? 'NEW v${available.latestVersion}'
                                        : 'v$currentVer',
                                    style: ScenixTheme.tabular(
                                      Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: hasNew
                                                ? c.primary
                                                : c.textSecondary,
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              hasNew
                                  ? 'Version v${available.latestVersion} is ready (installed v$currentVer). Download and auto-install directly inside SCENIX-H.'
                                  : 'Installed v$currentVer • Hidden background check compares GitHub Releases and selects matching Windows Setup / Split APK.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (hasNew && available.assetName.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: c.accentCyanSoft,
                                  borderRadius: BorderRadius.circular(
                                    ScenixRadius.sm,
                                  ),
                                  border: Border.all(
                                    color: c.accentCyan.withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      ScenixIcons.packageCheck,
                                      size: 15,
                                      color: c.accentCyan,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        available.formattedAssetSize.isNotEmpty
                                            ? '${available.assetName}  •  ${available.formattedAssetSize}'
                                            : available.assetName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: ScenixTheme.tabular(
                                          Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: c.textPrimary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (hasNew && available.notes.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(maxHeight: 130),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: c.glassFill,
                                  borderRadius: BorderRadius.circular(
                                    ScenixRadius.md,
                                  ),
                                  border: Border.all(color: c.glassBorder),
                                ),
                                child: SingleChildScrollView(
                                  child: Text(
                                    UpdateService.parseReleaseNotes(
                                      available.notes,
                                    )
                                        .map(
                                          (b) => b.segments
                                              .map((s) => s.text)
                                              .join(),
                                        )
                                        .join('\n'),
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ),
                            ],
                            if (downloading || installing) ...[
                              const SizedBox(height: 12),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  ScenixRadius.pill,
                                ),
                                child: LinearProgressIndicator(
                                  value: (downloading && totalMb > 0)
                                      ? progress
                                      : null,
                                  minHeight: 7,
                                  color: c.primary,
                                  backgroundColor: c.surfaceSubtle,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                downloading
                                    ? (totalMb > 0
                                        ? '$pct% • ${downloadedMb.toStringAsFixed(1)} / ${totalMb.toStringAsFixed(1)} MB${speedMbps > 0.01 ? ' • ${speedMbps.toStringAsFixed(1)} MB/s' : ''}'
                                        : '${downloadedMb.toStringAsFixed(1)} MB downloaded…')
                                    : (statusMsg ?? 'Launching installer…'),
                                style: ScenixTheme.tabular(
                                  Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: c.textPrimary),
                                ),
                              ),
                            ] else if (errMsg != null &&
                                errMsg.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                errMsg,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: c.danger),
                              ),
                            ] else if (statusMsg != null &&
                                statusMsg.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              Text(
                                statusMsg,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: c.accentCyan),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (downloading)
                                  GlassPillButton(
                                    icon: ScenixIcons.close,
                                    label: tr.cancelLabel,
                                    accentColor: c.danger,
                                    onTap: () => updateProv?.cancelDownload(),
                                  )
                                else if (cachedFile != null && !installing)
                                  ScenixPrimaryButton(
                                    icon: ScenixIcons.rocket,
                                    label: 'Install Update Now',
                                    onTap: () =>
                                        updateProv?.retryInstallDownloaded(),
                                  )
                                else if (hasNew && !installing)
                                  ScenixPrimaryButton(
                                    icon: ScenixIcons.download,
                                    label: tr.updateNow,
                                    onTap: () =>
                                        updateProv?.startInAppUpdate(),
                                  ),
                                GlassPillButton(
                                  icon: ScenixIcons.update,
                                  label: hasNew ? 'Check Again' : tr.checkForUpdates,
                                  accentColor: c.primary,
                                  onTap: () => UpdateService.checkForUpdate(
                                    context,
                                    onUpdateFound:
                                        updateProv?.setAvailableUpdate,
                                    onUpToDate: updateProv?.markUpToDate,
                                    onStartDownload: updateProv == null
                                        ? null
                                        : () => updateProv.startInAppUpdate(),
                                  ),
                                ),
                                GlassPillButton(
                                  icon: ScenixIcons.externalLink,
                                  label: 'GitHub Releases',
                                  accentColor: c.accentCyan,
                                  onTap: () async {
                                    final uri = Uri.tryParse(
                                      UpdateService.releasesUrl,
                                    );
                                    if (uri != null) {
                                      await launchUrl(
                                        uri,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // Device-to-Device Wi-Fi Sync (QR Camera & 6-Digit Code)
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(ScenixIcons.deviceSync, color: c.accentCyan),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tr.deviceSyncTitle,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            DubSubBadge(label: 'LAN WI-FI', isCyan: true),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Sync Watchlist, Watch History, Custom BDIX Servers & Live TV directly between your phone, tablet, and PC over Wi-Fi using Camera QR Scan or a 6-digit code.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              icon: ScenixIcons.qrCode,
                              label: tr.shareThisDevice,
                              accentColor: c.primary,
                              onTap: () => unawaited(
                                _openDeviceSync(DeviceSyncTab.share),
                              ),
                            ),
                            GlassPillButton(
                              icon: DeviceSyncService.isQrCameraSupported
                                  ? ScenixIcons.scanQr
                                  : ScenixIcons.deviceSync,
                              label: tr.receiveSync,
                              accentColor: c.accentCyan,
                              onTap: () => unawaited(
                                _openDeviceSync(DeviceSyncTab.receive),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Backup & Restore (.json)
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr.backupRestoreTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Export or restore Watchlist, Watch History, Custom BDIX Servers, Live TV favorites & theme settings across devices.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _backupIncludeKeys,
                          onChanged: (v) =>
                              setState(() => _backupIncludeKeys = v),
                          title: const Text('Include API keys in export'),
                          subtitle: const Text(
                            'Keep OFF before sharing backup files publicly.',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            GlassPillButton(
                              icon: ScenixIcons.save,
                              label: _backupBusy
                                  ? 'Working…'
                                  : 'Export Backup (.json)',
                              accentColor: c.accentCyan,
                              onTap: _exportBackup,
                            ),
                            GlassPillButton(
                              icon: ScenixIcons.uploadFile,
                              label: 'Import Backup (.json)',
                              accentColor: c.primary,
                              onTap: _importBackup,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Clear Cache
                  GlassContainer(
                    padding: const EdgeInsets.all(ScenixSpacing.lg),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Reset Cached ISP Scan',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                'Clear saved server list if you switch Wi-Fi or ISP.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        GlassPillButton(
                          icon: ScenixIcons.delete,
                          label: 'Clear',
                          onTap: () async {
                            final catalogProv = context.read<CatalogProvider>();
                            await serverProv.clearCachedServers();
                            await catalogProv.clearCachedCatalog();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Cleared cached BDIX server scan & catalog.',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ApiStatusBadge extends StatelessWidget {
  const _ApiStatusBadge({
    required this.testing,
    required this.connected,
    required this.hasSavedKey,
  });

  final bool testing;
  final bool? connected;
  final bool hasSavedKey;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;

    late final String label;
    late final Color tone;
    IconData? icon;

    if (testing) {
      label = 'TESTING...';
      tone = c.warning;
      icon = ScenixIcons.refresh;
    } else if (connected == true) {
      label = 'CONNECTED';
      tone = c.success;
      icon = ScenixIcons.check;
    } else if (connected == false) {
      label = 'FAILED';
      tone = c.danger;
      icon = ScenixIcons.error;
    } else if (hasSavedKey) {
      label = 'SAVED';
      tone = c.accentCyan;
      icon = ScenixIcons.checkCircle;
    } else {
      label = 'OPTIONAL';
      tone = c.textSecondary;
      icon = null;
    }

    final fg = c.isDark
        ? (connected == null && !testing && !hasSavedKey
            ? c.textSecondary
            : Colors.white)
        : tone;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tone.withValues(alpha: c.isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: tone.withValues(alpha: c.isDark ? 0.55 : 0.36),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.75,
                ),
          ),
        ],
      ),
    );
  }
}
