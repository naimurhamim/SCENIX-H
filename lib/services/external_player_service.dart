import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_settings.dart';
import 'bdix_transport.dart';
import 'm3u_exporter.dart';

/// Result returned when launching an external or desktop video player.
class PlayerLaunchOutcome {
  const PlayerLaunchOutcome({
    required this.success,
    required this.message,
  });

  final bool success;
  final String message;
}

/// Launches external players (MX Player, MX Player Pro, VLC, MPV) on Android
/// via native `MethodChannel` and on Chrome Web via the companion local proxy
/// or `.m3u` playlist download.
class ExternalPlayerService {
  ExternalPlayerService({required this.transport});

  final BdixTransport transport;

  static const MethodChannel _channel =
      MethodChannel('com.scenixh.app/external_player');

  /// Checks which Android video players are currently installed.
  Future<Map<String, bool>> getInstalledAndroidPlayers() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const {};
    }
    try {
      final raw = await _channel.invokeMapMethod<String, bool>('getInstalledPlayers');
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  /// Launches a stream URL in the requested external player.
  Future<PlayerLaunchOutcome> launch({
    required String streamUrl,
    required String title,
    required PreferredPlayer player,
    String? subtitleUrl,
  }) async {
    if (streamUrl.trim().isEmpty) {
      return const PlayerLaunchOutcome(
        success: false,
        message: 'No stream URL available for this source.',
      );
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final ok = await _channel.invokeMethod<bool>('launchPlayer', {
          'url': streamUrl,
          'title': title,
          'player': player.channelKey,
          'subtitleUrl': subtitleUrl,
        });
        if (ok == true) {
          return PlayerLaunchOutcome(
            success: true,
            message: 'Opened in ${player.label}',
          );
        }
      } on PlatformException catch (e) {
        return PlayerLaunchOutcome(
          success: false,
          message: e.message ?? 'Could not launch external player.',
        );
      }
    }

    // Native Desktop (Windows / Linux / macOS) direct player launch or .m3u
    final isDesktop = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS);
    if (isDesktop) {
      final desktopKey = switch (player) {
        PreferredPlayer.vlc => 'vlc',
        PreferredPlayer.mpv => 'mpv',
        PreferredPlayer.potPlayer => 'potplayer',
        _ => 'vlc',
      };
      final launched = await transport.openDesktopPlayer(
        url: streamUrl,
        player: desktopKey,
        title: title,
        subtitleUrl: subtitleUrl,
      );
      if (launched) {
        return PlayerLaunchOutcome(
          success: true,
          message: 'Launched ${player.label} with direct BDIX stream.',
        );
      }
      final openedM3u = await exportM3uPlaylist(
        filename: title,
        title: title,
        streamUrl: streamUrl,
        subtitleUrl: subtitleUrl,
      );
      if (openedM3u) {
        return const PlayerLaunchOutcome(
          success: true,
          message: 'Opened .m3u playlist in your default Windows media player.',
        );
      }
    }

    // Web launch via companion proxy (VLC / MPV / PotPlayer) or .m3u download
    if (kIsWeb) {
      final desktopKey = switch (player) {
        PreferredPlayer.vlc => 'vlc',
        PreferredPlayer.mpv => 'mpv',
        PreferredPlayer.potPlayer => 'potplayer',
        _ => 'vlc',
      };
      final launched = await transport.openDesktopPlayer(
        url: streamUrl,
        player: desktopKey,
        title: title,
        subtitleUrl: subtitleUrl,
      );
      if (launched) {
        return PlayerLaunchOutcome(
          success: true,
          message: 'Launched desktop player with BDIX stream.',
        );
      }
      final downloaded = await exportM3uPlaylist(
        filename: title,
        title: title,
        streamUrl: streamUrl,
        subtitleUrl: subtitleUrl,
      );
      if (downloaded) {
        return const PlayerLaunchOutcome(
          success: true,
          message: 'Downloaded .m3u playlist — open it in VLC or MX Player.',
        );
      }
    }

    final uri = Uri.tryParse(streamUrl);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return const PlayerLaunchOutcome(
        success: true,
        message: 'Opened stream link externally.',
      );
    }

    return const PlayerLaunchOutcome(
      success: false,
      message: 'Could not launch player automatically. Copy link or download .m3u.',
    );
  }
}
