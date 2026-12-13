import 'package:flutter_test/flutter_test.dart';
import 'package:scenix_h/models/download_task.dart';
import 'package:scenix_h/models/media_item.dart';
import 'package:scenix_h/models/watch_history_entry.dart';
import 'package:scenix_h/providers/library_provider.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('WatchHistoryEntry applies 30s-90% in-progress and >=90% completed rules', () {
    const media = MediaItem(
      id: 'm1',
      matchKey: 'interstellar_2014',
      title: 'Interstellar',
      kind: MediaKind.movie,
      year: '2014',
    );

    final under30s = WatchHistoryEntry(
      id: 'interstellar_2014',
      mediaMatchKey: 'interstellar_2014',
      mediaItem: media,
      streamUrl: 'http://bdix/interstellar.mkv',
      serverName: 'Circle FTP',
      positionSeconds: 20,
      durationSeconds: 3600,
      updatedAt: DateTime(2026),
    );
    expect(under30s.isInProgress, isFalse);
    expect(under30s.isCompleted, isFalse);

    final halfway = under30s.copyWith(positionSeconds: 1800);
    expect(halfway.isInProgress, isTrue);
    expect(halfway.isCompleted, isFalse);
    expect(halfway.remainingLabel, '30m left');

    final finished = under30s.copyWith(positionSeconds: 3300); // 91.6%
    expect(finished.isCompleted, isTrue);
    expect(finished.isInProgress, isFalse);

    final roundtrip = WatchHistoryEntry.fromJson(halfway.toJson());
    expect(roundtrip.mediaItem.title, 'Interstellar');
    expect(roundtrip.positionSeconds, 1800);
    expect(roundtrip.playedExternally, isFalse);

    final externalEntry = halfway.copyWith(playerName: 'VLC Media Player');
    expect(externalEntry.playedExternally, isTrue);
    final extRoundtrip = WatchHistoryEntry.fromJson(externalEntry.toJson());
    expect(extRoundtrip.playerName, 'VLC Media Player');
    expect(extRoundtrip.playedExternally, isTrue);
  });

  test('LibraryProvider.recordExternalLaunch saves VLC/MX entries & preserves checkpoints',
      () async {
    final storage = StorageService();
    final lib = LibraryProvider(storage: storage);
    await lib.init();

    const movie = MediaItem(
      id: 'ext_1',
      matchKey: 'dune_part_two_2024',
      title: 'Dune: Part Two',
      kind: MediaKind.movie,
      year: '2024',
    );

    // Cold launch in VLC records history without polluting Continue Watching.
    await lib.recordExternalLaunch(
      mediaItem: movie,
      streamUrl: 'http://bdix/dune2.mkv',
      serverName: 'Circle FTP',
      playerName: 'VLC Media Player',
    );
    expect(lib.history.length, 1);
    expect(lib.history.first.playedExternally, isTrue);
    expect(lib.history.first.playerName, 'VLC Media Player');
    expect(lib.continueWatching, isEmpty);

    // Launch with an existing in-progress checkpoint keeps prior timestamp intact.
    const series = MediaItem(
      id: 'ext_2',
      matchKey: 'severance_2022',
      title: 'Severance',
      kind: MediaKind.series,
      year: '2022',
    );
    await lib.recordPlayback(
      mediaItem: series,
      streamUrl: 'http://bdix/sev_s01e03.mkv',
      serverName: 'Circle FTP',
      positionSeconds: 420,
      durationSeconds: 3000,
      episodeTitle: 'In Perpetuity',
      seasonNumber: 1,
      episodeNumber: 3,
    );
    await lib.recordExternalLaunch(
      mediaItem: series,
      streamUrl: 'http://bdix/sev_s01e03.mkv',
      serverName: 'Circle FTP',
      playerName: 'MX Player Pro',
      seasonNumber: 1,
      episodeNumber: 3,
    );
    expect(lib.history.first.playerName, 'MX Player Pro');
    expect(lib.history.first.positionSeconds, 420);
    expect(lib.history.first.durationSeconds, 3000);
    expect(lib.history.first.episodeBadge, 'S01 E03');
  });

  test('LibraryProvider tracks playback across servers and watched episodes', () async {
    final storage = StorageService();
    final lib = LibraryProvider(storage: storage);
    await lib.init();

    const showServer1 = MediaItem(
      id: 'srv1_dark',
      matchKey: 'dark_2017',
      title: 'Dark',
      kind: MediaKind.series,
      year: '2017',
    );
    const showServer2 = MediaItem(
      id: 'srv2_dark',
      matchKey: 'the_dark_2017',
      title: 'The Dark',
      kind: MediaKind.series,
      year: '2017',
    );

    await lib.recordPlayback(
      mediaItem: showServer1,
      streamUrl: 'http://srv1/s01e01.mkv',
      serverName: 'Server 1',
      positionSeconds: 2700,
      durationSeconds: 2800,
      episodeTitle: 'Secrets',
      seasonNumber: 1,
      episodeNumber: 1,
    );
    await lib.recordPlayback(
      mediaItem: showServer1,
      streamUrl: 'http://srv1/s01e02.mkv',
      serverName: 'Server 1',
      positionSeconds: 600,
      durationSeconds: 2800,
      episodeTitle: 'Lies',
      seasonNumber: 1,
      episodeNumber: 2,
    );

    expect(lib.isEpisodeWatched(showServer1, 1, 1), isTrue);
    expect(lib.isEpisodeWatched(showServer1, 1, 2), isFalse);
    expect(lib.continueWatching.length, 1);
    expect(lib.continueWatching.first.episodeBadge, 'S01 E02');

    // Cross-server checkpoint resolution via fuzzy title + year match
    final crossMatch = lib.latestForMedia(showServer2);
    expect(crossMatch, isNotNull);
    expect(crossMatch!.episodeNumber, 2);

    await lib.removeEntry(crossMatch.id);
    expect(lib.history.length, 1);
    await lib.clearHistory();
    expect(lib.history, isEmpty);
  });

  test('DownloadTask helpers sanitize names, build folders, and plan segments cleanly', () {
    expect(
      sanitizeFilename('Spider-Man: Across / The*? <Spider>'),
      'Spider-Man Across The Spider',
    );

    expect(
      buildOrganizedRelativePath(
        title: 'Dune: Part Two',
        kind: MediaKind.movie,
        streamUrl: 'http://bdix/dune.mkv',
      ),
      'Movies/Dune Part Two/Dune Part Two.mkv',
    );

    expect(
      buildOrganizedRelativePath(
        title: 'Attack on Titan',
        kind: MediaKind.anime,
        streamUrl: 'http://bdix/aot_s02e05.mp4?token=1',
        seasonNumber: 2,
        episodeNumber: 5,
      ),
      'Anime/Attack on Titan/Season 2/Attack on Titan - S02E05.mp4',
    );

    final smallSegs = planDownloadSegments(totalBytes: 2 * 1024 * 1024);
    expect(smallSegs.length, 1);
    expect(smallSegs.first, (start: 0, end: 2 * 1024 * 1024 - 1));

    const fiftyMb = 50 * 1024 * 1024;
    final multiSegs = planDownloadSegments(totalBytes: fiftyMb);
    expect(multiSegs.length, 6);
    expect(multiSegs.first.start, 0);
    expect(multiSegs.last.end, fiftyMb - 1);
    for (var i = 1; i < multiSegs.length; i++) {
      expect(multiSegs[i].start, multiSegs[i - 1].end + 1);
    }
  });
}
