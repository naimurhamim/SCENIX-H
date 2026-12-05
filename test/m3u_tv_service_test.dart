import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/tv_channel.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/m3u_tv_service.dart';

void main() {
  test('M3uTvService parses quotes, BOM, commas inside attributes & titles, and EXTVLCOPT', () {
    final service = M3uTvService(transport: BdixTransport());
    const sample = '\uFEFF#EXTM3U\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=2500000\n'
        '#EXTINF:-1 tvg-id="somoy.bd" tvg-logo="http://logo/somoy.png" group-title="News, National",Somoy TV, Dhaka HD\n'
        '#EXTVLCOPT:http-user-agent=ScenixPlayer/1.0\n'
        '#EXTVLCOPT:http-referrer=https://example.tv/\n'
        'http://live.bdix/somoy.m3u8\n'
        "#EXTINF:-1 tvg-id='tsports.bd' tvg-logo='http://logo/ts.png' group-title='Sports',T Sports HD\n"
        'http://live.bdix/tsports.m3u8\n'
        '#EXTINF:-1,BTV National\n'
        'http://live.bdix/btv.m3u8\n';

    final channels = service.parseM3u(sample, playlistId: 'pl_1');
    expect(channels.length, 3);

    expect(channels[0].id, 'somoy.bd');
    expect(channels[0].name, 'Somoy TV, Dhaka HD');
    expect(channels[0].group, 'News, National');
    expect(channels[0].logoUrl, 'http://logo/somoy.png');
    expect(channels[0].userAgent, 'ScenixPlayer/1.0');
    expect(channels[0].referrer, 'https://example.tv/');
    expect(channels[0].streamUrl, 'http://live.bdix/somoy.m3u8');

    expect(channels[1].id, 'tsports.bd');
    expect(channels[1].name, 'T Sports HD');
    expect(channels[1].group, 'Sports');

    expect(channels[2].name, 'BTV National');
    expect(channels[2].group, 'General');
  });

  test('M3uTvService rejects local playlists larger than 15 MB limit', () async {
    final service = M3uTvService(transport: BdixTransport());
    final tmpDir = await Directory.systemTemp.createTemp('scenix_m3u_limit_');
    addTearDown(() async {
      if (await tmpDir.exists()) {
        await tmpDir.delete(recursive: true);
      }
    });
    final bigFile = File('${tmpDir.path}/oversized.m3u');
    final raf = await bigFile.open(mode: FileMode.write);
    await raf.truncate(M3uTvService.maxPlaylistBytes + 128);
    await raf.close();

    expect(
      () => service.loadPlaylist(
        TvPlaylistSource(
          id: 'big',
          name: 'Big File',
          source: bigFile.path,
          isLocalFile: true,
        ),
      ),
      throwsA(
        predicate(
          (e) => e.toString().contains('15MB size limit'),
        ),
      ),
    );
  });
}
