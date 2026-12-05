import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/bdix_server.dart';
import '../providers/catalog_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';
import 'directory_browser_screen.dart';

enum _ServerTabFilter { mediaOnly, openDirs, allAlive, offline }

/// BDIX ISP-Aware Scanner & Working Server Manager screen.
class ServersScreen extends StatefulWidget {
  const ServersScreen({super.key});

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  final TextEditingController _customCtrl = TextEditingController();
  _ServerTabFilter _tab = _ServerTabFilter.mediaOnly;
  bool _addingCustom = false;

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _startFullScan() async {
    final settings = context.read<SettingsProvider>().settings;
    final serverProv = context.read<ServerProvider>();
    final catalogProv = context.read<CatalogProvider>();

    await serverProv.runFullIspScan(
      sourceUrl: settings.bdixListUrl,
      timeoutMs: settings.scanTimeoutMs,
    );
    if (!mounted) return;
    final counts = await catalogProv.refreshCatalog(
      serverProv.servers,
      tmdbApiKey: settings.tmdbApiKey,
      omdbApiKey: settings.omdbApiKey,
      watchmodeApiKey: settings.watchmodeApiKey,
      enrichMissingPosters: settings.enrichMetadata,
    );
    await serverProv.updateServerCounts(counts);
  }

  Future<void> _addCustom() async {
    final raw = _customCtrl.text.trim();
    if (raw.isEmpty || _addingCustom) return;
    setState(() => _addingCustom = true);

    final settings = context.read<SettingsProvider>().settings;
    final serverProv = context.read<ServerProvider>();
    final catalogProv = context.read<CatalogProvider>();

    final probed = await serverProv.addCustomServer(
      raw,
      timeoutMs: settings.scanTimeoutMs + 700,
    );
    if (!mounted) return;
    setState(() => _addingCustom = false);
    _customCtrl.clear();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          probed.isAlive
              ? 'Connected to ${probed.name} (${probed.pingMs}ms, ${probed.type.label})'
              : 'Could not reach $raw on your current ISP.',
        ),
      ),
    );
    if (probed.isAlive && probed.type.isStreamCatalogSupported) {
      final counts = await catalogProv.refreshCatalog(
        serverProv.servers,
        tmdbApiKey: settings.tmdbApiKey,
        omdbApiKey: settings.omdbApiKey,
        watchmodeApiKey: settings.watchmodeApiKey,
        enrichMissingPosters: settings.enrichMetadata,
      );
      await serverProv.updateServerCounts(counts);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final serverProv = context.watch<ServerProvider>();
    final catalogProv = context.watch<CatalogProvider>();
    final settings = context.watch<SettingsProvider>().settings;

    final filtered = serverProv.servers.where((s) {
      switch (_tab) {
        case _ServerTabFilter.mediaOnly:
          return s.isAlive && s.type.isMediaServer;
        case _ServerTabFilter.openDirs:
          return s.isAlive &&
              (s.type == BdixServerType.openDirectory ||
                  s.type == BdixServerType.h5aiIndex);
        case _ServerTabFilter.allAlive:
          return s.isAlive;
        case _ServerTabFilter.offline:
          return !s.isAlive;
      }
    }).toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            wide ? ScenixSpacing.xl : ScenixSpacing.lg,
            wide ? 90 : 14,
            wide ? ScenixSpacing.xl : ScenixSpacing.lg,
            wide ? 48 : ScenixLayout.mobileNavClearance,
          ),
          children: [
            // Scanner Dashboard Card
            GlassContainer(
              borderRadius: ScenixRadius.xl,
              blur: 14,
              elevated: true,
              padding: const EdgeInsets.all(ScenixSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: c.accentCyanSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(ScenixIcons.radar, color: c.accentCyan),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'BDIX ISP Server Scanner',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              kIsWeb
                                  ? (serverProv.proxyHealth.isConnected
                                      ? 'Chrome Proxy Connected (${settings.proxyBaseUrl})'
                                      : 'Chrome Proxy Offline — Run: dart run tools/bdix_proxy.dart')
                                  : 'Direct Native Socket Mode',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: serverProv.proxyHealth.isConnected
                                        ? c.success
                                        : c.warning,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Stat pills
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _StatBadge(
                        label: 'Media Servers',
                        value: '${serverProv.mediaCount}',
                        color: c.primary,
                      ),
                      _StatBadge(
                        label: 'Total Alive',
                        value: '${serverProv.aliveCount}',
                        color: c.success,
                      ),
                      _StatBadge(
                        label: 'Scanned',
                        value: '${serverProv.servers.length}',
                        color: c.accentCyan,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  if (serverProv.isScanning) ...[
                    LinearProgressIndicator(
                      value: serverProv.totalCount > 0
                          ? serverProv.scanProgress
                          : null,
                      color: c.accentCyan,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Scanning ${serverProv.scannedCount} / ${serverProv.totalCount} BDIX hosts… (${serverProv.mediaCount} media servers found)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (serverProv.scanError != null) ...[
                    Text(
                      serverProv.scanError!,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: c.danger),
                    ),
                    const SizedBox(height: 10),
                  ],

                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed:
                            serverProv.isScanning ? null : _startFullScan,
                        icon: const Icon(ScenixIcons.radar),
                        label: Text(
                          serverProv.isScanning
                              ? 'Scanning ISP…'
                              : 'Scan All BDIX Servers (~723)',
                        ),
                      ),
                      GlassPillButton(
                        icon: ScenixIcons.bolt,
                        label: 'Sync Active Catalog',
                        onTap: () async {
                          final counts = await catalogProv.refreshCatalog(
                            serverProv.servers,
                            tmdbApiKey: settings.tmdbApiKey,
                            omdbApiKey: settings.omdbApiKey,
                            watchmodeApiKey: settings.watchmodeApiKey,
                            enrichMissingPosters: settings.enrichMetadata,
                          );
                          await serverProv.updateServerCounts(counts);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Add Custom Server
            GlassContainer(
              borderRadius: ScenixRadius.lg,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customCtrl,
                      onSubmitted: (_) => _addCustom(),
                      decoration: const InputDecoration(
                        hintText:
                            'Add custom BDIX IP/URL (e.g. http://103.58.73.10 or http://myisp.net)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _addingCustom ? null : _addCustom,
                    icon: const Icon(ScenixIcons.add, size: 18),
                    label: Text(_addingCustom ? 'Testing…' : 'Probe & Add'),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Filter tabs
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  GlassPillButton(
                    label:
                        'Media Servers (${serverProv.activeMediaServers.length})',
                    selected: _tab == _ServerTabFilter.mediaOnly,
                    onTap: () =>
                        setState(() => _tab = _ServerTabFilter.mediaOnly),
                  ),
                  const SizedBox(width: 8),
                  GlassPillButton(
                    label: 'Open Directories',
                    selected: _tab == _ServerTabFilter.openDirs,
                    accentColor: c.accentCyan,
                    onTap: () =>
                        setState(() => _tab = _ServerTabFilter.openDirs),
                  ),
                  const SizedBox(width: 8),
                  GlassPillButton(
                    label: 'All Alive (${serverProv.aliveCount})',
                    selected: _tab == _ServerTabFilter.allAlive,
                    onTap: () =>
                        setState(() => _tab = _ServerTabFilter.allAlive),
                  ),
                  const SizedBox(width: 8),
                  GlassPillButton(
                    label:
                        'Offline (${serverProv.servers.length - serverProv.aliveCount})',
                    selected: _tab == _ServerTabFilter.offline,
                    onTap: () =>
                        setState(() => _tab = _ServerTabFilter.offline),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            if (filtered.isEmpty)
              GlassContainer(
                padding: const EdgeInsets.all(24),
                child: Center(
                  child: Text(
                    serverProv.servers.isEmpty
                        ? 'Tap "Scan All BDIX Servers" above to discover which BDIX servers work on your ISP.'
                        : 'No servers in this category.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: c.textSecondary),
                  ),
                ),
              )
            else
              ...filtered.map((srv) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassContainer(
                    borderRadius: ScenixRadius.md,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      srv.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  DubSubBadge(
                                    label: srv.type.label,
                                    isCyan: srv.type.isStreamCatalogSupported,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                [
                                  srv.baseUrl,
                                  if (srv.catalogCount > 0)
                                    '${srv.catalogCount} items',
                                ].join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (srv.isAlive) PingBadge(pingMs: srv.pingMs),
                        if ((srv.type == BdixServerType.openDirectory ||
                                srv.type == BdixServerType.h5aiIndex) &&
                            srv.isAlive) ...[
                          const SizedBox(width: 8),
                          GlassPillButton(
                            icon: ScenixIcons.folderOpen,
                            label: 'Browse',
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    DirectoryBrowserScreen(server: srv),
                              ),
                            ),
                          ),
                        ] else if (srv.type == BdixServerType.mediaPortal &&
                            srv.isAlive) ...[
                          const SizedBox(width: 8),
                          GlassCircleButton(
                            icon: ScenixIcons.externalLink,
                            tooltip: 'Open Portal in Browser',
                            onTap: () {
                              final u = Uri.tryParse(srv.finalUrl ?? srv.baseUrl);
                              if (u != null) {
                                launchUrl(
                                  u,
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                            },
                          ),
                        ],
                        if (srv.type.isStreamCatalogSupported && srv.isAlive) ...[
                          const SizedBox(width: 6),
                          Switch(
                            value: srv.isEnabled,
                            activeThumbColor: c.primary,
                            onChanged: (v) =>
                                serverProv.toggleServerEnabled(srv.id, v),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(ScenixRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ],
      ),
    );
  }
}
