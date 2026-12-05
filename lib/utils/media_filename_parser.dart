/// Parsed metadata extracted from BDIX movie, series, and anime filenames.
class ParsedMediaMetadata {
  const ParsedMediaMetadata({
    required this.cleanTitle,
    this.year,
    this.quality,
    this.codec,
    this.releasePrint,
    this.audioLanguages = const [],
    this.isDubbed = false,
    this.hasEmbeddedSub = false,
    this.season,
    this.episode,
    required this.matchKey,
  });

  final String cleanTitle;
  final String? year;
  final String? quality;
  final String? codec;
  final String? releasePrint;
  final List<String> audioLanguages;
  final bool isDubbed;
  final bool hasEmbeddedSub;
  final int? season;
  final int? episode;
  final String matchKey;
}

/// Utilities for normalizing BDIX filenames, tags, audio/dubbing flags, and match keys.
abstract final class MediaFilenameParser {
  static const Set<String> videoExtensions = {
    '.mkv',
    '.mp4',
    '.avi',
    '.webm',
    '.mov',
    '.m4v',
    '.flv',
    '.wmv',
  };

  static const Set<String> subtitleExtensions = {
    '.srt',
    '.vtt',
    '.ass',
    '.ssa',
  };

  static bool isVideoFile(String nameOrUrl) {
    final lower = _stripQueryAndFragment(nameOrUrl).toLowerCase();
    return videoExtensions.any(lower.endsWith);
  }

  static bool isSubtitleFile(String nameOrUrl) {
    final lower = _stripQueryAndFragment(nameOrUrl).toLowerCase();
    return subtitleExtensions.any(lower.endsWith);
  }

  static String _stripQueryAndFragment(String input) {
    final q = input.indexOf('?');
    final h = input.indexOf('#');
    var end = input.length;
    if (q != -1 && q < end) end = q;
    if (h != -1 && h < end) end = h;
    return input.substring(0, end);
  }

  static final RegExp _extRegex = RegExp(
    r'\.(mkv|mp4|avi|webm|mov|m4v|ts|flv|wmv|srt|vtt|ass|ssa)$',
    caseSensitive: false,
  );
  static final RegExp _yearRegex = RegExp(r'\b(19[5-9]\d|20[0-3]\d)\b');
  static final RegExp _seasonEpRegex = RegExp(
    r'\bS(\d{1,2})[\s._-]*E(\d{1,3})\b',
    caseSensitive: false,
  );
  static final RegExp _seasonOnlyRegex = RegExp(
    r'\bSeason[\s._-]*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final RegExp _episodeOnlyRegex = RegExp(
    r'\b(?:Ep(?:isode)?|E)[\s._-]*(\d{1,3})\b',
    caseSensitive: false,
  );
  static final RegExp _qualityRegex = RegExp(
    r'\b(2160p|4K|UHD|1080p|720p|576p|480p|360p)\b',
    caseSensitive: false,
  );
  static final RegExp _releaseNoiseRegex = RegExp(
    r'\b(bluray|bdrip|brrip|web-?dl|webrip|hdrip|hdtv|dvdrip|camrip|hdcam|x264|x265|hevc|h\.?264|h\.?265|10bit|aac|ddp?5\.?1|ac3|dts|atmos|yify|rarbg|ddn|cbr|esub|esubs|multisub|hardsub|dual[\s._-]*audio|multi[\s._-]*audio|dubbed|subbed)\b.*',
    caseSensitive: false,
  );
  static final RegExp _preservedHyphenCompounds = RegExp(
    r'\b(spider-man|x-men|ant-man|iron-man|bat-man|kick-ass|non-stop|sci-fi|he-man|pac-man|shang-chi)\b',
    caseSensitive: false,
  );

