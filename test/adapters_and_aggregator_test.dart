import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/services/adapters/circle_ftp_adapter.dart';
import 'package:scenix_h/services/adapters/open_directory_adapter.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTransport extends BdixTransport {
  _FakeTransport(this.responses);

  final Map<String, dynamic> responses;

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async {
    return responses[url];
  }

  @override
  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) async {
    final val = responses[url];
    return val is String ? val : null;
  }
}

void main() {
  const circleServer = BdixServer(
    id: 'http://new.circleftp.net',
    name: 'Circle FTP',
    baseUrl: 'http://new.circleftp.net',
    apiBaseUrl: 'http://new.circleftp.net:5000/api',
    type: BdixServerType.circleFtp,
    isAlive: true,
    pingMs: 28,
  );

  test('CircleFtpAdapter parses homepage, filters non-video, and hydrates series', () async {
    final fake = _FakeTransport({
      'http://new.circleftp.net:5000/api/home-page/getHomePagePosts': {
        'mostVisitedPosts': [
          {
            'id': 79708,
            'title': "The Devil's Hour (TV Series 2022-) [Multi Audio] [Hin+Eng]",
            'name': "The Devil's Hour",
            'image': 'poster.jpeg',
            'quality': '1080p',
            'type': 'series',
            'year': '2022',
            'categories': [
              {'id': 22, 'name': 'Dubbed TV Series & Shows'},
            ],
          },
          {
            'id': 999,
            'title': 'Office Software Pack',
            'name': 'Office Pack',
            'type': 'singleVideo',
            'categories': [
              {'id': 11, 'name': 'Software'},
            ],
          },
        ],
        'latestPost': [],
        'categoryPosts': [],
      },
      'http://new.circleftp.net:5000/api/posts?category=21&limit=16&order=desc': {'posts': []},
      'http://new.circleftp.net:5000/api/posts?category=20&limit=12&order=desc': {'posts': []},
      'http://new.circleftp.net:5000/api/posts?category=3&limit=12&order=desc': {'posts': []},
      'http://new.circleftp.net:5000/api/posts/79708': {
        'id': 79708,
        'type': 'series',
        'metaData': 'Thriller series',
        'view': 420,
        'content': [
          {
            'seasonName': 'Season 1',
            'episodes': [
              {
                'title': 'The Devils Hour.S1.E1',
                'link': 'http://ftp16.circleftp.net/S01E01.mkv',
              },
            ],
          },
        ],
      },
    });

    final adapter = CircleFtpAdapter(transport: fake);
    final items = await adapter.fetchCatalog(circleServer);

    // Software category must be filtered out
    expect(items.length, 1);
    expect(items.first.title, "The Devil's Hour");
    expect(items.first.isDubbed, isTrue);
    expect(items.first.isTrending, isTrue);
    expect(items.first.posterUrl, 'http://new.circleftp.net:5000/uploads/poster.jpeg');

    final hydrated = await adapter.hydrateDetail(circleServer, items.first);
    expect(hydrated.detailLoaded, isTrue);
    expect(hydrated.seasons.length, 1);
    expect(hydrated.seasons.first.episodes.first.sources.first.streamUrl,
        'http://ftp16.circleftp.net/S01E01.mkv');
  });

  test('OpenDirectoryAdapter parses Apache index HTML and sorts folders first', () {
    final adapter = OpenDirectoryAdapter(transport: BdixTransport());
    const html = '''
<html><body><pre>
<a href="../">../</a>
<a href="?C=N;O=D">Name</a>
<a href="Movie.2026.1080p.mkv">Movie.2026.1080p.mkv</a> 05-Dec-2026 10:00 1.4G
<a href="Anime/">Anime/</a> 05-Dec-2026 09:00 -
<a href="Movie.2026.1080p.srt">Movie.2026.1080p.srt</a> 05-Dec-2026 10:00 42K
</pre></body></html>
''';
    final entries = adapter.parseDirectoryHtml('http://146.196.48.10/', html);
    expect(entries.length, 3);
    expect(entries.first.isDirectory, isTrue);
    expect(entries.first.name, 'Anime');
    expect(entries[1].name, 'Movie.2026.1080p.mkv');
    expect(entries[1].sizeLabel, '1.4G');
  });

  test('CatalogAggregatorService merges identical titles across multiple BDIX servers', () {
    const a = MediaItem(
      id: 'srv1_avengers',
      matchKey: 'the_avengers_2012',
      title: 'The Avengers',
      kind: MediaKind.movie,
      year: '2012',
      sources: [
        StreamSource(
          serverId: 's1',
          serverName: 'Circle FTP',
          serverPingMs: 28,
          streamUrl: 'http://s1/avengers.mkv',
          quality: '1080p',
        ),
      ],
    );
    const b = MediaItem(
      id: 'srv2_avengers',
      matchKey: 'the_avengers_2012',
      title: 'The Avengers',
      kind: MediaKind.movie,
      year: '2012',
      isDubbed: true,
      hasSubtitles: true,
      sources: [
        StreamSource(
          serverId: 's2',
          serverName: '146.196.48.10',
          serverPingMs: 24,
          streamUrl: 'http://s2/avengers.mkv',
          quality: '720p',
        ),
      ],
    );

    final merged = CatalogAggregatorService.mergeMediaLists([a, b]);
    expect(merged.length, 1);
    expect(merged.first.sources.length, 2);
    // Sorted fastest ping first
    expect(merged.first.sources.first.serverName, '146.196.48.10');
    expect(merged.first.isDubbed, isTrue);
    expect(merged.first.hasSubtitles, isTrue);
  });

  test('OpenDirectoryAdapter ignores giant transcoding-temp .ts dirs without freezing',
      () async {
    final hugeChunks = List.generate(
      25000,
      (i) => '<a href="seg_$i.ts">seg_$i.ts</a>',
    ).join('\n');

    final fake = _FakeTransport({
      'http://146.196.48.10/':
          '<a href="EMBY-SERVER-TEMP-FILE/">EMBY-SERVER-TEMP-FILE/</a><a href="FILE--SERVER/">FILE--SERVER/</a>',
      'http://146.196.48.10/EMBY-SERVER-TEMP-FILE/':
          '<a href="transcoding-temp/">transcoding-temp/</a>',
      'http://146.196.48.10/EMBY-SERVER-TEMP-FILE/transcoding-temp/': hugeChunks,
      'http://146.196.48.10/FILE--SERVER/': '<a href="Movies/">Movies/</a>',
      'http://146.196.48.10/FILE--SERVER/Movies/':
          '<a href="Dune.2024.1080p.mkv">Dune.2024.1080p.mkv</a>',
    });

    final adapter = OpenDirectoryAdapter(transport: fake);
    final capped = adapter.parseDirectoryHtml(
      'http://146.196.48.10/EMBY-SERVER-TEMP-FILE/transcoding-temp/',
      hugeChunks,
      maxEntries: 250,
    );
    expect(capped.length, 250);

    const server = BdixServer(
      id: 'http://146.196.48.10',
      name: '146.196.48.10',
      baseUrl: 'http://146.196.48.10',
      type: BdixServerType.openDirectory,
      isAlive: true,
      pingMs: 36,
    );
    final sw = Stopwatch()..start();
    final items = await adapter.crawlQuickCatalog(server);
    sw.stop();

    expect(sw.elapsedMilliseconds, lessThan(200));
    expect(items.length, 1);
    expect(items.first.title, 'Dune');
  });

  test('CatalogAggregatorService merges fuzzy titles, seasons/episodes & keeps remakes apart',
      () {
    const avengersA = MediaItem(
      id: 's1_av',
      matchKey: 'the_avengers_2012',
      title: 'The Avengers',
      kind: MediaKind.movie,
      year: '2012',
      sources: [
        StreamSource(
          serverId: 's1',
          serverName: 'Server 1',
          serverPingMs: 45,
          streamUrl: 'http://s1/av.mkv',
        ),
      ],
    );
    const avengersB = MediaItem(
      id: 's2_av',
      matchKey: 'avengers',
      title: 'Avengers',
      kind: MediaKind.movie,
      sources: [
        StreamSource(
          serverId: 's2',
          serverName: 'Server 2',
          serverPingMs: 22,
          streamUrl: 'http://s2/av.mkv',
        ),
      ],
    );
    const dune1984 = MediaItem(
      id: 's1_d84',
      matchKey: 'dune_1984',
      title: 'Dune',
      kind: MediaKind.movie,
      year: '1984',
    );
    const dune2021 = MediaItem(
      id: 's2_d21',
      matchKey: 'dune_2021',
      title: 'Dune',
      kind: MediaKind.movie,
      year: '2021',
    );
    const seriesS1 = MediaItem(
      id: 's1_ser',
      matchKey: 'dark_2017',
      title: 'Dark',
      kind: MediaKind.series,
      year: '2017',
      seasons: [
        SeasonItem(
          seasonNumber: 1,
          title: 'Season 1',
          episodes: [
            EpisodeItem(
              episodeNumber: 1,
              title: 'Secrets',
              sources: [
                StreamSource(
                  serverId: 's1',
                  serverName: 'Server 1',
                  serverPingMs: 60,
                  streamUrl: 'http://s1/s01e01.mkv',
                ),
              ],
            ),
          ],
        ),
      ],
    );
    const seriesS2 = MediaItem(
      id: 's2_ser',
      matchKey: 'the_dark_2017',
      title: 'The Dark',
      kind: MediaKind.series,
      year: '2017',
      seasons: [
        SeasonItem(
          seasonNumber: 1,
          title: 'Season 1',
          episodes: [
            EpisodeItem(
              episodeNumber: 1,
              title: 'Secrets',
              sources: [
                StreamSource(
                  serverId: 's2',
                  serverName: 'Server 2',
                  serverPingMs: 25,
                  streamUrl: 'http://s2/s01e01.mkv',
                ),
              ],
            ),
          ],
        ),
      ],
    );

    final merged = CatalogAggregatorService.mergeMediaLists([
      avengersA,
      avengersB,
      dune1984,
      dune2021,
      seriesS1,
      seriesS2,
    ]);
    // Avengers merged (1), Dune 1984 & 2021 kept separate (2), Dark series merged (1) => 4
    expect(merged.length, 4);
    final mergedAv = merged.firstWhere((e) => e.title.contains('Avengers'));
    expect(mergedAv.sources.length, 2);
    expect(mergedAv.sources.first.serverName, 'Server 2');

    final mergedDark = merged.firstWhere((e) => e.kind == MediaKind.series);
    expect(mergedDark.seasons.first.episodes.first.sources.length, 2);
    expect(mergedDark.seasons.first.episodes.first.sources.first.serverPingMs, 25);
  });

  test('On-Demand Mirror Resolver finds matching streams on another active server',
      () async {
    const srv1 = BdixServer(
      id: 'http://srv1.bdix',
      name: 'Fast Dir',
      baseUrl: 'http://srv1.bdix',
      type: BdixServerType.openDirectory,
      isAlive: true,
      pingMs: 30,
    );
    const srv2 = BdixServer(
      id: 'http://srv2.bdix',
      name: 'Circle Mirror',
      baseUrl: 'http://srv2.bdix',
      apiBaseUrl: 'http://srv2.bdix:5000/api',
      type: BdixServerType.circleFtp,
      isAlive: true,
      pingMs: 20,
    );

    final fake = _FakeTransport({
      'http://srv2.bdix:5000/api/posts?searchTerm=Inception&limit=28': {
        'posts': [
          {
            'id': 501,
            'title': 'Inception (2010) 1080p Dual Audio',
            'name': 'Inception',
            'type': 'singleVideo',
            'year': '2010',
            'quality': '1080p',
            'categories': [
              {'id': 7, 'name': 'English & Foreign Hindi Dubbed Movies'},
            ],
          },
        ],
      },
      'http://srv2.bdix:5000/api/posts/501': {
        'id': 501,
        'type': 'singleVideo',
        'content': 'http://srv2.bdix/Inception.2010.1080p.mkv',
      },
    });

    const initialItem = MediaItem(
      id: 'dir_inception',
      matchKey: 'inception_2010',
      title: 'Inception',
      kind: MediaKind.movie,
      year: '2010',
      remoteServerId: 'http://srv1.bdix',
      detailLoaded: true,
      sources: [
        StreamSource(
          serverId: 'http://srv1.bdix',
          serverName: 'Fast Dir',
          serverPingMs: 30,
          streamUrl: 'http://srv1.bdix/Inception.720p.mkv',
          quality: '720p',
        ),
      ],
    );

    final agg = CatalogAggregatorService(transport: fake);
    final hydrated = await agg.hydrateItem(initialItem, [srv1, srv2]);

    expect(hydrated.sources.length, 2);
    expect(hydrated.sources.first.serverName, 'Circle Mirror');
    expect(
      hydrated.sources.first.streamUrl,
      'http://srv2.bdix/Inception.2010.1080p.mkv',
    );
    expect(hydrated.isDubbed, isTrue);
  });

  test('StorageService saves and reloads cached catalog with timestamp', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    const item = MediaItem(
      id: 'cached_1',
      matchKey: 'interstellar_2014',
      title: 'Interstellar',
      kind: MediaKind.movie,
      year: '2014',
      remoteRefs: [
        RemoteMediaRef(serverId: 'http://new.circleftp.net', postId: '42'),
      ],
    );

    await storage.saveCachedCatalog([item]);
    final loaded = await storage.loadCachedCatalog();

    expect(loaded.items.length, 1);
    expect(loaded.items.first.title, 'Interstellar');
    expect(loaded.items.first.allRemoteRefs.first.postId, '42');
    expect(loaded.cachedAt, isNotNull);
  });
}
