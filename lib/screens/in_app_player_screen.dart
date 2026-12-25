import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';

import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../models/tv_channel.dart';
import '../providers/library_provider.dart';
import '../providers/live_tv_provider.dart';
import '../providers/settings_provider.dart';
import '../services/external_player_service.dart';
import '../services/online_subtitle_service.dart';
import '../services/storage_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import '../utils/player_helpers.dart';
import '../widgets/glass_surface.dart';

enum _ActiveDragGesture { none, brightness, volume, seek }

/// Full MX Player-style in-app media player powered by libmpv (`media_kit`),
/// featuring multi-track Dual Audio switching, embedded & sidecar/local `.srt`/`.vtt`
/// subtitles, 200% SW volume boost, brightness/seek gestures, aspect ratio cycling,
/// playback speed, screen lock, episode navigation, and BDIX server switching.
class InAppPlayerScreen extends StatefulWidget {
  const InAppPlayerScreen({
    super.key,
    required this.title,
    required this.sources,
    this.initialSourceIndex = 0,
    this.initialSubtitleUrl,
    this.playlistEpisodes = const [],
    this.currentEpisodeIndex = 0,
    this.mediaItem,
    this.seasonNumber,
    this.episodeNumber,
    this.isLiveStream = false,
    this.extraHttpHeaders = const {},
    this.liveChannels = const [],
    this.currentChannelIndex = 0,
  });

  final String title;
  final List<StreamSource> sources;
  final int initialSourceIndex;
  final String? initialSubtitleUrl;
  final List<EpisodeItem> playlistEpisodes;
  final int currentEpisodeIndex;
  final MediaItem? mediaItem;
  final int? seasonNumber;
  final int? episodeNumber;
  final bool isLiveStream;
  final Map<String, String> extraHttpHeaders;
  final List<TvChannel> liveChannels;
  final int currentChannelIndex;

  @override
  State<InAppPlayerScreen> createState() => _InAppPlayerScreenState();
}

class _InAppPlayerScreenState extends State<InAppPlayerScreen> {
  late final mk.Player _player;
  late final VideoController _videoController;
  final FocusNode _keyboardFocus = FocusNode();
  final List<StreamSubscription<dynamic>> _subs = [];

  late List<StreamSource> _activeSources;
  late int _sourceIndex;
  late int _episodeIndex;
  late int _channelIndex;
  late Map<String, String> _activeHeaders;
  late String _activeTitle;

  bool _playing = true;
  bool _buffering = true;
  bool _isLandscape = true;
  late final DesktopFullscreenController _desktopFullscreen;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _buffer = Duration.zero;
  double _volume = 100.0;
  double _preMuteVolume = 100.0;
  double _brightness = 1.0;
  double _speed = 1.0;
  PlayerAspectMode _aspectMode = PlayerAspectMode.fit;

  mk.Tracks _tracks = const mk.Tracks();
  mk.AudioTrack _activeAudio = mk.AudioTrack.auto();
  mk.SubtitleTrack _activeSub = mk.SubtitleTrack.auto();
  String? _activeExternalSubUrl;
  List<SubtitleTrack> _onlineSubs = const [];
  bool _initialSubApplied = false;
  bool _resumeApplied = false;

  final Set<String> _failedStreamUrls = {};
  bool _attemptingFailover = false;
  bool _refreshedPanelOnce = false;
  int _nextEpCountdown = 0;
  int _keyHoldRepeats = 0;
  bool _swDecodeFallbackTried = false;
  final HoldSpeedController _holdSpeed = HoldSpeedController();
  Map<String, bool> _installedAndroidPlayers = const {};
  Duration _lastPositionTick = Duration.zero;

  double _subtitleFontSize = 36.0;
  Color _subtitleColor = Colors.white;

  bool _showHud = true;
  bool _locked = false;
  bool _showUnlockButton = false;
  String? _playerError;
  String? _bannerNotice;

  _ActiveDragGesture _dragGesture = _ActiveDragGesture.none;
  Duration _seekPreviewPos = Duration.zero;
  Duration _seekDelta = Duration.zero;
  int _leftTapAccumSec = 0;
  int _rightTapAccumSec = 0;
  Offset? _doubleTapDownPos;

  Timer? _hudTimer;
  Timer? _bannerTimer;
  Timer? _tapAccumTimer;
  Timer? _saveProgressTimer;
  Timer? _unlockTimer;
  Timer? _nextEpTimer;
  Timer? _codecNoticeTimer;

  StorageService? _storage;
  LibraryProvider? _library;
  OnlineSubtitleService? _onlineSubService;
  LiveTvProvider? _liveTv;
  SettingsProvider? _settings;
  ExternalPlayerService? _externalPlayer;

  StreamSource get _currentSource => _activeSources[_sourceIndex];

  int? get _activeEpisodeNumber {
    if (widget.playlistEpisodes.isNotEmpty &&
        _episodeIndex >= 0 &&
        _episodeIndex < widget.playlistEpisodes.length) {
      return widget.playlistEpisodes[_episodeIndex].episodeNumber;
    }
    return widget.episodeNumber;
  }

  String? get _activeEpisodeTitle {
    if (widget.playlistEpisodes.isNotEmpty &&
        _episodeIndex >= 0 &&
        _episodeIndex < widget.playlistEpisodes.length) {
      return widget.playlistEpisodes[_episodeIndex].title;
    }
    return null;
  }

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _isDesktopPlatform =>
      isDesktopPlayerPlatform(defaultTargetPlatform, isWeb: kIsWeb);

  Future<void> _toggleDesktopFullscreen() async {
    await _desktopFullscreen.toggle();
    if (!mounted) return;
    setState(() {});
    _flashBanner(
      _desktopFullscreen.isFullscreen ? 'Borderless Fullscreen' : 'Windowed',
    );
  }

  Future<void> _exitDesktopFullscreen({bool showBanner = true}) async {
    final exited = await _desktopFullscreen.exit();
    if (!exited || !mounted) return;
    setState(() {});
    if (showBanner) _flashBanner('Windowed');
  }

