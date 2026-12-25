import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/utils/player_helpers.dart';

void main() {
  group('PlayerHelpers', () {
    test('formats short and long durations cleanly', () {
      expect(formatPlayerDuration(Duration.zero), '00:00');
      expect(formatPlayerDuration(const Duration(seconds: 65)), '01:05');
      expect(
        formatPlayerDuration(const Duration(hours: 2, minutes: 4, seconds: 9)),
        '2:04:09',
      );
      expect(formatPlayerDuration(const Duration(seconds: -5)), '00:00');
    });

    test('cycles through all MX-style aspect ratio modes', () {
      var mode = PlayerAspectMode.fit;
      mode = mode.next();
      expect(mode, PlayerAspectMode.crop);
      mode = mode.next();
      expect(mode, PlayerAspectMode.stretch);
      mode = mode.next();
      expect(mode, PlayerAspectMode.ratio16x9);
      mode = mode.next();
      expect(mode, PlayerAspectMode.ratio4x3);
      mode = mode.next();
      expect(mode, PlayerAspectMode.fit);
    });

    test('clamps 200% software volume boost and virtual brightness bounds', () {
      expect(clampVolumeBoost(-10), 0.0);
      expect(clampVolumeBoost(145), 145.0);
      expect(clampVolumeBoost(260), 200.0);

      expect(clampPlayerBrightness(0.02), 0.15);
      expect(clampPlayerBrightness(0.75), 0.75);
      expect(clampPlayerBrightness(1.5), 1.0);
    });

    test('includes standard playback speeds from 0.5x to 2.0x', () {
      expect(kPlayerPlaybackSpeeds, containsAllInOrder([0.5, 1.0, 1.5, 2.0]));
    });

    test('detects native desktop platforms cleanly', () {
      expect(isDesktopPlayerPlatform(TargetPlatform.windows), isTrue);
      expect(isDesktopPlayerPlatform(TargetPlatform.macOS), isTrue);
      expect(isDesktopPlayerPlatform(TargetPlatform.linux), isTrue);
      expect(
        isDesktopPlayerPlatform(TargetPlatform.windows, isWeb: true),
        isFalse,
      );
      expect(isDesktopPlayerPlatform(TargetPlatform.android), isFalse);
      expect(isDesktopPlayerPlatform(TargetPlatform.iOS), isFalse);
    });

    test('DesktopFullscreenController transitions and exits cleanly', () async {
      var enterCount = 0;
      var exitCount = 0;
      final ctrl = DesktopFullscreenController(
        enabled: true,
        onEnter: () async => enterCount++,
        onExit: () async => exitCount++,
      );

      expect(ctrl.isFullscreen, isFalse);
      expect(ctrl.handleEscape(), isFalse);

      // Entering twice only invokes callback once.
      expect(await ctrl.enter(), isTrue);
      expect(ctrl.isFullscreen, isTrue);
      expect(await ctrl.enter(), isFalse);
      expect(enterCount, 1);

      // Toggle exits fullscreen cleanly.
      expect(await ctrl.toggle(), isFalse);
      expect(ctrl.isFullscreen, isFalse);
      expect(exitCount, 1);

      // Redundant exit is a no-op.
      expect(await ctrl.exit(), isFalse);
      expect(exitCount, 1);

      // Escape exits active fullscreen, then becomes a no-op.
      expect(await ctrl.toggle(), isTrue);
      expect(ctrl.handleEscape(), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(ctrl.isFullscreen, isFalse);
      expect(ctrl.handleEscape(), isFalse);

      // exitIfActive resets state and invokes exit once when active.
      await ctrl.enter();
      ctrl.exitIfActive();
      expect(ctrl.isFullscreen, isFalse);
      ctrl.exitIfActive();
      expect(enterCount, 3);
      expect(exitCount, 3);
    });

    test('DesktopFullscreenController is a safe no-op when disabled', () async {
      var enterCount = 0;
      var exitCount = 0;
      final ctrl = DesktopFullscreenController(
        enabled: false,
        onEnter: () async => enterCount++,
        onExit: () async => exitCount++,
      );

      expect(await ctrl.enter(), isFalse);
      expect(await ctrl.toggle(), isFalse);
      expect(ctrl.handleEscape(), isFalse);
      ctrl.exitIfActive();
      expect(ctrl.isFullscreen, isFalse);
      expect(enterCount, 0);
      expect(exitCount, 0);
    });

    test('isSubtitlePlaybackError & isNonFatalPlaybackError classify mpv notices accurately', () {
      expect(
        isSubtitlePlaybackError(
          'sub-add: Can not open external file https://opensubtitles-v3.strem.io/sub.srt',
        ),
        isTrue,
      );
      expect(
        isNonFatalPlaybackError(
          'ffmpeg: tcp: failed to open external file sub.srt',
          isPlaying: false,
          position: Duration.zero,
          duration: Duration.zero,
        ),
        isTrue,
      );
      // Real playback failure at 0s (video never started) remains fatal
      expect(
        isNonFatalPlaybackError(
          'ffmpeg: tcp: Connection refused',
          isPlaying: false,
          position: Duration.zero,
          duration: Duration.zero,
        ),
        isFalse,
      );
      // Transient hwdec/vd error mid-playback is non-fatal
      expect(
        isNonFatalPlaybackError(
          'vd: Error while decoding frame!',
          isPlaying: true,
          position: const Duration(seconds: 42),
          duration: const Duration(minutes: 45),
        ),
        isTrue,
      );

      // Tablet hardware codec probe warnings are recognized and ignored once playing
      expect(isCodecProbeError('Could not open codec.'), isTrue);
      expect(
        isNonFatalPlaybackError(
          'Could not open codec.',
          isPlaying: true,
          position: Duration.zero,
          duration: Duration.zero,
        ),
        isTrue,
      );
      expect(isCodecProbeError('ffmpeg: tcp: Connection refused'), isFalse);
    });

    test('HoldSpeedController boosts to 2x on hold and restores prior speed on release', () {
      final ctrl = HoldSpeedController();
      expect(ctrl.isHolding, isFalse);

      // Ignored on live streams or when screen is locked
      expect(
        ctrl.startHold(currentSpeed: 1.0, isLiveStream: true, isLocked: false),
        isNull,
      );
      expect(
        ctrl.startHold(currentSpeed: 1.0, isLiveStream: false, isLocked: true),
        isNull,
      );
      expect(ctrl.isHolding, isFalse);

      // Normal 1.25x -> holds at 2.0x -> restores 1.25x
      final boost = ctrl.startHold(
        currentSpeed: 1.25,
        isLiveStream: false,
        isLocked: false,
      );
      expect(boost, 2.0);
      expect(ctrl.isHolding, isTrue);
      expect(ctrl.endHold(), 1.25);
      expect(ctrl.isHolding, isFalse);
      expect(ctrl.endHold(), isNull);

      // Already at 2.0x -> holds at 2.5x -> restores 2.0x
      expect(
        ctrl.startHold(currentSpeed: 2.0, isLiveStream: false, isLocked: false),
        2.5,
      );
      expect(ctrl.endHold(), 2.0);
    });
  });
}
