import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../providers/catalog_provider.dart';
import '../providers/settings_provider.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';

/// Netflix-style 2:3 vertical poster card with hover elevation, Dub/Sub/Quality
/// pills, multi-server badge, and optional Top-10 rank numeral.
class PosterCard extends StatefulWidget {
  const PosterCard({
    super.key,
    required this.item,
    required this.onTap,
    this.width = 152,
    this.rank,
  });

  final MediaItem item;
  final VoidCallback onTap;
  final double width;
  final int? rank;

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _maybeQueueLazyEnrich();
  }

  @override
  void didUpdateWidget(covariant PosterCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      _maybeQueueLazyEnrich();
    }
  }

  void _maybeQueueLazyEnrich() {
    if (widget.item.posterUrl != null && widget.item.posterUrl!.isNotEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final settings = context.read<SettingsProvider>().settings;
        context.read<CatalogProvider>().requestLazyEnrich(
              widget.item,
              tmdbApiKey: settings.tmdbApiKey,
              omdbApiKey: settings.omdbApiKey,
              enabled: settings.enrichMetadata,
            );
      } catch (_) {}
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    final resolvedPoster = transport.resolveImageUrl(widget.item.posterUrl);
    final cardHeight = widget.width * 1.48;
    final serverCount = widget.item.serverNames.length;
    var hasCatalog = false;
    var inWatchlist = false;
    try {
      inWatchlist = context.select<CatalogProvider, bool>((p) {
        hasCatalog = true;
        return p.isInWatchlist(widget.item.id);
      });
    } catch (_) {}

    final card = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hovered ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: widget.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: widget.width,
                  height: cardHeight,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(ScenixRadius.md),
                    border: Border.all(
                      color: _hovered
                          ? c.primary.withValues(alpha: 0.85)
                          : c.glassBorder,
                      width: _hovered ? 1.5 : 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: _hovered
                            ? c.orbCrimson
                                .withValues(alpha: c.isDark ? 0.28 : 0.20)
                            : c.glassShadow,
                        blurRadius: _hovered ? 20 : 10,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (resolvedPoster != null && resolvedPoster.isNotEmpty)
                        Image.network(
                          resolvedPoster,
                          fit: BoxFit.cover,
                          cacheWidth: 340,
                          errorBuilder: (_, _, _) =>
                              _FallbackPoster(item: widget.item),
                          loadingBuilder: (ctx, child, progress) {
                            if (progress == null) return child;
                            return _FallbackPoster(
                              item: widget.item,
                              shimmer: true,
                            );
                          },
                        )
                      else
                        _FallbackPoster(item: widget.item),

                      // Bottom dark readability gradient
                      const Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: [0.45, 1.0],
                              colors: [
                                Colors.transparent,
                                Color(0xCC06070B),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Top-left Quality / Kind badge
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Wrap(
                          spacing: 4,
                          children: [
                            if (widget.item.quality != null &&
                                widget.item.quality!.isNotEmpty)
                              _MicroTag(
                                text: _compactQuality(widget.item.quality!),
                                bg: const Color(0xCC0B0E17),
                                border: c.glassBorder,
                              ),
                            if (widget.item.kind == MediaKind.anime)
                              _MicroTag(
                                text: 'ANIME',
                                bg: c.accentCyan.withValues(alpha: 0.88),
                                fg: Colors.white,
                              )
                            else if (widget.item.kind == MediaKind.series)
                              _MicroTag(
                                text: 'SERIES',
                                bg: c.primary.withValues(alpha: 0.88),
                                fg: Colors.white,
                              ),
                          ],
                        ),
                      ),

                      // Top-right Server count badge & hover Watchlist button
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (serverCount > 0)
                              _MicroTag(
                                text: serverCount > 1
                                    ? '$serverCount SRV'
                                    : 'BDIX',
                                bg: const Color(0xCC0B0E17),
                                border: c.success.withValues(alpha: 0.55),
                                fg: c.success,
                              ),
                            if (_hovered && hasCatalog) ...[
                              const SizedBox(width: 4),
                              GestureDetector(
                                onTap: () {
                                  try {
                                    context
                                        .read<CatalogProvider>()
                                        .toggleWatchlist(widget.item);
                                  } catch (_) {}
                                },
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: const Color(0xDD0B0E17),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: inWatchlist
                                          ? c.primary
                                          : c.glassBorder,
                                    ),
                                  ),
                                  child: Icon(
                                    inWatchlist
                                        ? ScenixIcons.bookmarkActive
                                        : ScenixIcons.bookmark,
                                    size: 14,
                                    color:
                                        inWatchlist ? c.primary : Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (_hovered)
                        Center(
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.primary.withValues(alpha: 0.9),
                            ),
                            child: const Icon(
                              ScenixIcons.play,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),

                      // Bottom-left Dub / Sub / IMDb pills
                      Positioned(
                        bottom: 8,
                        left: 8,
                        right: 8,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (widget.item.rating != null &&
                                widget.item.rating! > 0)
                              _MicroTag(
                                icon: ScenixIcons.star,
                                text: widget.item.rating!.toStringAsFixed(1),
                                bg: const Color(0xFFF5C518),
                                fg: Colors.black,
                              ),
                            if (widget.item.isDubbed)
                              _MicroTag(
                                text: 'DUB',
                                bg: c.primary.withValues(alpha: 0.9),
                                fg: Colors.white,
                              ),
                            if (widget.item.hasSubtitles)
                              _MicroTag(
                                text: 'SUB',
                                bg: c.accentCyan.withValues(alpha: 0.32),
                                border: c.accentCyan.withValues(alpha: 0.78),
                                fg: Colors.white,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  widget.item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  [
                    if (widget.item.year != null) widget.item.year!,
                    if (widget.item.genres.isNotEmpty) widget.item.genres.first,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.rank == null) return card;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 34, right: 2),
          child: Text(
            '${widget.rank}',
            style: ScenixTheme.displayStyle(
              fontSize: 80,
              height: 0.84,
              fontWeight: FontWeight.w900,
              letterSpacing: -2.0,
              color: c.bg,
              shadows: [
                Shadow(color: c.primary, offset: const Offset(-1.5, -1.5)),
                Shadow(color: c.primary, offset: const Offset(1.5, 1.5)),
                Shadow(color: c.orbCrimson.withValues(alpha: 0.45), blurRadius: 12),
              ],
            ),
          ),
        ),
        card,
      ],
    );
  }

  String _compactQuality(String raw) {
    final upper = raw.toUpperCase();
    if (upper.contains('4K') || upper.contains('2160')) return '4K';
    if (upper.contains('1080')) return '1080p';
    if (upper.contains('720')) return '720p';
    if (upper.contains('480')) return '480p';
    return raw.length > 8 ? raw.substring(0, 8) : raw;
  }
}

