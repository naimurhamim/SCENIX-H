import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/scenix_strings.dart';
import '../models/media_item.dart';
import '../models/watch_history_entry.dart';
import '../providers/catalog_provider.dart';
import '../providers/library_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/continue_watching_row.dart';
import '../widgets/glass_surface.dart';
import '../widgets/hero_banner.dart';
import '../widgets/media_carousel.dart';
import '../widgets/player_picker_sheet.dart';
import 'in_app_player_screen.dart';
import 'media_detail_screen.dart';

/// Netflix + Glassmorphism Home view displaying Hero, ISP status, Quick Filters,
/// Top 10 Trending, Recently Added, Dubbed/Subbed, Series, Anime & Genre rows.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.onGoToServers,
    required this.onGoToMovies,
    required this.onGoToSeries,
    required this.onGoToAnime,
    required this.onExploreGenre,
    this.onGoToLibrary,
    this.onGoToLiveTv,
  });

  final VoidCallback onGoToServers;
  final VoidCallback onGoToMovies;
  final VoidCallback onGoToSeries;
  final VoidCallback onGoToAnime;
  final ValueChanged<String> onExploreGenre;
  final VoidCallback? onGoToLibrary;
  final VoidCallback? onGoToLiveTv;

  void _openDetail(BuildContext context, MediaItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => MediaDetailScreen(item: item)),
    );
  }

  Future<void> _resumeWatchEntry(
    BuildContext context,
    WatchHistoryEntry entry,
  ) async {
    if (entry.streamUrl.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InAppPlayerScreen(
            title: entry.episodeTitle != null && entry.episodeTitle!.isNotEmpty
                ? '${entry.mediaItem.title} — ${entry.episodeTitle}'
                : entry.mediaItem.title,
            sources: [
              StreamSource(
                serverId: entry.mediaItem.remoteServerId ?? '',
                serverName: entry.serverName,
                serverPingMs: 0,
                streamUrl: entry.streamUrl,
                quality: entry.mediaItem.quality,
              ),
            ],
            mediaItem: entry.mediaItem,
            seasonNumber: entry.seasonNumber,
            episodeNumber: entry.episodeNumber,
          ),
        ),
      );
      return;
    }
    _openDetail(context, entry.mediaItem);
  }

  Future<void> _quickPlay(BuildContext context, MediaItem item) async {
    final servers = context.read<ServerProvider>().servers;
    final settings = context.read<SettingsProvider>().settings;
    final hydrated = await context.read<CatalogProvider>().loadItemDetail(
          item,
          servers,
          tmdbApiKey: settings.tmdbApiKey,
          omdbApiKey: settings.omdbApiKey,
        );
    if (!context.mounted) return;
    final sources = hydrated.sources.where((s) => s.streamUrl.isNotEmpty).toList();
    if (sources.isNotEmpty) {
      await PlayerPickerSheet.show(
        context,
        title: hydrated.title,
        sources: sources,
        mediaItem: hydrated,
      );
      return;
    }
    _openDetail(context, hydrated);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final serverProv = context.watch<ServerProvider>();
    final catalog = context.watch<CatalogProvider>();
    final library = context.watch<LibraryProvider>();
    final settings = context.watch<SettingsProvider>().settings;

    final proxyOfflineOnWeb = kIsWeb && !serverProv.proxyHealth.isConnected;
    final hasCatalog = catalog.items.isNotEmpty;

    return RefreshIndicator(
      onRefresh: () async {
        await serverProv.refreshProxyHealth();
        final counts = await catalog.refreshCatalog(
          serverProv.servers,
          tmdbApiKey: settings.tmdbApiKey,
          omdbApiKey: settings.omdbApiKey,
          watchmodeApiKey: settings.watchmodeApiKey,
          enrichMissingPosters: settings.enrichMetadata,
        );
        await serverProv.updateServerCounts(counts);
      },
      child: ListView(
        padding: EdgeInsets.only(
          bottom: wide ? 48 : ScenixLayout.mobileNavClearance,
        ),
        children: [
          if (proxyOfflineOnWeb)
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                wide ? 88 : 12,
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                12,
              ),
              child: _ProxyHelpBanner(
                onRetry: () async {
                  final ok = await serverProv.quickDiscoverIfEmpty(
                    timeoutMs: settings.scanTimeoutMs,
                  );
                  if (ok && context.mounted) {
                    final counts = await catalog.refreshCatalog(
                      serverProv.servers,
                      tmdbApiKey: settings.tmdbApiKey,
                      omdbApiKey: settings.omdbApiKey,
                      watchmodeApiKey: settings.watchmodeApiKey,
                      enrichMissingPosters: settings.enrichMetadata,
                    );
                    await serverProv.updateServerCounts(counts);
                  }
                },
              ),
            ),

          if (hasCatalog)
            HeroBanner(
              items: catalog.heroItems,
              onPlayTap: (item) => _quickPlay(context, item),
              onDetailTap: (item) => _openDetail(context, item),
            )
          else
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                wide ? (proxyOfflineOnWeb ? 12 : 88) : 12,
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                16,
              ),
              child: _EmptyOnboardingCard(
                isScanning: serverProv.isScanning || catalog.isLoading,
                scannedCount: serverProv.scannedCount,
                totalCount: serverProv.totalCount,
                aliveCount: serverProv.aliveCount,
                onQuickScan: () async {
                  await serverProv.quickDiscoverIfEmpty(
                    timeoutMs: settings.scanTimeoutMs,
                  );
                  if (!context.mounted) return;
                  final counts = await catalog.refreshCatalog(
                    serverProv.servers,
                    tmdbApiKey: settings.tmdbApiKey,
                    omdbApiKey: settings.omdbApiKey,
                    watchmodeApiKey: settings.watchmodeApiKey,
                    enrichMissingPosters: settings.enrichMetadata,
                  );
                  await serverProv.updateServerCounts(counts);
                },
                onFullScan: onGoToServers,
              ),
            ),

          // Smart Network / ISP Changed Quick Re-Scan Hint
          if (!proxyOfflineOnWeb &&
              !serverProv.isScanning &&
              (serverProv.networkHintActive ||
                  (serverProv.servers.isNotEmpty &&
                      serverProv.enabledCatalogServers.isEmpty)))
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                12,
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                4,
              ),
              child: GlassContainer(
                borderRadius: ScenixRadius.md,
                borderColor: c.warning.withValues(alpha: 0.45),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(ScenixIcons.wifiOff, size: 18, color: c.warning),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Cached BDIX servers are unreachable — did your Wi-Fi or ISP change?',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlassPillButton(
                          icon: ScenixIcons.radar,
                          label: 'Quick Re-Scan',
                          accentColor: c.warning,
                          onTap: () async {
                            await serverProv.quickRescan(
                              timeoutMs: settings.scanTimeoutMs,
                            );
                            if (!context.mounted) return;
                            final counts = await catalog.refreshCatalog(
                              serverProv.servers,
                              tmdbApiKey: settings.tmdbApiKey,
                              omdbApiKey: settings.omdbApiKey,
                              watchmodeApiKey: settings.watchmodeApiKey,
                              enrichMissingPosters: settings.enrichMetadata,
                            );
                            await serverProv.updateServerCounts(counts);
                          },
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(ScenixIcons.close, size: 16),
                          tooltip: 'Dismiss',
                          onPressed: serverProv.dismissNetworkHint,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          // Live ISP status strip
          Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? ScenixSpacing.xl : ScenixSpacing.lg,
              12,
              wide ? ScenixSpacing.xl : ScenixSpacing.lg,
              8,
            ),
            child: GlassContainer(
              borderRadius: ScenixRadius.md,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        serverProv.enabledCatalogServers.isNotEmpty
                            ? ScenixIcons.wifiLive
                            : ScenixIcons.radar,
                        size: 18,
                        color: serverProv.enabledCatalogServers.isNotEmpty
                            ? c.success
                            : c.accentCyan,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${serverProv.activeMediaServers.length} Media Servers Alive • ${catalog.items.length} Titles Indexed',
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: c.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      GlassPillButton(
                        icon: ScenixIcons.servers,
                        label: 'Scan All BDIX (~723)',
                        onTap: onGoToServers,
                      ),
                      if (serverProv.enabledCatalogServers.isNotEmpty)
                        GlassPillButton(
                          icon: ScenixIcons.refresh,
                          label: catalog.isLoading ? 'Syncing…' : 'Refresh Feed',
                          onTap: catalog.isLoading
                              ? () {}
                              : () async {
                                  final counts = await catalog.refreshCatalog(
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
          ),

          // Quick Dub / Sub / Category Glass Filter Pills
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? ScenixSpacing.xl : ScenixSpacing.lg,
              vertical: 8,
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: QuickFilterMode.values.map((mode) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GlassPillButton(
                      label: mode.label,
                      selected: catalog.quickFilter == mode,
                      accentColor: mode == QuickFilterMode.subbed
                          ? c.accentCyan
                          : c.primary,
                      onTap: () => catalog.setQuickFilter(mode),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          if (catalog.isLoading && hasCatalog)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: LinearProgressIndicator(minHeight: 2),
            ),

          if (library.continueWatching.isNotEmpty) ...[
            const SizedBox(height: 12),
            ContinueWatchingRow(
              entries: library.continueWatching,
              onResumeTap: (entry) => _resumeWatchEntry(context, entry),
              onRemoveTap: (entry) => library.removeEntry(entry.id),
              onSeeAllTap: onGoToLibrary,
            ),
          ],

          if (hasCatalog) ...[
            const SizedBox(height: 12),
            MediaCarousel(
              title: tr.topTrendingTitle,
              subtitle: 'Most popular across active BDIX servers',
              items: catalog.topTrending,
              showRanks: true,
              onItemTap: (item) => _openDetail(context, item),
            ),
            const SizedBox(height: 24),
            MediaCarousel(
              title: tr.recentlyAddedTitle,
              subtitle: 'Latest releases fetched live from working servers',
              items: catalog.recentlyAdded,
              onItemTap: (item) => _openDetail(context, item),
            ),
          ],
          if (catalog.tmdbTrending.isNotEmpty) ...[
            const SizedBox(height: 24),
            MediaCarousel(
              title: 'Trending Worldwide (TMDB)',
              subtitle:
                  'Global trending movies & shows • auto-checks BDIX servers on tap',
              items: catalog.tmdbTrending,
              onItemTap: (item) => _openDetail(context, item),
            ),
          ],
          if (catalog.watchmodeReleases.isNotEmpty) ...[
            const SizedBox(height: 24),
            MediaCarousel(
              title: 'New Streaming Releases (Watchmode)',
              subtitle:
                  'Latest OTT drops • tap for BDIX check & official platforms',
              items: catalog.watchmodeReleases,
              onItemTap: (item) => _openDetail(context, item),
            ),
          ],
          if (hasCatalog) ...[
            const SizedBox(height: 24),
            MediaCarousel(
              title: tr.dubbedHighlightsTitle,
              subtitle: 'Hindi, Bangla, English & Multi-Audio tracks',
              items: catalog.dubbedHighlights,
              onItemTap: (item) => _openDetail(context, item),
            ),
            const SizedBox(height: 24),
            MediaCarousel(
              title: tr.tvSeriesTitle,
              items: catalog.seriesList.take(20).toList(),
              onSeeAll: onGoToSeries,
              onItemTap: (item) => _openDetail(context, item),
            ),
            const SizedBox(height: 24),
            MediaCarousel(
              title: tr.animeTitle,
              items: catalog.animeList.take(20).toList(),
              onSeeAll: onGoToAnime,
              onItemTap: (item) => _openDetail(context, item),
            ),
            for (final genre in catalog.genres.take(5)) ...[
              const SizedBox(height: 24),
              MediaCarousel(
                title: genre,
                items: catalog.byGenre(genre),
                onSeeAll: () => onExploreGenre(genre),
                onItemTap: (item) => _openDetail(context, item),
              ),
            ],
            if (catalog.watchlist.isNotEmpty) ...[
              const SizedBox(height: 24),
              MediaCarousel(
                title: tr.watchlistTitle,
                items: catalog.watchlist,
                onSeeAll: onGoToLibrary,
                onItemTap: (item) => _openDetail(context, item),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ProxyHelpBanner extends StatelessWidget {
  const _ProxyHelpBanner({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return GlassContainer(
      borderRadius: ScenixRadius.lg,
      elevated: true,
      borderColor: c.warning.withValues(alpha: 0.55),
      padding: const EdgeInsets.all(ScenixSpacing.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ScenixIcons.cable, color: c.warning, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Start Companion BDIX Proxy for Chrome Web Testing',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Chrome blocks direct HTTP requests to BDIX servers due to CORS. Run "dart run tools/bdix_proxy.dart" (or .\run_chrome.ps1) inside SCENIX-H so Chrome scans your real ISP BDIX servers.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(ScenixIcons.refresh, size: 16),
                      label: const Text('Retry & Auto-Discover'),
                    ),
                    GlassPillButton(
                      icon: ScenixIcons.copy,
                      label: 'Copy Command',
                      onTap: () {
                        Clipboard.setData(
                          const ClipboardData(text: 'dart run tools/bdix_proxy.dart'),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Copied: dart run tools/bdix_proxy.dart'),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyOnboardingCard extends StatelessWidget {
  const _EmptyOnboardingCard({
    required this.isScanning,
    required this.scannedCount,
    required this.totalCount,
    required this.aliveCount,
    required this.onQuickScan,
    required this.onFullScan,
  });

  final bool isScanning;
  final int scannedCount;
  final int totalCount;
  final int aliveCount;
  final VoidCallback onQuickScan;
  final VoidCallback onFullScan;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return GlassContainer(
      borderRadius: ScenixRadius.xl,
      blur: 14,
      elevated: true,
      padding: const EdgeInsets.all(ScenixSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ScenixLogoMark(size: 54),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Discover Working BDIX Servers on Your ISP',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'SCENIX-H probes BDIX media servers from your network, aggregates Trending, Movies, Series & Anime with Dub/Sub tags, and launches in MX Player or VLC.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (isScanning) ...[
            LinearProgressIndicator(
              value: totalCount > 0 ? scannedCount / totalCount : null,
              color: c.primary,
            ),
            const SizedBox(height: 8),
            Text(
              totalCount > 0
                  ? 'Scanning $scannedCount / $totalCount servers ($aliveCount alive)…'
                  : 'Syncing catalog from active BDIX servers…',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ] else
            Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                FilledButton.icon(
                  onPressed: onQuickScan,
                  icon: const Icon(ScenixIcons.bolt),
                  label: const Text('Quick Discover Popular Servers'),
                ),
                GlassPillButton(
                  icon: ScenixIcons.radar,
                  label: 'Full ~723 BDIX ISP Scan',
                  onTap: onFullScan,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
