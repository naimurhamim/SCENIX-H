import 'package:flutter/foundation.dart';

import '../models/bdix_server.dart';
import '../models/tv_channel.dart';
import '../services/adapters/bdix_live_tv_adapter.dart';
import '../services/m3u_tv_service.dart';
import '../services/storage_service.dart';

/// Manages Live TV M3U playlists & native BDIX Live TV `/api/channels` panels,
/// deduplicating identical channels across sources into multi-mirror failovers
/// while remembering category & last-watched channel.
class LiveTvProvider extends ChangeNotifier {
  LiveTvProvider({
    required this.service,
    required this.storage,
    BdixLiveTvAdapter? panelAdapter,
  }) : panelAdapter = panelAdapter ?? BdixLiveTvAdapter(transport: service.transport);

  final M3uTvService service;
  final StorageService storage;
  final BdixLiveTvAdapter panelAdapter;

  static final List<TvPlaylistSource> defaultPlaylists = [
    const TvPlaylistSource(
      id: 'iptv_bd',
      name: 'Bangladesh Live TV',
      source: 'https://iptv-org.github.io/iptv/countries/bd.m3u',
      isEnabled: true,
    ),
    const TvPlaylistSource(
      id: 'iptv_ben',
      name: 'Bengali Channels (BD & IN)',
      source: 'https://iptv-org.github.io/iptv/languages/ben.m3u',
      isEnabled: true,
    ),
    const TvPlaylistSource(
      id: 'iptv_movies',
      name: 'Free Movies Live TV',
      source: 'https://iptv-org.github.io/iptv/categories/movies.m3u',
      isEnabled: true,
    ),
    const TvPlaylistSource(
      id: 'iptv_sports',
      name: 'Global Sports IPTV',
      source: 'https://iptv-org.github.io/iptv/categories/sports.m3u',
      isEnabled: true,
    ),
    const TvPlaylistSource(
      id: 'iptv_news',
      name: 'World News IPTV',
      source: 'https://iptv-org.github.io/iptv/categories/news.m3u',
      isEnabled: false,
    ),
    const TvPlaylistSource(
      id: 'iptv_entertainment',
      name: 'Entertainment Live TV',
      source: 'https://iptv-org.github.io/iptv/categories/entertainment.m3u',
      isEnabled: false,
    ),
    const TvPlaylistSource(
      id: 'iptv_kids',
      name: 'Kids Live TV',
      source: 'https://iptv-org.github.io/iptv/categories/kids.m3u',
      isEnabled: false,
    ),
    const TvPlaylistSource(
      id: 'iptv_animation',
      name: 'Animation & Anime TV',
      source: 'https://iptv-org.github.io/iptv/categories/animation.m3u',
      isEnabled: false,
    ),
    const TvPlaylistSource(
      id: 'iptv_documentary',
      name: 'Documentary Live TV',
      source: 'https://iptv-org.github.io/iptv/categories/documentary.m3u',
      isEnabled: false,
    ),
    const TvPlaylistSource(
      id: 'iptv_in',
      name: 'India Live TV',
      source: 'https://iptv-org.github.io/iptv/countries/in.m3u',
      isEnabled: false,
    ),
  ];

  List<TvPlaylistSource> _playlists = const [];
  List<TvChannel> _m3uRawChannels = const [];
  List<TvChannel> _bdixPanelChannels = const [];
  List<TvChannel> _channels = const [];
  Map<String, List<TvChannel>> _mirrorsByKey = const {};

  Set<String> _favoriteIds = {};
  String _selectedGroup = 'All';
  String _searchQuery = '';
  String? _lastChannelKey;
  bool _favoritesOnly = false;
  bool _isLoading = false;
  bool _hasLoadedOnce = false;
  String? _error;

  List<TvPlaylistSource> get playlists => _playlists;
  List<TvChannel> get channels => _channels;
  Set<String> get favoriteIds => _favoriteIds;
  String get selectedGroup => _selectedGroup;
  String get searchQuery => _searchQuery;
  String? get lastChannelKey => _lastChannelKey;
  bool get favoritesOnly => _favoritesOnly;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get bdixPanelChannelCount => _bdixPanelChannels.length;

  /// Returns all mirror streams sorted cleanly (BDIX LAN panels first, then M3U).
  List<TvChannel> mirrorsFor(TvChannel channel) {
    final key = TvChannel.canonicalChannelKey(channel.name);
    return _mirrorsByKey[key] ?? [channel];
  }

