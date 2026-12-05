import '../../models/bdix_server.dart';
import '../../models/directory_entry.dart';
import '../../models/media_item.dart';
import '../../utils/media_filename_parser.dart';
import '../../utils/subtitle_converter.dart';
import '../bdix_transport.dart';

/// Adapter for Apache, Nginx, and h5ai HTTP Open Directory BDIX servers.
class OpenDirectoryAdapter {
  OpenDirectoryAdapter({required this.transport});

  final BdixTransport transport;

  static final RegExp _anchorRegex = RegExp(
    r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>([^\r\n<]*)',
    caseSensitive: false,
  );
  static final RegExp _sizeRegex = RegExp(r'\b(\d+(?:\.\d+)?\s*[KMGT]?B?|-)\s*$');

  static final RegExp _ignoredDirRegex = RegExp(
    r'temp|transcod|cache|cgi-bin|_h5ai|software|tutorial|firmwear|firmware|games|apps|backup|logs?|private|public|system|thumb|metadata',
    caseSensitive: false,
  );
  static final RegExp _imageFileRegex = RegExp(
    r'\.(jpe?g|png|webp)$',
    caseSensitive: false,
  );

  String? _pickFolderPoster(List<DirectoryEntry> images) {
    if (images.isEmpty) return null;
    for (final img in images) {
      final lower = img.name.toLowerCase();
      if (lower.startsWith('a_al_') ||
          lower.contains('poster') ||
          lower.contains('cover') ||
          lower.contains('folder')) {
        return img.url;
      }
    }
    return images.first.url;
  }

  /// Lists folders and files in a single Open Directory URL.
  Future<List<DirectoryEntry>> listDirectory(
    String directoryUrl, {
    int timeoutMs = 4500,
    int? maxEntries,
  }) async {
    final normalizedDir =
        directoryUrl.endsWith('/') ? directoryUrl : '$directoryUrl/';
    final html = await transport.getText(normalizedDir, timeoutMs: timeoutMs);
    if (html == null || html.isEmpty) return const [];
    return parseDirectoryHtml(normalizedDir, html, maxEntries: maxEntries);
  }

