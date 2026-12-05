import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../providers/catalog_provider.dart';
import '../providers/live_tv_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../services/bdix_transport.dart';
import '../services/discovery_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../utils/media_filename_parser.dart';
import '../widgets/glass_surface.dart';
import '../widgets/poster_card.dart';
import 'in_app_player_screen.dart';
import 'media_detail_screen.dart';

/// Unified multi-server search across all active BDIX servers.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  Timer? _suggestDebounce;
  List<SearchSuggestion> _remoteSuggestions = const [];
  bool _showSuggestions = false;
  int _suggestSeq = 0;
  bool _dubbedOnly = false;
  bool _subbedOnly = false;

  @override
  void initState() {
    super.initState();
    final last = context.read<CatalogProvider>().lastSearchQuery;
    if (last.isNotEmpty) {
      _controller.text = last;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _suggestDebounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    final trimmed = value.trim();
    final seq = ++_suggestSeq;
    _suggestDebounce?.cancel();
    _debounce?.cancel();

    setState(() {
      _showSuggestions = trimmed.length >= 2;
      if (trimmed.length < 2) {
        _remoteSuggestions = const [];
      }
    });

    if (trimmed.length >= 2) {
      _suggestDebounce = Timer(const Duration(milliseconds: 200), () async {
        if (!mounted) return;
        final tmdbKey = context.read<SettingsProvider>().settings.tmdbApiKey;
        if (tmdbKey.trim().isEmpty) return;
        final res = await context
            .read<CatalogProvider>()
            .discovery
            .fetchTmdbSuggestions(trimmed, tmdbApiKey: tmdbKey);
        if (!mounted || seq != _suggestSeq) return;
        setState(() {
          _remoteSuggestions = res;
        });
      });
    }

    _debounce = Timer(const Duration(milliseconds: 380), () {
      if (!mounted) return;
      final servers = context.read<ServerProvider>().servers;
      context.read<CatalogProvider>().search(value, servers);
    });
  }

  void _runImmediateSearch(String query) {
    _suggestDebounce?.cancel();
    _debounce?.cancel();
    _suggestSeq++;
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    setState(() {
      _showSuggestions = false;
      if (query.trim().isEmpty) {
        _remoteSuggestions = const [];
      }
    });
    final servers = context.read<ServerProvider>().servers;
    context.read<CatalogProvider>().search(query, servers);
  }

  void _openSuggestion(SearchSuggestion s) {
    _suggestDebounce?.cancel();
    _suggestSeq++;
    _controller.text = s.title;
    _controller.selection = TextSelection.collapsed(offset: s.title.length);
    setState(() => _showSuggestions = false);

    final slug = s.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final target = s.localItem ??
        MediaItem(
          id: 'suggest_$slug',
          matchKey: MediaFilenameParser.normalizedMatchKey(s.title, s.year),
          title: s.title,
          kind: s.kind,
          year: s.year,
          posterUrl: s.posterUrl,
          backdropUrl: s.posterUrl,
          overview: s.overview,
          rating: s.rating,
          detailLoaded: false,
        );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaDetailScreen(item: target),
      ),
    );
  }

  List<SearchSuggestion> _buildMergedSuggestions(
    CatalogProvider catalog,
    String rawQuery,
  ) {
    final q = rawQuery.trim().toLowerCase();
    if (q.length < 2) return const [];

    final localMatches = catalog.items
        .where((item) => item.title.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) {
        final aStarts = a.title.toLowerCase().startsWith(q) ? 1 : 0;
        final bStarts = b.title.toLowerCase().startsWith(q) ? 1 : 0;
        if (aStarts != bStarts) return bStarts.compareTo(aStarts);
        return b.popularityScore.compareTo(a.popularityScore);
      });

    final out = <SearchSuggestion>[];
    final seen = <String>{};

    void addSuggestion(SearchSuggestion s) {
      if (out.length >= 7) return;
      final fuzzy = MediaFilenameParser.fuzzyBaseTitleKey(s.title);
      if (fuzzy.isEmpty) return;
      final key = '${s.kind.name}:$fuzzy';
      if (!seen.add(key)) return;
      out.add(s);
    }

    for (final item in localMatches.take(5)) {
      addSuggestion(
        SearchSuggestion(
          title: item.title,
          kind: item.kind,
          year: item.year,
          posterUrl: item.posterUrl,
          rating: item.rating,
          overview: item.overview,
          localItem: item,
        ),
      );
    }

    for (final remote in _remoteSuggestions) {
      if (out.length >= 7) break;
      final local = catalog.findLocalBdixMatch(
        remote.title,
        kind: remote.kind,
        year: remote.year,
      );
      if (local != null) {
        addSuggestion(
          SearchSuggestion(
            title: local.title,
            kind: local.kind,
            year: local.year ?? remote.year,
            posterUrl: local.posterUrl ?? remote.posterUrl,
            rating: remote.rating ?? local.rating,
            overview: local.overview ?? remote.overview,
            localItem: local,
          ),
        );
      } else {
        addSuggestion(remote);
      }
    }

    return out;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final catalog = context.watch<CatalogProvider>();
    final liveTv = context.watch<LiveTvProvider>();
    final transport = context.read<BdixTransport>();
    final queryLower = _controller.text.trim().toLowerCase();
    final suggestions = _showSuggestions
        ? _buildMergedSuggestions(catalog, _controller.text)
        : const <SearchSuggestion>[];

    final matchingChannels = queryLower.isEmpty
        ? const <TvChannel>[]
        : liveTv.channels
            .where(
              (ch) =>
                  ch.name.toLowerCase().contains(queryLower) ||
                  ch.group.toLowerCase().contains(queryLower),
            )
            .take(12)
            .toList();

    final results = catalog.searchResults.where((item) {
      if (_dubbedOnly && !item.isDubbed) return false;
      if (_subbedOnly && !item.hasSubtitles) return false;
      return true;
    }).toList();

    return Scaffold(
      body: GlassBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Row(
                      children: [
                        GlassCircleButton(
                          icon: ScenixIcons.back,
                          tooltip: 'Back',
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            autofocus: true,
                            onChanged: _onQueryChanged,
                            onSubmitted: _runImmediateSearch,
                            decoration: InputDecoration(
                              hintText:
                                  'Search movies, series, anime & Live TV across BDIX…',
                              prefixIcon: const Icon(ScenixIcons.search),
                              suffixIcon: _controller.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(ScenixIcons.clear),
                                      onPressed: () {
                                        _controller.clear();
                                        _runImmediateSearch('');
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  if (suggestions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: GlassContainer(
                        borderRadius: ScenixRadius.md,
                        elevated: true,
                        blur: 0,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 272),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: suggestions.length,
                            separatorBuilder: (_, _) => Divider(
                              height: 1,
                              color: c.glassBorder,
                            ),
                            itemBuilder: (context, idx) {
                              final s = suggestions[idx];
                              final poster =
                                  transport.resolveImageUrl(s.posterUrl);
                              final fallbackIcon = switch (s.kind) {
                                MediaKind.movie => ScenixIcons.movies,
                                MediaKind.series => ScenixIcons.series,
                                MediaKind.anime => ScenixIcons.anime,
                              };
                              return InkWell(
                                onTap: () => _openSuggestion(s),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: SizedBox(
                                          width: 34,
                                          height: 48,
                                          child: poster != null &&
                                                  poster.isNotEmpty
                                              ? Image.network(
                                                  poster,
                                                  fit: BoxFit.cover,
                                                  cacheWidth: 96,
                                                  errorBuilder: (_, _, _) =>
                                                      ColoredBox(
                                                    color: c.surfaceSubtle,
                                                    child: Icon(
                                                      fallbackIcon,
                                                      size: 16,
                                                      color: c.textSecondary,
                                                    ),
                                                  ),
                                                )
                                              : ColoredBox(
                                                  color: c.surfaceSubtle,
                                                  child: Icon(
                                                    fallbackIcon,
                                                    size: 16,
                                                    color: c.textSecondary,
                                                  ),
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              s.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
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
                                                s.kind.label,
                                                if (s.year != null &&
                                                    s.year!.isNotEmpty)
                                                  s.year!,
                                                if (s.rating != null &&
                                                    s.rating! > 0)
                                                  s.rating!.toStringAsFixed(1),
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
                                      if (s.isOnBdix) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.success
                                                .withValues(alpha: 0.18),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: c.success
                                                  .withValues(alpha: 0.55),
                                            ),
                                          ),
                                          child: Text(
                                            'ON BDIX',
                                            style: TextStyle(
                                              color: c.success,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ],
                                      IconButton(
                                        icon: Icon(
                                          ScenixIcons.search,
                                          size: 18,
                                          color: c.textSecondary,
                                        ),
                                        tooltip: 'Search on BDIX',
                                        onPressed: () =>
                                            _runImmediateSearch(s.title),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GlassPillButton(
                          label: 'Dubbed Only',
                          icon: ScenixIcons.dubVoice,
                          selected: _dubbedOnly,
                          onTap: () => setState(() => _dubbedOnly = !_dubbedOnly),
                        ),
                        GlassPillButton(
                          label: 'With Subtitles',
                          icon: ScenixIcons.subtitles,
                          selected: _subbedOnly,
                          accentColor: c.accentCyan,
                          onTap: () => setState(() => _subbedOnly = !_subbedOnly),
                        ),
                      ],
                    ),
                  ),

                  if (_controller.text.trim().isEmpty &&
                      catalog.recentSearches.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Recent Searches',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: catalog.recentSearches
                                .map(
                                  (q) => GlassPillButton(
                                    icon: ScenixIcons.history,
                                    label: q,
                                    onTap: () => _runImmediateSearch(q),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ),
                    ),

                  if (catalog.isSearching)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),

                  if (matchingChannels.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Text(
                        'Live TV Channels (${matchingChannels.length})',
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    SizedBox(
                      height: 64,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: matchingChannels.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (context, i) {
                          final ch = matchingChannels[i];
                          return GlassContainer(
                            borderRadius: ScenixRadius.md,
                            blur: 0,
                            onTap: () {
                              liveTv.recordLastWatchedChannel(ch);
                              final mirrors = liveTv.mirrorsFor(ch);
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => InAppPlayerScreen(
                                    title: ch.name,
                                    isLiveStream: true,
                                    extraHttpHeaders: ch.httpHeaders,
                                    liveChannels: matchingChannels,
                                    currentChannelIndex: i,
                                    sources: mirrors
                                        .map(
                                          (m) => StreamSource(
                                            serverId: m.panelApiUrl ?? m.playlistId,
                                            serverName: m.isBdixPanel
                                                ? 'BDIX Live Panel • ${m.group}'
                                                : 'Live TV • ${m.group}',
                                            serverPingMs: m.isBdixPanel ? 10 : 50,
                                            streamUrl: m.streamUrl,
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ),
                              );
                            },
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: c.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ch.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      ch.group,
                                      style: TextStyle(
                                        color: c.accentCyan,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],

                  Expanded(
                    child: _controller.text.trim().isEmpty
                        ? Center(
                            child: Text(
                              'Type a movie, series, anime, or Live TV channel name to search across SCENIX-H.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: c.textSecondary),
                            ),
                          )
                        : results.isEmpty &&
                                matchingChannels.isEmpty &&
                                !catalog.isSearching
                            ? const Center(
                                child: Text('No matching titles found on active servers.'),
                              )
                            : LayoutBuilder(
                                builder: (context, constraints) {
                                  const pad = 16.0;
                                  final availW = constraints.maxWidth - pad * 2;
                                  const spacing = 12.0;
                                  final cols = (availW / (wide ? 172 : 138))
                                      .floor()
                                      .clamp(2, 7);
                                  final cardW =
                                      (availW - spacing * (cols - 1)) / cols;
                                  final cardH = cardW * 1.48 + 50;

                                  return GridView.builder(
                                    padding: const EdgeInsets.all(pad),
                                    gridDelegate:
                                        SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: cols,
                                      mainAxisSpacing: 16,
                                      crossAxisSpacing: spacing,
                                      mainAxisExtent: cardH,
                                    ),
                                    itemCount: results.length,
                                    itemBuilder: (context, idx) {
                                      final item = results[idx];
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
                                  );
                                },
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
