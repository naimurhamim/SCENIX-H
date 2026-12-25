import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../providers/download_provider.dart';
import '../providers/library_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/in_app_player_screen.dart';
import '../services/bdix_transport.dart';
import '../services/external_player_service.dart';
import '../services/m3u_exporter.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../utils/media_filename_parser.dart';
import 'glass_surface.dart';
import 'web_video_player.dart';

/// Frosted glass modal letting the user choose a BDIX server source, subtitle
/// track, and target player (MX Player, MX Player Pro, VLC, Built-in Web, M3U).
class PlayerPickerSheet extends StatefulWidget {
  const PlayerPickerSheet({
    super.key,
    required this.title,
    required this.sources,
    this.initialSourceIndex = 0,
    this.playlistEpisodes = const [],
    this.currentEpisodeIndex = 0,
    this.mediaItem,
    this.seasonNumber,
    this.episodeNumber,
  });

  final String title;
  final List<StreamSource> sources;
  final int initialSourceIndex;
  final List<EpisodeItem> playlistEpisodes;
  final int currentEpisodeIndex;
  final MediaItem? mediaItem;
  final int? seasonNumber;
  final int? episodeNumber;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<StreamSource> sources,
    int initialSourceIndex = 0,
    List<EpisodeItem> playlistEpisodes = const [],
    int currentEpisodeIndex = 0,
    MediaItem? mediaItem,
    int? seasonNumber,
    int? episodeNumber,
  }) {
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    if (wide) {
      return showDialog<void>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        builder: (_) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: PlayerPickerSheet(
              title: title,
              sources: sources,
              initialSourceIndex: initialSourceIndex,
              playlistEpisodes: playlistEpisodes,
              currentEpisodeIndex: currentEpisodeIndex,
              mediaItem: mediaItem,
              seasonNumber: seasonNumber,
              episodeNumber: episodeNumber,
            ),
          ),
        ),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: PlayerPickerSheet(
          title: title,
          sources: sources,
          initialSourceIndex: initialSourceIndex,
          playlistEpisodes: playlistEpisodes,
          currentEpisodeIndex: currentEpisodeIndex,
          mediaItem: mediaItem,
          seasonNumber: seasonNumber,
          episodeNumber: episodeNumber,
        ),
      ),
    );
  }

  @override
  State<PlayerPickerSheet> createState() => _PlayerPickerSheetState();
}

class _PlayerPickerSheetState extends State<PlayerPickerSheet> {
  late int _selectedSourceIndex;
  int _selectedSubIndex = 0;
  final TextEditingController _customSubController = TextEditingController();
  Map<String, bool> _installedPlayers = const {};
  bool _launching = false;

  @override
  void initState() {
    super.initState();
    _selectedSourceIndex = widget.initialSourceIndex.clamp(
      0,
      widget.sources.isEmpty ? 0 : widget.sources.length - 1,
    );
    _detectAndroidPlayers();
  }

  Future<void> _detectAndroidPlayers() async {
    final svc = context.read<ExternalPlayerService>();
    final map = await svc.getInstalledAndroidPlayers();
    if (mounted) setState(() => _installedPlayers = map);
  }

  @override
  void dispose() {
    _customSubController.dispose();
    super.dispose();
  }

  StreamSource? get _activeSource =>
      widget.sources.isEmpty ? null : widget.sources[_selectedSourceIndex];

  String? get _effectiveSubtitleUrl {
    final custom = _customSubController.text.trim();
    if (custom.isNotEmpty) return custom;
    final subs = _activeSource?.subtitles ?? const [];
    if (subs.isEmpty || _selectedSubIndex < 0 || _selectedSubIndex >= subs.length) {
      return null;
    }
    return subs[_selectedSubIndex].url;
  }

  String? get _activeEpisodeTitle {
    if (widget.playlistEpisodes.isNotEmpty &&
        _episodeIndexValid) {
      return widget.playlistEpisodes[widget.currentEpisodeIndex].title;
    }
    return null;
  }

  bool get _episodeIndexValid =>
      widget.currentEpisodeIndex >= 0 &&
      widget.currentEpisodeIndex < widget.playlistEpisodes.length;

