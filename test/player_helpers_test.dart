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
  });
}
