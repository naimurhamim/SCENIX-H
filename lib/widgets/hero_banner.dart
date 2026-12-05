import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/media_item.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import 'glass_surface.dart';

/// Full-bleed Netflix-style Hero showcase cycling featured BDIX titles.
class HeroBanner extends StatefulWidget {
  const HeroBanner({
    super.key,
    required this.items,
    required this.onPlayTap,
    required this.onDetailTap,
  });

  final List<MediaItem> items;
  final ValueChanged<MediaItem> onPlayTap;
  final ValueChanged<MediaItem> onDetailTap;

  @override
  State<HeroBanner> createState() => _HeroBannerState();
}

class _HeroBannerState extends State<HeroBanner> {
  final PageController _pageController = PageController();
  int _current = 0;
  bool _hovered = false;
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant HeroBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_current >= widget.items.length) {
      _current = 0;
    }
  }

  void _startTimer() {
    _autoTimer?.cancel();
    _autoTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted ||
          _hovered ||
          widget.items.length <= 1 ||
          !_pageController.hasClients) {
        return;
      }
      final next = (_current + 1) % widget.items.length;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final height = wide ? 460.0 : 400.0;
    final c = context.scenix;
    final transport = context.read<BdixTransport>();

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: SizedBox(
        height: height,
        child: Stack(
        children: [
          PageView.builder(
            controller: _pageController,
            itemCount: widget.items.length,
            onPageChanged: (i) => setState(() => _current = i),
            itemBuilder: (context, index) {
              final item = widget.items[index];
              final imgUrl = transport.resolveImageUrl(
                item.backdropUrl ?? item.posterUrl,
              );

              return Stack(
                fit: StackFit.expand,
                children: [
                  if (imgUrl != null && imgUrl.isNotEmpty)
                    Image.network(
                      imgUrl,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, _, _) => _HeroGradientArt(item: item),
                    )
                  else
                    _HeroGradientArt(item: item),

                  // Multi-stop cinema gradient scrim adapting cleanly to Dark & Light themes
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.35, 0.72, 1.0],
                        colors: [
                          c.bg.withValues(alpha: c.isDark ? 0.75 : 0.68),
                          c.bg.withValues(alpha: c.isDark ? 0.15 : 0.25),
                          c.bg.withValues(alpha: c.isDark ? 0.82 : 0.90),
                          c.bg,
                        ],
                      ),
                    ),
                  ),
                  if (wide)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          stops: const [0.0, 0.55, 1.0],
                          colors: [
                            c.bg.withValues(alpha: c.isDark ? 0.88 : 0.94),
                            c.bg.withValues(alpha: c.isDark ? 0.35 : 0.55),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),

                  // Hero content overlay
                  Positioned(
                    left: wide ? ScenixSpacing.xxl : ScenixSpacing.lg,
                    right: wide ? ScenixSpacing.xxl : ScenixSpacing.lg,
                    bottom: 34,
                    child: Align(
                      alignment: wide ? Alignment.bottomLeft : Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: wide
                              ? CrossAxisAlignment.start
                              : CrossAxisAlignment.center,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: wide
                                  ? WrapAlignment.start
                                  : WrapAlignment.center,
                              children: [
                                DubSubBadge(
                                  label: item.kind.label.toUpperCase(),
                                ),
                                if (item.isDubbed)
                                  const DubSubBadge(label: 'DUBBED / DUAL'),
                                if (item.hasSubtitles)
                                  const DubSubBadge(
                                    label: 'SUBTITLED',
                                    isCyan: true,
                                  ),
                                if (item.quality != null)
                                  DubSubBadge(
                                    label: item.quality!,
                                    isCyan: true,
                                  ),
                                if (item.rating != null && item.rating! > 0)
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
                                          'IMDb ${item.rating!.toStringAsFixed(1)}',
                                          style: ScenixTheme.tabular(
                                            const TextStyle(
                                              color: Colors.black,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 0.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign:
                                  wide ? TextAlign.left : TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                    height: 1.12,
                                  ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              [
                                if (item.year != null) item.year!,
                                ...item.genres.take(3),
                                if (item.serverNames.isNotEmpty)
                                  '${item.serverNames.length} BDIX Server${item.serverNames.length > 1 ? 's' : ''}',
                              ].join('  •  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign:
                                  wide ? TextAlign.left : TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(color: c.textSecondary),
                            ),
                            if (item.overview != null &&
                                item.overview!.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                item.overview!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign:
                                    wide ? TextAlign.left : TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color:
                                          c.textPrimary.withValues(alpha: 0.84),
                                    ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 12,
                              runSpacing: 10,
                              alignment: wide
                                  ? WrapAlignment.start
                                  : WrapAlignment.center,
                              children: [
                                ScenixPrimaryButton(
                                  icon: ScenixIcons.play,
                                  label: 'Play / Pick Server',
                                  onTap: () => widget.onPlayTap(item),
                                ),
                                GlassPillButton(
                                  icon: ScenixIcons.info,
                                  label: 'Details & Dub/Sub',
                                  blur: 14,
                                  onTap: () => widget.onDetailTap(item),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          // Carousel indicator dots
          if (widget.items.length > 1)
            Positioned(
              bottom: 10,
              left: 0,
              right: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(widget.items.length, (i) {
                  final active = i == _current;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: active ? 22 : 7,
                    height: 6,
                    decoration: BoxDecoration(
                      color: active
                          ? c.primary
                          : c.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(ScenixRadius.pill),
                    ),
                  );
                }),
              ),
            ),
        ],
      ),
    ),
    );
  }
}

class _HeroGradientArt extends StatelessWidget {
  const _HeroGradientArt({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.3, -0.4),
          radius: 1.1,
          colors: [
            c.orbCrimson.withValues(alpha: 0.38),
            c.orbIndigo.withValues(alpha: 0.45),
            c.bg,
          ],
        ),
      ),
    );
  }
}
