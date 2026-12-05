import '../models/directory_entry.dart';
import 'media_filename_parser.dart';

/// Helpers for converting SRT subtitles to WebVTT and pairing subtitles with video files.
abstract final class SubtitleConverter {
  static final RegExp _srtTimeLineRegex = RegExp(
    r'^(\d{1,2}:\d{2}:\d{2}),(\d{3})\s*-->\s*(\d{1,2}:\d{2}:\d{2}),(\d{3})(.*)$',
  );

  /// Converts raw `.srt` text into W3C `WEBVTT` format supported by HTML5 `<video><track>`.
  static String srtToWebVtt(String raw) {
    final clean = raw.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n').trim();
    if (clean.startsWith('WEBVTT')) return '$clean\n';

    final buffer = StringBuffer('WEBVTT\n\n');
    for (final line in clean.split('\n')) {
      final trimmed = line.trim();
      final match = _srtTimeLineRegex.firstMatch(trimmed);
      if (match != null) {
        buffer.writeln(
          '${match.group(1)}.${match.group(2)} --> ${match.group(3)}.${match.group(4)}${match.group(5) ?? ''}',
        );
      } else {
        buffer.writeln(line);
      }
    }
    return buffer.toString();
  }

  /// Finds the best matching `.srt` / `.vtt` entry in the same directory as [videoName].
  static List<DirectoryEntry> matchSubtitlesForVideo(
    String videoName,
    List<DirectoryEntry> siblingEntries,
  ) {
    final subEntries = siblingEntries
        .where((e) => !e.isDirectory && MediaFilenameParser.isSubtitleFile(e.name))
        .toList();
    if (subEntries.isEmpty) return const [];

    final videoBase = _baseStem(videoName);
    final videoParsed = MediaFilenameParser.parse(videoName);

    final scored = <({DirectoryEntry entry, int score})>[];
    for (final sub in subEntries) {
      final subBase = _baseStem(sub.name);
      var score = 1;
      if (subBase == videoBase) {
        score = 100;
      } else if (subBase.startsWith(videoBase) || videoBase.startsWith(subBase)) {
        score = 80;
      } else if (videoParsed.season != null && videoParsed.episode != null) {
        final subParsed = MediaFilenameParser.parse(sub.name);
        if (subParsed.season == videoParsed.season &&
            subParsed.episode == videoParsed.episode) {
          score = 70;
        }
      } else if (subEntries.length == 1) {
        score = 50;
      }
      scored.add((entry: sub, score: score));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.map((e) => e.entry).toList();
  }

  /// Extracts a human-friendly language label from a subtitle filename (e.g. `movie.bn.srt`).
  static String guessLanguageLabel(String filename) {
    final lower = filename.toLowerCase();
    if (lower.contains('.bn.') || lower.contains('bangla') || lower.contains('bengali')) {
      return 'Bangla';
    }
    if (lower.contains('.en.') || lower.contains('.eng.') || lower.contains('english')) {
      return 'English';
    }
    if (lower.contains('.hi.') || lower.contains('.hin.') || lower.contains('hindi')) {
      return 'Hindi';
    }
    if (lower.contains('.ja.') || lower.contains('japanese')) {
      return 'Japanese';
    }
    return 'Subtitle (${filename.split('.').last.toUpperCase()})';
  }

  static String _baseStem(String name) {
    final clean = name.toLowerCase().replaceAll(RegExp(r'\.(mkv|mp4|avi|webm|mov|m4v|srt|vtt|ass|ssa)$'), '');
    return clean.replaceAll(RegExp(r'\.(en|eng|bn|ben|hi|hin|spa|fre|ar)$'), '');
  }
}
