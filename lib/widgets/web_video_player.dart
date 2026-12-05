import 'package:flutter/material.dart';

import '../models/media_item.dart';
import 'web_video_player_stub.dart'
    if (dart.library.js_interop) 'web_video_player_web.dart' as impl;

/// Opens an in-app HTML5 `<video>` modal on Chrome Web (with WebVTT subtitle
/// support) or shows a helpful fallback dialog on non-web platforms.
Future<void> showBuiltInVideoPlayerModal(
  BuildContext context, {
  required String title,
  required String proxiedStreamUrl,
  required String rawStreamUrl,
  List<SubtitleTrack> subtitles = const [],
  String? selectedSubtitleVttUrl,
  VoidCallback? onOpenExternalVlc,
}) {
  return impl.showBuiltInVideoPlayerModalImpl(
    context,
    title: title,
    proxiedStreamUrl: proxiedStreamUrl,
    rawStreamUrl: rawStreamUrl,
    subtitles: subtitles,
    selectedSubtitleVttUrl: selectedSubtitleVttUrl,
    onOpenExternalVlc: onOpenExternalVlc,
  );
}
