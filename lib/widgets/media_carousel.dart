import 'package:flutter/material.dart';

import '../models/media_item.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import 'glass_surface.dart';
import 'poster_card.dart';

/// Horizontal Netflix-style carousel shelf with desktop hover arrow controls.
class MediaCarousel extends StatefulWidget {
  const MediaCarousel({
    super.key,
    required this.title,
    required this.items,
    required this.onItemTap,
    this.subtitle,
    this.onSeeAll,
    this.showRanks = false,
  });

  final String title;
  final String? subtitle;
  final List<MediaItem> items;
  final ValueChanged<MediaItem> onItemTap;
  final VoidCallback? onSeeAll;
  final bool showRanks;

  @override
  State<MediaCarousel> createState() => _MediaCarouselState();
}

class _MediaCarouselState extends State<MediaCarousel> {
  final ScrollController _scroll = ScrollController();
  bool _hovered = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scrollBy(double delta) {
    if (!_scroll.hasClients) return;
    final target = (_scroll.offset + delta).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    _scroll.animateTo(
      target,
      duration: const Duration(milliseconds: 340),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();

    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final cardWidth = wide ? 164.0 : 138.0;
    final rowHeight = cardWidth * 1.48 + 54;
    final c = context.scenix;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? ScenixSpacing.xl : ScenixSpacing.lg,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                    ),
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (widget.onSeeAll != null)
                TextButton.icon(
                  onPressed: widget.onSeeAll,
                  icon: Text(
                    'Explore',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: c.accentCyan,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  label: Icon(
                    ScenixIcons.arrowForward,
                    size: 14,
                    color: c.accentCyan,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: ScenixSpacing.md),
        MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: SizedBox(
            height: rowHeight,
            child: Stack(
              children: [
                ListView.separated(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(
                    horizontal: wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                  ),
                  itemCount: widget.items.length,
                  separatorBuilder: (_, _) =>
                      SizedBox(width: widget.showRanks ? 16 : 12),
                  itemBuilder: (context, index) {
                    final item = widget.items[index];
                    return PosterCard(
                      item: item,
                      width: cardWidth,
                      rank: widget.showRanks ? index + 1 : null,
                      onTap: () => widget.onItemTap(item),
                    );
                  },
                ),
                if (wide && _hovered) ...[
                  Positioned(
                    left: 8,
                    top: (cardWidth * 1.48) / 2 - 22,
                    child: GlassCircleButton(
                      icon: ScenixIcons.chevronLeft,
                      blur: 14,
                      tooltip: 'Scroll left',
                      onTap: () => _scrollBy(-(cardWidth * 3)),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    top: (cardWidth * 1.48) / 2 - 22,
                    child: GlassCircleButton(
                      icon: ScenixIcons.chevronRight,
                      blur: 14,
                      tooltip: 'Scroll right',
                      onTap: () => _scrollBy(cardWidth * 3),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