  List<String> get groups {
    final counts = <String, int>{};
    for (final ch in _channels) {
      counts[ch.group] = (counts[ch.group] ?? 0) + 1;
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    return ['All', ...keys];
  }

  List<TvChannel> get filteredChannels {
    final q = _searchQuery.trim().toLowerCase();
    return _channels.where((ch) {
      if (_favoritesOnly && !_favoriteIds.contains(ch.id)) return false;
      if (_selectedGroup != 'All' && ch.group != _selectedGroup) return false;
      if (q.isNotEmpty) {
        return ch.name.toLowerCase().contains(q) ||
            ch.group.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  Future<void> init() async {
    final saved = await storage.loadTvPlaylists();
    if (saved == null || saved.isEmpty) {
      _playlists = List<TvPlaylistSource>.from(defaultPlaylists);
    } else {
      final merged = List<TvPlaylistSource>.from(saved);
      final existingIds = merged.map((p) => p.id).toSet();
      var added = false;
      for (final def in defaultPlaylists) {
        if (existingIds.add(def.id)) {
          merged.add(def);
          added = true;
        }
      }
      _playlists = merged;
      if (added) {
        await storage.saveTvPlaylists(_playlists);
      }
    }
    final favs = await storage.loadFavoriteTvChannelIds();
    _favoriteIds = favs.toSet();
    final state = await storage.loadLiveTvState();
    if (state.lastGroup != null && state.lastGroup!.isNotEmpty) {
      _selectedGroup = state.lastGroup!;
    }
    _lastChannelKey = state.lastChannelKey;
    notifyListeners();
  }

  Future<void> ensureLoaded({List<BdixServer> bdixServers = const []}) async {
    if (_hasLoadedOnce || _isLoading) return;
    await refreshChannels(bdixServers: bdixServers);
  }

  void _rebuildUnifiedChannels() {
    final combined = <TvChannel>[..._bdixPanelChannels, ..._m3uRawChannels];
    final grouped = <String, List<TvChannel>>{};
    final seenUrlsByKey = <String, Set<String>>{};

    for (final ch in combined) {
      final key = TvChannel.canonicalChannelKey(ch.name);
      final urlSet = seenUrlsByKey.putIfAbsent(key, () => <String>{});
      if (!urlSet.add(ch.streamUrl)) continue;
      grouped.putIfAbsent(key, () => <TvChannel>[]).add(ch);
    }

    final primaryList = <TvChannel>[];
    for (final mirrors in grouped.values) {
      mirrors.sort((a, b) {
        if (a.isBdixPanel != b.isBdixPanel) {
          return a.isBdixPanel ? -1 : 1;
        }
        return 0;
      });
      primaryList.add(mirrors.first);
    }

    _mirrorsByKey = grouped;
    _channels = primaryList;
    if (_selectedGroup != 'All' && !groups.contains(_selectedGroup)) {
      _selectedGroup = 'All';
    }
  }

  /// Syncs native BDIX Live TV `/api/channels` panels discovered on the ISP.
  Future<void> syncBdixPanels(List<BdixServer> servers) async {
    final tvServers = servers
        .where((s) => s.isAlive && s.isEnabled && s.type.isLiveTvPanel)
        .toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));
    if (tvServers.isEmpty) {
      if (_bdixPanelChannels.isNotEmpty) {
        _bdixPanelChannels = const [];
        _rebuildUnifiedChannels();
        notifyListeners();
      }
      return;
    }

    final fetched = await Future.wait(
      tvServers.map(
        (s) => panelAdapter.fetchChannels(s).catchError((_) => <TvChannel>[]),
      ),
    );
    _bdixPanelChannels = fetched.expand((e) => e).toList();
    _rebuildUnifiedChannels();
    notifyListeners();
  }

  Future<void> refreshChannels({
    bool forceRefresh = false,
    List<BdixServer> bdixServers = const [],
  }) async {
    if (_playlists.isEmpty) {
      await init();
    }
    _hasLoadedOnce = true;
    _isLoading = true;
    _error = null;
    notifyListeners();

    final enabled = _playlists.where((p) => p.isEnabled).toList();
    final collectedM3u = <TvChannel>[];
    final seenUrls = <String>{};
    final updatedPlaylists = List<TvPlaylistSource>.from(_playlists);
    final errors = <String>[];

    final m3uFuture = Future.wait(
      enabled.map((pl) async {
        try {
          final parsed = await service.loadPlaylist(pl, forceRefresh: forceRefresh);
          final idx = updatedPlaylists.indexWhere((e) => e.id == pl.id);
          if (idx != -1) {
            updatedPlaylists[idx] = pl.copyWith(
              channelCount: parsed.length,
              lastSyncedAt: DateTime.now(),
            );
          }
          for (final ch in parsed) {
            if (seenUrls.add(ch.streamUrl)) {
              collectedM3u.add(ch);
            }
          }
        } catch (e) {
          errors.add('${pl.name}: $e');
        }
      }),
    );

    final panelFuture =
        bdixServers.isNotEmpty ? syncBdixPanels(bdixServers) : Future.value();

    await Future.wait([m3uFuture, panelFuture]);

    _playlists = updatedPlaylists;
    _m3uRawChannels = collectedM3u;
    _rebuildUnifiedChannels();
    if (_channels.isEmpty && errors.isNotEmpty) {
      _error = errors.first;
    }
    _isLoading = false;
    notifyListeners();
    await storage.saveTvPlaylists(_playlists);
  }

  /// Directly merges external or test-supplied channel lists into the unified catalog.
  void ingestTestChannels({
    List<TvChannel> bdixChannels = const [],
    List<TvChannel> m3uChannels = const [],
  }) {
    _bdixPanelChannels = bdixChannels;
    _m3uRawChannels = m3uChannels;
    _rebuildUnifiedChannels();
    notifyListeners();
  }

  Future<void> recordLastWatchedChannel(TvChannel ch) async {
    final key = TvChannel.canonicalChannelKey(ch.name);
    if (_lastChannelKey == key) return;
    _lastChannelKey = key;
    notifyListeners();
    await storage.saveLiveTvState(
      lastGroup: _selectedGroup,
      lastChannelKey: _lastChannelKey,
    );
  }

  Future<void> addPlaylist({
    required String name,
    required String source,
    bool isLocalFile = false,
  }) async {
    final cleanSrc = source.trim();
    if (cleanSrc.isEmpty) return;
    final cleanName = name.trim().isEmpty
        ? (isLocalFile ? 'Local M3U Playlist' : 'Custom IPTV Playlist')
        : name.trim();
    final created = TvPlaylistSource(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: cleanName,
      source: cleanSrc,
      isLocalFile: isLocalFile,
      isEnabled: true,
    );
    _playlists = [created, ..._playlists];
    await storage.saveTvPlaylists(_playlists);
    await refreshChannels(forceRefresh: true);
  }

  /// Imports raw M3U content parsed directly (useful when FilePicker returns bytes on Web).
  Future<void> importM3uText({
    required String name,
    required String content,
    String? sourcePath,
  }) async {
    if (sourcePath != null && sourcePath.isNotEmpty) {
      await addPlaylist(name: name, source: sourcePath, isLocalFile: true);
      return;
    }
    final pl = TvPlaylistSource(
      id: 'pl_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      source: name,
      isLocalFile: true,
      isEnabled: true,
    );
    final parsed = service.parseM3u(content, playlistId: pl.id);
    _playlists = [pl.copyWith(channelCount: parsed.length), ..._playlists];
    _m3uRawChannels = [...parsed, ..._m3uRawChannels];
    _rebuildUnifiedChannels();
    notifyListeners();
    await storage.saveTvPlaylists(_playlists);
  }

  Future<void> togglePlaylist(String playlistId, bool enabled) async {
    _playlists = _playlists
        .map((p) => p.id == playlistId ? p.copyWith(isEnabled: enabled) : p)
        .toList();
    notifyListeners();
    await storage.saveTvPlaylists(_playlists);
    await refreshChannels();
  }

  Future<void> removePlaylist(String playlistId) async {
    _playlists = _playlists.where((p) => p.id != playlistId).toList();
    await storage.saveTvPlaylists(_playlists);
    await refreshChannels();
  }

  void setGroup(String group) {
    if (_selectedGroup == group) return;
    _selectedGroup = group;
    notifyListeners();
    storage.saveLiveTvState(
      lastGroup: _selectedGroup,
      lastChannelKey: _lastChannelKey,
    );
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  void toggleFavoritesOnly() {
    _favoritesOnly = !_favoritesOnly;
    notifyListeners();
  }

  bool isFavorite(String channelId) => _favoriteIds.contains(channelId);

  Future<void> toggleFavorite(String channelId) async {
    if (_favoriteIds.contains(channelId)) {
      _favoriteIds.remove(channelId);
    } else {
      _favoriteIds.add(channelId);
    }
    notifyListeners();
    await storage.saveFavoriteTvChannelIds(_favoriteIds.toList());
  }
}