  void _recordExternalHistory(String playerLabel, StreamSource src) {
    try {
      final library = context.read<LibraryProvider>();
      final item = widget.mediaItem ??
          MediaItem(
            id: 'ext_${src.streamUrl.hashCode}',
            matchKey: MediaFilenameParser.normalizedMatchKey(widget.title),
            title: widget.title,
            kind: (widget.seasonNumber != null || widget.episodeNumber != null)
                ? MediaKind.series
                : MediaKind.movie,
            quality: src.quality,
            sources: widget.sources,
          );
      unawaited(
        library.recordExternalLaunch(
          mediaItem: item,
          streamUrl: src.streamUrl,
          serverName: src.serverName,
          playerName: playerLabel,
          episodeTitle: _activeEpisodeTitle,
          seasonNumber: widget.seasonNumber,
          episodeNumber: widget.episodeNumber,
        ),
      );
    } catch (_) {}
  }

  Future<void> _launchWithPlayer(PreferredPlayer player) async {
    final src = _activeSource;
    if (src == null || src.streamUrl.isEmpty) return;

    final transport = context.read<BdixTransport>();
    final playerService = context.read<ExternalPlayerService>();
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    if (player == PreferredPlayer.inAppMx) {
      final subUrl = _effectiveSubtitleUrl;
      nav.pop();
      await nav.push(
        MaterialPageRoute<void>(
          builder: (_) => InAppPlayerScreen(
            title: widget.title,
            sources: widget.sources,
            initialSourceIndex: _selectedSourceIndex,
            initialSubtitleUrl: subUrl,
            playlistEpisodes: widget.playlistEpisodes,
            currentEpisodeIndex: widget.currentEpisodeIndex,
            mediaItem: widget.mediaItem,
            seasonNumber: widget.seasonNumber,
            episodeNumber: widget.episodeNumber,
          ),
        ),
      );
      return;
    }

    if (player == PreferredPlayer.builtInWeb) {
      _recordExternalHistory(player.label, src);
      final proxied = transport.resolveStreamUrl(src.streamUrl);
      final subVtt = _effectiveSubtitleUrl != null
          ? transport.resolveSubtitleVttUrl(_effectiveSubtitleUrl!)
          : null;
      final rootCtx = nav.context;
      nav.pop();
      await showBuiltInVideoPlayerModal(
        rootCtx,
        title: widget.title,
        proxiedStreamUrl: proxied,
        rawStreamUrl: src.streamUrl,
        subtitles: src.subtitles,
        selectedSubtitleVttUrl: subVtt,
        onOpenExternalVlc: () async {
          final res = await playerService.launch(
            streamUrl: src.streamUrl,
            title: widget.title,
            player: PreferredPlayer.vlc,
            subtitleUrl: _effectiveSubtitleUrl,
          );
          if (res.success) {
            _recordExternalHistory(PreferredPlayer.vlc.label, src);
          }
        },
      );
      return;
    }

    setState(() => _launching = true);
    final outcome = await playerService.launch(
      streamUrl: src.streamUrl,
      title: widget.title,
      player: player,
      subtitleUrl: _effectiveSubtitleUrl,
    );
    if (outcome.success) {
      _recordExternalHistory(player.label, src);
    }
    if (!mounted) return;
    setState(() => _launching = false);
    messenger.showSnackBar(SnackBar(content: Text(outcome.message)));
    if (outcome.success) {
      nav.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    final preferred = context.watch<SettingsProvider>().settings.preferredPlayer;
    final health = context.watch<ServerProvider>().proxyHealth;
    final isWindowsDesktop =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final src = _activeSource;
    final subs = src?.subtitles ?? const [];

    return GlassContainer(
      borderRadius: ScenixRadius.xl,
      blur: 18,
      elevated: true,
      padding: const EdgeInsets.all(ScenixSpacing.lg),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select BDIX Server & Player',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                GlassCircleButton(
                  icon: ScenixIcons.close,
                  tooltip: 'Close',
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: ScenixSpacing.lg),

            // 1. Server selector
            Text(
              '1. Available Working BDIX Servers (${widget.sources.length})',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: c.accentCyan,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: ScenixSpacing.sm),
            if (widget.sources.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No direct stream link resolved for this item yet.'),
              )
            else
              ...List.generate(widget.sources.length, (i) {
                final s = widget.sources[i];
                final selected = i == _selectedSourceIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassContainer(
                    borderRadius: ScenixRadius.md,
                    borderColor: selected ? c.primary : c.glassBorder,
                    fillColor: selected ? c.primarySoft : c.surfaceSubtle,
                    onTap: () => setState(() {
                      _selectedSourceIndex = i;
                      _selectedSubIndex = 0;
                    }),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          selected
                              ? ScenixIcons.radioChecked
                              : ScenixIcons.radioOff,
                          color: selected ? c.primary : c.textSecondary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.serverName,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (s.quality != null) s.quality!,
                                  if (s.codec != null) s.codec!,
                                  if (s.releasePrint != null) s.releasePrint!,
                                  if (s.audioLanguages.isNotEmpty)
                                    s.audioLanguages.join(' + '),
                                  if (s.fileSizeLabel != null) s.fileSizeLabel!,
                                  if (s.subtitles.isNotEmpty)
                                    '${s.subtitles.length} SRT Sub',
                                  if (s.isPortalOnly) 'Web Portal Link',
                                ].join(' • '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        PingBadge(pingMs: s.serverPingMs, compact: true),
                      ],
                    ),
                  ),
                );
              }),

            const SizedBox(height: ScenixSpacing.md),

            // 2. Subtitle track selection
            Text(
              '2. Subtitle Track (Optional)',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: c.accentCyan,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: ScenixSpacing.sm),
            if (subs.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...List.generate(subs.length, (i) {
                    return GlassPillButton(
                      label: subs[i].label,
                      icon: ScenixIcons.subtitles,
                      selected: _selectedSubIndex == i,
                      accentColor: c.accentCyan,
                      onTap: () => setState(() => _selectedSubIndex = i),
                    );
                  }),
                  GlassPillButton(
                    label: 'None',
                    selected: _selectedSubIndex == -1,
                    onTap: () => setState(() => _selectedSubIndex = -1),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _customSubController,
              decoration: const InputDecoration(
                hintText: 'Or paste external .srt / .vtt subtitle URL…',
                prefixIcon: Icon(ScenixIcons.subtitles),
                isDense: true,
              ),
            ),

            const SizedBox(height: ScenixSpacing.lg),

            // 3. Player selector
            Text(
              '3. Play Now With',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: c.accentCyan,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: ScenixSpacing.sm),

            if (_launching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (!kIsWeb)
                    FilledButton.icon(
                      onPressed: src == null ||
                              src.streamUrl.isEmpty ||
                              src.isPortalOnly
                          ? null
                          : () => _launchWithPlayer(PreferredPlayer.inAppMx),
                      icon: const Icon(ScenixIcons.playCircle),
                      label: const Text('Play in SCENIX Player (MX Style)'),
                    ),
                  if (kIsWeb)
                    FilledButton.icon(
                      onPressed: src == null || src.isPortalOnly
                          ? null
                          : () => _launchWithPlayer(PreferredPlayer.builtInWeb),
                      icon: const Icon(ScenixIcons.playCircle),
                      label: const Text('Built-in Browser Player'),
                    ),
                  if (isWindowsDesktop) ...[
                    _playerActionButton(
                      player: PreferredPlayer.vlc,
                      icon: ScenixIcons.vlc,
                      highlight: preferred == PreferredPlayer.vlc ||
                          preferred == PreferredPlayer.askEveryTime,
                      installed: health.hasVlc,
                    ),
                    _playerActionButton(
                      player: PreferredPlayer.mpv,
                      icon: ScenixIcons.mpv,
                      highlight: preferred == PreferredPlayer.mpv,
                      installed: health.hasMpv,
                    ),
                    _playerActionButton(
                      player: PreferredPlayer.potPlayer,
                      icon: ScenixIcons.potPlayer,
                      highlight: preferred == PreferredPlayer.potPlayer,
                      installed: health.hasPotPlayer,
                    ),
                  ] else ...[
                    _playerActionButton(
                      player: PreferredPlayer.mxFree,
                      icon: ScenixIcons.play,
                      highlight: preferred == PreferredPlayer.mxFree,
                      installed: _installedPlayers['mx_free'] == true,
                    ),
                    _playerActionButton(
                      player: PreferredPlayer.mxPro,
                      icon: ScenixIcons.hd,
                      highlight: preferred == PreferredPlayer.mxPro,
                      installed: _installedPlayers['mx_pro'] == true,
                    ),
                    _playerActionButton(
                      player: PreferredPlayer.vlc,
                      icon: ScenixIcons.vlc,
                      highlight: preferred == PreferredPlayer.vlc || kIsWeb,
                      installed: _installedPlayers['vlc'] == true,
                    ),
                    _playerActionButton(
                      player: PreferredPlayer.mpv,
                      icon: ScenixIcons.mpv,
                      highlight: preferred == PreferredPlayer.mpv,
                      installed: _installedPlayers['mpv'] == true,
                    ),
                    if (!kIsWeb)
                      _playerActionButton(
                        player: PreferredPlayer.askEveryTime,
                        icon: ScenixIcons.externalLink,
                        highlight: preferred == PreferredPlayer.askEveryTime,
                        installed: true,
                      ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (!kIsWeb &&
                      src != null &&
                      src.streamUrl.isNotEmpty &&
                      !src.isPortalOnly)
                    GlassPillButton(
                      icon: ScenixIcons.download,
                      label: 'Download (Fast BDIX)',
                      accentColor: c.accentCyan,
                      onTap: () async {
                        final dl = context.read<DownloadProvider>();
                        await dl.enqueueDownload(
                          title: widget.mediaItem?.title ?? widget.title,
                          streamUrl: src.streamUrl,
                          serverName: src.serverName,
                          mediaKind: widget.mediaItem?.kind ?? MediaKind.movie,
                          subtitleUrl: _effectiveSubtitleUrl,
                          posterUrl: widget.mediaItem?.posterUrl,
                          seasonNumber: widget.seasonNumber,
                          episodeNumber: widget.episodeNumber,
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Queued download from ${src.serverName} — view progress in Library → Downloads.',
                            ),
                          ),
                        );
                      },
                    ),
                  if ((kIsWeb || isWindowsDesktop) &&
                      src != null &&
                      src.streamUrl.isNotEmpty)
                    GlassPillButton(
                      icon: ScenixIcons.playlist,
                      label: isWindowsDesktop
                          ? 'Open .m3u Playlist'
                          : 'Download .m3u for VLC/MX',
                      onTap: () async {
                        final ok = await exportM3uPlaylist(
                          filename: widget.title,
                          title: widget.title,
                          streamUrl: src.streamUrl,
                          subtitleUrl: _effectiveSubtitleUrl,
                        );
                        if (ok) {
                          _recordExternalHistory('M3U Playlist', src);
                        }
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? (isWindowsDesktop
                                      ? 'Opened .m3u playlist!'
                                      : 'Downloaded .m3u playlist!')
                                  : 'Could not export .m3u playlist.',
                            ),
                          ),
                        );
                      },
                    ),
                  if (src != null && src.streamUrl.isNotEmpty)
                    GlassPillButton(
                      icon: ScenixIcons.copy,
                      label: 'Copy BDIX Stream Link',
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: src.streamUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Direct BDIX stream URL copied!'),
                          ),
                        );
                      },
                    ),
                  if (kIsWeb && src != null && src.streamUrl.isNotEmpty)
                    GlassPillButton(
                      icon: ScenixIcons.link,
                      label: 'Copy Proxy Stream URL',
                      onTap: () {
                        final p = transport.resolveStreamUrl(src.streamUrl);
                        Clipboard.setData(ClipboardData(text: p));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Local proxy stream URL copied!'),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _playerActionButton({
    required PreferredPlayer player,
    required IconData icon,
    required bool highlight,
    required bool installed,
  }) {
    final c = context.scenix;
    return GlassContainer(
      borderRadius: ScenixRadius.pill,
      fillColor: highlight ? c.primary : c.surfaceSubtle,
      borderColor: highlight ? c.primary : c.glassBorder,
      onTap: _activeSource == null || _activeSource!.streamUrl.isEmpty
          ? null
          : () => _launchWithPlayer(player),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 17,
            color: highlight ? Colors.white : c.textPrimary,
          ),
          const SizedBox(width: 6),
          Text(
            player.label,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: highlight ? Colors.white : c.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
          if (installed) ...[
            const SizedBox(width: 5),
            Icon(
              ScenixIcons.checkCircle,
              size: 14,
              color: highlight ? Colors.white : c.success,
            ),
          ],
        ],
      ),
    );
  }
}
