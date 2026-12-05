import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/bdix_server.dart';
import '../models/media_item.dart';
import '../providers/catalog_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';
import '../widgets/poster_card.dart';
import 'media_detail_screen.dart';

enum _CatalogSort { popular, newest, titleAz }

/// Filterable responsive OTT grid for Movies, TV Series, Anime, or a Genre.
class CatalogScreen extends StatefulWidget {
  const CatalogScreen({
    super.key,
    this.kindFilter,
    this.initialGenre,
    this.titleOverride,
  });

  final MediaKind? kindFilter;
  final String? initialGenre;
  final String? titleOverride;

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  String? _selectedGenre;
  bool _dubbedOnly = false;
  bool _subbedOnly = false;
  _CatalogSort _sort = _CatalogSort.popular;
  late final ScrollController _scrollCtrl;

  @override
  void initState() {
    super.initState();
    _selectedGenre = widget.initialGenre;
    _scrollCtrl = ScrollController()..addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollCtrl
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    if (pos.maxScrollExtent <= 0) return;
    if (pos.extentAfter < 1100) {
      unawaited(_loadMore(silent: true));
    }
  }

  Future<void> _loadMore({required bool silent}) async {
    if (!mounted) return;
    final catalog = context.read<CatalogProvider>();
    final serverProv = context.read<ServerProvider>();
    final settings = context.read<SettingsProvider>().settings;
    final hasPaginated = serverProv.servers.any(
      (s) =>
          s.isAlive &&
          s.isEnabled &&
          (s.type == BdixServerType.circleFtp ||
              s.type == BdixServerType.wordPressDooPlay),
    );
    if (!hasPaginated ||
        catalog.isLoadingMore ||
        catalog.isLoading ||
        catalog.isScopeExhausted(
          kind: widget.kindFilter,
          genre: _selectedGenre,
        )) {
      return;
    }

    final messenger = silent ? null : ScaffoldMessenger.of(context);
    final added = await catalog.loadMoreFromServers(
      serverProv.servers,
      tmdbApiKey: settings.tmdbApiKey,
      omdbApiKey: settings.omdbApiKey,
      enrichMissingPosters: settings.enrichMetadata,
      kindFilter: widget.kindFilter,
      genreHint: _selectedGenre,
    );
    if (!mounted || messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added > 0
              ? 'Loaded $added more playable titles from BDIX (Total: ${catalog.items.length}).'
              : 'No additional new titles found on the next BDIX archive page.',
        ),
      ),
    );
  }

  String _formatCount(int n) => n.toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => ',',
      );

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final catalog = context.watch<CatalogProvider>();
    final serverProv = context.watch<ServerProvider>();
    final hasPaginatedServers = serverProv.servers.any(
      (s) =>
          s.isAlive &&
          s.isEnabled &&
          (s.type == BdixServerType.circleFtp ||
              s.type == BdixServerType.wordPressDooPlay),
    );

    final baseList = widget.kindFilter == null
        ? catalog.items
        : catalog.items.where((e) => e.kind == widget.kindFilter).toList();

    final genresInScope = <String>{};
    for (final item in baseList) {
      genresInScope.addAll(item.genres);
    }
    final sortedGenres = genresInScope.toList()..sort();

    final filtered = baseList.where((item) {
      if (_dubbedOnly && !item.isDubbed) return false;
      if (_subbedOnly && !item.hasSubtitles) return false;
      if (_selectedGenre != null &&
          !item.genres.any(
            (g) => g.toLowerCase() == _selectedGenre!.toLowerCase(),
          )) {
        return false;
      }
      return true;
    }).toList();

    switch (_sort) {
      case _CatalogSort.popular:
        filtered.sort((a, b) => b.popularityScore.compareTo(a.popularityScore));
      case _CatalogSort.newest:
        filtered.sort(
          (a, b) => (b.year ?? '0').compareTo(a.year ?? '0'),
        );
      case _CatalogSort.titleAz:
        filtered.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    }

    final heading = widget.titleOverride ??
        switch (widget.kindFilter) {
          MediaKind.movie => 'Movies',
          MediaKind.series => 'TV Series',
          MediaKind.anime => 'Anime',
          null => 'Explore Catalog',
        };
    final remoteTotal = catalog.remoteTotalFor(
      kind: widget.kindFilter,
      genre: _selectedGenre,
    );
    final exhausted = catalog.isScopeExhausted(
      kind: widget.kindFilter,
      genre: _selectedGenre,
    );
    final nextPage = catalog.nextPageFor(
      kind: widget.kindFilter,
      genre: _selectedGenre,
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? ScenixSpacing.xl : ScenixSpacing.lg,
            wide ? 90 : 12,
            wide ? ScenixSpacing.xl : ScenixSpacing.lg,
            8,
          ),
          child: Row(
            children: [
              if (widget.initialGenre != null || widget.titleOverride != null) ...[
                GlassCircleButton(
                  icon: ScenixIcons.back,
                  tooltip: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    Text(
                      remoteTotal != null
                          ? '${_formatCount(filtered.length)} loaded • ${_formatCount(remoteTotal)}+ available on BDIX'
                          : '${_formatCount(filtered.length)} titles from active BDIX servers',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              DropdownButton<_CatalogSort>(
                value: _sort,
                dropdownColor: c.surface,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                    value: _CatalogSort.popular,
                    child: Text('Top Trending'),
                  ),
                  DropdownMenuItem(
                    value: _CatalogSort.newest,
                    child: Text('Newest Year'),
                  ),
                  DropdownMenuItem(
                    value: _CatalogSort.titleAz,
                    child: Text('Title A–Z'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _sort = v);
                },
              ),
            ],
          ),
        ),

        // Filter row: Dub/Sub + Genres
        if (hasPaginatedServers)
          Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? ScenixSpacing.xl : ScenixSpacing.lg,
              0,
              wide ? ScenixSpacing.xl : ScenixSpacing.lg,
              8,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                GlassPillButton(
                  icon: ScenixIcons.refresh,
                  label: catalog.isLoadingMore
                      ? 'Loading BDIX Page $nextPage…'
                      : (exhausted
                          ? 'All BDIX Pages Loaded'
                          : 'Load More from BDIX'),
                  accentColor: c.accentCyan,
                  onTap: (catalog.isLoadingMore || exhausted)
                      ? () {}
                      : () => unawaited(_loadMore(silent: false)),
                ),
              ],
            ),
          ),
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(
              horizontal: wide ? ScenixSpacing.xl : ScenixSpacing.lg,
            ),
            children: [
              GlassPillButton(
                label: 'Dubbed',
                icon: ScenixIcons.dubVoice,
                selected: _dubbedOnly,
                onTap: () => setState(() => _dubbedOnly = !_dubbedOnly),
              ),
              const SizedBox(width: 8),
              GlassPillButton(
                label: 'Subtitles',
                icon: ScenixIcons.subtitles,
                selected: _subbedOnly,
                accentColor: c.accentCyan,
                onTap: () => setState(() => _subbedOnly = !_subbedOnly),
              ),
              const SizedBox(width: 8),
              GlassPillButton(
                label: 'All Genres',
                selected: _selectedGenre == null,
                onTap: () => setState(() => _selectedGenre = null),
              ),
              for (final g in sortedGenres) ...[
                const SizedBox(width: 8),
                GlassPillButton(
                  label: g,
                  selected: _selectedGenre == g,
                  onTap: () => setState(
                    () => _selectedGenre = _selectedGenre == g ? null : g,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      baseList.isEmpty
                          ? 'No titles indexed yet. Scan your BDIX servers in the Servers tab.'
                          : 'No titles match the active Dub/Sub/Genre filters.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: c.textSecondary,
                          ),
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontalPad =
                        wide ? ScenixSpacing.xl : ScenixSpacing.lg;
                    final availW = constraints.maxWidth - horizontalPad * 2;
                    const spacing = 12.0;
                    final cols = (availW / (wide ? 172 : 136)).floor().clamp(2, 8);
                    final cardW = (availW - spacing * (cols - 1)) / cols;
                    final cardH = cardW * 1.48 + 50;

                    return CustomScrollView(
                      controller: _scrollCtrl,
                      cacheExtent: 650,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            8,
                            horizontalPad,
                            16,
                          ),
                          sliver: SliverGrid(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: spacing,
                              mainAxisExtent: cardH,
                            ),
                            delegate: SliverChildBuilderDelegate(
                              (context, idx) {
                                final item = filtered[idx];
                                return PosterCard(
                                  item: item,
                                  width: cardW,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          MediaDetailScreen(item: item),
                                    ),
                                  ),
                                );
                              },
                              childCount: filtered.length,
                            ),
                          ),
                        ),
                        if (hasPaginatedServers)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                horizontalPad,
                                8,
                                horizontalPad,
                                wide ? 40 : ScenixLayout.mobileNavClearance,
                              ),
                              child: Center(
                                child: catalog.isLoadingMore
                                    ? Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            'Loading more from BDIX…',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: c.textSecondary,
                                                ),
                                          ),
                                        ],
                                      )
                                    : exhausted
                                        ? Text(
                                            'All indexed titles in this category loaded',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: c.textSecondary,
                                                ),
                                          )
                                        : GlassPillButton(
                                            icon: ScenixIcons.refresh,
                                            label: 'Load More from BDIX',
                                            accentColor: c.accentCyan,
                                            onTap: () => unawaited(
                                              _loadMore(silent: false),
                                            ),
                                          ),
                              ),
                            ),
                          )
                        else
                          SliverToBoxAdapter(
                            child: SizedBox(
                              height:
                                  wide ? 40 : ScenixLayout.mobileNavClearance,
                            ),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );

    if (widget.initialGenre != null || widget.titleOverride != null) {
      return Scaffold(body: GlassBackdrop(child: SafeArea(child: body)));
    }
    return body;
  }
}
