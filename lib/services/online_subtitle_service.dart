import '../models/media_item.dart';
import 'bdix_transport.dart';

/// Fetches free, keyless subtitles from OpenSubtitles v3 (`opensubtitles-v3.strem.io`)
/// by IMDb ID in Bangla (`ben`), English (`eng`), and Hindi (`hin`).
class OnlineSubtitleService {
  OnlineSubtitleService({required this.transport});

  final BdixTransport transport;
  final Map<String, List<SubtitleTrack>> _cache = {};

  static const String _endpointBase = 'https://opensubtitles-v3.strem.io';
  static const Map<String, String> _langNames = {
    'ben': 'বাংলা',
    'eng': 'English',
    'hin': 'Hindi',
  };
  static const List<String> _defaultOrder = ['ben', 'eng', 'hin'];

  Future<List<SubtitleTrack>> fetchSubtitles({
    required String imdbId,
    required MediaKind kind,
    int? season,
    int? episode,
    String preferredLang = 'auto',
  }) async {
    final cleanId = imdbId.trim();
    if (cleanId.isEmpty || preferredLang == 'off') return const [];

    final type = kind == MediaKind.movie ? 'movie' : 'series';
    final subKey = (type == 'series' && season != null && episode != null)
        ? '$cleanId:$season:$episode'
        : cleanId;
    final cacheKey = '$type|$subKey|$preferredLang';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    try {
      final url = '$_endpointBase/subtitles/$type/$subKey.json';
      final json = await transport.getJson(
        url,
        timeoutMs: 8000,
        directIfCorsSupported: true,
      );
      if (json is! Map<String, dynamic>) return const [];

      final rawList = (json['subtitles'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList();
      if (rawList.isEmpty) {
        _cache[cacheKey] = const [];
        return const [];
      }

      final orderedLangs = [
        if (_langNames.containsKey(preferredLang)) preferredLang,
        ..._defaultOrder.where((l) => l != preferredLang),
      ];

      final tracks = <SubtitleTrack>[];
      for (final lang in orderedLangs) {
        final matches = rawList.where((s) {
          final l = (s['lang'] ?? '').toString().toLowerCase();
          final u = (s['url'] ?? '').toString().trim();
          return l == lang &&
              (u.startsWith('http://') || u.startsWith('https://'));
        }).take(2);

        var idx = 0;
        for (final m in matches) {
          idx++;
          final u = (m['url'] ?? '').toString().trim();
          final baseName = _langNames[lang] ?? lang.toUpperCase();
          final suffix = idx > 1 ? ' $idx' : '';
          tracks.add(
            SubtitleTrack(
              label: '$baseName$suffix · Online',
              url: u,
              languageCode: lang,
            ),
          );
        }
      }

      _cache[cacheKey] = tracks;
      return tracks;
    } catch (_) {
      return const [];
    }
  }
}