  Future<void> _enterMobilePlaybackOrientation() async {
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } catch (_) {}
  }

  Future<void> _restoreSystemOrientation() async {
    try {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {}
  }

  Future<void> _toggleOrientation() async {
    final nextLandscape = !_isLandscape;
    setState(() => _isLandscape = nextLandscape);
    try {
      await SystemChrome.setPreferredOrientations(
        nextLandscape
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      );
    } catch (_) {}
    _flashBanner(nextLandscape ? 'Landscape' : 'Portrait');
  }

  @override
  void initState() {
    super.initState();
    _desktopFullscreen = DesktopFullscreenController(
      enabled: _isDesktopPlatform,
      onEnter: defaultEnterNativeFullscreen,
      onExit: defaultExitNativeFullscreen,
    );
    if (_isMobilePlatform) {
      unawaited(_enterMobilePlaybackOrientation());
    }
    _activeSources = List<StreamSource>.from(widget.sources);
    _sourceIndex = widget.initialSourceIndex.clamp(
      0,
      _activeSources.isEmpty ? 0 : _activeSources.length - 1,
    );
    _episodeIndex = widget.currentEpisodeIndex;
    _channelIndex = widget.currentChannelIndex;
    _activeHeaders = Map<String, String>.from(widget.extraHttpHeaders);
    _activeTitle = widget.title;

    _player = mk.Player(
      configuration: const mk.PlayerConfiguration(
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    _videoController = VideoController(_player);

    try {
      _storage = context.read<StorageService>();
    } catch (_) {}
    try {
      _library = context.read<LibraryProvider>();
    } catch (_) {}
    try {
      _onlineSubService = context.read<OnlineSubtitleService>();
    } catch (_) {}
    try {
      _liveTv = context.read<LiveTvProvider>();
    } catch (_) {}
    try {
      _settings = context.read<SettingsProvider>();
    } catch (_) {}
    try {
      _externalPlayer = context.read<ExternalPlayerService>();
    } catch (_) {}

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_detectInstalledAndroidPlayers());
    }

    _bindPlayerStreams();
    _openCurrentSource(initialSubUrl: widget.initialSubtitleUrl);
    if (!widget.isLiveStream) {
      unawaited(_loadOnlineSubtitles());
    }
    _scheduleHudAutoHide();

    if (!widget.isLiveStream) {
      _saveProgressTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _persistPosition(),
      );
    }
  }

  Future<void> _detectInstalledAndroidPlayers() async {
    final svc = _externalPlayer;
    if (svc == null) return;
    try {
      final installed = await svc.getInstalledAndroidPlayers();
      if (mounted) {
        setState(() => _installedAndroidPlayers = installed);
      }
    } catch (_) {}
  }

  PreferredPlayer _bestAvailableExternalPlayer() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      if (_installedAndroidPlayers['mx_pro'] == true) {
        return PreferredPlayer.mxPro;
      }
      if (_installedAndroidPlayers['mx_free'] == true) {
        return PreferredPlayer.mxFree;
      }
      if (_installedAndroidPlayers['vlc'] == true) {
        return PreferredPlayer.vlc;
      }
      if (_installedAndroidPlayers['mpv'] == true) {
        return PreferredPlayer.mpv;
      }
      return PreferredPlayer.askEveryTime;
    }
    return PreferredPlayer.vlc;
  }

  String _externalPlayerButtonLabel(PreferredPlayer p) =>
      p == PreferredPlayer.askEveryTime ? 'Open Externally' : 'Open in ${p.label}';

  void _startHoldSpeed() {
    final rate = _holdSpeed.startHold(
      currentSpeed: _speed,
      isLiveStream: widget.isLiveStream,
      isLocked: _locked,
    );
    if (rate == null) return;
    setState(() {});
    unawaited(_player.setRate(rate));
  }

  void _endHoldSpeed({bool applyRate = true}) {
    final restore = _holdSpeed.endHold();
    if (restore == null) return;
    if (mounted) {
      setState(() {});
    }
    if (applyRate) {
      unawaited(_player.setRate(restore));
    }
  }

  void _bindPlayerStreams() {
    _subs.add(
      _player.stream.playing.listen((v) {
        if (!mounted) return;
        setState(() {
          _playing = v;
          if (v &&
              _playerError != null &&
              _duration > Duration.zero &&
              _position > const Duration(seconds: 2)) {
            _playerError = null;
          }
        });
        if (v) {
          _scheduleHudAutoHide();
        } else {
          _hudTimer?.cancel();
        }
      }),
    );
    _subs.add(
      _player.stream.buffering.listen((v) {
        if (mounted) setState(() => _buffering = v);
      }),
    );
    _subs.add(
      _player.stream.position.listen((v) {
        if (!mounted) return;
        if (v > Duration.zero) {
          _codecNoticeTimer?.cancel();
        }
        final advanced =
            _playerError != null &&
            (v > _lastPositionTick + const Duration(milliseconds: 500) ||
                v > Duration.zero);
        _lastPositionTick = v;
        setState(() {
          _position = v;
          if (advanced) {
            _playerError = null;
          }
        });
      }),
    );
    _subs.add(
      _player.stream.duration.listen((v) {
        if (!mounted) return;
        setState(() => _duration = v);
        if (!widget.isLiveStream && v > Duration.zero && !_resumeApplied) {
          _resumeApplied = true;
          unawaited(_maybeApplyResume(v));
        }
        if (v > Duration.zero && !_initialSubApplied) {
          _initialSubApplied = true;
          unawaited(_applyInitialSubtitle());
        }
      }),
    );
    _subs.add(
      _player.stream.buffer.listen((v) {
        if (mounted) setState(() => _buffer = v);
      }),
    );
    _subs.add(
      _player.stream.tracks.listen((v) {
        if (mounted) setState(() => _tracks = v);
      }),
    );
    _subs.add(
      _player.stream.track.listen((v) {
        if (!mounted) return;
        setState(() {
          _activeAudio = v.audio;
          _activeSub = v.subtitle;
        });
      }),
    );
    _subs.add(
      _player.stream.volume.listen((v) {
        if (mounted && _dragGesture != _ActiveDragGesture.volume) {
          setState(() => _volume = v);
        }
      }),
    );
    _subs.add(
      _player.stream.rate.listen((v) {
        if (mounted && !_holdSpeed.isHolding) setState(() => _speed = v);
      }),
    );
    _subs.add(
      _player.stream.error.listen((err) {
        if (mounted && err.isNotEmpty) {
          unawaited(_handlePlaybackError(err));
        }
      }),
    );
    _subs.add(
      _player.stream.completed.listen((done) {
        if (mounted &&
            done &&
            !widget.isLiveStream &&
            _hasNextEpisode &&
            _nextEpCountdown == 0) {
          _startNextEpisodeCountdown();
        }
      }),
    );
  }

  Future<void> _trySoftwareDecodeFallback(String originalErr) async {
    if (!mounted) return;
    if (!_swDecodeFallbackTried) {
      _swDecodeFallbackTried = true;
      try {
        await (_player.platform as dynamic).setProperty('hwdec', 'no');
      } catch (_) {}
      if (!mounted) return;
      _flashBanner('Switched to Software Decode');
      await _openCurrentSource(
        startAt: _position > Duration.zero ? _position : null,
      );
      return;
    }
    if (_position == Duration.zero) {
      setState(() {
        _playerError = originalErr;
        _buffering = false;
      });
    }
  }

  Future<void> _handlePlaybackError(String err) async {
    if (isNonFatalPlaybackError(
      err,
      isPlaying: _playing,
      position: _position,
      duration: _duration,
    )) {
      if (isSubtitlePlaybackError(err) && mounted) {
        _flashBanner('Subtitle failed to load — continuing playback');
      }
      return;
    }
    if (isCodecProbeError(err)) {
      _codecNoticeTimer?.cancel();
      _codecNoticeTimer = Timer(const Duration(milliseconds: 2500), () {
        if (!mounted) return;
        if (_playing && _position > Duration.zero) return;
        unawaited(_trySoftwareDecodeFallback(err));
      });
      return;
    }
    if (_attemptingFailover || !mounted) return;
    _attemptingFailover = true;
    try {
      if (widget.isLiveStream &&
          !_refreshedPanelOnce &&
          _liveTv != null &&
          _channelIndex >= 0 &&
          _channelIndex < widget.liveChannels.length) {
        final ch = widget.liveChannels[_channelIndex];
        if (ch.isBdixPanel && ch.panelApiUrl != null) {
          _refreshedPanelOnce = true;
          final freshUrl = await _liveTv!.panelAdapter.fetchFreshStreamUrl(
            panelApiUrl: ch.panelApiUrl!,
            remoteChannelId: ch.remoteChannelId ?? '',
            channelName: ch.name,
          );
          if (mounted &&
              freshUrl != null &&
              freshUrl.isNotEmpty &&
              freshUrl != _currentSource.streamUrl) {
            final cur = _activeSources[_sourceIndex];
            _activeSources[_sourceIndex] = StreamSource(
              serverId: cur.serverId,
              serverName: cur.serverName,
              serverPingMs: cur.serverPingMs,
              streamUrl: freshUrl,
              quality: cur.quality,
            );
            await _openCurrentSource();
            _flashBanner('Refreshed BDIX live session…');
            return;
          }
        }
      }

      if (_activeSources.isNotEmpty) {
        _failedStreamUrls.add(_currentSource.streamUrl);
        final backupIdx = _activeSources.indexWhere(
          (s) =>
              s.streamUrl.isNotEmpty &&
              !_failedStreamUrls.contains(s.streamUrl),
        );
        if (backupIdx != -1) {
          final resumePos = widget.isLiveStream ? null : _position;
          setState(() {
            _sourceIndex = backupIdx;
            _refreshedPanelOnce = false;
          });
          await _openCurrentSource(startAt: resumePos);
          _flashBanner(
            'Switched to backup mirror (${_currentSource.serverName})',
          );
          return;
        }
      }

      if (mounted) {
        setState(() {
          _playerError = err;
          _buffering = false;
        });
      }
    } finally {
      _attemptingFailover = false;
    }
  }

  Future<void> _loadOnlineSubtitles() async {
    final imdbId = widget.mediaItem?.imdbId;
    if (_onlineSubService == null || imdbId == null || imdbId.isEmpty) return;
    final prefLang = _settings?.settings.preferredSubtitleLang ?? 'auto';
    if (prefLang == 'off') return;

    final fetched = await _onlineSubService!.fetchSubtitles(
      imdbId: imdbId,
      kind: widget.mediaItem!.kind,
      season: widget.seasonNumber,
      episode: _activeEpisodeNumber,
      preferredLang: prefLang,
    );
    if (!mounted) return;
    setState(() => _onlineSubs = fetched);

    if (_activeExternalSubUrl == null &&
        (_activeSub.id == 'auto' || _activeSub.id == 'no') &&
        fetched.isNotEmpty) {
      SubtitleTrack pick = fetched.first;
      if (prefLang == 'auto') {
        pick = fetched.firstWhere(
          (s) => s.languageCode == 'eng',
          orElse: () => fetched.first,
        );
      }
      _activeExternalSubUrl = pick.url;
      try {
        await _player.setSubtitleTrack(mk.SubtitleTrack.uri(pick.url));
        if (mounted) _flashBanner('Auto Subtitle: ${pick.label}');
      } catch (_) {}
    }
  }

  void _startNextEpisodeCountdown() {
    _nextEpTimer?.cancel();
    setState(() => _nextEpCountdown = 5);
    _nextEpTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_nextEpCountdown <= 1) {
        timer.cancel();
        setState(() => _nextEpCountdown = 0);
        unawaited(_switchEpisode(_episodeIndex + 1));
      } else {
        setState(() => _nextEpCountdown--);
      }
    });
  }

  void _cancelNextEpisodeCountdown() {
    _nextEpTimer?.cancel();
    if (_nextEpCountdown != 0) {
      setState(() => _nextEpCountdown = 0);
    }
  }

  Future<void> _openCurrentSource({
    String? initialSubUrl,
    Duration? startAt,
  }) async {
    if (_activeSources.isEmpty) return;
    _cancelNextEpisodeCountdown();
    _codecNoticeTimer?.cancel();
    _endHoldSpeed(applyRate: false);
    final src = _currentSource;
    setState(() {
      _playerError = null;
      _buffering = true;
      _position = Duration.zero;
      _duration = Duration.zero;
      _buffer = Duration.zero;
      _lastPositionTick = Duration.zero;
      _initialSubApplied = false;
      _resumeApplied = startAt != null;
      _activeExternalSubUrl = initialSubUrl ??
          (src.subtitles.isNotEmpty ? src.subtitles.first.url : null);
    });

    final mergedHeaders = <String, String>{
      'User-Agent': 'Mozilla/5.0 SCENIX-H/1.0',
      ..._activeHeaders,
    };

    await _player.open(
      mk.Media(
        src.streamUrl,
        httpHeaders: mergedHeaders,
        start: widget.isLiveStream ? null : startAt,
      ),
    );
  }

  Future<void> _maybeApplyResume(Duration totalDuration) async {
    if (widget.isLiveStream || _storage == null || _activeSources.isEmpty) {
      return;
    }
    var savedSec =
        await _storage!.loadPlaybackPositionSec(_currentSource.streamUrl);
    if (savedSec <= 10 && widget.mediaItem != null && _library != null) {
      final hist = _library!.latestForMedia(widget.mediaItem!);
      if (hist != null &&
          hist.seasonNumber == widget.seasonNumber &&
          hist.episodeNumber == _activeEpisodeNumber &&
          hist.isInProgress) {
        savedSec = hist.positionSeconds;
      }
    }
    if (!mounted) return;
    if (savedSec > 10 && savedSec < totalDuration.inSeconds - 15) {
      await _player.seek(Duration(seconds: savedSec));
      _flashBanner(
        'Resumed from ${formatPlayerDuration(Duration(seconds: savedSec))}',
      );
    }
  }

  Future<void> _applyInitialSubtitle() async {
    final url = _activeExternalSubUrl;
    if (url != null && url.isNotEmpty) {
      await _player.setSubtitleTrack(mk.SubtitleTrack.uri(url));
    }
  }

  Future<void> _persistPosition() async {
    if (widget.isLiveStream || _storage == null || _activeSources.isEmpty) {
      return;
    }
    if (_position.inSeconds > 8) {
      await _storage!.savePlaybackPositionSec(
        _currentSource.streamUrl,
        _position.inSeconds,
      );
      if (widget.mediaItem != null && _library != null) {
        await _library!.recordPlayback(
          mediaItem: widget.mediaItem!,
          streamUrl: _currentSource.streamUrl,
          serverName: _currentSource.serverName,
          positionSeconds: _position.inSeconds,
          durationSeconds: _duration.inSeconds,
          episodeTitle: _activeEpisodeTitle,
          seasonNumber: widget.seasonNumber,
          episodeNumber: _activeEpisodeNumber,
        );
      }
    }
  }

  @override
  void dispose() {
    unawaited(_persistPosition());
    _endHoldSpeed(applyRate: false);
    _desktopFullscreen.exitIfActive();
    if (_isMobilePlatform) {
      unawaited(_restoreSystemOrientation());
    }
    _hudTimer?.cancel();
    _bannerTimer?.cancel();
    _tapAccumTimer?.cancel();
    _saveProgressTimer?.cancel();
    _unlockTimer?.cancel();
    _nextEpTimer?.cancel();
    _codecNoticeTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _keyboardFocus.dispose();
    _player.dispose();
    super.dispose();
  }

  void _scheduleHudAutoHide() {
    _hudTimer?.cancel();
    if (!_playing || _locked) return;
    _hudTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing && _dragGesture == _ActiveDragGesture.none) {
        setState(() => _showHud = false);
      }
    });
  }

  void _flashBanner(String msg) {
    _bannerTimer?.cancel();
    setState(() => _bannerNotice = msg);
    _bannerTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _bannerNotice = null);
    });
  }

  Future<void> _seekBy(int deltaSeconds) async {
    final maxSec = _duration.inSeconds;
    final targetSec = (_position.inSeconds + deltaSeconds).clamp(
      0,
      maxSec > 0 ? maxSec : 999999,
    );
    await _player.seek(Duration(seconds: targetSec));
  }

  void _handleSingleTap() {
    if (_locked) {
      setState(() => _showUnlockButton = true);
      _unlockTimer?.cancel();
      _unlockTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _showUnlockButton = false);
      });
      return;
    }
    setState(() => _showHud = !_showHud);
    if (_showHud) _scheduleHudAutoHide();
  }

  void _handleDoubleTap(double viewportWidth) {
    if (_locked || _doubleTapDownPos == null) return;
    if (widget.isLiveStream) {
      if (_isDesktopPlatform) {
        unawaited(_toggleDesktopFullscreen());
      } else {
        _player.playOrPause();
      }
      return;
    }
    final x = _doubleTapDownPos!.dx;
    if (x < viewportWidth * 0.34) {
      _seekBy(-10);
      _tapAccumTimer?.cancel();
      setState(() {
        _leftTapAccumSec += 10;
        _rightTapAccumSec = 0;
      });
      _tapAccumTimer = Timer(const Duration(milliseconds: 850), () {
        if (mounted) setState(() => _leftTapAccumSec = 0);
      });
    } else if (x > viewportWidth * 0.66) {
      _seekBy(10);
      _tapAccumTimer?.cancel();
      setState(() {
        _rightTapAccumSec += 10;
        _leftTapAccumSec = 0;
      });
      _tapAccumTimer = Timer(const Duration(milliseconds: 850), () {
        if (mounted) setState(() => _rightTapAccumSec = 0);
      });
    } else if (_isDesktopPlatform) {
      unawaited(_toggleDesktopFullscreen());
    } else {
      _player.playOrPause();
      _flashBanner(_playing ? 'Paused' : 'Playing');
    }
  }

  void _onVerticalDragStart(DragStartDetails details, double viewportWidth) {
    if (_locked) return;
    _hudTimer?.cancel();
    setState(() {
      _dragGesture = details.localPosition.dx < viewportWidth * 0.5
          ? _ActiveDragGesture.brightness
          : _ActiveDragGesture.volume;
    });
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double viewportHeight) {
    if (_locked || _dragGesture == _ActiveDragGesture.none) return;
    final deltaFrac = -details.delta.dy / (viewportHeight * 0.65);
    if (_dragGesture == _ActiveDragGesture.brightness) {
      setState(() {
        _brightness = clampPlayerBrightness(_brightness + deltaFrac);
      });
    } else if (_dragGesture == _ActiveDragGesture.volume) {
      final nextVol = clampVolumeBoost(_volume + deltaFrac * 200.0);
      setState(() => _volume = nextVol);
      unawaited(_player.setVolume(nextVol));
    }
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_locked || widget.isLiveStream || _duration <= Duration.zero) return;
    _hudTimer?.cancel();
    setState(() {
      _dragGesture = _ActiveDragGesture.seek;
      _seekPreviewPos = _position;
      _seekDelta = Duration.zero;
    });
  }

  void _onHorizontalDragUpdate(
    DragUpdateDetails details,
    double viewportWidth,
  ) {
    if (_locked || _dragGesture != _ActiveDragGesture.seek) return;
    final deltaSec = (details.delta.dx / viewportWidth) * 180.0;
    final nextSec = (_seekPreviewPos.inSeconds + deltaSec).clamp(
      0.0,
      _duration.inSeconds.toDouble(),
    );
    final nextPos = Duration(seconds: nextSec.round());
    setState(() {
      _seekPreviewPos = nextPos;
      _seekDelta = nextPos - _position;
    });
  }

  Future<void> _onDragEnd() async {
    if (_dragGesture == _ActiveDragGesture.seek) {
      await _player.seek(_seekPreviewPos);
    }
    if (mounted) {
      setState(() => _dragGesture = _ActiveDragGesture.none);
      _scheduleHudAutoHide();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      if (_desktopFullscreen.isFullscreen) {
        unawaited(_exitDesktopFullscreen());
        return KeyEventResult.handled;
      }
      _desktopFullscreen.exitIfActive();
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (_locked) return KeyEventResult.ignored;

    if (_isDesktopPlatform &&
        event is KeyDownEvent &&
        (key == LogicalKeyboardKey.keyF ||
            key == LogicalKeyboardKey.f11 ||
            (key == LogicalKeyboardKey.enter &&
                HardwareKeyboard.instance.isAltPressed))) {
      unawaited(_toggleDesktopFullscreen());
      return KeyEventResult.handled;
    }

    if (widget.isLiveStream && widget.liveChannels.length > 1) {
      if (key == LogicalKeyboardKey.pageUp) {
        _switchLiveChannel(
          (_channelIndex + 1) % widget.liveChannels.length,
        );
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.pageDown) {
        _switchLiveChannel(
          (_channelIndex - 1 + widget.liveChannels.length) %
              widget.liveChannels.length,
        );
        return KeyEventResult.handled;
      }
    }

    if (event is KeyDownEvent &&
        (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK)) {
      _player.playOrPause();
      return KeyEventResult.handled;
    }
    if (!widget.isLiveStream &&
        (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyJ)) {
      _keyHoldRepeats = event is KeyRepeatEvent ? _keyHoldRepeats + 1 : 0;
      final step = _keyHoldRepeats < 3
          ? 10
          : (_keyHoldRepeats < 8 ? 20 : (_keyHoldRepeats < 14 ? 30 : 60));
      _seekBy(-step);
      _flashBanner('-${step}s');
      return KeyEventResult.handled;
    }
    if (!widget.isLiveStream &&
        (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyL)) {
      _keyHoldRepeats = event is KeyRepeatEvent ? _keyHoldRepeats + 1 : 0;
      final step = _keyHoldRepeats < 3
          ? 10
          : (_keyHoldRepeats < 8 ? 20 : (_keyHoldRepeats < 14 ? 30 : 60));
      _seekBy(step);
      _flashBanner('+${step}s');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      final next = clampVolumeBoost(_volume + 10);
      setState(() => _volume = next);
      _player.setVolume(next);
      _flashBanner('Volume ${next.round()}%');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      final next = clampVolumeBoost(_volume - 10);
      setState(() => _volume = next);
      _player.setVolume(next);
      _flashBanner('Volume ${next.round()}%');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _toggleMute();
      return KeyEventResult.handled;
    }
    if (!_isDesktopPlatform && key == LogicalKeyboardKey.keyC) {
      _cycleAspectRatio();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA) {
      _showAudioTrackSheet();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS) {
      _showSubtitleManagerSheet();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toggleMute() {
    if (_volume > 0) {
      _preMuteVolume = _volume;
      setState(() => _volume = 0);
      _player.setVolume(0);
      _flashBanner('Muted');
    } else {
      final restore = _preMuteVolume > 0 ? _preMuteVolume : 100.0;
      setState(() => _volume = restore);
      _player.setVolume(restore);
      _flashBanner('Volume ${restore.round()}%');
    }
  }

  void _cycleAspectRatio() {
    setState(() => _aspectMode = _aspectMode.next());
    _flashBanner('Aspect: ${_aspectMode.label}');
  }

  bool get _hasPrevEpisode =>
      widget.playlistEpisodes.isNotEmpty && _episodeIndex > 0;
  bool get _hasNextEpisode =>
      widget.playlistEpisodes.isNotEmpty &&
      _episodeIndex < widget.playlistEpisodes.length - 1;

  bool get _hasPrevChannel =>
      widget.isLiveStream && widget.liveChannels.length > 1 && _channelIndex > 0;
  bool get _hasNextChannel =>
      widget.isLiveStream &&
      widget.liveChannels.length > 1 &&
      _channelIndex < widget.liveChannels.length - 1;

  Future<void> _switchLiveChannel(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= widget.liveChannels.length) return;
    final ch = widget.liveChannels[nextIdx];
    final mirrors = _liveTv?.mirrorsFor(ch) ?? [ch];
    unawaited(_liveTv?.recordLastWatchedChannel(ch));
    setState(() {
      _channelIndex = nextIdx;
      _activeTitle = ch.name;
      _activeHeaders = ch.httpHeaders;
      _failedStreamUrls.clear();
      _refreshedPanelOnce = false;
      _swDecodeFallbackTried = false;
      _activeSources = mirrors
          .map(
            (m) => StreamSource(
              serverId: m.panelApiUrl ?? m.playlistId,
              serverName: m.isBdixPanel
                  ? 'BDIX Live Panel • ${m.group}'
                  : 'Live TV • ${m.group}',
              serverPingMs: m.isBdixPanel ? 10 : 50,
              streamUrl: m.streamUrl,
            ),
          )
          .toList();
      _sourceIndex = 0;
    });
    await _openCurrentSource();
    _flashBanner(ch.name);
  }

  Future<void> _switchEpisode(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= widget.playlistEpisodes.length) return;
    await _persistPosition();
    _cancelNextEpisodeCountdown();
    final ep = widget.playlistEpisodes[nextIdx];
    if (ep.sources.isEmpty) return;
    final baseShow = widget.title.split(' — ').first;
    setState(() {
      _episodeIndex = nextIdx;
      _activeSources = List<StreamSource>.from(ep.sources);
      _sourceIndex = 0;
      _activeTitle = '$baseShow — ${ep.title}';
      _onlineSubs = const [];
      _failedStreamUrls.clear();
      _swDecodeFallbackTried = false;
    });
    await _openCurrentSource();
    unawaited(_loadOnlineSubtitles());
  }

  Future<void> _switchServer(int idx) async {
    if (idx < 0 || idx >= _activeSources.length || idx == _sourceIndex) return;
    final resumeFrom = _position;
    setState(() => _sourceIndex = idx);
    await _openCurrentSource(startAt: resumeFrom);
    _flashBanner('Switched to ${_currentSource.serverName}');
  }

  Future<void> _launchExternalPlayer([PreferredPlayer? preferred]) async {
    final svc = _externalPlayer ?? context.read<ExternalPlayerService>();
    final src = _currentSource;
    final target = preferred ?? _bestAvailableExternalPlayer();
    final outcome = await svc.launch(
      streamUrl: src.streamUrl,
      title: _activeTitle,
      player: target,
      subtitleUrl: _activeExternalSubUrl,
    );
    if (outcome.success && !widget.isLiveStream && _library != null) {
      final fallbackKey = _activeTitle.trim().toLowerCase();
      final item = widget.mediaItem ??
          MediaItem(
            id: 'ext_${src.streamUrl.hashCode}',
            matchKey: fallbackKey,
            title: _activeTitle,
            kind: MediaKind.movie,
            sources: _activeSources,
          );
      unawaited(
        _library!.recordExternalLaunch(
          mediaItem: item,
          streamUrl: src.streamUrl,
          serverName: src.serverName,
          playerName: target == PreferredPlayer.askEveryTime
              ? 'External Player'
              : target.label,
          episodeTitle: _activeEpisodeTitle,
          seasonNumber: widget.seasonNumber,
          episodeNumber: _activeEpisodeNumber,
        ),
      );
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(outcome.message)));
  }

  void _showAudioTrackSheet() {
    final c = context.scenix;
    final audioTracks = _tracks.audio;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassContainer(
        borderRadius: ScenixRadius.xl,
        blur: 18,
        elevated: true,
        padding: const EdgeInsets.all(ScenixSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Audio / Dub Track',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Switch between Hindi, English, Bangla, Japanese or Original audio tracks.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final t in audioTracks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassContainer(
                      borderRadius: ScenixRadius.md,
                      borderColor: t.id == _activeAudio.id
                          ? c.primary
                          : c.glassBorder,
                      fillColor: t.id == _activeAudio.id
                          ? c.primarySoft
                          : c.surfaceSubtle,
                      onTap: () {
                        _player.setAudioTrack(t);
                        Navigator.of(ctx).pop();
                        _flashBanner('Audio: ${_audioTrackLabel(t)}');
                      },
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            t.id == _activeAudio.id
                                ? ScenixIcons.audioTrack
                                : ScenixIcons.audioTrack,
                            color: t.id == _activeAudio.id
                                ? c.primary
                                : c.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _audioTrackLabel(t),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (t.id == _activeAudio.id)
                            Icon(ScenixIcons.check, color: c.primary),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSubtitleManagerSheet() {
    final c = context.scenix;
    final urlCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final embeddedSubs = _tracks.subtitle;
          final sidecars = _currentSource.subtitles;
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: GlassContainer(
              borderRadius: ScenixRadius.xl,
              blur: 18,
              elevated: true,
              padding: const EdgeInsets.all(ScenixSpacing.lg),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 540),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Subtitles & Styling',
                        style: Theme.of(context)
                            .textTheme
                            .titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),

                      // Local FilePicker + URL loader
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () async {
                              final res = await FilePicker.pickFiles(
                                type: FileType.custom,
                                allowedExtensions: ['srt', 'vtt', 'ass', 'ssa'],
                              );
                              if (res == null || res.files.isEmpty) return;
                              final path = res.files.first.path;
                              if (path != null && path.isNotEmpty) {
                                await _player.setSubtitleTrack(
                                  mk.SubtitleTrack.uri(path),
                                );
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                if (mounted) {
                                  _flashBanner('Loaded local subtitle');
                                }
                              }
                            },
                            icon: const Icon(ScenixIcons.folderOpen, size: 18),
                            label: const Text('Pick Local .srt / .vtt / .ass'),
                          ),
                          GlassPillButton(
                            icon: ScenixIcons.subtitlesOff,
                            label: 'Disable Subtitles',
                            selected: _activeSub.id == 'no',
                            onTap: () {
                              _player.setSubtitleTrack(mk.SubtitleTrack.no());
                              Navigator.of(ctx).pop();
                              _flashBanner('Subtitles Off');
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: urlCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Paste external .srt / .vtt URL…',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GlassPillButton(
                            label: 'Load URL',
                            onTap: () {
                              final u = urlCtrl.text.trim();
                              if (u.isEmpty) return;
                              _activeExternalSubUrl = u;
                              _player.setSubtitleTrack(mk.SubtitleTrack.uri(u));
                              Navigator.of(ctx).pop();
                              _flashBanner('Loaded subtitle URL');
                            },
                          ),
                        ],
                      ),

                      if (_onlineSubs.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Online Subtitles (বাংলা / English / Hindi)',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: c.accentCyan),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _onlineSubs.map((s) {
                            final active = _activeExternalSubUrl == s.url;
                            return GlassPillButton(
                              label: s.label,
                              icon: ScenixIcons.downloadOffline,
                              selected: active,
                              accentColor: c.primary,
                              onTap: () {
                                _activeExternalSubUrl = s.url;
                                _player.setSubtitleTrack(
                                  mk.SubtitleTrack.uri(s.url),
                                );
                                Navigator.of(ctx).pop();
                                _flashBanner('Subtitle: ${s.label}');
                              },
                            );
                          }).toList(),
                        ),
                      ],

                      if (sidecars.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'BDIX Server Subtitles',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: c.accentCyan),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: sidecars.map((s) {
                            final active = _activeExternalSubUrl == s.url;
                            return GlassPillButton(
                              label: s.label,
                              icon: ScenixIcons.subtitles,
                              selected: active,
                              accentColor: c.accentCyan,
                              onTap: () {
                                _activeExternalSubUrl = s.url;
                                _player.setSubtitleTrack(
                                  mk.SubtitleTrack.uri(s.url),
                                );
                                Navigator.of(ctx).pop();
                                _flashBanner('Subtitle: ${s.label}');
                              },
                            );
                          }).toList(),
                        ),
                      ],

                      if (embeddedSubs.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Text(
                          'Embedded Video Subtitle Tracks',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: c.accentCyan),
                        ),
                        const SizedBox(height: 6),
                        for (final t in embeddedSubs)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: GlassContainer(
                              borderRadius: ScenixRadius.sm,
                              borderColor: t.id == _activeSub.id
                                  ? c.accentCyan
                                  : c.glassBorder,
                              onTap: () {
                                _player.setSubtitleTrack(t);
                                Navigator.of(ctx).pop();
                                _flashBanner('Subtitle: ${_subTrackLabel(t)}');
                              },
                              padding: const EdgeInsets.all(10),
                              child: Row(
                                children: [
                                  Expanded(child: Text(_subTrackLabel(t))),
                                  if (t.id == _activeSub.id)
                                    Icon(ScenixIcons.check,
                                        color: c.accentCyan),
                                ],
                              ),
                            ),
                          ),
                      ],

                      const SizedBox(height: 14),
                      Text(
                        'Subtitle Appearance',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: c.accentCyan),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          GlassPillButton(
                            label: 'Small',
                            selected: _subtitleFontSize == 26.0,
                            onTap: () {
                              setState(() => _subtitleFontSize = 26.0);
                              setSheetState(() {});
                            },
                          ),
                          GlassPillButton(
                            label: 'Medium',
                            selected: _subtitleFontSize == 36.0,
                            onTap: () {
                              setState(() => _subtitleFontSize = 36.0);
                              setSheetState(() {});
                            },
                          ),
                          GlassPillButton(
                            label: 'Large',
                            selected: _subtitleFontSize == 48.0,
                            onTap: () {
                              setState(() => _subtitleFontSize = 48.0);
                              setSheetState(() {});
                            },
                          ),
                          GlassPillButton(
                            label: 'White',
                            selected: _subtitleColor == Colors.white,
                            onTap: () {
                              setState(() => _subtitleColor = Colors.white);
                              setSheetState(() {});
                            },
                          ),
                          GlassPillButton(
                            label: 'MX Yellow',
                            selected:
                                _subtitleColor == const Color(0xFFFACC15),
                            accentColor: const Color(0xFFCA8A04),
                            onTap: () {
                              setState(
                                () => _subtitleColor = const Color(0xFFFACC15),
                              );
                              setSheetState(() {});
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(urlCtrl.dispose);
  }

  void _showSpeedSheet() {
    final c = context.scenix;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassContainer(
        borderRadius: ScenixRadius.xl,
        blur: 18,
        elevated: true,
        padding: const EdgeInsets.all(ScenixSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Playback Speed',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: kPlayerPlaybackSpeeds.map((s) {
                return GlassPillButton(
                  label: '${s}x',
                  selected: (_speed - s).abs() < 0.05,
                  accentColor: c.primary,
                  onTap: () {
                    _player.setRate(s);
                    Navigator.of(ctx).pop();
                    _flashBanner('Speed ${s}x');
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  void _showServerSwitcherSheet() {
    final c = context.scenix;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GlassContainer(
        borderRadius: ScenixRadius.xl,
        blur: 18,
        elevated: true,
        padding: const EdgeInsets.all(ScenixSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Switch BDIX Server (Keeps Timestamp)',
              style: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            ...List.generate(_activeSources.length, (i) {
              final s = _activeSources[i];
              final selected = i == _sourceIndex;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassContainer(
                  borderRadius: ScenixRadius.md,
                  borderColor: selected ? c.primary : c.glassBorder,
                  fillColor: selected ? c.primarySoft : c.surfaceSubtle,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _switchServer(i);
                  },
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.serverName}${s.quality != null ? ' • ${s.quality}' : ''}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      PingBadge(pingMs: s.serverPingMs, compact: true),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  String _audioTrackLabel(mk.AudioTrack t) {
    if (t.id == 'auto') return 'Auto (Default)';
    if (t.id == 'no') return 'Mute / Off';
    final parts = [
      if (t.title != null && t.title!.isNotEmpty) t.title!,
      if (t.language != null && t.language!.isNotEmpty)
        t.language!.toUpperCase(),
      if (t.codec != null && t.codec!.isNotEmpty) t.codec!,
    ];
    return parts.isEmpty ? 'Track ${t.id}' : parts.join(' • ');
  }

  String _subTrackLabel(mk.SubtitleTrack t) {
    if (t.id == 'auto') return 'Auto';
    if (t.id == 'no') return 'Off';
    final parts = [
      if (t.title != null && t.title!.isNotEmpty) t.title!,
      if (t.language != null && t.language!.isNotEmpty)
        t.language!.toUpperCase(),
    ];
    return parts.isEmpty ? 'Subtitle ${t.id}' : parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final maxMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final posMs = (_dragGesture == _ActiveDragGesture.seek
            ? _seekPreviewPos
            : _position)
        .inMilliseconds
        .toDouble()
        .clamp(0.0, maxMs);
    final bufMs = _buffer.inMilliseconds.toDouble().clamp(0.0, maxMs);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _keyboardFocus,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final vw = constraints.maxWidth;
            final vh = constraints.maxHeight;

            return MouseRegion(
              cursor: (_isDesktopPlatform &&
                      !_showHud &&
                      !_locked &&
                      _playing)
                  ? SystemMouseCursors.none
                  : MouseCursor.defer,
              onHover: _isDesktopPlatform
                  ? (event) {
                      if (_locked || event.delta.distanceSquared <= 4.0) {
                        return;
                      }
                      if (!_showHud) {
                        setState(() => _showHud = true);
                      }
                      _scheduleHudAutoHide();
                    }
                  : null,
              child: Stack(
                fit: StackFit.expand,
              children: [
                // 1. Hardware Video Output with Subtitle Styling
                Center(
                  child: Video(
                    controller: _videoController,
                    controls: NoVideoControls,
                    fit: _aspectMode.boxFit,
                    aspectRatio: _aspectMode.forcedAspectRatio,
                    subtitleViewConfiguration: SubtitleViewConfiguration(
                      style: TextStyle(
                        height: 1.35,
                        fontSize: _subtitleFontSize,
                        fontWeight: FontWeight.w700,
                        color: _subtitleColor,
                        backgroundColor: const Color(0x88000000),
                        shadows: const [
                          Shadow(
                            color: Colors.black,
                            blurRadius: 6,
                            offset: Offset(1, 1),
                          ),
                        ],
                      ),
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
                    ),
                  ),
                ),

                // 2. Virtual Brightness Scrim
                if (_brightness < 1.0)
                  IgnorePointer(
                    child: Container(
                      color: Colors.black.withValues(alpha: 1.0 - _brightness),
                    ),
                  ),

                // 3. MX Player Fullscreen Gesture Capture Layer
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _handleSingleTap,
                    onDoubleTapDown: (d) => _doubleTapDownPos = d.localPosition,
                    onDoubleTap: () => _handleDoubleTap(vw),
                    onLongPressStart: (_) => _startHoldSpeed(),
                    onLongPressEnd: (_) => _endHoldSpeed(),
                    onLongPressCancel: _endHoldSpeed,
                    onVerticalDragStart: (d) => _onVerticalDragStart(d, vw),
                    onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, vh),
                    onVerticalDragEnd: (_) => _onDragEnd(),
                    onHorizontalDragStart: _onHorizontalDragStart,
                    onHorizontalDragUpdate: (d) => _onHorizontalDragUpdate(d, vw),
                    onHorizontalDragEnd: (_) => _onDragEnd(),
                  ),
                ),

                // 3.5 Hold-to-2x Corner Pill (Theme-Adaptive & Medium Opacity)
                if (_holdSpeed.isHolding)
                  Positioned(
                    top: (_showHud && !_locked) ? 68 : 16,
                    right: 16,
                    child: SafeArea(
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: (c.isDark ? Colors.black : Colors.white)
                                .withValues(alpha: c.isDark ? 0.54 : 0.72),
                            borderRadius: BorderRadius.circular(ScenixRadius.pill),
                            border: Border.all(
                              color: (c.isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: c.isDark ? 0.22 : 0.14),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                ScenixIcons.fastForward,
                                color: c.primary,
                                size: 16,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                '${_holdSpeed.holdRate.toStringAsFixed(_holdSpeed.holdRate % 1 == 0 ? 0 : 1)}x',
                                style: TextStyle(
                                  color: (c.isDark
                                          ? Colors.white
                                          : const Color(0xFF111827))
                                      .withValues(alpha: 0.92),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                // 4. Buffering Indicator or Error Banner
                if (_buffering)
                  Center(
                    child: GlassContainer(
                      borderRadius: ScenixRadius.pill,
                      blur: 12,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          ),
                          SizedBox(width: 10),
                          Text('Buffering BDIX Stream…'),
                        ],
                      ),
                    ),
                  ),

                if (_playerError != null)
                  Center(
                    child: GlassContainer(
                      borderRadius: ScenixRadius.lg,
                      blur: 16,
                      elevated: true,
                      padding: const EdgeInsets.all(20),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(ScenixIcons.error,
                                color: c.danger, size: 36),
                            const SizedBox(height: 10),
                            Text(
                              'Playback Notice',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _playerError!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 14),
                            Builder(
                              builder: (_) {
                                final ext = _bestAvailableExternalPlayer();
                                return Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () => _openCurrentSource(),
                                      icon: const Icon(ScenixIcons.refresh),
                                      label: const Text('Retry'),
                                    ),
                                    GlassPillButton(
                                      icon: ScenixIcons.close,
                                      label: 'Dismiss',
                                      onTap: () =>
                                          setState(() => _playerError = null),
                                    ),
                                    GlassPillButton(
                                      icon: ScenixIcons.externalLink,
                                      label: _externalPlayerButtonLabel(ext),
                                      onTap: () => _launchExternalPlayer(ext),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // 5. Double-Tap Rewind / Forward Indicators
                if (_leftTapAccumSec > 0)
                  Positioned(
                    left: 40,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _SeekTapBubble(
                        icon: ScenixIcons.fastRewind,
                        label: '-${_leftTapAccumSec}s',
                      ),
                    ),
                  ),
                if (_rightTapAccumSec > 0)
                  Positioned(
                    right: 40,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _SeekTapBubble(
                        icon: ScenixIcons.fastForward,
                        label: '+${_rightTapAccumSec}s',
                      ),
                    ),
                  ),

                // 6. Gesture Drag HUD (Brightness / Volume / Seek Preview)
                if (_dragGesture == _ActiveDragGesture.brightness)
                  Positioned(
                    left: 28,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _VerticalGestureMeter(
                        icon: ScenixIcons.brightness,
                        label: '${(_brightness * 100).round()}%',
                        fraction: _brightness,
                        color: c.accentCyan,
                      ),
                    ),
                  ),
                if (_dragGesture == _ActiveDragGesture.volume)
                  Positioned(
                    right: 28,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: _VerticalGestureMeter(
                        icon: _volume == 0
                            ? ScenixIcons.volumeOff
                            : ScenixIcons.volumeUp,
                        label: '${_volume.round()}%',
                        fraction: (_volume / 200.0).clamp(0.0, 1.0),
                        color: _volume > 100 ? c.warning : c.primary,
                      ),
                    ),
                  ),
                if (_dragGesture == _ActiveDragGesture.seek)
                  Center(
                    child: GlassContainer(
                      borderRadius: ScenixRadius.lg,
                      blur: 16,
                      elevated: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatPlayerDuration(_seekPreviewPos),
                            style: ScenixTheme.tabular(
                              Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_seekDelta.isNegative ? '-' : '+'}${formatPlayerDuration(_seekDelta.abs())}',
                            style: ScenixTheme.tabular(
                              TextStyle(
                                color: _seekDelta.isNegative
                                    ? c.warning
                                    : c.accentCyan,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                // 7. Brief Mode Announcement Pill
                if (_bannerNotice != null && _dragGesture == _ActiveDragGesture.none)
                  Positioned(
                    top: 84,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: GlassContainer(
                        borderRadius: ScenixRadius.pill,
                        blur: 14,
                        elevated: true,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          _bannerNotice!,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),

                // 8. Screen Lock Unlock Pill
                if (_locked && _showUnlockButton)
                  Positioned(
                    left: 24,
                    bottom: 36,
                    child: GlassPillButton(
                      icon: ScenixIcons.unlock,
                      label: 'Unlock Controls',
                      selected: true,
                      onTap: () => setState(() {
                        _locked = false;
                        _showUnlockButton = false;
                        _showHud = true;
                        _scheduleHudAutoHide();
                      }),
                    ),
                  ),

                // 8.5 Auto-Next Episode Countdown Card
                if (_nextEpCountdown > 0 && _hasNextEpisode)
                  Positioned(
                    right: 24,
                    bottom: 92,
                    child: GlassContainer(
                      borderRadius: ScenixRadius.lg,
                      blur: 16,
                      elevated: true,
                      borderColor: c.primary.withValues(alpha: 0.7),
                      padding: const EdgeInsets.all(16),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Up Next in ${_nextEpCountdown}s',
                              style: TextStyle(
                                color: c.accentCyan,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              widget.playlistEpisodes[_episodeIndex + 1].title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FilledButton.icon(
                                  onPressed: () {
                                    _cancelNextEpisodeCountdown();
                                    unawaited(_switchEpisode(_episodeIndex + 1));
                                  },
                                  icon: const Icon(ScenixIcons.skipNext, size: 18),
                                  label: const Text('Play Next'),
                                ),
                                const SizedBox(width: 8),
                                GlassPillButton(
                                  label: 'Cancel',
                                  onTap: _cancelNextEpisodeCountdown,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // 9. Frosted Glass MX-Style Top & Bottom HUD
                if (_showHud && !_locked) ...[
                  // Top Bar
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.85),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                          child: Row(
                            children: [
                              GlassCircleButton(
                                icon: ScenixIcons.back,
                                tooltip: 'Back',
                                onTap: () {
                                  _desktopFullscreen.exitIfActive();
                                  Navigator.of(context).pop();
                                },
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        if (widget.isLiveStream) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            margin: const EdgeInsets.only(right: 8),
                                            decoration: BoxDecoration(
                                              color: c.primary,
                                              borderRadius: BorderRadius.circular(6),
                                            ),
                                            child: const Text(
                                              'LIVE',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w900,
                                                letterSpacing: 0.8,
                                              ),
                                            ),
                                          ),
                                        ],
                                        Flexible(
                                          child: Text(
                                            _activeTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  color: Colors.white,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      widget.isLiveStream
                                          ? _currentSource.serverName
                                          : '${_currentSource.serverName} • ${_currentSource.serverPingMs}ms${_currentSource.quality != null ? ' • ${_currentSource.quality}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(color: c.accentCyan),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (vw >= 740)
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    if (_activeSources.length > 1)
                                      GlassPillButton(
                                        icon: ScenixIcons.servers,
                                        label:
                                            'Servers (${_activeSources.length})',
                                        onTap: _showServerSwitcherSheet,
                                      ),
                                    GlassPillButton(
                                      icon: ScenixIcons.audioTrack,
                                      label: 'Audio / Dub',
                                      onTap: _showAudioTrackSheet,
                                    ),
                                    GlassPillButton(
                                      icon: ScenixIcons.subtitles,
                                      label: 'Subtitles',
                                      accentColor: c.accentCyan,
                                      onTap: _showSubtitleManagerSheet,
                                    ),
                                    GlassCircleButton(
                                      icon: ScenixIcons.externalLink,
                                      tooltip: _externalPlayerButtonLabel(
                                        _bestAvailableExternalPlayer(),
                                      ),
                                      onTap: _launchExternalPlayer,
                                    ),
                                  ],
                                )
                              else
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_activeSources.length > 1) ...[
                                      GlassCircleButton(
                                        icon: ScenixIcons.servers,
                                        tooltip: 'Switch BDIX Server',
                                        badgeText: '${_activeSources.length}',
                                        size: 38,
                                        onTap: _showServerSwitcherSheet,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    GlassCircleButton(
                                      icon: ScenixIcons.audioTrack,
                                      tooltip: 'Audio / Dub Track',
                                      size: 38,
                                      onTap: _showAudioTrackSheet,
                                    ),
                                    const SizedBox(width: 6),
                                    GlassCircleButton(
                                      icon: ScenixIcons.subtitles,
                                      tooltip: 'Subtitles',
                                      iconColor: c.accentCyan,
                                      size: 38,
                                      onTap: _showSubtitleManagerSheet,
                                    ),
                                    const SizedBox(width: 6),
                                    GlassCircleButton(
                                      icon: ScenixIcons.externalLink,
                                      tooltip: _externalPlayerButtonLabel(
                                        _bestAvailableExternalPlayer(),
                                      ),
                                      size: 38,
                                      onTap: _launchExternalPlayer,
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Bottom Bar
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.90),
                            Colors.transparent,
                          ],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.isLiveStream)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (_hasPrevChannel)
                                      GlassPillButton(
                                        icon: ScenixIcons.skipPrevious,
                                        label: 'Prev Channel',
                                        onTap: () => _switchLiveChannel(
                                          _channelIndex - 1,
                                        ),
                                      ),
                                    if (_hasPrevChannel && _hasNextChannel)
                                      const SizedBox(width: 10),
                                    GlassPillButton(
                                      icon: ScenixIcons.streamSpeed,
                                      label: 'LIVE IPTV',
                                      selected: true,
                                      accentColor: c.primary,
                                      onTap: () {},
                                    ),
                                    if (_hasNextChannel) ...[
                                      const SizedBox(width: 10),
                                      GlassPillButton(
                                        icon: ScenixIcons.skipNext,
                                        label: 'Next Channel',
                                        onTap: () => _switchLiveChannel(
                                          _channelIndex + 1,
                                        ),
                                      ),
                                    ],
                                  ],
                                )
                              else
                                // Timeline Seekbar with buffer visualization
                                Row(
                                  children: [
                                    Text(
                                      formatPlayerDuration(
                                        _dragGesture == _ActiveDragGesture.seek
                                            ? _seekPreviewPos
                                            : _position,
                                      ),
                                      style: ScenixTheme.tabular(
                                        Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                            ),
                                      ),
                                    ),
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 4,
                                          thumbShape: const RoundSliderThumbShape(
                                            enabledThumbRadius: 7,
                                          ),
                                        ),
                                        child: Slider(
                                          value: posMs,
                                          max: maxMs,
                                          secondaryTrackValue: bufMs,
                                          activeColor: c.primary,
                                          secondaryActiveColor:
                                              c.accentCyan.withValues(alpha: 0.45),
                                          inactiveColor:
                                              Colors.white.withValues(alpha: 0.2),
                                          onChangeStart: (_) => _hudTimer?.cancel(),
                                          onChanged: (v) {
                                            setState(() {
                                              _position =
                                                  Duration(milliseconds: v.round());
                                            });
                                          },
                                          onChangeEnd: (v) async {
                                            await _player.seek(
                                              Duration(milliseconds: v.round()),
                                            );
                                            _scheduleHudAutoHide();
                                          },
                                        ),
                                      ),
                                    ),
                                    Text(
                                      formatPlayerDuration(_duration),
                                      style: ScenixTheme.tabular(
                                        Theme.of(context)
                                            .textTheme
                                            .labelMedium
                                            ?.copyWith(
                                              color: Colors.white.withValues(
                                                alpha: 0.78,
                                              ),
                                            ),
                                      ),
                                    ),
                                  ],
                                ),

                              const SizedBox(height: 6),

                              // MX Action Controls Row (True-Centered Transport)
                              Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            GlassCircleButton(
                                              icon: ScenixIcons.lock,
                                              tooltip: 'Lock Screen Controls',
                                              size: 38,
                                              onTap: () => setState(() {
                                                _locked = true;
                                                _showHud = false;
                                                _showUnlockButton = true;
                                              }),
                                            ),
                                            const SizedBox(width: 6),
                                            GlassPillButton(
                                              label: '${_speed}x',
                                              onTap: _showSpeedSheet,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_hasPrevEpisode && vw >= 520) ...[
                                          GlassCircleButton(
                                            icon: ScenixIcons.skipPrevious,
                                            tooltip: 'Previous Episode',
                                            size: 38,
                                            onTap: () => _switchEpisode(
                                              _episodeIndex - 1,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                        ],
                                        GlassCircleButton(
                                          icon: ScenixIcons.replay10,
                                          tooltip: 'Rewind 10s',
                                          size: 38,
                                          onTap: () => _seekBy(-10),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          style: FilledButton.styleFrom(
                                            shape: const CircleBorder(),
                                            padding: EdgeInsets.all(
                                              vw >= 500 ? 14 : 11,
                                            ),
                                          ),
                                          onPressed: _player.playOrPause,
                                          child: Icon(
                                            _playing
                                                ? ScenixIcons.pause
                                                : ScenixIcons.play,
                                            size: vw >= 500 ? 26 : 22,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        GlassCircleButton(
                                          icon: ScenixIcons.forward10,
                                          tooltip: 'Forward 10s',
                                          size: 38,
                                          onTap: () => _seekBy(10),
                                        ),
                                        if (_hasNextEpisode && vw >= 520) ...[
                                          const SizedBox(width: 6),
                                          GlassCircleButton(
                                            icon: ScenixIcons.skipNext,
                                            tooltip: 'Next Episode',
                                            size: 38,
                                            onTap: () => _switchEpisode(
                                              _episodeIndex + 1,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_isDesktopPlatform &&
                                                vw >= 740) ...[
                                              IconButton(
                                                icon: Icon(
                                                  _volume == 0
                                                      ? ScenixIcons.volumeOff
                                                      : ScenixIcons.volumeUp,
                                                  color: _volume > 100
                                                      ? c.warning
                                                      : Colors.white,
                                                ),
                                                tooltip:
                                                    'Volume ${_volume.round()}%',
                                                onPressed: _toggleMute,
                                              ),
                                              SizedBox(
                                                width: 105,
                                                child: Slider(
                                                  value:
                                                      _volume.clamp(0.0, 200.0),
                                                  min: 0,
                                                  max: 200,
                                                  activeColor: _volume > 100
                                                      ? c.warning
                                                      : c.accentCyan,
                                                  onChanged: (v) {
                                                    setState(() => _volume = v);
                                                    _player.setVolume(v);
                                                  },
                                                ),
                                              ),
                                            ],
                                            if (_isDesktopPlatform)
                                              GlassPillButton(
                                                icon: _desktopFullscreen
                                                        .isFullscreen
                                                    ? ScenixIcons.exitFullscreen
                                                    : ScenixIcons.fullscreen,
                                                label: _desktopFullscreen
                                                        .isFullscreen
                                                    ? 'Windowed'
                                                    : 'Fullscreen',
                                                selected: _desktopFullscreen
                                                    .isFullscreen,
                                                onTap: () => unawaited(
                                                  _toggleDesktopFullscreen(),
                                                ),
                                              )
                                            else ...[
                                              GlassPillButton(
                                                icon: ScenixIcons.aspectRatio,
                                                label: _aspectMode.label
                                                    .split(' ')
                                                    .first,
                                                onTap: _cycleAspectRatio,
                                              ),
                                              if (_isMobilePlatform) ...[
                                                const SizedBox(width: 6),
                                                GlassCircleButton(
                                                  icon: ScenixIcons.rotateScreen,
                                                  tooltip: _isLandscape
                                                      ? 'Portrait'
                                                      : 'Landscape',
                                                  size: 38,
                                                  onTap: _toggleOrientation,
                                                ),
                                              ],
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            );
          },
        ),
      ),
    );
  }
}

class _SeekTapBubble extends StatelessWidget {
  const _SeekTapBubble({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: ScenixRadius.pill,
      blur: 14,
      elevated: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 22),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalGestureMeter extends StatelessWidget {
  const _VerticalGestureMeter({
    required this.icon,
    required this.label,
    required this.fraction,
    required this.color,
  });

  final IconData icon;
  final String label;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: ScenixRadius.lg,
      blur: 14,
      elevated: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          SizedBox(
            width: 8,
            height: 110,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: RotatedBox(
                quarterTurns: 3,
                child: LinearProgressIndicator(
                  value: fraction,
                  color: color,
                  backgroundColor: Colors.white.withValues(alpha: 0.16),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
