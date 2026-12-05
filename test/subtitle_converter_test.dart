import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/directory_entry.dart';
import 'package:scenix_h/utils/subtitle_converter.dart';

void main() {
  group('SubtitleConverter', () {
    test('converts SRT cue timestamps into valid WEBVTT', () {
      const srt = '''
1
00:00:01,500 --> 00:00:04,200
Hello BDIX Cinema!

2
00:01:10,050 --> 00:01:12,900
Enjoy dual audio & subtitles.
''';
      final vtt = SubtitleConverter.srtToWebVtt(srt);
      expect(vtt.startsWith('WEBVTT\n\n'), isTrue);
      expect(vtt, contains('00:00:01.500 --> 00:00:04.200'));
      expect(vtt, contains('00:01:10.050 --> 00:01:12.900'));
      expect(vtt, contains('Hello BDIX Cinema!'));
    });

    test('pairs exact-stem and language-suffixed subtitle files with videos', () {
      const entries = [
        DirectoryEntry(
          name: 'Dune.Part.Two.2024.1080p.mkv',
          url: 'http://10.0.0.1/Dune.Part.Two.2024.1080p.mkv',
          isDirectory: false,
        ),
        DirectoryEntry(
          name: 'Other.Movie.srt',
          url: 'http://10.0.0.1/Other.Movie.srt',
          isDirectory: false,
        ),
        DirectoryEntry(
          name: 'Dune.Part.Two.2024.1080p.bn.srt',
          url: 'http://10.0.0.1/Dune.Part.Two.2024.1080p.bn.srt',
          isDirectory: false,
        ),
      ];

      final matched = SubtitleConverter.matchSubtitlesForVideo(
        'Dune.Part.Two.2024.1080p.mkv',
        entries,
      );
      expect(matched.first.name, 'Dune.Part.Two.2024.1080p.bn.srt');
      expect(
        SubtitleConverter.guessLanguageLabel(matched.first.name),
        'Bangla',
      );
    });
  });
}