  /// Parses Apache/Nginx directory index HTML into normalized [DirectoryEntry] items.
  List<DirectoryEntry> parseDirectoryHtml(
    String baseUrl,
    String html, {
    int? maxEntries,
  }) {
    final normalizedBase = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
    final baseUri = Uri.tryParse(normalizedBase);
    if (baseUri == null) return const [];

    final entries = <DirectoryEntry>[];
    final seenUrls = <String>{};

    for (final match in _anchorRegex.allMatches(html)) {
      if (maxEntries != null && entries.length >= maxEntries) break;

      final rawHref = (match.group(1) ?? '').trim();
      final rawText =
          (match.group(2) ?? '').replaceAll(RegExp(r'<[^>]+>'), '').trim();
      final trailing = (match.group(3) ?? '').trim();

      if (rawHref.isEmpty ||
          rawHref.startsWith('?') ||
          rawHref.startsWith('#') ||
          rawHref == '../' ||
          rawHref == '..' ||
          rawHref == '/') {
        continue;
      }
      if (rawText.toLowerCase().contains('parent directory')) continue;

      final resolved =
          baseUri.resolve(rawHref.replaceAll('&amp;', '&')).toString();
      if (!resolved.startsWith(baseUri.origin)) continue;
      // Avoid crawling up to parent paths like '/FILE--SERVER/' from a deeper path
      if (resolved.length <= normalizedBase.length &&
          normalizedBase.startsWith(resolved)) {
        continue;
      }
      if (!seenUrls.add(resolved)) continue;

      final isDir = rawHref.endsWith('/');
      var displayName = rawHref;
      try {
        displayName = Uri.decodeComponent(rawHref);
      } catch (_) {}
      if (displayName.endsWith('/')) {
        displayName = displayName.substring(0, displayName.length - 1);
      }
      if (displayName.contains('/')) {
        displayName = displayName.split('/').where((e) => e.isNotEmpty).last;
      }
      if (displayName.isEmpty) displayName = rawText;

      String? sizeLabel;
      final sizeMatch = _sizeRegex.firstMatch(trailing);
      if (!isDir && sizeMatch != null && sizeMatch.group(1) != '-') {
        sizeLabel = sizeMatch.group(1);
      }

      entries.add(
        DirectoryEntry(
          name: displayName,
          url: resolved,
          isDirectory: isDir,
          sizeLabel: sizeLabel,
        ),
      );
    }

    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  /// Performs a fast, bounded crawl of an Open Directory server to populate the
  /// unified catalog without overloading the BDIX host or freezing the UI.
  Future<List<MediaItem>> crawlQuickCatalog(
    BdixServer server, {
    int maxFolderFetches = 18,
    int maxItems = 64,
  }) async {
    final queue = <({String url, int depth, String folderHint})>[
      (url: server.baseUrl, depth: 0, folderHint: ''),
    ];
    final visited = <String>{};
    final items = <MediaItem>[];
    var fetches = 0;

    while (queue.isNotEmpty &&
        fetches < maxFolderFetches &&
        items.length < maxItems) {
      final current = queue.removeAt(0);
      final normalized =
          current.url.endsWith('/') ? current.url : '${current.url}/';
      if (!visited.add(normalized)) continue;

      fetches++;
      final entries = await listDirectory(
        normalized,
        timeoutMs: 2800,
        maxEntries: 250,
      );
      await Future<void>.delayed(Duration.zero);
      if (entries.isEmpty) continue;

      final videoEntries = <DirectoryEntry>[];
      final subEntries = <DirectoryEntry>[];
      final imageEntries = <DirectoryEntry>[];
      final subDirs = <DirectoryEntry>[];

      for (final e in entries) {
        if (e.isDirectory) {
          if (!_ignoredDirRegex.hasMatch(e.name)) {
            subDirs.add(e);
          }
        } else if (MediaFilenameParser.isVideoFile(e.name)) {
          videoEntries.add(e);
        } else if (MediaFilenameParser.isSubtitleFile(e.name)) {
          subEntries.add(e);
        } else if (_imageFileRegex.hasMatch(e.name)) {
          imageEntries.add(e);
        }
      }
      final folderPoster = _pickFolderPoster(imageEntries);

      for (final vid in videoEntries) {
        if (items.length >= maxItems) break;

        final parsed = MediaFilenameParser.parse(
          vid.name,
          categoryHint: current.folderHint,
        );
        final matchedSubs = subEntries.isEmpty
            ? const <DirectoryEntry>[]
            : SubtitleConverter.matchSubtitlesForVideo(vid.name, subEntries);
        final subTracks = matchedSubs
            .map(
              (s) => SubtitleTrack(
                label: SubtitleConverter.guessLanguageLabel(s.name),
                url: s.url,
              ),
            )
            .toList();

        final lowerHint = '${current.folderHint} ${vid.name}'.toLowerCase();
        final kind = lowerHint.contains('anime')
            ? MediaKind.anime
            : (parsed.season != null ||
                    parsed.episode != null ||
                    lowerHint.contains('series') ||
                    lowerHint.contains('tv show'))
                ? MediaKind.series
                : MediaKind.movie;

        final genres = _genresFromHint(current.folderHint, kind);

        items.add(
          MediaItem(
            id: 'dir_${server.hostLabel}_${vid.url.hashCode}',
            matchKey: parsed.matchKey,
            title: parsed.cleanTitle,
            rawTitle: vid.name,
            kind: kind,
            year: parsed.year,
            posterUrl: folderPoster,
            backdropUrl: folderPoster,
            genres: genres,
            audioLanguages: parsed.audioLanguages,
            isDubbed: parsed.isDubbed,
            hasSubtitles: parsed.hasEmbeddedSub || subTracks.isNotEmpty,
            quality: parsed.quality,
            isRecent: true,
            sources: [
              StreamSource(
                serverId: server.id,
                serverName: server.name,
                serverPingMs: server.pingMs,
                streamUrl: vid.url,
                quality: parsed.quality,
                codec: parsed.codec,
                releasePrint: parsed.releasePrint,
                fileSizeLabel: vid.sizeLabel,
                audioLanguages: parsed.audioLanguages,
                subtitles: subTracks,
              ),
            ],
            remoteServerId: server.id,
            detailLoaded: true,
          ),
        );
      }

      if (current.depth < 5 && subDirs.isNotEmpty) {
        subDirs.sort((a, b) => _dirPriority(b.name).compareTo(_dirPriority(a.name)));

        for (final dir in subDirs.take(4)) {
          final hint = current.folderHint.isEmpty
              ? dir.name
              : '${current.folderHint} / ${dir.name}';
          queue.add((url: dir.url, depth: current.depth + 1, folderHint: hint));
        }
      }
    }

    return items;
  }

  int _dirPriority(String name) {
    final l = name.toLowerCase();
    var score = 0;
    if (l.contains('2026')) score += 60;
    if (l.contains('2025')) score += 55;
    if (l.contains('2024')) score += 50;
    if (l.contains('2023') || l.contains('2022')) score += 40;
    if (l.contains('recent') || l.contains('new')) score += 38;
    if (l.contains('movie') || l.contains('series') || l.contains('anime')) {
      score += 32;
    }
    if (l.contains('english') ||
        l.contains('hindi') ||
        l.contains('bangla') ||
        l.contains('animation') ||
        l.contains('south')) {
      score += 24;
    }
    if (l.contains('file--server') || l.startsWith('ftp') || l.startsWith('disk')) {
      score += 20;
    }
    return score;
  }

  List<String> _genresFromHint(String hint, MediaKind kind) {
    final l = hint.toLowerCase();
    final genres = <String>{};
    if (l.contains('english')) genres.add('Hollywood');
    if (l.contains('hindi')) genres.add('Hindi');
    if (l.contains('bangla')) genres.add('Bangla');
    if (l.contains('south')) genres.add('South Indian');
    if (l.contains('animation')) genres.add('Animation');
    if (l.contains('anime')) genres.add('Anime');
    if (l.contains('foreign')) genres.add('Foreign');
    if (genres.isEmpty) {
      genres.add(kind == MediaKind.anime
          ? 'Anime'
          : (kind == MediaKind.series ? 'TV Series' : 'Cinema'));
    }
    return genres.toList();
  }
}
