import '../../models/bdix_server.dart';
import '../../models/media_item.dart';
import '../../utils/media_filename_parser.dart';
import '../bdix_transport.dart';

/// Adapter for Emby / Jellyfin BDIX servers when public/guest browsing is enabled.
class EmbyJellyfinAdapter {
  EmbyJellyfinAdapter({required this.transport});

  final BdixTransport transport;

  String _root(BdixServer server) {
    if (server.apiBaseUrl != null && server.apiBaseUrl!.isNotEmpty) {
      return server.apiBaseUrl!;
    }
    final uri = Uri.parse(server.baseUrl);
    return '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
  }

  Future<List<MediaItem>> fetchCatalog(BdixServer server) async {
    final root = _root(server);
    final users = await transport.getJson('$root/Users/Public', timeoutMs: 4000);
    if (users is! List<dynamic> || users.isEmpty) return const [];

    final userId = (users.first as Map<String, dynamic>)['Id']?.toString();
    if (userId == null || userId.isEmpty) return const [];

    final data = await transport.getJson(
      '$root/Users/$userId/Items?Recursive=true&IncludeItemTypes=Movie,Series&SortBy=DateCreated&SortOrder=Descending&Limit=60&Fields=Overview,Genres,ProductionYear',
      timeoutMs: 6000,
    );
    if (data is! Map<String, dynamic>) return const [];

    final rawItems = data['Items'] as List<dynamic>? ?? const [];
    final out = <MediaItem>[];
    for (final raw in rawItems) {
      if (raw is! Map<String, dynamic>) continue;
      final id = raw['Id']?.toString() ?? '';
      final name = (raw['Name'] ?? '').toString().trim();
      if (id.isEmpty || name.isEmpty) continue;

      final type = (raw['Type'] ?? 'Movie').toString();
      final genres = (raw['Genres'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList();
      final isAnime = genres.any((g) => g.toLowerCase().contains('anime'));
      final kind = isAnime
          ? MediaKind.anime
          : (type == 'Series' ? MediaKind.series : MediaKind.movie);
      final year = raw['ProductionYear']?.toString();
      final poster = '$root/Items/$id/Images/Primary?maxWidth=500';
      final streamUrl = type == 'Series'
          ? '$root/web/index.html#!/item?id=$id'
          : '$root/Videos/$id/stream?static=true';

      out.add(
        MediaItem(
          id: 'emby_${server.hostLabel}_$id',
          matchKey: MediaFilenameParser.normalizedMatchKey(name, year),
          title: name,
          kind: kind,
          year: year,
          posterUrl: poster,
          backdropUrl: '$root/Items/$id/Images/Backdrop?maxWidth=1280',
          overview: raw['Overview']?.toString(),
          genres: genres.isEmpty ? [kind.label] : genres,
          rating: (raw['CommunityRating'] as num?)?.toDouble(),
          isRecent: true,
          sources: [
            StreamSource(
              serverId: server.id,
              serverName: server.name,
              serverPingMs: server.pingMs,
              streamUrl: streamUrl,
              isPortalOnly: type == 'Series',
            ),
          ],
          remoteServerId: server.id,
          remotePostId: id,
          detailLoaded: type != 'Series',
        ),
      );
    }
    return out;
  }
}
