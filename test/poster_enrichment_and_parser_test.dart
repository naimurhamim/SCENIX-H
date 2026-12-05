import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/providers/catalog_provider.dart';
import 'package:scenix_h/services/adapters/open_directory_adapter.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:scenix_h/utils/media_filename_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EnrichTransport extends BdixTransport {
  _EnrichTransport(this.responses);

  final Map<String, dynamic> responses;
  final List<String> requestedJsonUrls = [];

  @override
  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) async {
    final v = responses[url];
    return v is String ? v : null;
  }

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async {
    requestedJsonUrls.add(url);
    return responses[url];
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('MediaFilenameParser cleans slug hyphens while preserving compound titles', () {
    final bluff = MediaFilenameParser.parse('The-Bluff.2026.1080p.WEB-DL.mkv');
    expect(bluff.cleanTitle, 'The Bluff');
    expect(bluff.year, '2026');

    final heart = MediaFilenameParser.parse('Heart-of-the-Beast.2026.1080p.mkv');
    expect(heart.cleanTitle, 'Heart of the Beast');

    final spidey = MediaFilenameParser.parse('Spider-Man.No.Way.Home.2021.1080p.mkv');
    expect(spidey.cleanTitle, 'Spider-Man No Way Home');

    final spideySlug = MediaFilenameParser.parse('Spider-Man-2002-1080p.mkv');
    expect(spideySlug.cleanTitle, 'Spider-Man');
  });

  test('OpenDirectoryAdapter attaches local folder poster image when present', () async {
    final fake = _EnrichTransport({
      'http://146.196.48.10/':
          '<a href="The.Bluff.2026.1080p.mkv">The.Bluff.2026.1080p.mkv</a><a href="poster.jpg">poster.jpg</a>',
    });

    final adapter = OpenDirectoryAdapter(transport: fake);
    const server = BdixServer(
      id: 'http://146.196.48.10',
      name: '146.196.48.10',
      baseUrl: 'http://146.196.48.10',
      type: BdixServerType.openDirectory,
      isAlive: true,
      pingMs: 30,
    );

    final items = await adapter.crawlQuickCatalog(server);
    expect(items.length, 1);
    expect(items.first.posterUrl, 'http://146.196.48.10/poster.jpg');
    expect(items.first.backdropUrl, 'http://146.196.48.10/poster.jpg');
  });

  test('CatalogAggregatorService enriches poster-less items ahead of postered items', () async {
    final fake = _EnrichTransport({
      'https://v3-cinemeta.strem.io/catalog/movie/top/search=The%20Bluff.json': {
        'metas': [
          {'id': 'tt31184028', 'name': 'The Bluff', 'releaseInfo': '2026'},
        ],
      },
      'https://v3-cinemeta.strem.io/meta/movie/tt31184028.json': {
        'meta': {
          'id': 'tt31184028',
          'name': 'The Bluff',
          'poster': 'https://cdn.example/the_bluff.jpg',
          'imdbRating': '7.4',
        },
      },
      'http://fast.dir/':
          '<a href="The-Bluff.2026.1080p.mkv">The-Bluff.2026.1080p.mkv</a>',
    });

    final agg = CatalogAggregatorService(transport: fake);
    const server = BdixServer(
      id: 'http://fast.dir',
      name: 'Fast FTP',
      baseUrl: 'http://fast.dir',
      type: BdixServerType.openDirectory,
      isAlive: true,
      pingMs: 12,
    );

    final result = await agg.buildCatalog([server], enrichMissingPosters: true);
    expect(result.allItems.length, 1);
    expect(result.allItems.first.title, 'The Bluff');
    expect(result.allItems.first.posterUrl, 'https://cdn.example/the_bluff.jpg');
    expect(result.allItems.first.rating, 7.4);
  });

  test('CatalogProvider.requestLazyEnrich updates item poster in-place and deduplicates', () async {
    final fake = _EnrichTransport({
      'http://fast.dir/':
          '<a href="Cold.Storage.2026.1080p.mkv">Cold.Storage.2026.1080p.mkv</a>',
      'https://v3-cinemeta.strem.io/catalog/movie/top/search=Cold%20Storage.json': {
        'metas': [
          {'id': 'tt8879946', 'name': 'Cold Storage', 'releaseInfo': '2026'},
        ],
      },
      'https://v3-cinemeta.strem.io/meta/movie/tt8879946.json': {
        'meta': {
          'id': 'tt8879946',
          'name': 'Cold Storage',
          'poster': 'https://cdn.example/cold_storage.jpg',
          'imdbRating': '6.8',
        },
      },
    });

    final storage = StorageService();
    final agg = CatalogAggregatorService(transport: fake);
    final provider = CatalogProvider(aggregator: agg, storage: storage);
    addTearDown(provider.dispose);

    const server = BdixServer(
      id: 'http://fast.dir',
      name: 'Fast FTP',
      baseUrl: 'http://fast.dir',
      type: BdixServerType.openDirectory,
      isAlive: true,
      pingMs: 12,
    );

    await provider.refreshCatalog([server], enrichMissingPosters: false);
    expect(provider.items.first.posterUrl, isNull);
    final callsBefore = fake.requestedJsonUrls.length;

    // Duplicate requests should only trigger one Cinemeta lookup
    provider.requestLazyEnrich(provider.items.first);
    provider.requestLazyEnrich(provider.items.first);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(provider.items.first.posterUrl, 'https://cdn.example/cold_storage.jpg');
    expect(provider.items.first.rating, 6.8);
    expect(fake.requestedJsonUrls.length - callsBefore, 2);
  });
}
