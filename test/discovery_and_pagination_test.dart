import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/providers/catalog_provider.dart';
import 'package:scenix_h/services/adapters/circle_ftp_adapter.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/discovery_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDiscoveryTransport extends BdixTransport {
  _FakeDiscoveryTransport(this.responses, {this.failingUrls = const {}});

  final Map<String, dynamic> responses;
  final Set<String> failingUrls;
  final List<String> requestedJsonUrls = [];

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async {
    requestedJsonUrls.add(url);
    if (failingUrls.contains(url)) {
      throw Exception('Simulated timeout');
    }
    return responses[url];
  }
}

void main() {
  test('AppSettings serializes tasteDiveApiKey & watchmodeApiKey and defaults to empty', () {
    const def = AppSettings();
    expect(def.tasteDiveApiKey, '');
    expect(def.watchmodeApiKey, '');

    final decoded = AppSettings.fromJson(
      const AppSettings(
        tasteDiveApiKey: 'demoTdKey',
        watchmodeApiKey: 'demoWmKey',
      ).toJson(),
    );
    expect(decoded.tasteDiveApiKey, 'demoTdKey');
    expect(decoded.watchmodeApiKey, 'demoWmKey');
  });

  test('DiscoveryService verifies Watchmode & TasteDive keys and reports 403/empty errors', () async {
    final transport = _FakeDiscoveryTransport({
      'https://api.watchmode.com/v1/search/?apiKey=demoWm&search_field=imdb_id&search_value=tt1375666':
          {
        'title_results': [
          {'id': 1182444, 'name': 'Inception'},
        ],
      },
      'https://tastedive.com/api/similar?q=Inception&type=movie&info=1&limit=2&k=demoTdUpper':
          {
        'Similar': {
          'Results': [
            {'Name': 'Interstellar', 'Type': 'movie'},
          ],
        },
      },
      'https://tastedive.com/api/similar?q=Inception&type=movie&info=1&limit=2&k=demoTdLower':
          {
        'similar': {
          'results': [
            {'name': 'Shutter Island', 'type': 'movie'},
          ],
        },
      },
    });
    final discovery = DiscoveryService(transport: transport);

    expect((await discovery.verifyWatchmodeKey('')).ok, isFalse);
    expect((await discovery.verifyWatchmodeKey('demoWm')).ok, isTrue);
    expect((await discovery.verifyWatchmodeKey('badWm')).ok, isFalse);

    expect((await discovery.verifyTasteDiveKey('')).ok, isFalse);
    expect((await discovery.verifyTasteDiveKey('demoTdUpper')).ok, isTrue);
    expect((await discovery.verifyTasteDiveKey('demoTdLower')).ok, isTrue);

    final blockedRes = await discovery.verifyTasteDiveKey('blocked403');
    expect(blockedRes.ok, isFalse);
    expect(blockedRes.message, contains('403'));
  });

  test('DiscoveryService parses TMDB Trending and Watchmode Releases with poster upgrade & dedup', () async {
    final transport = _FakeDiscoveryTransport({
      'https://api.themoviedb.org/3/trending/movie/week?api_key=demoTmdb': {
        'results': [
          {
            'id': 27205,
            'title': 'Inception',
            'poster_path': '/inception_p.jpg',
            'backdrop_path': '/inception_b.jpg',
            'overview': 'Dream within a dream.',
            'vote_average': 8.36,
            'release_date': '2010-07-16',
            'genre_ids': [28, 878],
          },
        ],
      },
      'https://api.themoviedb.org/3/trending/tv/week?api_key=demoTmdb': {
        'results': [
          {
            'id': 1396,
            'name': 'Breaking Bad',
            'poster_path': '/bb_p.jpg',
            'backdrop_path': '/bb_b.jpg',
            'overview': 'Chemistry teacher becomes kingpin.',
            'vote_average': 8.91,
            'first_air_date': '2008-01-20',
            'genre_ids': [18, 80],
          },
        ],
      },
      'https://api.watchmode.com/v1/releases/?apiKey=demoWm&limit=24': {
        'releases': [
          {
            'id': 3162071,
            'title': 'Selling Sunset',
            'type': 'tv_series',
            'imdb_id': 'tt9817298',
            'poster_url': 'https://image.tmdb.org/t/p/w185/sunset.jpg',
            'source_release_date': '2026-12-04',
            'source_name': 'Netflix',
          },
          {
            'id': 3162072,
            'title': 'Selling Sunset Duplicate',
            'type': 'tv_series',
            'imdb_id': 'tt9817298',
            'poster_url': 'https://image.tmdb.org/t/p/w185/sunset2.jpg',
            'source_release_date': '2026-12-04',
            'source_name': 'Prime Video',
          },
        ],
      },
    });
    final discovery = DiscoveryService(transport: transport);

    final trending = await discovery.fetchTmdbTrending('demoTmdb');
    expect(trending.length, 2);
    expect(trending[0].title, 'Inception');
    expect(trending[0].kind, MediaKind.movie);
    expect(trending[0].posterUrl, 'https://image.tmdb.org/t/p/w500/inception_p.jpg');
    expect(trending[0].backdropUrl, 'https://image.tmdb.org/t/p/w1280/inception_b.jpg');
    expect(trending[0].rating, 8.4);
    expect(trending[0].genres, ['Action', 'Sci-Fi']);

    expect(trending[1].title, 'Breaking Bad');
    expect(trending[1].kind, MediaKind.series);
    expect(trending[1].year, '2008');

    final releases = await discovery.fetchWatchmodeReleases('demoWm');
    expect(releases.length, 1);
    expect(releases.first.posterUrl, 'https://image.tmdb.org/t/p/w500/sunset.jpg');
    expect(releases.first.imdbId, 'tt9817298');
    expect(releases.first.genres, ['Netflix']);
    expect(releases.first.kind, MediaKind.series);
  });

  test('DiscoveryService fetches Watchmode insight with deduped sources, trailer & caching', () async {
    final transport = _FakeDiscoveryTransport({
      'https://api.watchmode.com/v1/search/?apiKey=demoWm&search_field=imdb_id&search_value=tt1375666':
          {
        'title_results': [
          {'id': 1182444, 'name': 'Inception', 'type': 'movie'},
        ],
      },
      'https://api.watchmode.com/v1/title/1182444/details/?apiKey=demoWm&append_to_response=sources':
          {
        'id': 1182444,
        'title': 'Inception',
        'trailer': 'https://www.youtube.com/watch?v=Jvurpf91omw',
        'critic_score': 80,
        'user_rating': 9.0,
        'sources': [
          {
            'name': 'Apple TV',
            'type': 'rent',
            'web_url': 'https://tv.apple.com/inception',
          },
          {
            'name': 'Netflix',
            'type': 'sub',
            'web_url': 'https://netflix.com/title/70131314',
          },
          {
            'name': 'Tubi',
            'type': 'free',
            'web_url': 'https://tubitv.com/movies/123',
          },
          {
            'name': 'Tubi',
            'type': 'free',
            'web_url': 'https://tubitv.com/movies/duplicate',
          },
          {
            'name': 'InvalidSource',
            'type': 'sub',
            'web_url': 'Deeplinks available for paid plans only.',
          },
        ],
      },
    });
    final discovery = DiscoveryService(transport: transport);
    const item = MediaItem(
      id: 'm_inc',
      matchKey: 'inception_2010',
      title: 'Inception',
      kind: MediaKind.movie,
      year: '2010',
      imdbId: 'tt1375666',
    );

    final insight = await discovery.fetchWatchmodeInsight(
      item: item,
      watchmodeApiKey: 'demoWm',
    );
    expect(insight, isNotNull);
    expect(insight!.trailerUrl, 'https://www.youtube.com/watch?v=Jvurpf91omw');
    expect(insight.criticScore, 80);
    expect(insight.sources.length, 3);
    expect(insight.sources.first.name, 'Tubi');
    expect(insight.sources[1].name, 'Netflix');
    expect(insight.sources[2].name, 'Apple TV');

    final beforeCount = transport.requestedJsonUrls.length;
    final cached = await discovery.fetchWatchmodeInsight(
      item: item,
      watchmodeApiKey: 'demoWm',
    );
    expect(cached!.criticScore, 80);
    expect(transport.requestedJsonUrls.length, beforeCount);
  });

  test('DiscoveryService fetches TasteDive suggestions and auto-falls back to TMDB on 403/empty', () async {
    final transport = _FakeDiscoveryTransport({
      'https://tastedive.com/api/similar?q=Inception&type=movie&info=1&limit=10&k=demoTd':
          {
        'Similar': {
          'Results': [
            {
              'Name': 'Shutter Island',
              'Type': 'movie',
              'wTeaser': 'A U.S. Marshal investigates a psychiatric facility.',
              'yUrl': 'https://www.youtube.com/watch?v=5iaYLCiq5RM',
            },
          ],
        },
      },
      'https://api.themoviedb.org/3/search/movie?api_key=demoTmdb&query=The%20Prestige':
          {
        'results': [
          {'id': 1124, 'title': 'The Prestige', 'release_date': '2006-10-19'},
        ],
      },
      'https://api.themoviedb.org/3/movie/1124/recommendations?api_key=demoTmdb':
          {
        'results': [
          {
            'id': 77,
            'title': 'Memento',
            'release_date': '2000-10-11',
            'poster_path': '/memento.jpg',
            'vote_average': 8.2,
            'overview': 'Short-term memory loss thriller.',
          },
        ],
      },
    });
    final discovery = DiscoveryService(transport: transport);

    final tdResults = await discovery.fetchSimilarTitles(
      item: const MediaItem(
        id: 'm1',
        matchKey: 'inception_2010',
        title: 'Inception',
        kind: MediaKind.movie,
      ),
      tasteDiveApiKey: 'demoTd',
      tmdbApiKey: 'demoTmdb',
    );
    expect(tdResults.length, 1);
    expect(tdResults.first.sourceLabel, 'TasteDive');
    expect(tdResults.first.title, 'Shutter Island');
    expect(
      tdResults.first.trailerUrl,
      'https://www.youtube.com/watch?v=5iaYLCiq5RM',
    );

    // When TasteDive returns null (e.g. 403 Cloudflare), falls back to TMDB
    final fallbackResults = await discovery.fetchSimilarTitles(
      item: const MediaItem(
        id: 'm2',
        matchKey: 'the_prestige_2006',
        title: 'The Prestige',
        kind: MediaKind.movie,
        year: '2006',
      ),
      tasteDiveApiKey: 'blockedKey',
      tmdbApiKey: 'demoTmdb',
    );
    expect(fallbackResults.length, 1);
    expect(fallbackResults.first.sourceLabel, 'TMDB');
    expect(fallbackResults.first.title, 'Memento');
    expect(
      fallbackResults.first.posterUrl,
      'https://image.tmdb.org/t/p/w500/memento.jpg',
    );
    expect(fallbackResults.first.rating, 8.2);
  });

  test('CircleFtpAdapter.fetchPage, CatalogProvider.loadMoreFromServers & refreshDiscovery overlay BDIX streams cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();

    const circleServer = BdixServer(
      id: 'http://new.circleftp.net',
      name: 'Circle FTP',
      baseUrl: 'http://new.circleftp.net',
      apiBaseUrl: 'http://new.circleftp.net:5000/api',
      type: BdixServerType.circleFtp,
      isAlive: true,
      pingMs: 18,
    );

    final transport = _FakeDiscoveryTransport({
      'http://new.circleftp.net:5000/api/home-page/getHomePagePosts': {
        'mostVisitedPosts': [
          {
            'id': 101,
            'title': 'Inception (2010) 1080p',
            'name': 'Inception',
            'year': '2010',
            'type': 'singleVideo',
            'image': 'inc.jpg',
            'categories': [
              {'id': 1, 'name': 'English Movies'},
            ],
          },
        ],
        'latestPost': [],
        'categoryPosts': [],
      },
      'http://new.circleftp.net:5000/api/posts?limit=60&page=4&order=desc': {
        'posts': [
          {
            'id': 202,
            'title': 'Tenet (2020) 1080p',
            'name': 'Tenet',
            'year': '2020',
            'type': 'singleVideo',
            'image': 'tenet.jpg',
            'categories': [
              {'id': 1, 'name': 'English Movies'},
            ],
          },
        ],
      },
      'https://api.themoviedb.org/3/trending/movie/week?api_key=demoTmdb': {
        'results': [
          {
            'id': 27205,
            'title': 'Inception',
            'poster_path': '/tmdb_inc.jpg',
            'backdrop_path': '/tmdb_inc_bg.jpg',
            'vote_average': 8.4,
            'release_date': '2010-07-16',
          },
          {
            'id': 99999,
            'title': 'Avatar: Fire and Ash',
            'poster_path': '/avatar3.jpg',
            'vote_average': 7.9,
            'release_date': '2025-12-19',
          },
        ],
      },
    });

    final adapter = CircleFtpAdapter(transport: transport);
    final page4 = await adapter.fetchPage(circleServer, page: 4);
    expect(page4.length, 1);
    expect(page4.first.title, 'Tenet');

    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    addTearDown(catalogProv.dispose);

    await catalogProv.refreshCatalog(
      const [circleServer],
      enrichMissingPosters: false,
    );
    expect(catalogProv.items.length, 1);
    expect(catalogProv.nextBdixPage, 4);

    final added = await catalogProv.loadMoreFromServers(
      const [circleServer],
      enrichMissingPosters: false,
    );
    expect(added, 1);
    expect(catalogProv.items.length, 2);
    expect(catalogProv.nextBdixPage, 5);

    await catalogProv.refreshDiscovery(tmdbApiKey: 'demoTmdb');
    expect(catalogProv.tmdbTrending.length, 2);
    final matchedInception =
        catalogProv.tmdbTrending.firstWhere((e) => e.title == 'Inception');
    // Matched Inception retains its playable CircleFTP server ref & local BDIX poster
    expect(matchedInception.remoteServerId, 'http://new.circleftp.net');
    expect(
      matchedInception.posterUrl,
      'http://new.circleftp.net:5000/uploads/inc.jpg',
    );
    expect(
      matchedInception.backdropUrl,
      'https://image.tmdb.org/t/p/w1280/tmdb_inc_bg.jpg',
    );
    expect(matchedInception.rating, 8.4);

    // Non-BDIX TMDB discovery card keeps TMDB metadata & remoteSources empty
    final nonBdix = catalogProv.tmdbTrending
        .firstWhere((e) => e.title == 'Avatar: Fire and Ash');
    expect(nonBdix.remoteServerId, isNull);
    expect(nonBdix.sources, isEmpty);
  });

  test('CircleFtpAdapter.fetchPageWithMeta routes categories for Anime, Series, Movies & Genres with totals', () async {
    const circleServer = BdixServer(
      id: 'http://new.circleftp.net',
      name: 'Circle FTP',
      baseUrl: 'http://new.circleftp.net',
      apiBaseUrl: 'http://new.circleftp.net:5000/api',
      type: BdixServerType.circleFtp,
      isAlive: true,
      pingMs: 18,
    );

    final transport = _FakeDiscoveryTransport({
      'http://new.circleftp.net:5000/api/posts?category=21&limit=60&page=2&order=desc':
          {
        'pagination': {'total': 2293, 'pages': 39, 'active': 2},
        'posts': [
          {
            'id': 501,
            'title': 'Solo Leveling (2024)',
            'name': 'Solo Leveling',
            'year': '2024',
            'type': 'series',
            'categories': [
              {'id': 21, 'name': 'English & Foreign Anime Series'},
            ],
          },
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=9&limit=30&page=1&order=desc':
          {
        'pagination': {'total': 800, 'pages': 27},
        'posts': [
          {
            'id': 502,
            'title': 'Severance (2022)',
            'name': 'Severance',
            'type': 'series',
          },
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=22&limit=30&page=1&order=desc':
          {
        'pagination': {'total': 300, 'pages': 10},
        'posts': [
          {
            'id': 503,
            'title': 'Money Heist (2017)',
            'name': 'Money Heist',
            'type': 'series',
          },
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=6&limit=20&page=1&order=desc':
          {
        'pagination': {'total': 5000, 'pages': 250},
        'posts': [
          {'id': 504, 'title': 'Gladiator II (2024)', 'name': 'Gladiator II'},
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=2&limit=20&page=1&order=desc':
          {
        'pagination': {'total': 2000, 'pages': 100},
        'posts': [],
      },
      'http://new.circleftp.net:5000/api/posts?category=7&limit=20&page=1&order=desc':
          {
        'pagination': {'total': 1200, 'pages': 60},
        'posts': [],
      },
      'http://new.circleftp.net:5000/api/posts?category=4&limit=30&page=1&order=desc':
          {
        'pagination': {'total': 900, 'pages': 30},
        'posts': [
          {'id': 505, 'title': 'Pushpa 2 (2024)', 'name': 'Pushpa 2'},
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=3&limit=30&page=1&order=desc':
          {
        'pagination': {'total': 400, 'pages': 14},
        'posts': [],
      },
    });

    final adapter = CircleFtpAdapter(transport: transport);

    final animePage = await adapter.fetchPageWithMeta(
      circleServer,
      page: 2,
      kindFilter: MediaKind.anime,
    );
    expect(animePage.items.length, 1);
    expect(animePage.items.first.title, 'Solo Leveling');
    expect(animePage.totalAvailable, 2293);
    expect(animePage.hasMore, isTrue);

    final seriesPage = await adapter.fetchPageWithMeta(
      circleServer,
      page: 1,
      kindFilter: MediaKind.series,
    );
    expect(seriesPage.items.length, 2);
    expect(seriesPage.totalAvailable, 1100);
    expect(seriesPage.hasMore, isTrue);

    final moviePage = await adapter.fetchPageWithMeta(
      circleServer,
      page: 1,
      kindFilter: MediaKind.movie,
    );
    expect(moviePage.items.length, 1);
    expect(moviePage.items.first.title, 'Gladiator II');
    expect(moviePage.totalAvailable, 8200);

    final southPage = await adapter.fetchPageWithMeta(
      circleServer,
      page: 1,
      kindFilter: MediaKind.movie,
      genreHint: 'South Indian',
    );
    expect(southPage.items.length, 1);
    expect(southPage.items.first.title, 'Pushpa 2');
    expect(southPage.totalAvailable, 1300);
  });

  test('CatalogProvider.loadMoreFromServers scopes pagination per kindFilter, deduplicates via O(1) index & respects exhausted flag', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    const circleServer = BdixServer(
      id: 'http://new.circleftp.net',
      name: 'Circle FTP',
      baseUrl: 'http://new.circleftp.net',
      apiBaseUrl: 'http://new.circleftp.net:5000/api',
      type: BdixServerType.circleFtp,
      isAlive: true,
      pingMs: 18,
    );

    final transport = _FakeDiscoveryTransport({
      'http://new.circleftp.net:5000/api/posts?limit=60&page=1&order=desc': {
        'pagination': {'total': 54138, 'pages': 903},
        'posts': [
          {
            'id': 601,
            'title': 'Attack on Titan (2013)',
            'name': 'Attack on Titan',
            'year': '2013',
            'type': 'series',
            'categories': [
              {'id': 21, 'name': 'English & Foreign Anime Series'},
            ],
          },
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=21&limit=60&page=2&order=desc':
          {
        'pagination': {'total': 2293, 'pages': 3},
        'posts': [
          // Duplicate already in catalog — should merge without inflating item count
          {
            'id': 601,
            'title': 'Attack on Titan (2013)',
            'name': 'Attack on Titan',
            'year': '2013',
            'type': 'series',
            'categories': [
              {'id': 21, 'name': 'English & Foreign Anime Series'},
            ],
          },
          {
            'id': 602,
            'title': 'Jujutsu Kaisen (2020)',
            'name': 'Jujutsu Kaisen',
            'year': '2020',
            'type': 'series',
            'categories': [
              {'id': 21, 'name': 'English & Foreign Anime Series'},
            ],
          },
        ],
      },
      'http://new.circleftp.net:5000/api/posts?category=21&limit=60&page=3&order=desc':
          {
        'pagination': {'total': 2293, 'pages': 3},
        'posts': [
          {
            'id': 603,
            'title': 'Frieren (2023)',
            'name': 'Frieren',
            'year': '2023',
            'type': 'series',
            'categories': [
              {'id': 21, 'name': 'English & Foreign Anime Series'},
            ],
          },
        ],
      },
    });

    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    addTearDown(catalogProv.dispose);

    await catalogProv.refreshCatalog(
      const [circleServer],
      enrichMissingPosters: false,
    );
    expect(catalogProv.items.length, 1);
    expect(catalogProv.remoteTotalFor(), 54138);
    expect(catalogProv.nextPageFor(kind: MediaKind.anime), 2);

    final added2 = await catalogProv.loadMoreFromServers(
      const [circleServer],
      kindFilter: MediaKind.anime,
      enrichMissingPosters: false,
    );
    expect(added2, 1);
    expect(catalogProv.items.length, 2);
    expect(catalogProv.nextPageFor(kind: MediaKind.anime), 3);
    expect(catalogProv.remoteTotalFor(kind: MediaKind.anime), 2293);
    expect(catalogProv.isScopeExhausted(kind: MediaKind.anime), isFalse);

    final added3 = await catalogProv.loadMoreFromServers(
      const [circleServer],
      kindFilter: MediaKind.anime,
      enrichMissingPosters: false,
    );
    expect(added3, 1);
    expect(catalogProv.items.length, 3);
    expect(catalogProv.isScopeExhausted(kind: MediaKind.anime), isTrue);

    final callsBeforeExhausted = transport.requestedJsonUrls.length;
    final addedAfter = await catalogProv.loadMoreFromServers(
      const [circleServer],
      kindFilter: MediaKind.anime,
      enrichMissingPosters: false,
    );
    expect(addedAfter, 0);
    expect(transport.requestedJsonUrls.length, callsBeforeExhausted);
  });

  test('DiscoveryService.fetchSimilarTitles enriches TasteDive results with TMDB posters, years & ratings', () async {
    final transport = _FakeDiscoveryTransport({
      'https://tastedive.com/api/similar?q=Inception&type=movie&info=1&limit=10&k=demoTd':
          {
        'Similar': {
          'Results': [
            {
              'Name': 'Interstellar',
              'Type': 'movie',
              'wTeaser': 'Space-time rescue mission.',
              'yUrl': 'https://www.youtube.com/watch?v=zSWdZVtXT7E',
            },
          ],
        },
      },
      'https://api.themoviedb.org/3/search/movie?api_key=demoTmdb&query=Interstellar':
          {
        'results': [
          {
            'id': 157336,
            'title': 'Interstellar',
            'poster_path': '/interstellar_p.jpg',
            'release_date': '2014-11-05',
            'vote_average': 8.42,
          },
        ],
      },
    });
    final discovery = DiscoveryService(transport: transport);

    final enriched = await discovery.fetchSimilarTitles(
      item: const MediaItem(
        id: 'm_inc',
        matchKey: 'inception_2010',
        title: 'Inception',
        kind: MediaKind.movie,
      ),
      tasteDiveApiKey: 'demoTd',
      tmdbApiKey: 'demoTmdb',
    );
    expect(enriched.length, 1);
    expect(enriched.first.sourceLabel, 'TasteDive');
    expect(
      enriched.first.posterUrl,
      'https://image.tmdb.org/t/p/w500/interstellar_p.jpg',
    );
    expect(enriched.first.year, '2014');
    expect(enriched.first.rating, 8.4);
    expect(
      enriched.first.trailerUrl,
      'https://www.youtube.com/watch?v=zSWdZVtXT7E',
    );
  });

  test('DiscoveryService.fetchTmdbSuggestions filters persons, deduplicates, formats & caches', () async {
    final transport = _FakeDiscoveryTransport({
      'https://api.themoviedb.org/3/search/multi?api_key=demoTmdb&query=Inter&include_adult=false':
          {
        'results': [
          {'media_type': 'person', 'name': 'Christopher Nolan'},
          {
            'media_type': 'movie',
            'title': 'Interstellar',
            'poster_path': '/inter_p.jpg',
            'release_date': '2014-11-05',
            'vote_average': 8.44,
            'overview': 'Space mission.',
          },
          {
            'media_type': 'movie',
            'title': 'Interstellar',
            'poster_path': '/dup.jpg',
          },
          {
            'media_type': 'tv',
            'name': 'Interview with the Vampire',
            'poster_path': '/iwv.jpg',
            'first_air_date': '2022-10-02',
            'vote_average': 7.5,
          },
        ],
      },
    });
    final discovery = DiscoveryService(transport: transport);

    expect(
      await discovery.fetchTmdbSuggestions('I', tmdbApiKey: 'demoTmdb'),
      isEmpty,
    );

    final hits =
        await discovery.fetchTmdbSuggestions('Inter', tmdbApiKey: 'demoTmdb');
    expect(hits.length, 2);
    expect(hits[0].title, 'Interstellar');
    expect(hits[0].kind, MediaKind.movie);
    expect(hits[0].year, '2014');
    expect(hits[0].rating, 8.4);
    expect(hits[0].posterUrl, 'https://image.tmdb.org/t/p/w500/inter_p.jpg');
    expect(hits[1].title, 'Interview with the Vampire');
    expect(hits[1].kind, MediaKind.series);

    final reqCount = transport.requestedJsonUrls.length;
    final cached =
        await discovery.fetchTmdbSuggestions(' inter ', tmdbApiKey: 'demoTmdb');
    expect(cached.length, 2);
    expect(transport.requestedJsonUrls.length, reqCount);
  });

  test('CatalogAggregatorService.fetchNextPageWithMeta streams fast batches, cools down failing servers, and avoids duplicates', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    const fastCircle = BdixServer(
      id: 'http://new.circleftp.net',
      name: 'Circle FTP',
      baseUrl: 'http://new.circleftp.net',
      apiBaseUrl: 'http://new.circleftp.net:5000/api',
      type: BdixServerType.circleFtp,
      isAlive: true,
      pingMs: 18,
    );
    const brokenWp = BdixServer(
      id: 'http://slow.wp.local',
      name: 'Slow WP',
      baseUrl: 'http://slow.wp.local',
      apiBaseUrl: 'http://slow.wp.local/wp-json/wp/v2',
      type: BdixServerType.wordPressDooPlay,
      isAlive: true,
      pingMs: 120,
    );

    final transport = _FakeDiscoveryTransport(
      {
        'http://new.circleftp.net:5000/api/posts?limit=60&page=4&order=desc': {
          'pagination': {'total': 54138, 'pages': 903},
          'posts': [
            {
              'id': 801,
              'title': 'Dune: Part Two (2024)',
              'name': 'Dune: Part Two',
              'year': '2024',
              'type': 'singleVideo',
            },
          ],
        },
      },
      failingUrls: {
        'http://slow.wp.local/wp-json/wp/v2/movies?per_page=30&page=4&_embed=1',
      },
    );

    final aggregator = CatalogAggregatorService(transport: transport);
    final streamedBatches = <List<MediaItem>>[];

    final metaRes = await aggregator.fetchNextPageWithMeta(
      const [fastCircle, brokenWp],
      page: 4,
      onServerBatch: streamedBatches.add,
    );
    expect(streamedBatches.length, 1);
    expect(streamedBatches.first.single.title, 'Dune: Part Two');
    expect(metaRes.items.length, 1);
    expect(aggregator.healthGuard.isAvailable(fastCircle.id), isTrue);
    expect(aggregator.healthGuard.isAvailable(brokenWp.id), isFalse);

    final catalogProv = CatalogProvider(aggregator: aggregator, storage: storage);
    addTearDown(catalogProv.dispose);
    final added = await catalogProv.loadMoreFromServers(
      const [fastCircle, brokenWp],
    );
    expect(added, 1);
    expect(catalogProv.items.length, 1);
  });
}