class _MicroTag extends StatelessWidget {
  const _MicroTag({
    required this.text,
    required this.bg,
    this.border,
    this.fg = Colors.white,
    this.icon,
  });

  final String text;
  final Color bg;
  final Color? border;
  final Color fg;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(5),
        border: border != null ? Border.all(color: border!, width: 0.9) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10.5, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            text,
            style: ScenixTheme.tabular(
              TextStyle(
                color: fg,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.65,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FallbackPoster extends StatelessWidget {
  const _FallbackPoster({required this.item, this.shimmer = false});

  final MediaItem item;
  final bool shimmer;

  @override
  Widget build(BuildContext context) {
    final hash = item.title.hashCode.abs();
    final hueA = (hash % 360).toDouble();
    final hueB = ((hash + 55) % 360).toDouble();
    final colA = HSLColor.fromAHSL(1, hueA, 0.55, 0.16).toColor();
    final colB = HSLColor.fromAHSL(1, hueB, 0.65, 0.10).toColor();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colA, colB, const Color(0xFF07090F)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              shimmer
                  ? ScenixIcons.movies
                  : (item.kind == MediaKind.anime
                      ? ScenixIcons.anime
                      : ScenixIcons.series),
              size: 34,
              color: Colors.white.withValues(alpha: 0.55),
            ),
            const SizedBox(height: 10),
            Text(
              item.title,
              maxLines: 3,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
