import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/l10n/scenix_strings.dart';
import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/tv_channel.dart';
import 'package:scenix_h/providers/live_tv_provider.dart';
import 'package:scenix_h/services/adapters/bdix_live_tv_adapter.dart';
import 'package:scenix_h/services/bdix_scanner_service.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/m3u_tv_service.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTvTransport extends BdixTransport {
  _FakeTvTransport(
    this.responses, {
    this.textResponses = const {},
    this.urlLists = const {},
  });

  final Map<String, dynamic> responses;
  final Map<String, String> textResponses;
  final Map<String, List<String>> urlLists;

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async =>
      responses[url];

  @override
  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) async =>
      textResponses[url];

  @override
  Future<List<String>> fetchBdixUrlList(String sourceUrl) async =>
      urlLists[sourceUrl] ?? const [];
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('TvChannel.canonicalChannelKey deduplicates HD/SD variants and preserves Bengali', () {
    expect(
      TvChannel.canonicalChannelKey('Jamuna TV HD'),
      TvChannel.canonicalChannelKey('JAMUNA TV'),
    );
    expect(
      TvChannel.canonicalChannelKey('Somoy TV'),
      isNot(TvChannel.canonicalChannelKey('সময় টিভি')),
    );
    expect(
      TvChannel.canonicalChannelKey('সময় টিভি HD'),
      TvChannel.canonicalChannelKey('সময় টিভি'),
    );
  });

  test('BdixLiveTvAdapter parses /api/channels and refreshes session stream URLs', () async {
    final fake = _FakeTvTransport({
      'http://10.99.99.99/api/channels': [
        {
          'id': 'jamuna',
          'name': 'Jamuna TV HD',
          'logo': '/logos/jamuna.png',
          'category': 'Bangla News',
          'url': 'http://10.99.99.99:8282/jamuna/index.m3u8?session=abc123',
        },
      ],
    });

    final adapter = BdixLiveTvAdapter(transport: fake);
    const srv = BdixServer(
      id: 'http://10.99.99.99',
      name: 'LiveTV Panel',
      baseUrl: 'http://10.99.99.99',
      apiBaseUrl: 'http://10.99.99.99/api/channels',
      type: BdixServerType.liveTvPanel,
      isAlive: true,
      pingMs: 8,
    );

    final channels = await adapter.fetchChannels(srv);
    expect(channels.length, 1);
    expect(channels.first.logoUrl, 'http://10.99.99.99/logos/jamuna.png');
    expect(channels.first.isBdixPanel, isTrue);

    fake.responses['http://10.99.99.99/api/channels'] = [
      {
        'id': 'jamuna',
        'name': 'Jamuna TV HD',
        'url': 'http://10.99.99.99:8282/jamuna/index.m3u8?session=fresh999',
      },
    ];
    final fresh = await adapter.fetchFreshStreamUrl(
      panelApiUrl: 'http://10.99.99.99/api/channels',
      remoteChannelId: 'jamuna',
      channelName: 'Jamuna TV HD',
    );
    expect(fresh, 'http://10.99.99.99:8282/jamuna/index.m3u8?session=fresh999');
  });

  test('LiveTvProvider merges mirrors by canonical key and prioritizes BDIX panel first', () async {
    final storage = StorageService();
    final provider = LiveTvProvider(
      service: M3uTvService(transport: BdixTransport()),
      storage: storage,
    );
    await provider.init();

    provider.ingestTestChannels(
      m3uChannels: [
        const TvChannel(
          id: 'm3u_1',
          name: 'Jamuna TV HD',
          streamUrl: 'https://public.iptv/jamuna.m3u8',
          group: 'News',
          playlistId: 'iptv_bd',
        ),
      ],
      bdixChannels: [
        const TvChannel(
          id: 'bdix_1',
          name: 'JAMUNA TV',
          streamUrl: 'http://10.99.99.99:8282/jamuna/index.m3u8',
          group: 'Bangla News',
          playlistId: 'http://10.99.99.99',
          panelApiUrl: 'http://10.99.99.99/api/channels',
          remoteChannelId: 'jamuna',
        ),
      ],
    );

    expect(provider.channels.length, 1);
    final primary = provider.channels.first;
    expect(primary.isBdixPanel, isTrue);
    final mirrors = provider.mirrorsFor(primary);
    expect(mirrors.length, 2);
    expect(mirrors.first.streamUrl, 'http://10.99.99.99:8282/jamuna/index.m3u8');
    expect(mirrors.last.streamUrl, 'https://public.iptv/jamuna.m3u8');

    await provider.recordLastWatchedChannel(primary);
    final persisted = await storage.loadLiveTvState();
    expect(persisted.lastChannelKey, TvChannel.canonicalChannelKey('Jamuna TV HD'));
  });

  test('AppSettings serializes language prefs and ScenixStrings resolves EN/BN cleanly', () {
    const cfg = AppSettings(
      preferredSubtitleLang: 'ben',
      uiLanguage: 'bn',
    );
    final decoded = AppSettings.fromJson(cfg.toJson());
    expect(decoded.preferredSubtitleLang, 'ben');
    expect(decoded.uiLanguage, 'bn');

    final en = ScenixStrings.fromCode('en');
    final bn = ScenixStrings.fromCode('bn');
    expect(en.navLiveTv, 'Live TV');
    expect(bn.navLiveTv, 'লাইভ টিভি');
  });

  test('BdixLiveTvAdapter parses {data: [...]} JSON panels and direct .m3u BDIX TV endpoints',
      () async {
    final fake = _FakeTvTransport(
      {
        'http://tv.example.bd/api/tv/channels': {
          'data': [
            {
              'id': 'gtv',
              'title': 'GTV HD',
              'icon': '/img/gtv.png',
              'group': 'Sports',
              'stream': '/live/gtv.m3u8',
            },
          ],
        },
      },
      textResponses: {
        'http://tv.example.bd/playlist.m3u': '''#EXTM3U
#EXTINF:-1 tvg-id="tsports" tvg-logo="/logos/tsports.png" group-title="Sports",T Sports HD
/hls/tsports/index.m3u8
''',
      },
    );

    final adapter = BdixLiveTvAdapter(transport: fake);

    final jsonChannels = await adapter.fetchChannels(
      const BdixServer(
        id: 'http://tv.example.bd',
        name: 'TV Panel',
        baseUrl: 'http://tv.example.bd',
        apiBaseUrl: 'http://tv.example.bd/api/tv/channels',
        type: BdixServerType.liveTvPanel,
        isAlive: true,
        pingMs: 12,
      ),
    );
    expect(jsonChannels.length, 1);
    expect(jsonChannels.first.name, 'GTV HD');
    expect(jsonChannels.first.logoUrl, 'http://tv.example.bd/img/gtv.png');
    expect(jsonChannels.first.streamUrl, 'http://tv.example.bd/live/gtv.m3u8');

    final m3uChannels = await adapter.fetchChannels(
      const BdixServer(
        id: 'http://tv.example.bd',
        name: 'TV M3U Panel',
        baseUrl: 'http://tv.example.bd',
        apiBaseUrl: 'http://tv.example.bd/playlist.m3u',
        type: BdixServerType.liveTvPanel,
        isAlive: true,
        pingMs: 10,
      ),
    );
    expect(m3uChannels.length, 1);
    expect(m3uChannels.first.name, 'T Sports HD');
    expect(
      m3uChannels.first.streamUrl,
      'http://tv.example.bd/hls/tsports/index.m3u8',
    );
    expect(m3uChannels.first.isBdixPanel, isTrue);

    final refreshed = await adapter.fetchFreshStreamUrl(
      panelApiUrl: 'http://tv.example.bd/playlist.m3u',
      remoteChannelId: m3uChannels.first.remoteChannelId ?? '',
      channelName: 'T Sports HD',
    );
    expect(refreshed, 'http://tv.example.bd/hls/tsports/index.m3u8');
  });

  test('LiveTvProvider.init merges new default ad-free playlists while preserving saved choices',
      () async {
    final storage = StorageService();
    await storage.saveTvPlaylists([
      const TvPlaylistSource(
        id: 'iptv_bd',
        name: 'Bangladesh Live TV',
        source: 'https://iptv-org.github.io/iptv/countries/bd.m3u',
        isEnabled: false,
      ),
      const TvPlaylistSource(
        id: 'custom_1',
        name: 'My Custom List',
        source: 'https://example.com/my.m3u',
        isEnabled: true,
      ),
    ]);

    final provider = LiveTvProvider(
      service: M3uTvService(transport: BdixTransport()),
      storage: storage,
    );
    await provider.init();

    expect(provider.playlists.length, LiveTvProvider.defaultPlaylists.length + 1);
    final bd = provider.playlists.firstWhere((p) => p.id == 'iptv_bd');
    final custom = provider.playlists.firstWhere((p) => p.id == 'custom_1');
    final movies = provider.playlists.firstWhere((p) => p.id == 'iptv_movies');
    expect(bd.isEnabled, isFalse);
    expect(custom.isEnabled, isTrue);
    expect(movies.isEnabled, isTrue);
  });

  test('BdixScannerService.loadCandidateUrls queries both FTP and Live TV pages cleanly',
      () async {
    final fake = _FakeTvTransport(
      const {},
      urlLists: {
        BdixScannerService.defaultSourceUrl: [
          'http://ftp.example.bd/',
          'http://tv.example.bd/',
        ],
        BdixScannerService.defaultLiveTvSourceUrl: [
          'http://tv.example.bd/',
          'https://hdtv.example.bd',
        ],
      },
    );

    final scanner = BdixScannerService(transport: fake);
    final urls = await scanner.loadCandidateUrls(
      customUrls: const ['http://custom.local/'],
    );

    expect(urls, contains('http://custom.local'));
    expect(urls, contains('http://ftp.example.bd'));
    expect(urls, contains('http://tv.example.bd'));
    expect(urls, contains('https://hdtv.example.bd'));
    expect(urls.where((u) => u == 'http://tv.example.bd').length, 1);
  });
}
