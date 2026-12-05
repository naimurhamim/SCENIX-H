import 'dart:convert';

import '../models/tv_channel.dart';
import 'bdix_transport.dart';
import 'tv_playlist_cache.dart';

/// Fresh Dart M3U/M3U8 parser and playlist loader with 24h cache & 15 MB safety guard.
class M3uTvService {
  M3uTvService({required this.transport});

  final BdixTransport transport;

  static const int maxPlaylistBytes = 15 * 1024 * 1024;

  /// Loads and parses channels from either a remote HTTP(S) M3U URL (with 24h
  /// local cache) or a local `.m3u` / `.m3u8` file path.
  Future<List<TvChannel>> loadPlaylist(
    TvPlaylistSource source, {
    bool forceRefresh = false,
  }) async {
    final trimmed = source.source.trim();
    if (trimmed.isEmpty) return const [];

    final isRemote = !source.isLocalFile &&
        (trimmed.startsWith('http://') || trimmed.startsWith('https://'));

    if (!isRemote) {
      final rawText = await TvPlaylistCache.readLocalPlaylist(
        trimmed,
        maxBytes: maxPlaylistBytes,
      );
      return parseM3u(rawText, playlistId: source.id);
    }

    if (!forceRefresh) {
      final cached = await TvPlaylistCache.readFreshRemoteCache(trimmed);
      if (cached != null && cached.isNotEmpty) {
        final parsedCached = parseM3u(cached, playlistId: source.id);
        if (parsedCached.isNotEmpty) {
          return parsedCached;
        }
        await TvPlaylistCache.deleteRemoteCache(trimmed);
      }
    }

    final head = await transport.headInfo(trimmed, timeoutMs: 4000);
    if (head != null && head.contentLength > maxPlaylistBytes) {
      throw const FormatException(
        'Remote playlist exceeds maximum 15MB size limit',
      );
    }

    final text = await transport.getText(
      trimmed,
      timeoutMs: 20000,
      directIfCorsSupported: true,
      maxBytes: maxPlaylistBytes,
    );
    if (text == null || text.trim().isEmpty) {
      throw const FormatException('Could not load playlist from URL');
    }
    if (utf8.encode(text).length > maxPlaylistBytes) {
      throw const FormatException(
        'Remote playlist exceeds maximum 15MB size limit',
      );
    }

    final channels = parseM3u(text, playlistId: source.id);
    if (channels.isNotEmpty) {
      await TvPlaylistCache.writeRemoteCache(trimmed, text);
    }
    return channels;
  }

  /// Parses raw M3U / M3U8 text into structured [TvChannel] entries.
  List<TvChannel> parseM3u(
    String content, {
    String playlistId = '',
  }) {
    final channels = <TvChannel>[];
    String pendingId = '';
    String pendingName = '';
    String pendingLogo = '';
    String pendingGroup = '';
    String? pendingUa;
    String? pendingReferrer;

    void resetPending() {
      pendingId = '';
      pendingName = '';
      pendingLogo = '';
      pendingGroup = '';
      pendingUa = null;
      pendingReferrer = null;
    }

    for (final rawLine in const LineSplitter().convert(content)) {
      var line = rawLine.trim();
      if (line.startsWith('\uFEFF')) {
        line = line.substring(1).trim();
      }
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF:')) {
        resetPending();
        pendingId = _extractAttribute(line, 'tvg-id');
        pendingLogo = _extractAttribute(line, 'tvg-logo');
        pendingGroup = _extractAttribute(line, 'group-title');
        final tvgName = _extractAttribute(line, 'tvg-name');
        final commaIdx = _findTitleCommaIndex(line);
        if (commaIdx != -1 && commaIdx + 1 < line.length) {
          pendingName = line.substring(commaIdx + 1).trim();
        }
        if (pendingName.isEmpty && tvgName.isNotEmpty) {
          pendingName = tvgName;
        }
      } else if (line.startsWith('#EXTVLCOPT:')) {
        final opt = line.substring('#EXTVLCOPT:'.length).trim();
        final lowerOpt = opt.toLowerCase();
        if (lowerOpt.startsWith('http-user-agent=')) {
          pendingUa = opt.substring('http-user-agent='.length).trim();
        } else if (lowerOpt.startsWith('http-referrer=')) {
          pendingReferrer = opt.substring('http-referrer='.length).trim();
        }
      } else if (!line.startsWith('#')) {
        final name = pendingName.isNotEmpty ? pendingName : line;
        final id = pendingId.isNotEmpty ? pendingId : '$playlistId::$name';
        channels.add(
          TvChannel(
            id: id,
            name: name,
            streamUrl: line,
            logoUrl: pendingLogo,
            group: pendingGroup.isNotEmpty ? pendingGroup : 'General',
            playlistId: playlistId,
            userAgent: pendingUa,
            referrer: pendingReferrer,
          ),
        );
        resetPending();
      }
    }

    return channels;
  }

  /// Extracts `attr="val"` or `attr='val'` case-insensitively without splitting
  /// on commas inside quotes.
  String _extractAttribute(String line, String attrName) {
    final lower = line.toLowerCase();
    final target = attrName.toLowerCase();
    var idx = 0;
    while (idx <= lower.length - target.length - 2) {
      final found = lower.indexOf(target, idx);
      if (found == -1) return '';
      final boundaryBefore = found == 0 ||
          line[found - 1] == ' ' ||
          line[found - 1] == ',' ||
          line[found - 1] == ':';
      final eqPos = found + target.length;
      if (boundaryBefore &&
          eqPos + 1 < line.length &&
          line[eqPos] == '=') {
        final quote = line[eqPos + 1];
        if (quote == '"' || quote == "'") {
          final start = eqPos + 2;
          final end = line.indexOf(quote, start);
          if (end != -1) {
            return line.substring(start, end).trim();
          }
        }
      }
      idx = found + 1;
    }
    return '';
  }

  /// Finds the unquoted `,` separating EXTINF attributes from the channel title.
  int _findTitleCommaIndex(String line) {
    String? activeQuote;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (activeQuote != null) {
        if (ch == activeQuote) activeQuote = null;
      } else if (ch == '"' || ch == "'") {
        activeQuote = ch;
      } else if (ch == ',') {
        return i;
      }
    }
    return line.indexOf(',');
  }
}
