import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/scenix_strings.dart';
import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../providers/live_tv_provider.dart';
import '../providers/server_provider.dart';
import '../services/external_player_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';
import 'in_app_player_screen.dart';

/// Glassmorphism Live TV / IPTV Hub powered by M3U/M3U8 playlists with
/// group filtering, search, favorites, local `.m3u` import, and live playback.
class LiveTvScreen extends StatefulWidget {
  const LiveTvScreen({super.key});

  @override
  State<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends State<LiveTvScreen> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _playChannel(List<TvChannel> list, int index) async {
    final tv = context.read<LiveTvProvider>();
    final ch = list[index];
    await tv.recordLastWatchedChannel(ch);

    final mirrors = tv.mirrorsFor(ch);
    final mirrorSources = mirrors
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
        .toList();

    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InAppPlayerScreen(
          title: ch.name,
          isLiveStream: true,
          extraHttpHeaders: ch.httpHeaders,
          liveChannels: list,
          currentChannelIndex: index,
          sources: mirrorSources,
        ),
      ),
    );
  }

  Future<void> _launchExternalVlc(TvChannel ch) async {
    final outcome = await context.read<ExternalPlayerService>().launch(
          streamUrl: ch.streamUrl,
          title: ch.name,
          player: PreferredPlayer.vlc,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(outcome.message)),
    );
  }

  Future<void> _importLocalM3u() async {
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['m3u', 'm3u8'],
      withData: true,
    );
    if (res == null || res.files.isEmpty || !mounted) return;
    final picked = res.files.single;
    final tv = context.read<LiveTvProvider>();
    if (picked.path != null && picked.path!.isNotEmpty) {
      await tv.addPlaylist(
        name: picked.name,
        source: picked.path!,
        isLocalFile: true,
      );
    } else if (picked.bytes != null) {
      await tv.importM3uText(
        name: picked.name,
        content: utf8.decode(picked.bytes!, allowMalformed: true),
      );
    }
  }

  Future<void> _showAddUrlDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add M3U / IPTV Playlist URL'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Playlist Name',
                hintText: 'e.g. Bangla Sports IPTV',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'M3U / M3U8 URL',
                hintText: 'https://example.com/playlist.m3u',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add & Load'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text;
    final url = urlCtrl.text;
    nameCtrl.dispose();
    urlCtrl.dispose();

    if (confirmed == true && url.trim().isNotEmpty && mounted) {
      await context.read<LiveTvProvider>().addPlaylist(
            name: name,
            source: url,
          );
    }
  }

  void _showPlaylistManager() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Consumer<LiveTvProvider>(
        builder: (context, tv, _) => GlassContainer(
          borderRadius: ScenixRadius.xl,
          blur: 18,
          elevated: true,
          padding: const EdgeInsets.all(ScenixSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 520),
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  'Manage TV Playlists',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  '100% Ad-Free Direct IPTV & BDIX Streams — Toggle categories anytime',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final pl in tv.playlists)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassContainer(
                      borderRadius: ScenixRadius.md,
                      blur: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pl.name,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  '${pl.channelCount} channels • ${pl.source}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: pl.isEnabled,
                            onChanged: (v) => tv.togglePlaylist(pl.id, v),
                          ),
                          IconButton(
                            icon: const Icon(ScenixIcons.delete),
                            onPressed: () => tv.removePlaylist(pl.id),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final s = ScenixStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= ScenixLayout.wideBreakpoint;
    final tv = context.watch<LiveTvProvider>();
    final servers = context.read<ServerProvider>().servers;
    final channels = tv.filteredChannels;
    final cols = width >= 1200 ? 4 : (width >= 820 ? 3 : (width >= 520 ? 2 : 1));

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                wide ? 90 : 12,
                wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                10,
              ),
              child: GlassContainer(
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
                          child: Icon(ScenixIcons.liveTv, color: c.primary),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.liveTvHubTitle,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                '${channels.length} channels${tv.bdixPanelChannelCount > 0 ? ' (${tv.bdixPanelChannelCount} BDIX Direct)' : ''} • Auto Failover',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: tv.setSearchQuery,
                            decoration: InputDecoration(
                              hintText: 'Search TV channels or category…',
                              prefixIcon: const Icon(ScenixIcons.search),
                              isDense: true,
                              suffixIcon: tv.searchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(ScenixIcons.clear),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        tv.setSearchQuery('');
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GlassPillButton(
                          icon: ScenixIcons.addLink,
                          label: 'Add M3U URL',
                          onTap: _showAddUrlDialog,
                        ),
                        GlassPillButton(
                          icon: ScenixIcons.uploadFile,
                          label: 'Import .m3u File',
                          accentColor: c.accentCyan,
                          onTap: _importLocalM3u,
                        ),
                        GlassPillButton(
                          icon: ScenixIcons.playlist,
                          label: 'Playlists (${tv.playlists.length})',
                          onTap: _showPlaylistManager,
                        ),
                        GlassPillButton(
                          icon: ScenixIcons.refresh,
                          label: tv.isLoading ? 'Loading…' : 'Refresh',
                          onTap: tv.isLoading
                              ? () {}
                              : () => tv.refreshChannels(
                                    forceRefresh: true,
                                    bdixServers: servers,
                                  ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: GlassPillButton(
                              icon: ScenixIcons.star,
                              label: 'Favorites (${tv.favoriteIds.length})',
                              selected: tv.favoritesOnly,
                              accentColor: c.warning,
                              onTap: tv.toggleFavoritesOnly,
                            ),
                          ),
                          for (final g in tv.groups.take(18))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: GlassPillButton(
                                label: g,
                                selected: tv.selectedGroup == g,
                                accentColor: c.accentCyan,
                                onTap: () => tv.setGroup(g),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (tv.isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),

            Expanded(
              child: channels.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: GlassContainer(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(ScenixIcons.tvOff,
                                  color: c.textSecondary, size: 42),
                              const SizedBox(height: 10),
                              Text(
                                tv.isLoading
                                    ? 'Loading live TV channels from M3U playlist…'
                                    : (tv.error ??
                                        'No channels matched your filter. Add an M3U URL or import a local .m3u file.'),
                                textAlign: TextAlign.center,
                              ),
                              if (!tv.isLoading) ...[
                                const SizedBox(height: 14),
                                FilledButton.icon(
                                  onPressed: () =>
                                      tv.refreshChannels(forceRefresh: true),
                                  icon: const Icon(ScenixIcons.refresh),
                                  label: const Text('Retry Playlist Sync'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: EdgeInsets.fromLTRB(
                        wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                        4,
                        wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                        wide ? 40 : ScenixLayout.mobileNavClearance,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 2.35,
                      ),
                      itemCount: channels.length,
                      itemBuilder: (context, idx) {
                        final ch = channels[idx];
                        final fav = tv.isFavorite(ch.id);
                        final mirrorsCount = tv.mirrorsFor(ch).length;
                        final isLastWatched = tv.lastChannelKey ==
                            TvChannel.canonicalChannelKey(ch.name);
                        return GlassContainer(
                          borderRadius: ScenixRadius.md,
                          borderColor:
                              isLastWatched ? c.accentCyan : c.glassBorder,
                          blur: 0,
                          onTap: () => _playChannel(channels, idx),
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Container(
                                width: 54,
                                height: 54,
                                decoration: BoxDecoration(
                                  color: c.surfaceSubtle,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: c.glassBorder),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: ch.logoUrl.isNotEmpty
                                    ? Image.network(
                                        ch.logoUrl,
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, _, _) =>
                                            _ChannelMonogram(name: ch.name),
                                      )
                                    : _ChannelMonogram(name: ch.name),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          margin: const EdgeInsets.only(right: 6),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: c.primary,
                                          ),
                                        ),
                                        Flexible(
                                          child: Text(
                                            ch.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Text(
                                          mirrorsCount > 1
                                              ? '${ch.group} • $mirrorsCount Mirrors'
                                              : ch.group,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(color: c.accentCyan),
                                        ),
                                        if (isLastWatched) ...[
                                          const SizedBox(width: 6),
                                          Icon(
                                            ScenixIcons.history,
                                            size: 13,
                                            color: c.accentCyan,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  ScenixIcons.star,
                                  color: fav ? c.warning : c.textSecondary,
                                  size: 20,
                                ),
                                tooltip: 'Favorite',
                                onPressed: () => tv.toggleFavorite(ch.id),
                              ),
                              IconButton(
                                icon: const Icon(
                                  ScenixIcons.externalLink,
                                  size: 18,
                                ),
                                tooltip: 'Open in VLC',
                                onPressed: () => _launchExternalVlc(ch),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChannelMonogram extends StatelessWidget {
  const _ChannelMonogram({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final letter = name.trim().isEmpty ? 'TV' : name.trim()[0].toUpperCase();
    return Center(
      child: Text(
        letter,
        style: TextStyle(
          color: c.accentCyan,
          fontWeight: FontWeight.w900,
          fontSize: 20,
        ),
      ),
    );
  }
}
