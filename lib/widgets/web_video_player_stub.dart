import 'package:flutter/material.dart';

import '../models/media_item.dart';
import '../theme/scenix_icons.dart';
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
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: const Text(
        'Built-in HTML5 player is active on Chrome Web. On Android/Desktop, launch directly in MX Player or VLC for full MKV, dual-audio track switching, and subtitle support.',
      ),
      actions: [
        if (onOpenExternalVlc != null)
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              onOpenExternalVlc();
            },
            icon: const Icon(ScenixIcons.playCircle),
            label: const Text('Open External Player'),
          ),
        GlassPillButton(
          label: 'Close',
          onTap: () => Navigator.of(ctx).pop(),
        ),
      ],
    ),
  );
}
