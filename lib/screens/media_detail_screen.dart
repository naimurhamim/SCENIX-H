import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/bdix_server.dart';
import '../models/media_item.dart';
import '../providers/catalog_provider.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../services/bdix_transport.dart';
import '../services/discovery_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../utils/player_helpers.dart';
import '../widgets/glass_surface.dart';
import '../widgets/player_picker_sheet.dart';
import 'in_app_player_screen.dart';

/// Cinematic detail view with Dub/Sub metadata, multi-server BDIX sources,
/// Series/Anime episode picker, and MX Player / VLC / Web Player launcher.
class MediaDetailScreen extends StatefulWidget {
  const MediaDetailScreen({super.key, required this.item});

  final MediaItem item;

  @override
  State<MediaDetailScreen> createState() => _MediaDetailScreenState();
}

class _MediaDetailScreenState extends State<MediaDetailScreen> {
  late MediaItem _item;
  bool _hydrating = false;
  int _selectedSeasonIdx = 0;
  WatchmodeInsight? _watchmodeInsight;
  List<SimilarTitleItem> _similarTitles = const [];
  bool _loadingDiscoveryExtras = false;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    final servers = context.read<ServerProvider>().servers;
    final hasExtraSearchable = servers.any(
      (s) =>
          s.isAlive &&
          s.isEnabled &&
          (s.type == BdixServerType.circleFtp ||
              s.type == BdixServerType.h5aiIndex ||
              s.type == BdixServerType.wordPressDooPlay) &&
          !_item.allRemoteRefs.any((r) => r.serverId == s.id) &&
          !_item.sources.any(
            (src) => src.serverId == s.id && src.streamUrl.isNotEmpty,
          ),
    );
    if (!_item.detailLoaded || hasExtraSearchable) {
      _hydrate();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadDiscoveryExtras());
      });
    }
  }

  Future<void> _hydrate() async {
    setState(() => _hydrating = true);
    final servers = context.read<ServerProvider>().servers;
    final settings = context.read<SettingsProvider>().settings;
    final updated = await context.read<CatalogProvider>().loadItemDetail(
          _item,
          servers,
          tmdbApiKey: settings.tmdbApiKey,
          omdbApiKey: settings.omdbApiKey,
        );
    if (!mounted) return;
    setState(() {
      _item = updated;
      _hydrating = false;
    });
    await _loadDiscoveryExtras();
  }

  Future<void> _loadDiscoveryExtras() async {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>().settings;
    final wmKey = settings.watchmodeApiKey.trim();
    final tdKey = settings.tasteDiveApiKey.trim();
    final tmdbKey = settings.tmdbApiKey.trim();
    if (wmKey.isEmpty && tdKey.isEmpty && tmdbKey.isEmpty) return;

    setState(() => _loadingDiscoveryExtras = true);
    final discovery = context.read<CatalogProvider>().discovery;
    try {
      final results = await Future.wait([
        wmKey.isNotEmpty
            ? discovery.fetchWatchmodeInsight(
                item: _item,
                watchmodeApiKey: wmKey,
              )
            : Future<WatchmodeInsight?>.value(null),
        (tdKey.isNotEmpty || tmdbKey.isNotEmpty)
            ? discovery.fetchSimilarTitles(
                item: _item,
                tasteDiveApiKey: tdKey,
                tmdbApiKey: tmdbKey,
              )
            : Future<List<SimilarTitleItem>>.value(const []),
      ]);
      if (!mounted) return;
      setState(() {
        _watchmodeInsight = results[0] as WatchmodeInsight?;
        _similarTitles = results[1] as List<SimilarTitleItem>;
        _loadingDiscoveryExtras = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingDiscoveryExtras = false);
    }
  }

  Future<void> _launchExternal(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open link: $rawUrl')),
      );
    }
  }

  void _openSimilarTitle(SimilarTitleItem sim) {
    final catalog = context.read<CatalogProvider>();
    final localMatch = catalog.findLocalBdixMatch(
      sim.title,
      kind: sim.kind,
      year: sim.year,
    );
    final slug = sim.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final targetItem = localMatch ??
        MediaItem(
          id: 'sim_$slug',
          matchKey: '${slug}_${sim.year ?? ''}',
          title: sim.title,
          kind: sim.kind,
          year: sim.year,
          posterUrl: sim.posterUrl,
          backdropUrl: sim.posterUrl,
          overview: sim.overview,
          rating: sim.rating,
          detailLoaded: false,
        );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaDetailScreen(item: targetItem),
      ),
    );
  }

  void _openPlayerForMovie([int initialSourceIdx = 0]) {
    final playable =
        _item.sources.where((s) => s.streamUrl.isNotEmpty).toList();
    if (playable.isEmpty) {
      if (_item.seasons.isNotEmpty &&
          _item.seasons.first.episodes.isNotEmpty) {
        final firstSeason = _item.seasons.first;
        _openPlayerForEpisode(
          firstSeason.episodes,
          0,
          seasonNumber: firstSeason.seasonNumber,
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Resolving stream URL from BDIX server… please wait.'),
        ),
      );
      return;
    }

    PlayerPickerSheet.show(
      context,
      title: _item.title,
      sources: playable,
      initialSourceIndex: initialSourceIdx.clamp(0, playable.length - 1),
      mediaItem: _item,
    );
  }

  void _openPlayerForEpisode(
    List<EpisodeItem> episodes,
    int index, {
    int? seasonNumber,
  }) {
    if (index < 0 || index >= episodes.length) return;
    final ep = episodes[index];
    if (ep.sources.isEmpty) return;
    PlayerPickerSheet.show(
      context,
      title: '${_item.title} — ${ep.title}',
      sources: ep.sources,
      playlistEpisodes: episodes,
      currentEpisodeIndex: index,
      mediaItem: _item,
      seasonNumber: seasonNumber,
      episodeNumber: ep.episodeNumber,
    );
  }

  Future<void> _enqueueDownload(
    StreamSource src, {
    int? seasonNumber,
    int? episodeNumber,
  }) async {
    final dl = context.read<DownloadProvider>();
    await dl.enqueueDownload(
      title: _item.title,
      streamUrl: src.streamUrl,
      serverName: src.serverName,
      mediaKind: _item.kind,
      subtitleUrl: src.subtitles.isNotEmpty ? src.subtitles.first.url : null,
      posterUrl: _item.posterUrl,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Queued download from ${src.serverName} — check Library → Downloads.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final transport = context.read<BdixTransport>();
    final catalog = context.watch<CatalogProvider>();
    final library = context.watch<LibraryProvider>();
    final latestCheckpoint = library.latestForMedia(_item);
    final inWatchlist = catalog.isInWatchlist(_item.id);
    final resolvedBackdrop =
        transport.resolveImageUrl(_item.backdropUrl ?? _item.posterUrl);
    final resolvedPoster = transport.resolveImageUrl(_item.posterUrl);

    final playableSources =
        _item.sources.where((s) => s.streamUrl.isNotEmpty).toList();
    final hasSeasons = _item.seasons.isNotEmpty;

    return Scaffold(
      body: GlassBackdrop(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              expandedHeight: wide ? 340 : 280,
              pinned: true,
              backgroundColor: c.bg.withValues(alpha: 0.9),
              leading: Padding(
                padding: const EdgeInsets.all(8),
                child: GlassCircleButton(
                  icon: ScenixIcons.back,
                  blur: 14,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GlassCircleButton(
                    icon: inWatchlist
                        ? ScenixIcons.bookmarkActive
                        : ScenixIcons.bookmark,
                    blur: 14,
                    iconColor: inWatchlist ? c.primary : c.textPrimary,
                    tooltip:
                        inWatchlist ? 'Remove from Watchlist' : 'Add to Watchlist',
                    onTap: () => catalog.toggleWatchlist(_item),
                  ),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (resolvedBackdrop != null && resolvedBackdrop.isNotEmpty)
                      Image.network(
                        resolvedBackdrop,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    else
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              c.orbCrimson.withValues(alpha: 0.3),
                              c.orbIndigo.withValues(alpha: 0.4),
                              c.bg,
                            ],
                          ),
                        ),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            c.bg.withValues(alpha: 0.35),
                            c.bg.withValues(alpha: 0.85),
                            c.bg,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: EdgeInsets.all(
                      wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Header row: Poster + Metadata + Primary Actions
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (wide) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(ScenixRadius.lg),
                                child: SizedBox(
                                  width: 190,
                                  height: 280,
                                  child: resolvedPoster != null
                                      ? Image.network(
                                          resolvedPoster,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) =>
                                              _PosterEmptyBox(title: _item.title),
                                        )
                                      : _PosterEmptyBox(title: _item.title),
                                ),
                              ),
                              const SizedBox(width: ScenixSpacing.xl),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      DubSubBadge(label: _item.kind.label.toUpperCase()),
                                      if (_item.isDubbed)
                                        const DubSubBadge(label: 'DUBBED / DUAL AUDIO'),
                                      if (_item.hasSubtitles)
                                        const DubSubBadge(
                                          label: 'SUBTITLES AVAILABLE',
                                          isCyan: true,
                                        ),
                                      if (_item.quality != null)
                                        DubSubBadge(
                                          label: _item.quality!,
                                          isCyan: true,
                                        ),
                                      if (_item.rating != null && _item.rating! > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFF5C518),
                                            borderRadius: BorderRadius.circular(
                                              ScenixRadius.sm,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                ScenixIcons.star,
                                                size: 11,
                                                color: Colors.black,
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                'IMDb ${_item.rating!.toStringAsFixed(1)}',
                                                style: const TextStyle(
                                                  color: Colors.black,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w900,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (_watchmodeInsight?.criticScore != null)
                                        DubSubBadge(
                                          label:
                                              'CRITIC ${_watchmodeInsight!.criticScore}%',
                                          icon: ScenixIcons.star,
                                          isCyan: true,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _item.title,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    [
                                      if (_item.year != null) _item.year!,
                                      if (_item.watchTime != null) _item.watchTime!,
                                      if (_item.audioLanguages.isNotEmpty)
                                        'Audio: ${_item.audioLanguages.join(', ')}',
                                    ].join('  •  '),
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(color: c.textSecondary),
                                  ),
                                  const SizedBox(height: 12),
                                  if (_item.genres.isNotEmpty)
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: _item.genres
                                          .map(
                                            (g) => GlassContainer(
                                              borderRadius: ScenixRadius.pill,
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 12,
                                                vertical: 6,
                                              ),
                                              child: Text(
                                                g,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .labelMedium,
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  const SizedBox(height: 16),
                                  if (_item.overview != null &&
                                      _item.overview!.isNotEmpty)
                                    Text(
                                      _item.overview!,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            height: 1.55,
                                            color: c.textPrimary
                                                .withValues(alpha: 0.88),
                                          ),
                                    ),
                                  if (_item.directors.isNotEmpty ||
                                      _item.cast.isNotEmpty) ...[
                                    const SizedBox(height: 10),
                                    if (_item.directors.isNotEmpty)
                                      Text(
                                        'Director: ${_item.directors.join(', ')}',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: c.textSecondary),
                                      ),
                                    if (_item.cast.isNotEmpty)
                                      Text(
                                        'Cast: ${_item.cast.join(', ')}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: c.textSecondary),
                                      ),
                                  ],
                                  const SizedBox(height: 18),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 10,
                                    children: [
                                      if (_item.seasons.isEmpty &&
                                          playableSources.isNotEmpty &&
                                          latestCheckpoint != null &&
                                          latestCheckpoint.isInProgress)
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: c.accentCyan,
                                            foregroundColor: Colors.white,
                                          ),
                                          onPressed: () {
                                            Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) => InAppPlayerScreen(
                                                  title: _item.title,
                                                  sources: playableSources,
                                                  mediaItem: _item,
                                                ),
                                              ),
                                            );
                                          },
                                          icon: const Icon(ScenixIcons.replay),
                                          label: Text(
                                            'Resume ${formatPlayerDuration(Duration(seconds: latestCheckpoint.positionSeconds))}',
                                          ),
                                        ),
                                      FilledButton.icon(
                                        onPressed: (_hydrating &&
                                                playableSources.isEmpty &&
                                                !hasSeasons)
                                            ? null
                                            : () => _openPlayerForMovie(),
                                        icon: const Icon(ScenixIcons.play),
                                        label: Text(
                                          hasSeasons
                                              ? 'Play S1 E1 / Pick Player'
                                              : 'Play / Choose BDIX Server',
                                        ),
                                      ),
                                      GlassPillButton(
                                        icon: inWatchlist
                                            ? ScenixIcons.check
                                            : ScenixIcons.add,
                                        label: inWatchlist
                                            ? 'In Watchlist'
                                            : 'Add to Watchlist',
                                        selected: inWatchlist,
                                        onTap: () => catalog.toggleWatchlist(_item),
                                      ),
                                      if (latestCheckpoint != null &&
                                          latestCheckpoint.isCompleted)
                                        const DubSubBadge(
                                          label: 'WATCHED',
                                          icon: ScenixIcons.check,
                                          isCyan: true,
                                        ),
                                      if (_watchmodeInsight?.trailerUrl != null)
                                        GlassPillButton(
                                          icon: ScenixIcons.video,
                                          label: 'Watch Trailer',
                                          accentColor: c.accentCyan,
                                          onTap: () => unawaited(
                                            _launchExternal(
                                              _watchmodeInsight!.trailerUrl!,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: ScenixSpacing.xl),

                        if (_hydrating)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: GlassContainer(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      (playableSources.isNotEmpty || hasSeasons)
                                          ? 'Checking other working BDIX servers for mirror links…'
                                          : 'Fetching live stream links, episodes & subtitle files from BDIX server…',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        if (!_hydrating &&
                            playableSources.isEmpty &&
                            !hasSeasons)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: GlassContainer(
                              padding: const EdgeInsets.all(14),
                              borderColor: c.warning.withValues(alpha: 0.45),
                              child: Row(
                                children: [
                                  Icon(
                                    ScenixIcons.info,
                                    size: 18,
                                    color: c.warning,
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'Not found on your currently active BDIX servers — check official Watchmode platforms or Watch Trailer below.',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // Available BDIX servers for single movie
                        if (playableSources.isNotEmpty) ...[
                          Text(
                            'Working BDIX Servers Carrying This Title',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: ScenixSpacing.md),
                          ...List.generate(playableSources.length, (idx) {
                            final src = playableSources[idx];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: GlassContainer(
                                borderRadius: ScenixRadius.md,
                                elevated: true,
                                onTap: () => _openPlayerForMovie(idx),
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: c.primarySoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        ScenixIcons.servers,
                                        color: c.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            src.serverName,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              if (src.quality != null)
                                                src.quality!,
                                              if (src.codec != null)
                                                src.codec!,
                                              if (src.releasePrint != null)
                                                src.releasePrint!,
                                              if (src.audioLanguages.isNotEmpty)
                                                src.audioLanguages.join(' + '),
                                              if (src.subtitles.isNotEmpty)
                                                '${src.subtitles.length} Subtitles',
                                              if (src.fileSizeLabel != null)
                                                src.fileSizeLabel!,
                                            ].join(' • '),
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                    PingBadge(pingMs: src.serverPingMs),
                                    if (!kIsWeb && !src.isPortalOnly) ...[
                                      const SizedBox(width: 8),
                                      GlassCircleButton(
                                        icon: ScenixIcons.download,
                                        tooltip: 'Download for Offline',
                                        size: 36,
                                        onTap: () => _enqueueDownload(src),
                                      ),
                                    ],
                                    const SizedBox(width: 10),
                                    const Icon(ScenixIcons.playCircle,
                                        size: 26),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],

                        // Seasons & Episodes for Series / Anime
                        if (hasSeasons) ...[
                          const SizedBox(height: ScenixSpacing.lg),
                          Text(
                            'Seasons & Episodes',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: ScenixSpacing.md),
                          SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: List.generate(_item.seasons.length, (i) {
                                final s = _item.seasons[i];
                                return Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: GlassPillButton(
                                    label: s.title,
                                    selected: _selectedSeasonIdx == i,
                                    onTap: () =>
                                        setState(() => _selectedSeasonIdx = i),
                                  ),
                                );
                              }),
                            ),
                          ),
                          const SizedBox(height: ScenixSpacing.md),
                          ...() {
                            final activeSeason = _item.seasons[
                                    _selectedSeasonIdx.clamp(
                                      0,
                                      _item.seasons.length - 1,
                                    )];
                            final currentEpisodes = activeSeason.episodes;
                            return List.generate(currentEpisodes.length, (epIdx) {
                              final ep = currentEpisodes[epIdx];
                              final src =
                                  ep.sources.isNotEmpty ? ep.sources.first : null;
                              final watched = library.isEpisodeWatched(
                                _item,
                                activeSeason.seasonNumber,
                                ep.episodeNumber,
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: GlassContainer(
                                  borderRadius: ScenixRadius.md,
                                  onTap: () => _openPlayerForEpisode(
                                    currentEpisodes,
                                    epIdx,
                                    seasonNumber: activeSeason.seasonNumber,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: c.accentCyanSoft,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'E${ep.episodeNumber}',
                                        style: TextStyle(
                                          color: c.accentCyan,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  ep.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleSmall
                                                      ?.copyWith(
                                                        fontWeight: FontWeight.w600,
                                                      ),
                                                ),
                                              ),
                                              if (watched) ...[
                                                const SizedBox(width: 6),
                                                Icon(
                                                  ScenixIcons.checkCircle,
                                                  size: 15,
                                                  color: c.success,
                                                ),
                                              ],
                                            ],
                                          ),
                                          if (src != null)
                                            Text(
                                              [
                                                src.serverName,
                                                if (src.quality != null)
                                                  src.quality!,
                                                if (src.codec != null)
                                                  src.codec!,
                                                if (src.fileSizeLabel != null)
                                                  src.fileSizeLabel!,
                                                if (src.audioLanguages.isNotEmpty)
                                                  src.audioLanguages.join(' + '),
                                              ].join(' • '),
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .labelSmall,
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (src != null)
                                      PingBadge(
                                        pingMs: src.serverPingMs,
                                        compact: true,
                                      ),
                                    if (!kIsWeb &&
                                        src != null &&
                                        src.streamUrl.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      GlassCircleButton(
                                        icon: ScenixIcons.download,
                                        tooltip: 'Download Episode',
                                        size: 34,
                                        onTap: () => _enqueueDownload(
                                          src,
                                          seasonNumber: activeSeason.seasonNumber,
                                          episodeNumber: ep.episodeNumber,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 10),
                                      Icon(
                                        ScenixIcons.play,
                                        color: c.primary,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            });
                          }(),
                        ],
                        if (_watchmodeInsight != null &&
                            _watchmodeInsight!.sources.isNotEmpty) ...[
                          const SizedBox(height: ScenixSpacing.lg),
                          Text(
                            'Where to Stream (Watchmode)',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: ScenixSpacing.sm),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _watchmodeInsight!.sources.map((src) {
                              return GlassPillButton(
                                icon: ScenixIcons.externalLink,
                                label: '${src.name} • ${src.shortTypeLabel}',
                                accentColor: src.type.toLowerCase() == 'free'
                                    ? c.success
                                    : c.accentCyan,
                                onTap: () =>
                                    unawaited(_launchExternal(src.webUrl)),
                              );
                            }).toList(),
                          ),
                        ],
                        if (_loadingDiscoveryExtras &&
                            _watchmodeInsight == null &&
                            _similarTitles.isEmpty) ...[
                          const SizedBox(height: ScenixSpacing.lg),
                          const LinearProgressIndicator(minHeight: 2),
                        ],
                        if (_similarTitles.isNotEmpty) ...[
                          const SizedBox(height: ScenixSpacing.xl),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'More Like This',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              DubSubBadge(
                                label: _similarTitles.first.sourceLabel
                                    .toUpperCase(),
                                isCyan: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: ScenixSpacing.md),
                          SizedBox(
                            height: 268,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _similarTitles.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (context, idx) {
                                final sim = _similarTitles[idx];
                                final localMatch = catalog.findLocalBdixMatch(
                                  sim.title,
                                  kind: sim.kind,
                                  year: sim.year,
                                );
                                final hasBdix = localMatch != null;
                                final simPoster = transport.resolveImageUrl(
                                  (sim.posterUrl != null &&
                                          sim.posterUrl!.isNotEmpty)
                                      ? sim.posterUrl
                                      : localMatch?.posterUrl,
                                );
                                return SizedBox(
                                  width: 138,
                                  child: InkWell(
                                    borderRadius:
                                        BorderRadius.circular(ScenixRadius.md),
                                    onTap: () => _openSimilarTitle(sim),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          height: 184,
                                          width: 138,
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                  ScenixRadius.md,
                                                ),
                                                child: simPoster != null &&
                                                        simPoster.isNotEmpty
                                                    ? Image.network(
                                                        simPoster,
                                                        fit: BoxFit.cover,
                                                        cacheWidth: 280,
                                                        errorBuilder: (_, _, _) =>
                                                            _PosterEmptyBox(
                                                          title: sim.title,
                                                        ),
                                                      )
                                                    : _PosterEmptyBox(
                                                        title: sim.title,
                                                      ),
                                              ),
                                              Positioned(
                                                top: 6,
                                                left: 6,
                                                child: DubSubBadge(
                                                  label: sim.sourceLabel
                                                      .toUpperCase(),
                                                  isCyan: true,
                                                  onImage: true,
                                                ),
                                              ),
                                              if (hasBdix)
                                                Positioned(
                                                  bottom: 6,
                                                  right: 6,
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: c.success,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        6,
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'ON BDIX',
                                                      style: TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          sim.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelLarge
                                              ?.copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        Text(
                                          [
                                            sim.kind.label,
                                            if (sim.year != null) sim.year!,
                                            if (sim.rating != null)
                                              sim.rating!.toStringAsFixed(1),
                                          ].join(' • '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: c.textSecondary,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterEmptyBox extends StatelessWidget {
  const _PosterEmptyBox({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: ScenixRadius.lg,
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
  }
}
