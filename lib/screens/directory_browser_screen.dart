import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/bdix_server.dart';
import '../models/directory_entry.dart';
import '../models/media_item.dart';
import '../services/adapters/open_directory_adapter.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../utils/media_filename_parser.dart';
import '../utils/subtitle_converter.dart';
import '../widgets/glass_surface.dart';
import '../widgets/player_picker_sheet.dart';

/// Live folder-by-folder explorer for HTTP Open Directory BDIX servers
/// (e.g. Apache / Nginx / h5ai index servers).
class DirectoryBrowserScreen extends StatefulWidget {
  const DirectoryBrowserScreen({super.key, required this.server});

  final BdixServer server;

  @override
  State<DirectoryBrowserScreen> createState() => _DirectoryBrowserScreenState();
}

class _DirectoryBrowserScreenState extends State<DirectoryBrowserScreen> {
  late final OpenDirectoryAdapter _adapter;
  final List<({String label, String url})> _breadcrumbs = [];
  List<DirectoryEntry> _entries = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _adapter = OpenDirectoryAdapter(transport: context.read<BdixTransport>());
    _navigateTo(widget.server.name, widget.server.baseUrl, resetStack: true);
  }

  Future<void> _navigateTo(
    String label,
    String url, {
    bool resetStack = false,
  }) async {
    setState(() {
      _loading = true;
      _error = null;
      if (resetStack) {
        _breadcrumbs
          ..clear()
          ..add((label: label, url: url));
      } else {
        _breadcrumbs.add((label: label, url: url));
      }
    });

    try {
      final list = await _adapter.listDirectory(url, timeoutMs: 6000);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _popToBreadcrumb(int idx) {
    final target = _breadcrumbs[idx];
    _breadcrumbs.removeRange(idx + 1, _breadcrumbs.length);
    _navigateTo(target.label, target.url, resetStack: false);
    // Avoid duplicating last breadcrumb when reloading
    if (_breadcrumbs.length > idx + 1) {
      _breadcrumbs.removeLast();
    }
  }

  void _openVideo(DirectoryEntry video) {
    final parsed = MediaFilenameParser.parse(video.name);
    final subs = SubtitleConverter.matchSubtitlesForVideo(video.name, _entries);
    final source = StreamSource(
      serverId: widget.server.id,
      serverName: widget.server.name,
      serverPingMs: widget.server.pingMs,
      streamUrl: video.url,
      quality: parsed.quality,
      fileSizeLabel: video.sizeLabel,
      audioLanguages: parsed.audioLanguages,
      subtitles: subs
          .map(
            (s) => SubtitleTrack(
              label: SubtitleConverter.guessLanguageLabel(s.name),
              url: s.url,
            ),
          )
          .toList(),
    );

    final dirMedia = MediaItem(
      id: 'dir_${video.url.hashCode}',
      matchKey: MediaFilenameParser.normalizedMatchKey(
        parsed.cleanTitle,
        parsed.year,
      ),
      title: parsed.cleanTitle,
      year: parsed.year,
      kind: (parsed.season != null || parsed.episode != null)
          ? MediaKind.series
          : MediaKind.movie,
      quality: parsed.quality,
      sources: [source],
    );

    PlayerPickerSheet.show(
      context,
      title: parsed.cleanTitle,
      sources: [source],
      mediaItem: dirMedia,
      seasonNumber: parsed.season,
      episodeNumber: parsed.episode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return Scaffold(
      body: GlassBackdrop(
        child: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    GlassCircleButton(
                      icon: ScenixIcons.back,
                      tooltip: 'Back',
                      onTap: () {
                        if (_breadcrumbs.length > 1) {
                          _breadcrumbs.removeLast();
                          final prev = _breadcrumbs.removeLast();
                          _navigateTo(prev.label, prev.url);
                        } else {
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.server.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            widget.server.baseUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                    PingBadge(pingMs: widget.server.pingMs),
                  ],
                ),
              ),

              // Breadcrumbs
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _breadcrumbs.length,
                  separatorBuilder: (_, _) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      ScenixIcons.chevronRight,
                      size: 16,
                      color: c.textSecondary,
                    ),
                  ),
                  itemBuilder: (context, idx) {
                    final crumb = _breadcrumbs[idx];
                    final isLast = idx == _breadcrumbs.length - 1;
                    return Center(
                      child: GlassPillButton(
                        label: crumb.label,
                        selected: isLast,
                        onTap: isLast ? () {} : () => _popToBreadcrumb(idx),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 8),

              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(child: Text('Failed to load directory: $_error'))
                        : _entries.isEmpty
                            ? const Center(
                                child: Text('Empty directory or unsupported index format.'),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.all(16),
                                itemCount: _entries.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, idx) {
                                  final entry = _entries[idx];
                                  final isVideo = !entry.isDirectory &&
                                      MediaFilenameParser.isVideoFile(entry.name);
                                  final isSub = !entry.isDirectory &&
                                      MediaFilenameParser.isSubtitleFile(entry.name);
                                  final parsed = isVideo
                                      ? MediaFilenameParser.parse(entry.name)
                                      : null;

                                  return GlassContainer(
                                    borderRadius: ScenixRadius.md,
                                    onTap: entry.isDirectory
                                        ? () => _navigateTo(entry.name, entry.url)
                                        : (isVideo ? () => _openVideo(entry) : null),
                                    padding: const EdgeInsets.all(14),
                                    child: Row(
                                      children: [
                                        Icon(
                                          entry.isDirectory
                                              ? ScenixIcons.folder
                                              : isVideo
                                                  ? ScenixIcons.movies
                                                  : isSub
                                                      ? ScenixIcons.subtitles
                                                      : ScenixIcons.file,
                                          color: entry.isDirectory
                                              ? c.warning
                                              : isVideo
                                                  ? c.primary
                                                  : isSub
                                                      ? c.accentCyan
                                                      : c.textSecondary,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.name,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                              ),
                                              if (parsed != null ||
                                                  entry.sizeLabel != null)
                                                Text(
                                                  [
                                                    if (parsed?.quality != null)
                                                      parsed!.quality!,
                                                    if (parsed != null &&
                                                        parsed.isDubbed)
                                                      'Dubbed',
                                                    if (parsed != null &&
                                                        parsed.hasEmbeddedSub)
                                                      'ESub',
                                                    if (entry.sizeLabel != null)
                                                      entry.sizeLabel!,
                                                  ].join(' • '),
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall,
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (entry.isDirectory)
                                          Icon(
                                            ScenixIcons.chevronRight,
                                            color: c.textSecondary,
                                          )
                                        else if (isVideo)
                                          Icon(
                                            ScenixIcons.playCircle,
                                            color: c.primary,
                                            size: 26,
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
      ),
    );
  }
}
