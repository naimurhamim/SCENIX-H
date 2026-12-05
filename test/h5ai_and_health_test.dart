import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/services/adapters/h5ai_adapter.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/server_health_guard.dart';
import 'package:scenix_h/utils/media_filename_parser.dart';

class _FakeH5aiTransport extends BdixTransport {
  _FakeH5aiTransport(this.handler);

  final Map<String, dynamic>? Function(String url, Map<String, dynamic> body)
      handler;

  @override
  Future<dynamic> postJson(
    String url,
    Map<String, dynamic> body, {
    int timeoutMs = 8000,
  }) async {
    return handler(url, body);
  }
}

void main() {
  const h5Server = BdixServer(
    id: 'http://172.16.50.7/DHAKA-FLIX-7',
    name: 'DhakaFlix 7',
    baseUrl: 'http://172.16.50.7/DHAKA-FLIX-7',
    apiBaseUrl: 'http://172.16.50.7/DHAKA-FLIX-7/',
    type: BdixServerType.h5aiIndex,
    isAlive: true,
    pingMs: 18,
  );

  test('MediaFilenameParser detects codec, release print, byte sizes & ranks', () {
    final meta = MediaFilenameParser.parse(
      'Dune.Part.Two.2024.1080p.BluRay.x265.HEVC.Dual.Audio.mkv',
    );
    expect(meta.cleanTitle, 'Dune Part Two');
    expect(meta.year, '2024');
    expect(meta.quality, '1080p');
    expect(meta.codec, 'HEVC');
    expect(meta.releasePrint, 'BluRay');
    expect(meta.isDubbed, isTrue);

    expect(MediaFilenameParser.formatByteSize(0), isNull);
    expect(MediaFilenameParser.formatByteSize(512 * 1024), '512 KB');
    expect(MediaFilenameParser.formatByteSize(150 * 1024 * 1024), '150.0 MB');
    expect(MediaFilenameParser.formatByteSize(4 * 1024 * 1024 * 1024), '4.00 GB');

    expect(MediaFilenameParser.qualityRank('2160p'), 4);
    expect(MediaFilenameParser.qualityRank('1080p'), 3);
    expect(MediaFilenameParser.qualityRank('720p'), 2);
  });

  test('ServerHealthGuard enforces 60s cooldown circuit breaker and recovery', () {
    final guard = ServerHealthGuard(cooldown: const Duration(seconds: 60));
    final t0 = DateTime(2026, 12, 5, 12, 0, 0);

    expect(guard.isAvailable('srv1', now: t0), isTrue);
    guard.recordFailure('srv1', now: t0);
    expect(guard.isAvailable('srv1', now: t0.add(const Duration(seconds: 30))), isFalse);
    expect(guard.isAvailable('srv1', now: t0.add(const Duration(seconds: 61))), isTrue);

    guard.recordFailure('srv2', now: t0);
    expect(guard.isAvailable('srv2', now: t0), isFalse);
    guard.recordSuccess('srv2');
    expect(guard.isAvailable('srv2', now: t0), isTrue);
  });

  test('H5aiAdapter searches JSON index, dedups best quality, and hydrates series', () async {
    final transport = _FakeH5aiTransport((url, body) {
      if (body.containsKey('search')) {
        return {
          'search': [
            {
              'href': '/DHAKA-FLIX-7/English/Inception (2010) 720p WEB-DL/',
            },
            {
              'href': '/DHAKA-FLIX-7/English/Inception (2010) 1080p BluRay/',
            },
            {
              'href': '/DHAKA-FLIX-7/TV Series/Dark (2017)/Season 1/Dark.S01E01.1080p.mkv',
            },
          ],
        };
      }
      final itemsReq = body['items'] as Map<String, dynamic>?;
      final href = itemsReq?['href']?.toString() ?? '';
      if (href.contains('Inception (2010) 1080p BluRay')) {
        return {
          'items': [
            {
              'href': '/DHAKA-FLIX-7/English/Inception (2010) 1080p BluRay/poster.jpg',
              'size': 85000,
            },
            {
              'href': '/DHAKA-FLIX-7/English/Inception (2010) 1080p BluRay/Inception.2010.1080p.BluRay.x265.mkv',
              'size': 3221225472, // 3.00 GB
            },
            {
              'href': '/DHAKA-FLIX-7/English/Inception (2010) 1080p BluRay/Inception.2010.en.srt',
              'size': 62000,
            },
          ],
        };
      }
      if (href == '/DHAKA-FLIX-7/TV Series/Dark (2017)/') {
        return {
          'items': [
            {'href': '/DHAKA-FLIX-7/TV Series/Dark (2017)/cover.jpg', 'size': 42000},
            {'href': '/DHAKA-FLIX-7/TV Series/Dark (2017)/Season 1/', 'size': 0},
          ],
        };
      }
      if (href == '/DHAKA-FLIX-7/TV Series/Dark (2017)/Season 1/') {
        return {
          'items': [
            {
              'href': '/DHAKA-FLIX-7/TV Series/Dark (2017)/Season 1/Dark.S01E01.1080p.x264.mkv',
              'size': 1572864000,
            },
          ],
        };
      }
      return {'items': const []};
    });

    final guard = ServerHealthGuard();
    final adapter = H5aiAdapter(transport: transport, healthGuard: guard);
    final results = await adapter.search(h5Server, 'Inception');

    expect(results.length, 2);
    final movie = results.firstWhere((e) => e.title.contains('Inception'));
    expect(movie.kind, MediaKind.movie);
    expect(movie.posterUrl,
        'http://172.16.50.7/DHAKA-FLIX-7/English/Inception%20(2010)%201080p%20BluRay/poster.jpg');
    expect(movie.sources.first.quality, '1080p');
    expect(movie.sources.first.codec, 'HEVC');
    expect(movie.sources.first.releasePrint, 'BluRay');
    expect(movie.sources.first.fileSizeLabel, '3.00 GB');
    expect(movie.sources.first.subtitles.length, 1);

    final seriesHit = results.firstWhere((e) => e.title.contains('Dark'));
    expect(seriesHit.kind, MediaKind.series);
    expect(seriesHit.seasons.length, 1);
    expect(seriesHit.seasons.first.episodes.first.sources.first.codec, 'x264');

    // Ensure null response trips failure guard cleanly
    final failTransport = _FakeH5aiTransport((_, _) => null);
    final failingAdapter = H5aiAdapter(transport: failTransport, healthGuard: guard);
    expect(await failingAdapter.search(h5Server, jsonEncode('test')), isEmpty);
    expect(guard.isAvailable(h5Server.id), isFalse);
  });
}
