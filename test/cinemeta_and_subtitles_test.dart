import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/providers/catalog_provider.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/metadata_enricher_service.dart';
import 'package:scenix_h/services/online_subtitle_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMetaTransport extends BdixTransport {
  _FakeMetaTransport(this.responses);

  final Map<String, dynamic> responses;
  int getCount = 0;
  final List<String> requestedUrls = [];

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async {
    getCount++;
    requestedUrls.add(url);
    return responses[url];
  }
}

void main() {
  test('MetadataEnricherService.pickBestCinemetaMatch prevents false year-only matches', () {
    final candidates = [
      {
        'id': 'tt0000001',
        'name': 'Jeevan Ya Bheema Con',
        'releaseInfo': '2024',
      },
      {
        'id': 'tt0000002',
        'name': 'Jeevan Bheema Yojana',
        'releaseInfo': '2024',
      },
    ];

    final match = MetadataEnricherService.pickBestCinemetaMatch(
      candidates,
      'Jeevan Bheema Yojana',
      year: '2024',
    );
    expect(match, isNotNull);
    expect(match!['id'], 'tt0000002');

    final mismatch = MetadataEnricherService.pickBestCinemetaMatch(
      candidates,
      'Completely Unrelated Title',
      year: '2024',
    );
    expect(mismatch, isNull);
  });

  test('MetadataEnricherService enriches IMDb rating, cast, directors, and upgrades http posters', () async {
    final transport = _FakeMetaTransport({
      'https://v3-cinemeta.strem.io/catalog/movie/top/search=Inception.json': {
        'metas': [
          {
            'id': 'tt1375666',
            'name': 'Inception',
            'releaseInfo': '2010',
          },
        ],
      },
      'https://v3-cinemeta.strem.io/meta/movie/tt1375666.json': {
        'meta': {
          'id': 'tt1375666',
          'name': 'Inception',
          'releaseInfo': '2010',
          'poster': 'http://images.metahub.space/poster/small/tt1375666/img',
          'background': 'http://images.metahub.space/background/medium/tt1375666/img',
          'imdbRating': '8.8',
          'runtime': '148 min',
          'description': 'A thief who steals corporate secrets through dream-sharing.',
          'genres': ['Action', 'Sci-Fi'],
          'director': ['Christopher Nolan'],
          'cast': ['Leonardo DiCaprio', 'Joseph Gordon-Levitt'],
        },
      },
    });

    final enricher = MetadataEnricherService(transport: transport);
    const raw = MediaItem(
      id: 'm1',
      matchKey: 'inception_2010',
      title: 'Inception',
      kind: MediaKind.movie,
      year: '2010',
    );

    final enriched = await enricher.enrichIfNeeded(raw, ensureImdbMetadata: true);
    expect(enriched.imdbId, 'tt1375666');
    expect(enriched.rating, 8.8);
    expect(enriched.posterUrl,
        'https://images.metahub.space/poster/small/tt1375666/img');
    expect(enriched.backdropUrl,
        'https://images.metahub.space/background/medium/tt1375666/img');
    expect(enriched.directors, ['Christopher Nolan']);
    expect(enriched.cast, ['Leonardo DiCaprio', 'Joseph Gordon-Levitt']);
    expect(enriched.watchTime, '148 min');
  });

  test('OnlineSubtitleService fetches Bangla, English & Hindi subs, prioritizes pref, and caches', () async {
    final transport = _FakeMetaTransport({
      'https://opensubtitles-v3.strem.io/subtitles/series/tt0944947:1:2.json': {
        'subtitles': [
          {'lang': 'spa', 'url': 'https://subs/es.srt'},
          {'lang': 'eng', 'url': 'https://subs/en1.srt'},
          {'lang': 'ben', 'url': 'https://subs/bn1.srt'},
          {'lang': 'hin', 'url': 'https://subs/hi1.srt'},
          {'lang': 'ben', 'url': 'https://subs/bn2.srt'},
          {'lang': 'ben', 'url': 'https://subs/bn3.srt'},
        ],
      },
    });

    final service = OnlineSubtitleService(transport: transport);
    final subs = await service.fetchSubtitles(
      imdbId: 'tt0944947',
      kind: MediaKind.series,
      season: 1,
      episode: 2,
      preferredLang: 'ben',
    );

    // Preferred language (`ben`) first, capped at 2 per language; `spa` ignored
    expect(subs.length, 4);
    expect(subs.first.languageCode, 'ben');
    expect(subs.first.label, 'বাংলা · Online');
    expect(subs[1].label, 'বাংলা 2 · Online');
    expect(subs[2].languageCode, 'eng');
    expect(subs[3].languageCode, 'hin');

    // Second call hits memory cache without triggering extra HTTP call
    final before = transport.getCount;
    final cachedSubs = await service.fetchSubtitles(
      imdbId: 'tt0944947',
      kind: MediaKind.series,
      season: 1,
      episode: 2,
      preferredLang: 'ben',
    );
    expect(cachedSubs.length, 4);
    expect(transport.getCount, before);

    final disabled = await service.fetchSubtitles(
      imdbId: 'tt0944947',
      kind: MediaKind.series,
      preferredLang: 'off',
    );
    expect(disabled, isEmpty);
  });

  test('MetadataEnricherService.normalizeTmdbApiKey extracts v3 key from JWT and preserves plain keys', () {
    final header = base64Url.encode(utf8.encode('{"alg":"HS256"}'));
    final payload = base64Url.encode(utf8.encode('{"aud":"samplekey123"}'));
    final jwt = '$header.$payload.sigpart';

    expect(MetadataEnricherService.normalizeTmdbApiKey(jwt), 'samplekey123');
    expect(
      MetadataEnricherService.normalizeTmdbApiKey('  plainv3key999  '),
      'plainv3key999',
    );
  });

  test('TMDB enriches poster/backdrop/cast and OMDb refines official IMDb rating cleanly', () async {
    final transport = _FakeMetaTransport({
      'https://api.themoviedb.org/3/search/movie?api_key=samplekey123&query=Dune&year=2021':
          {
        'results': [
          {
            'id': 438631,
            'title': 'Dune',
            'release_date': '2021-09-15',
            'vote_average': 7.8,
          },
        ],
      },
      'https://api.themoviedb.org/3/movie/438631?api_key=samplekey123&append_to_response=external_ids,credits':
          {
        'id': 438631,
        'title': 'Dune',
        'poster_path': '/dune_poster.jpg',
        'backdrop_path': '/dune_backdrop.jpg',
        'overview': 'Paul Atreides arrives on Arrakis.',
        'vote_average': 7.8,
        'runtime': 155,
        'external_ids': {'imdb_id': 'tt1160419'},
        'genres': [
          {'name': 'Sci-Fi'},
        ],
        'credits': {
          'cast': [
            {'name': 'Timothee Chalamet'},
            {'name': 'Rebecca Ferguson'},
          ],
          'crew': [
            {'name': 'Denis Villeneuve', 'job': 'Director'},
          ],
        },
      },
      'https://www.omdbapi.com/?i=tt1160419&plot=short&apikey=omdbdemo': {
        'Response': 'True',
        'imdbID': 'tt1160419',
        'Poster': 'http://img.omdb/dune.jpg',
        'Plot': 'Official OMDb plot.',
        'imdbRating': '8.0',
        'Runtime': '155 min',
        'Genre': 'Action, Adventure, Sci-Fi',
        'Actors': 'Timothee Chalamet, Rebecca Ferguson',
        'Director': 'Denis Villeneuve',
      },
    });

    final enricher = MetadataEnricherService(transport: transport);
    const raw = MediaItem(
      id: 'm_dune',
      matchKey: 'dune_2021',
      title: 'Dune',
      kind: MediaKind.movie,
      year: '2021',
    );

    final enriched = await enricher.enrichIfNeeded(
      raw,
      tmdbApiKey: 'samplekey123',
      omdbApiKey: 'omdbdemo',
      ensureImdbMetadata: true,
      refineImdbRating: true,
    );

    expect(enriched.imdbId, 'tt1160419');
    expect(enriched.posterUrl, 'https://image.tmdb.org/t/p/w500/dune_poster.jpg');
    expect(
      enriched.backdropUrl,
      'https://image.tmdb.org/t/p/w1280/dune_backdrop.jpg',
    );
    expect(enriched.rating, 8.0);
    expect(enriched.watchTime, '155 min');
    expect(enriched.cast, ['Timothee Chalamet', 'Rebecca Ferguson']);
    expect(enriched.directors, ['Denis Villeneuve']);
  });

  test('OMDb fallback rescues poster-less item with yearless retry while preserving BDIX poster', () async {
    final transport = _FakeMetaTransport({
      'https://www.omdbapi.com/?t=The%20Bluff&type=movie&plot=short&apikey=omdbdemo':
          {
        'Response': 'True',
        'imdbID': 'tt14181714',
        'Poster': 'http://posters.example/thebluff.jpg',
        'Plot': 'N/A',
        'imdbRating': '7.2',
        'Runtime': '112 min',
        'Genre': 'Action, Thriller',
        'Actors': 'Priyanka Chopra, Karl Urban',
        'Director': 'Frank E. Flowers',
      },
    });

    final enricher = MetadataEnricherService(transport: transport);
    const noPoster = MediaItem(
      id: 'od_1',
      matchKey: 'thebluff_2026',
      title: 'The Bluff',
      kind: MediaKind.movie,
      year: '2026',
    );

    final rescued = await enricher.enrichIfNeeded(
      noPoster,
      omdbApiKey: 'omdbdemo',
      ensureImdbMetadata: true,
    );
    expect(rescued.imdbId, 'tt14181714');
    expect(rescued.posterUrl, 'https://posters.example/thebluff.jpg');
    expect(rescued.overview, isNull);
    expect(rescued.rating, 7.2);

    const existingBdixPoster = MediaItem(
      id: 'od_2',
      matchKey: 'thebluff_2026',
      title: 'The Bluff',
      kind: MediaKind.movie,
      year: '2026',
      posterUrl: 'http://10.16.100.244/posters/bluff.jpg',
    );
    final preserved = await enricher.enrichIfNeeded(
      existingBdixPoster,
      omdbApiKey: 'omdbdemo',
      ensureImdbMetadata: true,
    );
    expect(preserved.posterUrl, 'http://10.16.100.244/posters/bluff.jpg');
    expect(preserved.imdbId, 'tt14181714');
  });

  test('AppSettings serializes omdbApiKey and keeps both keys empty by default', () {
    const def = AppSettings();
    expect(def.tmdbApiKey, '');
    expect(def.omdbApiKey, '');

    final decoded = AppSettings.fromJson(
      const AppSettings(
        tmdbApiKey: 'demoTmdb',
        omdbApiKey: 'demoOmdb',
      ).toJson(),
    );
    expect(decoded.tmdbApiKey, 'demoTmdb');
    expect(decoded.omdbApiKey, 'demoOmdb');
  });

  test('verifyTmdbKey validates plain v3 keys and JWT tokens and handles invalid/empty inputs', () async {
    final transport = _FakeMetaTransport({
      'https://api.themoviedb.org/3/configuration?api_key=samplekey123': {
        'images': {'base_url': 'http://image.tmdb.org/t/p/'},
      },
      'https://api.themoviedb.org/3/configuration?api_key=msgkey': {
        'status_code': 7,
        'status_message': 'Invalid API key: You must be granted a valid key.',
      },
    });
    final enricher = MetadataEnricherService(transport: transport);

    final emptyRes = await enricher.verifyTmdbKey('   ');
    expect(emptyRes.ok, isFalse);

    final v3Res = await enricher.verifyTmdbKey('samplekey123');
    expect(v3Res.ok, isTrue);

    final header = base64Url.encode(utf8.encode('{"alg":"HS256"}'));
    final payload = base64Url.encode(utf8.encode('{"aud":"samplekey123"}'));
    final jwt = '$header.$payload.sigpart';
    final jwtRes = await enricher.verifyTmdbKey(jwt);
    expect(jwtRes.ok, isTrue);
    expect(
      transport.requestedUrls.last,
      'https://api.themoviedb.org/3/configuration?api_key=samplekey123',
    );

    final nullRes = await enricher.verifyTmdbKey('badkey');
    expect(nullRes.ok, isFalse);

    final msgRes = await enricher.verifyTmdbKey('msgkey');
    expect(msgRes.ok, isFalse);
    expect(msgRes.message, contains('Invalid API key'));
  });

  test('verifyOmdbKey validates Response True and surfaces Error or 401 failures', () async {
    final transport = _FakeMetaTransport({
      'https://www.omdbapi.com/?i=tt1375666&apikey=omdbdemo': {
        'Response': 'True',
        'Title': 'Inception',
      },
      'https://www.omdbapi.com/?i=tt1375666&apikey=badomdb': {
        'Response': 'False',
        'Error': 'Invalid API key!',
      },
    });
    final enricher = MetadataEnricherService(transport: transport);

    final emptyRes = await enricher.verifyOmdbKey('');
    expect(emptyRes.ok, isFalse);

    final okRes = await enricher.verifyOmdbKey(' omdbdemo ');
    expect(okRes.ok, isTrue);

    final errRes = await enricher.verifyOmdbKey('badomdb');
    expect(errRes.ok, isFalse);
    expect(errRes.message, 'Invalid API key!');

    final nullRes = await enricher.verifyOmdbKey('nullomdb');
    expect(nullRes.ok, isFalse);
  });

  test('MetadataEnricherService.clearCache clears misses so newly supplied keys fetch metadata', () async {
    final responses = <String, dynamic>{};
    final transport = _FakeMetaTransport(responses);
    final enricher = MetadataEnricherService(transport: transport);

    const item = MediaItem(
      id: 'm_cache',
      matchKey: 'interstellar_2014',
      title: 'Interstellar',
      kind: MediaKind.movie,
      year: '2014',
    );

    final initial = await enricher.enrichIfNeeded(item);
    expect(initial.posterUrl, isNull);

    responses['https://api.themoviedb.org/3/search/movie?api_key=samplekey123&query=Interstellar&year=2014'] = {
      'results': [
        {
          'id': 157336,
          'title': 'Interstellar',
          'release_date': '2014-11-05',
          'vote_average': 8.4,
        },
      ],
    };
    responses['https://api.themoviedb.org/3/movie/157336?api_key=samplekey123&append_to_response=external_ids,credits'] = {
      'id': 157336,
      'title': 'Interstellar',
      'poster_path': '/interstellar.jpg',
      'backdrop_path': '/interstellar_bg.jpg',
      'overview': 'Explorers travel through a wormhole in space.',
      'vote_average': 8.4,
      'external_ids': {'imdb_id': 'tt0816692'},
    };

    enricher.clearCache();
    final upgraded = await enricher.enrichIfNeeded(
      item,
      tmdbApiKey: 'samplekey123',
      ensureImdbMetadata: true,
    );
    expect(upgraded.posterUrl, 'https://image.tmdb.org/t/p/w500/interstellar.jpg');
    expect(upgraded.backdropUrl, 'https://image.tmdb.org/t/p/w1280/interstellar_bg.jpg');
    expect(upgraded.imdbId, 'tt0816692');
  });

  test('CatalogProvider.reenrichLoadedCatalog upgrades loaded BDIX & poster-less items while keeping local BDIX posters and sources', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = StorageService();
    await storage.saveCachedCatalog(const [
      MediaItem(
        id: 'm_dune',
        matchKey: 'dune_2021',
        title: 'Dune',
        kind: MediaKind.movie,
        year: '2021',
        posterUrl: 'http://10.16.100.244/posters/dune.jpg',
        backdropUrl: 'http://10.16.100.244/posters/dune.jpg',
        popularityScore: 95,
        sources: [
          StreamSource(
            serverId: 's1',
            serverName: 'SamOnline',
            serverPingMs: 8,
            streamUrl: 'http://10.16.100.244/Dune.2021.mkv',
          ),
        ],
      ),
      MediaItem(
        id: 'm_noposter',
        matchKey: 'coldstorage_2026',
        title: 'Cold Storage',
        kind: MediaKind.movie,
        year: '2026',
        sources: [
          StreamSource(
            serverId: 's1',
            serverName: 'SamOnline',
            serverPingMs: 8,
            streamUrl: 'http://10.16.100.244/Cold.Storage.2026.mkv',
          ),
        ],
      ),
    ]);

    final transport = _FakeMetaTransport({
      'https://api.themoviedb.org/3/search/movie?api_key=samplekey123&query=Dune&year=2021': {
        'results': [
          {'id': 438631, 'title': 'Dune', 'release_date': '2021-09-15'},
        ],
      },
      'https://api.themoviedb.org/3/movie/438631?api_key=samplekey123&append_to_response=external_ids,credits': {
        'id': 438631,
        'title': 'Dune',
        'poster_path': '/dune_tmdb.jpg',
        'backdrop_path': '/dune_backdrop.jpg',
        'overview': 'Paul Atreides arrives on Arrakis.',
        'vote_average': 7.8,
        'runtime': 155,
        'external_ids': {'imdb_id': 'tt1160419'},
        'genres': [
          {'name': 'Sci-Fi'},
        ],
        'credits': {
          'cast': [
            {'name': 'Timothee Chalamet'},
            {'name': 'Rebecca Ferguson'},
          ],
          'crew': [
            {'name': 'Denis Villeneuve', 'job': 'Director'},
          ],
        },
      },
      'https://www.omdbapi.com/?i=tt1160419&plot=short&apikey=omdbdemo': {
        'Response': 'True',
        'imdbID': 'tt1160419',
        'Poster': 'http://img.omdb/dune.jpg',
        'imdbRating': '8.0',
      },
      'https://api.themoviedb.org/3/search/movie?api_key=samplekey123&query=Cold%20Storage&year=2026': {
        'results': [
          {'id': 9901, 'title': 'Cold Storage', 'release_date': '2026-02-01'},
        ],
      },
      'https://api.themoviedb.org/3/movie/9901?api_key=samplekey123&append_to_response=external_ids,credits': {
        'id': 9901,
        'title': 'Cold Storage',
        'poster_path': '/cold_tmdb.jpg',
        'backdrop_path': '/cold_backdrop.jpg',
        'overview': 'A bio-threat escapes storage.',
        'vote_average': 6.9,
        'external_ids': {'imdb_id': 'tt8879946'},
      },
      'https://www.omdbapi.com/?i=tt8879946&plot=short&apikey=omdbdemo': {
        'Response': 'True',
        'imdbID': 'tt8879946',
        'imdbRating': '6.9',
      },
    });

    final catalogProv = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    addTearDown(catalogProv.dispose);
    await catalogProv.init();
    expect(catalogProv.items.length, 2);

    final updated = await catalogProv.reenrichLoadedCatalog(
      tmdbApiKey: 'samplekey123',
      omdbApiKey: 'omdbdemo',
    );
    expect(updated, 2);

    final dune = catalogProv.items.firstWhere((e) => e.id == 'm_dune');
    expect(dune.posterUrl, 'http://10.16.100.244/posters/dune.jpg');
    expect(dune.backdropUrl, 'https://image.tmdb.org/t/p/w1280/dune_backdrop.jpg');
    expect(dune.imdbId, 'tt1160419');
    expect(dune.rating, 8.0);
    expect(dune.cast, ['Timothee Chalamet', 'Rebecca Ferguson']);
    expect(dune.directors, ['Denis Villeneuve']);
    expect(dune.sources.single.streamUrl, 'http://10.16.100.244/Dune.2021.mkv');

    final cold = catalogProv.items.firstWhere((e) => e.id == 'm_noposter');
    expect(cold.posterUrl, 'https://image.tmdb.org/t/p/w500/cold_tmdb.jpg');
    expect(cold.backdropUrl, 'https://image.tmdb.org/t/p/w1280/cold_backdrop.jpg');
    expect(cold.imdbId, 'tt8879946');
    expect(cold.rating, 6.9);
    expect(cold.sources.single.streamUrl, 'http://10.16.100.244/Cold.Storage.2026.mkv');

    // Confirm updated catalog was persisted to local cache
    final reloaded = CatalogProvider(
      aggregator: CatalogAggregatorService(transport: transport),
      storage: storage,
    );
    addTearDown(reloaded.dispose);
    await reloaded.init();
    expect(
      reloaded.items.firstWhere((e) => e.id == 'm_dune').backdropUrl,
      'https://image.tmdb.org/t/p/w1280/dune_backdrop.jpg',
    );
    expect(
      reloaded.items.firstWhere((e) => e.id == 'm_noposter').posterUrl,
      'https://image.tmdb.org/t/p/w500/cold_tmdb.jpg',
    );
  });
}
