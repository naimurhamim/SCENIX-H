import '../../models/bdix_server.dart';
import '../../models/tv_channel.dart';
import '../bdix_transport.dart';
import '../m3u_tv_service.dart';

/// Adapter for BDIX ISP Live TV JSON panels & direct BDIX M3U endpoints,
/// supporting zero-buffering LAN/BDIX channels and session URL refreshes.
class BdixLiveTvAdapter {
  BdixLiveTvAdapter({required this.transport});

  final BdixTransport transport;

  String _channelsEndpoint(BdixServer server) {
    if (server.apiBaseUrl != null && server.apiBaseUrl!.isNotEmpty) {
      return server.apiBaseUrl!;
    }
    final uri = Uri.parse(server.baseUrl);
    final origin =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    return '$origin/api/channels';
  }

  String _originOf(String endpointUrl) {
    final uri = Uri.parse(endpointUrl);
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  String _resolveAgainstOrigin(String origin, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final clean = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return '$origin$clean';
  }

  bool _isM3uEndpoint(String endpoint) {
    final path = (Uri.tryParse(endpoint)?.path ?? endpoint).toLowerCase();
    return path.endsWith('.m3u') || path.endsWith('.m3u8');
  }

  Future<List<TvChannel>> _loadEndpointChannels(
    String endpoint,
    String playlistId, {
    required int timeoutMs,
  }) async {
    if (_isM3uEndpoint(endpoint)) {
      final raw = await transport.getText(endpoint, timeoutMs: timeoutMs);
      if (raw == null || raw.trim().isEmpty) return const [];
      final parsed = M3uTvService(transport: transport)
          .parseM3u(raw, playlistId: playlistId);
      final origin = _originOf(endpoint);
      return [
        for (final ch in parsed)
          if (_resolveAgainstOrigin(origin, ch.streamUrl).isNotEmpty)
            TvChannel(
              id: ch.id,
              name: ch.name,
              streamUrl: _resolveAgainstOrigin(origin, ch.streamUrl),
              logoUrl: _resolveAgainstOrigin(origin, ch.logoUrl),
              group: ch.group,
              playlistId: playlistId,
              userAgent: ch.userAgent,
              referrer: ch.referrer,
              panelApiUrl: endpoint,
              remoteChannelId: ch.id,
            ),
      ];
    }

    final data = await transport.getJson(endpoint, timeoutMs: timeoutMs);
    return parsePanelJson(
      data,
      endpoint: endpoint,
      playlistId: playlistId,
    );
  }

  /// Fetches live TV channels from a BDIX Live TV JSON panel or `.m3u` endpoint.
  Future<List<TvChannel>> fetchChannels(BdixServer server) async {
    final endpoint = _channelsEndpoint(server);
    return _loadEndpointChannels(endpoint, server.id, timeoutMs: 4500);
  }

  /// Pure parser converting raw `/api/channels` JSON into structured [TvChannel] entries.
  List<TvChannel> parsePanelJson(
    dynamic data, {
    required String endpoint,
    required String playlistId,
  }) {
    final List<dynamic> rawList;
    if (data is List<dynamic>) {
      rawList = data;
    } else if (data is Map<String, dynamic> && data['channels'] is List) {
      rawList = data['channels'] as List<dynamic>;
    } else if (data is Map<String, dynamic> && data['data'] is List) {
      rawList = data['data'] as List<dynamic>;
    } else {
      return const [];
    }

    final origin = _originOf(endpoint);
    final out = <TvChannel>[];

    for (final raw in rawList) {
      if (raw is! Map<String, dynamic>) continue;
      final name = (raw['name'] ?? raw['title'] ?? '').toString().trim();
      final rawUrl = (raw['url'] ?? raw['stream'] ?? '').toString().trim();
      if (name.isEmpty || rawUrl.isEmpty) continue;

      final remoteId = (raw['id'] ?? name).toString();
      final rawLogo = (raw['logo'] ?? raw['icon'] ?? '').toString();
      final category = (raw['category'] ?? raw['group'] ?? 'BDIX TV')
          .toString()
          .trim();

      out.add(
        TvChannel(
          id: '$playlistId::$remoteId',
          name: name,
          streamUrl: _resolveAgainstOrigin(origin, rawUrl),
          logoUrl: _resolveAgainstOrigin(origin, rawLogo),
          group: category.isEmpty ? 'BDIX TV' : category,
          playlistId: playlistId,
          panelApiUrl: endpoint,
          remoteChannelId: remoteId,
        ),
      );
    }

    return out;
  }

  /// Re-fetches fresh session-tokenized stream URL right before tuning or failing over.
  Future<String?> fetchFreshStreamUrl({
    required String panelApiUrl,
    required String remoteChannelId,
    required String channelName,
  }) async {
    final channels = await _loadEndpointChannels(
      panelApiUrl,
      'refresh',
      timeoutMs: 3000,
    );
    if (channels.isEmpty) return null;

    for (final ch in channels) {
      if (ch.remoteChannelId == remoteChannelId) {
        return ch.streamUrl;
      }
    }
    final canonical = TvChannel.canonicalChannelKey(channelName);
    for (final ch in channels) {
      if (TvChannel.canonicalChannelKey(ch.name) == canonical) {
        return ch.streamUrl;
      }
    }
    return null;
  }
}
