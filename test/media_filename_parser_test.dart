import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/utils/media_filename_parser.dart';

void main() {
  group('MediaFilenameParser', () {
    test('parses real CircleFTP dual-audio movie filename', () {
      const raw =
          'The.Avengers.2012.1080p.BluRay.x264.Dual.Audio.[Hindi+English].ESUB.mkv';
      final parsed = MediaFilenameParser.parse(raw);

      expect(parsed.cleanTitle, 'The Avengers');
      expect(parsed.year, '2012');
      expect(parsed.quality, '1080p');
      expect(parsed.isDubbed, isTrue);
      expect(parsed.hasEmbeddedSub, isTrue);
      expect(parsed.audioLanguages, containsAll(['Dual Audio', 'Hindi', 'English']));
      expect(parsed.matchKey, 'the_avengers_2012');
    });

    test('parses series SxxExx with multi-audio tags', () {
      const raw =
          'The.Devils.Hour.S02E01.DI.Chambers.1080p.AMZN.WEB-DL.DUAL.DDP5.1.H.265.mkv';
      final parsed = MediaFilenameParser.parse(raw);

      expect(parsed.cleanTitle, 'The Devils Hour');
      expect(parsed.season, 2);
      expect(parsed.episode, 1);
      expect(parsed.quality, '1080p');
      expect(parsed.isDubbed, isTrue);
    });

    test('detects anime dub & sub from category hints', () {
      final parsed = MediaFilenameParser.parse(
        'Solo Leveling (2024) 720p',
        categoryHint: 'English & Foreign Anime Series Subbed',
      );

      expect(parsed.cleanTitle, 'Solo Leveling');
      expect(parsed.year, '2024');
      expect(parsed.quality, '720p');
      expect(parsed.hasEmbeddedSub, isTrue);
      expect(parsed.matchKey, 'solo_leveling_2024');
    });

    test('identifies video vs subtitle extensions', () {
      expect(MediaFilenameParser.isVideoFile('Movie.2026.mkv'), isTrue);
      expect(MediaFilenameParser.isVideoFile('clip.mp4?token=123'), isTrue);
      expect(MediaFilenameParser.isVideoFile('sub.srt'), isFalse);
      expect(MediaFilenameParser.isSubtitleFile('Movie.2026.bn.srt'), isTrue);
      expect(MediaFilenameParser.isSubtitleFile('track.vtt'), isTrue);
    });

    test('computes fuzzyBaseTitleKey & checks year compatibility cleanly', () {
      expect(
        MediaFilenameParser.fuzzyBaseTitleKey('The Avengers'),
        MediaFilenameParser.fuzzyBaseTitleKey('Avengers'),
      );
      expect(
        MediaFilenameParser.fuzzyBaseTitleKey('Fast & Furious IV'),
        MediaFilenameParser.fuzzyBaseTitleKey('Fast and Furious 4'),
      );
      expect(MediaFilenameParser.areYearsCompatible('2012', null), isTrue);
      expect(MediaFilenameParser.areYearsCompatible('2021', '2022'), isTrue);
      expect(MediaFilenameParser.areYearsCompatible('1984', '2021'), isFalse);
    });
  });
}
