import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/models/watch_history_entry.dart';
import 'package:scenix_h/providers/catalog_provider.dart';
import 'package:scenix_h/services/backup_service.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/catalog_aggregator_service.dart';
import 'package:scenix_h/services/device_sync_service.dart';
import 'package:scenix_h/services/storage_service.dart';

class _StubTransport extends BdixTransport {}

class _ControllableAggregator extends CatalogAggregatorService {
  _ControllableAggregator() : super(transport: _StubTransport());

  final Map<String, Completer<List<MediaItem>>> completers = {};

  @override
  Future<List<MediaItem>> searchAcrossServers(
    String query,
    List<BdixServer> servers,
    List<MediaItem> localCatalog,
  ) {
    final c = Completer<List<MediaItem>>();
    completers[query.trim()] = c;
    return c.future;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('DeviceSyncUri builds, parses, normalizes codes and rejects malformed QRs', () {
    final generated = DeviceSyncUri.generateSixDigitCode();
    expect(generated.length, 6);
    expect(int.tryParse(generated), isNotNull);

    final formatted = DeviceSyncUri.formatCode('482915');
    expect(formatted, '482 - 915');
    expect(DeviceSyncUri.normalizeCode('482 - 915'), '482915');

    final uri = DeviceSyncUri.buildSyncUri(
      host: '192.168.1.42',
      port: 51234,
      code: '482-915',
      deviceName: 'Tab S9',
    );
    final parsed = DeviceSyncUri.parseSyncQr(uri);
    expect(parsed, isNotNull);
    expect(parsed!.host, '192.168.1.42');
    expect(parsed.port, 51234);
    expect(parsed.code, '482915');
    expect(parsed.deviceName, 'Tab S9');

    final httpParsed = DeviceSyncUri.parseSyncQr(
      'http://10.0.0.5:8080/sync?code=123456',
    );
    expect(httpParsed?.host, '10.0.0.5');
    expect(httpParsed?.port, 8080);
    expect(httpParsed?.code, '123456');

    expect(DeviceSyncUri.parseSyncQr('https://google.com'), isNull);
    expect(DeviceSyncUri.parseSyncQr('scenix-sync://v1?host=1.2.3.4'), isNull);
    expect(DeviceSyncUri.parseEndpoint('192.168.1.5:5555')?.port, 5555);
    expect(DeviceSyncUri.parseEndpoint('192.168.1.5'), isNull);
  });

  test('DeviceSyncService transfers payload over loopback HTTP only with matching 6-digit code', () async {
    final sourceStorage = StorageService();
    const movie = MediaItem(
      id: 'sync_m1',
      matchKey: 'interstellar_2014',
      title: 'Interstellar',
      kind: MediaKind.movie,
      year: '2014',
    );
    await sourceStorage.saveWatchlist([movie]);

    final session = await DeviceSyncService.startHost(
      bindHost: '127.0.0.1',
      deviceName: 'SenderPC',
      payloadBuilder: () => BackupService.exportBackupJson(sourceStorage),
    );
    try {
      expect(session.port, greaterThan(0));
      expect(session.lastSyncedAt, isNull);

      // Wrong 6-digit code is rejected with DeviceSyncException
      final badCode = session.code == '000000' ? '111111' : '000000';
      await expectLater(
        DeviceSyncService.fetchSyncPayload(
          host: '127.0.0.1',
          port: session.port,
          code: badCode,
        ),
        throwsA(isA<DeviceSyncException>()),
      );

      // Correct 6-digit code retrieves full JSON backup
      final payload = await DeviceSyncService.fetchSyncPayload(
        host: '127.0.0.1',
        port: session.port,
        code: session.code,
      );
      expect(payload, contains('Interstellar'));
      expect(session.lastSyncedAt, isNotNull);

      final targetStorage = StorageService();
      final summary = await BackupService.importBackupJson(
        targetStorage,
        payload,
        mode: BackupImportMode.merge,
      );
      expect(summary.watchlistCount, 1);
      final restored = await targetStorage.loadWatchlist();
      expect(restored.single.title, 'Interstellar');
    } finally {
      await session.stop();
    }
  });

  test('BackupImportMode.merge preserves existing items, higher playback timestamps, and local API keys', () async {
    const oldItem = MediaItem(
      id: 'id_old',
      matchKey: 'inception_2010',
      title: 'Inception',
      kind: MediaKind.movie,
      year: '2010',
    );
    const localOnly = MediaItem(
      id: 'id_local',
      matchKey: 'arrival_2016',
      title: 'Arrival',
      kind: MediaKind.movie,
      year: '2016',
    );
    const incomingSameKey = MediaItem(
      id: 'id_other_server',
      matchKey: 'inception_2010',
      title: 'Inception',
      kind: MediaKind.movie,
      year: '2010',
      posterUrl: 'https://img.example/inception.jpg',
    );
    const incomingOnly = MediaItem(
      id: 'id_remote',
      matchKey: 'dune_2021',
      title: 'Dune',
      kind: MediaKind.movie,
      year: '2021',
    );

    final srcStorage = StorageService();
    await srcStorage.saveWatchlist([incomingSameKey, incomingOnly]);
    await srcStorage.saveCustomUrls(['http://remote.bdix']);
    await srcStorage.saveWatchHistory([
      WatchHistoryEntry(
        id: 'inception_2010',
        mediaMatchKey: 'inception_2010',
        mediaItem: incomingSameKey,
        streamUrl: 'http://remote.bdix/inception.mkv',
        serverName: 'Remote BDIX',
        positionSeconds: 1850,
        durationSeconds: 7200,
        updatedAt: DateTime(2026, 12, 24, 12),
      ),
    ]);
    final exportedJson = await BackupService.exportBackupJson(srcStorage);

    final dstStorage = StorageService();
    await dstStorage.saveSettings(
      const AppSettings(tmdbApiKey: 'my-local-tmdb-secret'),
    );
    await dstStorage.saveWatchlist([oldItem, localOnly]);
    await dstStorage.saveCustomUrls(['http://local.bdix']);
    await dstStorage.saveWatchHistory([
      WatchHistoryEntry(
        id: 'inception_2010',
        mediaMatchKey: 'inception_2010',
        mediaItem: oldItem,
        streamUrl: 'http://local.bdix/inception.mkv',
        serverName: 'Local BDIX',
        positionSeconds: 0,
        durationSeconds: 0,
        updatedAt: DateTime(2026, 12, 25, 8),
        playerName: 'MX Player',
      ),
    ]);

    final summary = await BackupService.importBackupJson(
      dstStorage,
      exportedJson,
      mode: BackupImportMode.merge,
    );
    expect(summary.watchlistCount, 3);
    expect(summary.customUrlsCount, 2);

    final mergedHistory = await dstStorage.loadWatchHistory();
    expect(mergedHistory.length, 1);
    expect(mergedHistory.first.positionSeconds, 1850);
    expect(mergedHistory.first.playerName, 'MX Player');

    final mergedSettings = await dstStorage.loadSettings();
    expect(mergedSettings.tmdbApiKey, 'my-local-tmdb-secret');
  });

  test('CatalogProvider watchlist toggles cleanly by matchKey and ignores stale search responses', () async {
    final agg = _ControllableAggregator();
    final provider = CatalogProvider(
      aggregator: agg,
      storage: StorageService(),
    );
    await provider.init();

    const server1Item = MediaItem(
      id: 'srv1_title',
      matchKey: 'andor_2022',
      title: 'Andor',
      kind: MediaKind.series,
    );
    const server2Item = MediaItem(
      id: 'srv2_title',
      matchKey: 'andor_2022',
      title: 'Andor',
      kind: MediaKind.series,
    );

    await provider.toggleWatchlist(server1Item);
    expect(provider.isInWatchlist(server2Item.id), isFalse);
    expect(provider.isInWatchlist(server2Item.matchKey), isTrue);

    // Toggling with equivalent matchKey item removes instead of duplicating
    await provider.toggleWatchlist(server2Item);
    expect(provider.watchlist, isEmpty);

    // Stale search query finishing late must not clobber newer query results
    final slowFirst = provider.search('old query', const []);
    final fastSecond = provider.search('new query', const []);

    agg.completers['new query']!.complete(const [server1Item]);
    await fastSecond;
    expect(provider.searchResults.map((e) => e.title), ['Andor']);

    agg.completers['old query']!.complete(const []);
    await slowFirst;
    expect(provider.searchResults.map((e) => e.title), ['Andor']);
    provider.dispose();
  });
}
