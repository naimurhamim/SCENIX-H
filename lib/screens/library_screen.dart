import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/scenix_strings.dart';
import '../models/download_task.dart';
import '../models/media_item.dart';
import '../models/watch_history_entry.dart';
import '../providers/catalog_provider.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import '../utils/player_helpers.dart';
import '../widgets/glass_surface.dart';
import 'in_app_player_screen.dart';
import 'media_detail_screen.dart';

enum _LibraryTab { continueWatching, history, watchlist, downloads }

/// Personal OTT Hub managing Continue Watching, Watch History, My Watchlist,
/// and Offline Multi-Segment BDIX Downloads.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  _LibraryTab _tab = _LibraryTab.continueWatching;

  Future<void> _resumeEntry(WatchHistoryEntry entry) async {
    final item = entry.mediaItem;
    if (entry.streamUrl.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => InAppPlayerScreen(
            title: entry.episodeTitle != null && entry.episodeTitle!.isNotEmpty
                ? '${item.title} — ${entry.episodeTitle}'
                : item.title,
            sources: [
              StreamSource(
                serverId: item.remoteServerId ?? '',
                serverName: entry.serverName,
                serverPingMs: 0,
                streamUrl: entry.streamUrl,
                quality: item.quality,
              ),
            ],
            mediaItem: item,
            seasonNumber: entry.seasonNumber,
            episodeNumber: entry.episodeNumber,
          ),
        ),
      );
      return;
    }

    final servers = context.read<ServerProvider>().servers;
    final settings = context.read<SettingsProvider>().settings;
    final hydrated = await context.read<CatalogProvider>().loadItemDetail(
          item,
          servers,
          tmdbApiKey: settings.tmdbApiKey,
          omdbApiKey: settings.omdbApiKey,
        );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MediaDetailScreen(item: hydrated),
      ),
    );
  }

  Future<void> _playOfflineDownload(DownloadTask task) async {
    final dl = context.read<DownloadProvider>();
    final path = task.localFilePath;
    if (path == null || path.isEmpty || !(await dl.verifyLocalFileExists(task))) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Offline file was moved or deleted from disk.'),
        ),
      );
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InAppPlayerScreen(
          title: task.title,
          sources: [
            StreamSource(
              serverId: 'offline',
              serverName: 'Offline Storage',
              serverPingMs: 0,
              streamUrl: path,
            ),
          ],
          initialSubtitleUrl: task.subtitleUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final library = context.watch<LibraryProvider>();
    final catalog = context.watch<CatalogProvider>();
    final downloads = context.watch<DownloadProvider>();

    final cw = library.continueWatching;
    final history = library.history;
    final watchlist = catalog.watchlist;
    final dlTasks = downloads.tasks;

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
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: c.primarySoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(ScenixIcons.library, color: c.primary),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr.libraryHubTitle,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '${cw.length} In Progress • ${history.length} History • ${watchlist.length} Watchlist • ${dlTasks.length} Downloads',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (_tab == _LibraryTab.history && history.isNotEmpty)
                        GlassPillButton(
                          icon: ScenixIcons.deleteSweep,
                          label: 'Clear History',
                          onTap: () => library.clearHistory(),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        GlassPillButton(
                          icon: ScenixIcons.playCircle,
                          label: 'Continue Watching (${cw.length})',
                          selected: _tab == _LibraryTab.continueWatching,
                          onTap: () => setState(
                            () => _tab = _LibraryTab.continueWatching,
                          ),
                        ),
                        const SizedBox(width: 8),
                        GlassPillButton(
                          icon: ScenixIcons.history,
                          label: 'Watch History (${history.length})',
                          selected: _tab == _LibraryTab.history,
                          onTap: () => setState(() => _tab = _LibraryTab.history),
                        ),
                        const SizedBox(width: 8),
                        GlassPillButton(
                          icon: ScenixIcons.bookmarkActive,
                          label: 'Watchlist (${watchlist.length})',
                          selected: _tab == _LibraryTab.watchlist,
                          accentColor: c.accentCyan,
                          onTap: () =>
                              setState(() => _tab = _LibraryTab.watchlist),
                        ),
                        const SizedBox(width: 8),
                        GlassPillButton(
                          icon: ScenixIcons.downloadOffline,
                          label: 'Downloads (${dlTasks.length})',
                          selected: _tab == _LibraryTab.downloads,
                          accentColor: c.accentCyan,
                          onTap: () =>
                              setState(() => _tab = _LibraryTab.downloads),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            if (_tab == _LibraryTab.continueWatching)
              _buildHistoryList(
                entries: cw,
                emptyMessage:
                    'Titles you watch for 30+ seconds appear here for instant 1-tap resume.',
                library: library,
              )
            else if (_tab == _LibraryTab.history)
              _buildHistoryList(
                entries: history,
                emptyMessage: 'Your watch history is currently empty.',
                library: library,
              )
            else if (_tab == _LibraryTab.watchlist)
              _buildWatchlist(watchlist, catalog)
            else
              _buildDownloads(dlTasks, downloads),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryList({
    required List<WatchHistoryEntry> entries,
    required String emptyMessage,
    required LibraryProvider library,
  }) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    if (entries.isEmpty) {
      return GlassContainer(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            emptyMessage,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: c.textSecondary),
          ),
        ),
      );
    }

    return Column(
      children: entries.map((entry) {
        final img = transport.resolveImageUrl(entry.mediaItem.posterUrl);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassContainer(
            borderRadius: ScenixRadius.md,
            blur: 0,
            onTap: () => _resumeEntry(entry),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 64,
                    height: 88,
                    child: img != null && img.isNotEmpty
                        ? Image.network(
                            img,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                ColoredBox(color: c.surfaceSubtle),
                          )
                        : ColoredBox(
                            color: c.surfaceSubtle,
                            child: Icon(ScenixIcons.movies, color: c.textSecondary),
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              entry.mediaItem.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          if (entry.playedExternally) ...[
                            const SizedBox(width: 8),
                            DubSubBadge(
                              label: entry.playerName!.toUpperCase(),
                              icon: ScenixIcons.externalLink,
                              isCyan: true,
                            ),
                          ],
                          if (entry.episodeBadge.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            DubSubBadge(label: entry.episodeBadge, isCyan: true),
                          ],
                          if (entry.isCompleted) ...[
                            const SizedBox(width: 8),
                            const DubSubBadge(
                              label: 'WATCHED',
                              icon: ScenixIcons.check,
                              isCyan: true,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (entry.episodeTitle != null &&
                              entry.episodeTitle!.isNotEmpty)
                            entry.episodeTitle!,
                          if (entry.durationSeconds > 0)
                            '${formatPlayerDuration(Duration(seconds: entry.positionSeconds))} / ${formatPlayerDuration(Duration(seconds: entry.durationSeconds))}'
                          else if (entry.playedExternally)
                            'Played in ${entry.playerName}',
                          entry.serverName,
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (entry.durationSeconds > 0) ...[
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: entry.progressFraction,
                            minHeight: 4,
                            color: entry.isCompleted ? c.success : c.primary,
                            backgroundColor: c.border,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                GlassCircleButton(
                  icon: ScenixIcons.play,
                  tooltip: 'Resume Playback',
                  size: 36,
                  onTap: () => _resumeEntry(entry),
                ),
                const SizedBox(width: 6),
                GlassCircleButton(
                  icon: ScenixIcons.close,
                  tooltip: 'Remove Entry',
                  size: 34,
                  onTap: () => library.removeEntry(entry.id),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildWatchlist(List<MediaItem> items, CatalogProvider catalog) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    if (items.isEmpty) {
      return GlassContainer(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Tap "Add to Watchlist" on any Movie, Series, or Anime to save it here.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: c.textSecondary),
          ),
        ),
      );
    }

    return Column(
      children: items.map((item) {
        final img = transport.resolveImageUrl(item.posterUrl);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassContainer(
            borderRadius: ScenixRadius.md,
            blur: 0,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MediaDetailScreen(item: item),
              ),
            ),
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 56,
                    height: 80,
                    child: img != null && img.isNotEmpty
                        ? Image.network(
                            img,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                ColoredBox(color: c.surfaceSubtle),
                          )
                        : ColoredBox(
                            color: c.surfaceSubtle,
                            child: Icon(ScenixIcons.movies, color: c.textSecondary),
                          ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          item.kind.label,
                          if (item.year != null) item.year!,
                          if (item.quality != null) item.quality!,
                          if (item.genres.isNotEmpty) item.genres.take(2).join(', '),
                        ].join(' • '),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                GlassCircleButton(
                  icon: ScenixIcons.bookmarkRemove,
                  tooltip: 'Remove from Watchlist',
                  size: 36,
                  onTap: () => catalog.toggleWatchlist(item),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildDownloads(List<DownloadTask> tasks, DownloadProvider dl) {
    final c = context.scenix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dl.downloadRootPath.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassContainer(
              borderRadius: ScenixRadius.md,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(ScenixIcons.folder, color: c.accentCyan, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Download Folder: ${dl.downloadRootPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows)
                    GlassPillButton(
                      icon: ScenixIcons.externalLink,
                      label: 'Open Folder',
                      onTap: () => dl.openFolder(
                        DownloadTask(
                          id: '',
                          title: '',
                          mediaKind: MediaKind.movie,
                          streamUrl: '',
                          serverName: '',
                          relativePath: '',
                          createdAt: DateTime.now(),
                          updatedAt: DateTime.now(),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        if (tasks.isEmpty)
          GlassContainer(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'No downloads yet. Tap the Download icon on any Movie or Episode to save it for offline playback.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: c.textSecondary),
              ),
            ),
          )
        else
          ...tasks.map((task) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: GlassContainer(
                borderRadius: ScenixRadius.md,
                blur: 0,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                task.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  task.status.label,
                                  task.serverName,
                                  if (task.segmentCount > 1)
                                    '${task.segmentCount}x Fast Segments',
                                  if (task.formattedSpeed.isNotEmpty)
                                    task.formattedSpeed,
                                ].join(' • '),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        if (task.status == DownloadStatus.completed) ...[
                          FilledButton.icon(
                            onPressed: () => _playOfflineDownload(task),
                            icon: const Icon(ScenixIcons.play, size: 18),
                            label: const Text('Play Offline'),
                          ),
                          if (!kIsWeb &&
                              defaultTargetPlatform == TargetPlatform.windows) ...[
                            const SizedBox(width: 6),
                            GlassCircleButton(
                              icon: ScenixIcons.folderOpen,
                              tooltip: 'Show in Explorer',
                              size: 36,
                              onTap: () => dl.openFolder(task),
                            ),
                          ],
                        ] else if (task.canPause)
                          GlassCircleButton(
                            icon: ScenixIcons.pause,
                            tooltip: 'Pause Download',
                            size: 36,
                            onTap: () => dl.pauseTask(task.id),
                          )
                        else if (task.canResume)
                          GlassCircleButton(
                            icon: ScenixIcons.play,
                            tooltip: 'Resume Download',
                            size: 36,
                            onTap: () => dl.resumeTask(task.id),
                          ),
                        const SizedBox(width: 6),
                        GlassCircleButton(
                          icon: ScenixIcons.delete,
                          tooltip: 'Cancel / Remove',
                          size: 36,
                          onTap: () => dl.cancelAndRemove(task.id),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: task.totalBytes > 0 ||
                                task.status == DownloadStatus.completed
                            ? task.progressFraction
                            : null,
                        minHeight: 5,
                        color: task.status == DownloadStatus.completed
                            ? c.success
                            : (task.status == DownloadStatus.failed
                                ? c.danger
                                : c.accentCyan),
                        backgroundColor: c.border,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          task.relativePath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                        Text(
                          task.formattedProgress,
                          style: ScenixTheme.tabular(
                            Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: c.textPrimary),
                          ),
                        ),
                      ],
                    ),
                    if (task.errorMessage != null &&
                        task.errorMessage!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        task.errorMessage!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(color: c.danger),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
