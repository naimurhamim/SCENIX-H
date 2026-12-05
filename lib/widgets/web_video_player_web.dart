import 'dart:ui_web' as ui_web;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:web/web.dart' as web;

import '../models/media_item.dart';
import '../services/bdix_transport.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import 'glass_surface.dart';

Future<void> showBuiltInVideoPlayerModalImpl(
  BuildContext context, {
  required String title,
  required String proxiedStreamUrl,
  required String rawStreamUrl,
  List<SubtitleTrack> subtitles = const [],
  String? selectedSubtitleVttUrl,
  VoidCallback? onOpenExternalVlc,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.82),
    builder: (_) => _WebVideoPlayerDialog(
      title: title,
      proxiedStreamUrl: proxiedStreamUrl,
      rawStreamUrl: rawStreamUrl,
      subtitles: subtitles,
      selectedSubtitleVttUrl: selectedSubtitleVttUrl,
      onOpenExternalVlc: onOpenExternalVlc,
    ),
  );
}

class _WebVideoPlayerDialog extends StatefulWidget {
  const _WebVideoPlayerDialog({
    required this.title,
    required this.proxiedStreamUrl,
    required this.rawStreamUrl,
    required this.subtitles,
    this.selectedSubtitleVttUrl,
    this.onOpenExternalVlc,
  });

  final String title;
  final String proxiedStreamUrl;
  final String rawStreamUrl;
  final List<SubtitleTrack> subtitles;
  final String? selectedSubtitleVttUrl;
  final VoidCallback? onOpenExternalVlc;

  @override
  State<_WebVideoPlayerDialog> createState() => _WebVideoPlayerDialogState();
}

class _WebVideoPlayerDialogState extends State<_WebVideoPlayerDialog> {
  late final String _viewType;
  final TextEditingController _subCtrl = TextEditingController();
  web.HTMLVideoElement? _video;
  String? _activeSubUrl;

  @override
  void initState() {
    super.initState();
    _activeSubUrl = widget.selectedSubtitleVttUrl;
    _viewType = 'scenix-video-${DateTime.now().microsecondsSinceEpoch}';

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final video = web.HTMLVideoElement()
        ..src = widget.proxiedStreamUrl
        ..controls = true
        ..autoplay = true
        ..crossOrigin = 'anonymous'
        ..preload = 'metadata';

      video.style.width = '100%';
      video.style.height = '100%';
      video.style.backgroundColor = '#05060A';
      video.style.borderRadius = '14px';
      video.style.outline = 'none';

      _video = video;
      _syncTracks(video);
      return video;
    });
  }

  void _syncTracks(web.HTMLVideoElement video) {
    final existing = video.querySelectorAll('track');
    for (var i = 0; i < existing.length; i++) {
      existing.item(i)?.parentNode?.removeChild(existing.item(i)!);
    }

    if (_activeSubUrl != null && _activeSubUrl!.isNotEmpty) {
      final track = web.HTMLTrackElement()
        ..kind = 'subtitles'
        ..label = 'SCENIX Subtitle'
        ..srclang = 'en'
        ..src = _activeSubUrl!;
      track.setAttribute('default', '');
      video.append(track);
    }
  }

  @override
  void dispose() {
    _video?.pause();
    _video?.src = '';
    _subCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final transport = context.read<BdixTransport>();
    final isMkv = widget.rawStreamUrl.toLowerCase().contains('.mkv');

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980, maxHeight: 740),
        child: GlassContainer(
          borderRadius: ScenixRadius.xl,
          blur: 18,
          elevated: true,
          padding: const EdgeInsets.all(ScenixSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const ScenixLogoMark(size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        Text(
                          widget.rawStreamUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenExternalVlc != null) ...[
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: widget.onOpenExternalVlc,
                      icon: const Icon(ScenixIcons.externalLink, size: 16),
                      label: const Text('Open in VLC'),
                    ),
                  ],
                  const SizedBox(width: 8),
                  GlassCircleButton(
                    icon: ScenixIcons.close,
                    tooltip: 'Close player',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(ScenixRadius.md),
                    child: HtmlElementView(viewType: _viewType),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (isMkv)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: c.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(ScenixRadius.sm),
                    border: Border.all(color: c.warning.withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    children: [
                      Icon(ScenixIcons.info, size: 18, color: c.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'MKV Tip: Chrome does not decode AC3/DTS or multi-track audio inside MKV natively. Use "Open in VLC" or Android MX Player for full Dual Audio & Subtitle switching.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: c.textPrimary,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Attach custom .srt or .vtt subtitle URL…',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlassPillButton(
                    icon: ScenixIcons.subtitles,
                    label: 'Load Sub',
                    onTap: () {
                      final raw = _subCtrl.text.trim();
                      if (raw.isEmpty) return;
                      setState(() {
                        _activeSubUrl = transport.resolveSubtitleVttUrl(raw);
                      });
                      if (_video != null) _syncTracks(_video!);
                    },
                  ),
                  const SizedBox(width: 8),
                  GlassPillButton(
                    icon: ScenixIcons.copy,
                    label: 'Copy URL',
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: widget.rawStreamUrl));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Direct BDIX stream URL copied!')),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
