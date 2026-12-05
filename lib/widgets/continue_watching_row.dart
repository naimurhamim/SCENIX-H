import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/watch_history_entry.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';

/// Netflix-style landscape Continue Watching row with progress bars & 1-tap resume.
class ContinueWatchingRow extends StatelessWidget {
  const ContinueWatchingRow({
    super.key,
    required this.entries,
    required this.onResumeTap,
    required this.onRemoveTap,
    this.onSeeAllTap,
  });

  final List<WatchHistoryEntry> entries;
  final ValueChanged<WatchHistoryEntry> onResumeTap;
  final ValueChanged<WatchHistoryEntry> onRemoveTap;
  final VoidCallback? onSeeAllTap;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final c = context.scenix;
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final sidePad = wide ? ScenixSpacing.xl : ScenixSpacing.lg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: sidePad),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Continue Watching',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    Text(
                      'Pick up right where you left off',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (onSeeAllTap != null)
                TextButton.icon(
                  onPressed: onSeeAllTap,
                  icon: Text(
                    'Library',
                    style: TextStyle(
                      color: c.accentCyan,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  label: Icon(
                    ScenixIcons.chevronRight,
                    color: c.accentCyan,
                    size: 18,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: sidePad),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return _ContinueCard(
                entry: entry,
                onTap: () => onResumeTap(entry),
                onRemove: () => onRemoveTap(entry),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.entry,
    required this.onTap,
    required this.onRemove,
  });

  final WatchHistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    final imgUrl = transport.resolveImageUrl(
      entry.mediaItem.backdropUrl ?? entry.mediaItem.posterUrl,
    );

    return SizedBox(
      width: 248,
      child: GlassContainer(
        borderRadius: ScenixRadius.md,
        blur: 0, // zero blur on scrollable list cards for smooth 60fps scrolling
        onTap: onTap,
        padding: EdgeInsets.zero,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (imgUrl != null && imgUrl.isNotEmpty)
                  Image.network(
                    imgUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _PlaceholderArt(
                      title: entry.mediaItem.title,
                    ),
                  )
                else
                  _PlaceholderArt(title: entry.mediaItem.title),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x44000000), Color(0xCC070910)],
                    ),
                  ),
                ),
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
                      size: 22,
                    ),
                  ),
                ),
                if (entry.episodeBadge.isNotEmpty)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        entry.episodeBadge,
                        style: TextStyle(
                          color: c.accentCyan,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: InkWell(
                    onTap: onRemove,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        ScenixIcons.close,
                        size: 14,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    value: entry.progressFraction,
                    minHeight: 3.5,
                    color: c.primary,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.mediaItem.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (entry.episodeTitle != null &&
                        entry.episodeTitle!.isNotEmpty)
                      entry.episodeTitle!,
                    if (entry.remainingLabel.isNotEmpty) entry.remainingLabel,
                    entry.serverName,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class _PlaceholderArt extends StatelessWidget {
  const _PlaceholderArt({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            c.orbCrimson.withValues(alpha: 0.35),
            c.orbIndigo.withValues(alpha: 0.45),
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            title,
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Colors.white70,
            ),
          ),
        ),
      ),
    );
  }
}