  static String _cleanSlugHyphens(String input) {
    if (!input.contains('-')) return input;
    final saved = <String>[];
    var work = input.replaceAllMapped(_preservedHyphenCompounds, (m) {
      saved.add(m.group(0)!);
      return '__HYPHEN_${saved.length - 1}__';
    });

    if (!work.contains(' ') && work.contains('-')) {
      work = work.replaceAll('-', ' ');
    } else {
      work = work.replaceAllMapped(
        RegExp(r'\b(the|a|an)-', caseSensitive: false),
        (m) => '${m.group(1)} ',
      );
    }

    for (var i = 0; i < saved.length; i++) {
      work = work.replaceAll('__HYPHEN_${i}__', saved[i]);
    }
    return work.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const Map<String, String> _languageKeywords = {
    'hindi': 'Hindi',
    'hin': 'Hindi',
    'bangla': 'Bangla',
    'bengali': 'Bangla',
    'ben': 'Bangla',
    'english': 'English',
    'eng': 'English',
    'tamil': 'Tamil',
    'telugu': 'Telugu',
    'malayalam': 'Malayalam',
    'kannada': 'Kannada',
    'japanese': 'Japanese',
    'jap': 'Japanese',
    'jpn': 'Japanese',
    'korean': 'Korean',
    'kor': 'Korean',
    'spanish': 'Spanish',
    'spa': 'Spanish',
    'french': 'French',
    'fre': 'French',
    'chinese': 'Chinese',
    'turkish': 'Turkish',
    'arabic': 'Arabic',
  };

  /// Parses raw filename or CircleFTP/WordPress post title into rich metadata.
  static ParsedMediaMetadata parse(String rawInput, {String? categoryHint}) {
    var decoded = rawInput.trim();
    try {
      decoded = Uri.decodeComponent(decoded);
    } catch (_) {}

    final withoutExt = decoded.replaceAll(_extRegex, '');
    final combinedLower = '${withoutExt.toLowerCase()} ${(categoryHint ?? '').toLowerCase()}';

    // Season & episode detection
    int? season;
    int? episode;
    final seMatch = _seasonEpRegex.firstMatch(withoutExt);
    if (seMatch != null) {
      season = int.tryParse(seMatch.group(1)!);
      episode = int.tryParse(seMatch.group(2)!);
    } else {
      final sMatch = _seasonOnlyRegex.firstMatch(withoutExt);
      if (sMatch != null) season = int.tryParse(sMatch.group(1)!);
      final eMatch = _episodeOnlyRegex.firstMatch(withoutExt);
      if (eMatch != null) episode = int.tryParse(eMatch.group(1)!);
    }

    // Quality, codec & release print detection
    String? quality;
    final qMatch = _qualityRegex.firstMatch(withoutExt);
    if (qMatch != null) {
      final q = qMatch.group(1)!.toUpperCase();
      quality = (q == '2160P' || q == 'UHD') ? '4K' : qMatch.group(1)!;
    }

    String? codec;
    if (RegExp(r'\b(x265|hevc|h\.?265)\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      codec = 'HEVC';
    } else if (RegExp(r'\b(x264|h\.?264|avc)\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      codec = 'x264';
    } else if (RegExp(r'\bav1\b', caseSensitive: false).hasMatch(withoutExt)) {
      codec = 'AV1';
    }

    String? releasePrint;
    if (RegExp(r'\b(bluray|bdrip|brrip)\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'BluRay';
    } else if (RegExp(r'\bweb-?dl\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'WEB-DL';
    } else if (RegExp(r'\bwebrip\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'WEBRip';
    } else if (RegExp(r'\bhdrip\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'HDRip';
    } else if (RegExp(r'\bhdtv\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'HDTV';
    } else if (RegExp(r'\b(hdcam|camrip|cam|ts|telesync)\b', caseSensitive: false)
        .hasMatch(withoutExt)) {
      releasePrint = 'CAM';
    }

    // Audio languages detection
    final langs = <String>[];
    if (RegExp(r'\bdual[\s._-]*audio\b', caseSensitive: false).hasMatch(combinedLower)) {
      langs.add('Dual Audio');
    } else if (RegExp(r'\bmulti[\s._-]*audio\b', caseSensitive: false).hasMatch(combinedLower)) {
      langs.add('Multi Audio');
    }
    for (final entry in _languageKeywords.entries) {
      final wordPattern = RegExp('(?:^|[^a-z])${entry.key}(?:[^a-z]|\$)');
      if (wordPattern.hasMatch(combinedLower) && !langs.contains(entry.value)) {
        langs.add(entry.value);
      }
    }

    final isDubbed = langs.contains('Dual Audio') ||
        langs.contains('Multi Audio') ||
        RegExp(
          r'\b(dub|dubbed|dual|hin\+eng|eng\+hin|hindi\s+dubbed|bangla\s+dub)\b',
          caseSensitive: false,
        ).hasMatch(combinedLower);

    final hasEmbeddedSub = RegExp(
      r'\b(esub|esubs|e-sub|multisub|subbed|hardsub|softsub|subtitle|subs)\b',
      caseSensitive: false,
    ).hasMatch(combinedLower);

    // Year extraction
    final yearMatches = _yearRegex.allMatches(withoutExt).toList();
    final year = yearMatches.isNotEmpty ? yearMatches.last.group(1) : null;

    // Clean title extraction
    var clean = withoutExt
        .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
        .replaceAll(RegExp(r'\((?:TV\s+Series[^)]*|19\d\d[^\)]*|20\d\d[^\)]*)\)', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'@\S+'), ' ');

    if (seMatch != null) {
      clean = clean.substring(0, seMatch.start);
    }
    if (year != null) {
      final yIdx = clean.indexOf(year);
      if (yIdx > 1) {
        clean = clean.substring(0, yIdx);
      }
    }
    clean = clean
        .replaceAll(_qualityRegex, ' ')
        .replaceAll(_releaseNoiseRegex, ' ')
        .replaceAll(RegExp(r'[._]+'), ' ')
        .replaceAll(RegExp(r'[\(\)\[\]\-]+$'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    clean = _cleanSlugHyphens(clean);

    if (clean.isEmpty) {
      clean = _cleanSlugHyphens(
        withoutExt.replaceAll(RegExp(r'[._]+'), ' ').trim(),
      );
    }

    return ParsedMediaMetadata(
      cleanTitle: clean,
      year: year,
      quality: quality,
      codec: codec,
      releasePrint: releasePrint,
      audioLanguages: langs,
      isDubbed: isDubbed,
      hasEmbeddedSub: hasEmbeddedSub,
      season: season,
      episode: episode,
      matchKey: normalizedMatchKey(clean, year),
    );
  }

  /// Formats a byte count into human-readable MB / GB text, or `null` if unknown.
  static String? formatByteSize(int bytes) {
    if (bytes <= 0) return null;
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }

  /// Numeric rank helper for choosing best resolution when deduplicating variants.
  static int qualityRank(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('2160') || lower.contains('4k') || lower.contains('uhd')) {
      return 4;
    }
    if (lower.contains('1080')) return 3;
    if (lower.contains('720')) return 2;
    if (lower.contains('480') || lower.contains('360')) return 1;
    return 0;
  }

  /// Generates a stable lowercase alphanumeric match key for cross-server grouping.
  static String normalizedMatchKey(String title, [String? year]) {
    final norm = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(' ', '_');
    if (year != null && year.isNotEmpty) {
      return '${norm}_$year';
    }
    return norm;
  }

  /// Generates a canonical fuzzy base key (ignoring leading articles, punctuation,
  /// `&` vs `and`, and Roman numerals II–VI vs Arabic 2–6) for cross-server matching.
  static String fuzzyBaseTitleKey(String title) {
    var s = title.toLowerCase().replaceAll('&', ' and ');
    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    s = s.replaceFirst(RegExp(r'^(?:the|a|an)\s+'), '');

    const romanToArabic = {
      'ii': '2',
      'iii': '3',
      'iv': '4',
      'v': '5',
      'vi': '6',
    };
    final tokens = s
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => romanToArabic[t] ?? t)
        .toList();
    return tokens.join('_');
  }

  /// Returns true when two optional release years match or differ by at most 1
  /// (tolerating uploader year typos while separating remakes like 1984 vs 2021).
  static bool areYearsCompatible(String? y1, String? y2) {
    if (y1 == null || y1.isEmpty || y2 == null || y2.isEmpty) return true;
    final n1 = int.tryParse(y1);
    final n2 = int.tryParse(y2);
    if (n1 == null || n2 == null) return y1 == y2;
    return (n1 - n2).abs() <= 1;
  }
}
