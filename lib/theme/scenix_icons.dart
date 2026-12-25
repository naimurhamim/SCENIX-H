import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Centralized Lucide thin-stroke vector icon registry for SCENIX-H.
abstract final class ScenixIcons {
  // Navigation & Shell
  static const IconData home = LucideIcons.house;
  static const IconData movies = LucideIcons.film;
  static const IconData series = LucideIcons.clapperboard;
  static const IconData anime = LucideIcons.sparkles;
  static const IconData liveTv = LucideIcons.tv;
  static const IconData library = LucideIcons.library;
  static const IconData servers = LucideIcons.server;
  static const IconData search = LucideIcons.search;
  static const IconData settings = LucideIcons.settings;
  static const IconData back = LucideIcons.arrowLeft;
  static const IconData chevronLeft = LucideIcons.chevronLeft;
  static const IconData chevronRight = LucideIcons.chevronRight;
  static const IconData arrowForward = LucideIcons.chevronRight;
  static const IconData close = LucideIcons.x;
  static const IconData clear = LucideIcons.x;
  static const IconData externalLink = LucideIcons.externalLink;

  // Theme
  static const IconData themeSystem = LucideIcons.monitor;
  static const IconData themeDark = LucideIcons.moon;
  static const IconData themeLight = LucideIcons.sun;

  // Media & Player
  static const IconData play = LucideIcons.play;
  static const IconData playCircle = LucideIcons.circlePlay;
  static const IconData pause = LucideIcons.pause;
  static const IconData skipNext = LucideIcons.skipForward;
  static const IconData skipPrevious = LucideIcons.skipBack;
  static const IconData fastForward = LucideIcons.fastForward;
  static const IconData fastRewind = LucideIcons.rewind;
  static const IconData forward10 = LucideIcons.rotateCw;
  static const IconData replay10 = LucideIcons.rotateCcw;
  static const IconData replay = LucideIcons.rotateCcw;
  static const IconData volumeUp = LucideIcons.volume2;
  static const IconData volumeOff = LucideIcons.volumeX;
  static const IconData brightness = LucideIcons.sunMedium;
  static const IconData aspectRatio = LucideIcons.maximize2;
  static const IconData fullscreen = LucideIcons.maximize2;
  static const IconData exitFullscreen = LucideIcons.monitor;
  static const IconData rotateScreen = LucideIcons.rotateCw;
  static const IconData lock = LucideIcons.lock;
  static const IconData unlock = LucideIcons.lockOpen;
  static const IconData subtitles = LucideIcons.captions;
  static const IconData subtitlesOff = LucideIcons.captionsOff;
  static const IconData audioTrack = LucideIcons.audioLines;
  static const IconData dubVoice = LucideIcons.mic;
  static const IconData playlist = LucideIcons.listVideo;
  static const IconData hd = LucideIcons.tvMinimal;
  static const IconData video = LucideIcons.video;
  static const IconData tvOff = LucideIcons.tvMinimal;
  static const IconData playerApp = LucideIcons.monitorPlay;
  static const IconData vlc = LucideIcons.clapperboard;
  static const IconData mpv = LucideIcons.play;
  static const IconData potPlayer = LucideIcons.circlePlay;
  static const IconData mobilePlayer = LucideIcons.smartphone;

  // Actions & Status
  static const IconData info = LucideIcons.info;
  static const IconData bookmark = LucideIcons.bookmark;
  static const IconData bookmarkActive = LucideIcons.bookmarkCheck;
  static const IconData bookmarkRemove = LucideIcons.bookmarkMinus;
  static const IconData star = LucideIcons.star;
  static const IconData check = LucideIcons.check;
  static const IconData checkCircle = LucideIcons.circleCheck;
  static const IconData add = LucideIcons.plus;
  static const IconData addLink = LucideIcons.link2;
  static const IconData link = LucideIcons.link;
  static const IconData copy = LucideIcons.copy;
  static const IconData save = LucideIcons.save;
  static const IconData refresh = LucideIcons.refreshCw;
  static const IconData delete = LucideIcons.trash2;
  static const IconData deleteSweep = LucideIcons.trash;
  static const IconData download = LucideIcons.download;
  static const IconData downloadOffline = LucideIcons.hardDriveDownload;
  static const IconData uploadFile = LucideIcons.upload;
  static const IconData folder = LucideIcons.folder;
  static const IconData folderOpen = LucideIcons.folderOpen;
  static const IconData file = LucideIcons.file;
  static const IconData history = LucideIcons.history;
  static const IconData wifiLive = LucideIcons.wifi;
  static const IconData radar = LucideIcons.radar;
  static const IconData cable = LucideIcons.cable;
  static const IconData bolt = LucideIcons.zap;
  static const IconData error = LucideIcons.circleAlert;
  static const IconData radioChecked = LucideIcons.circleDot;
  static const IconData radioOff = LucideIcons.circle;
  static const IconData sliders = LucideIcons.slidersHorizontal;
  static const IconData streamSpeed = LucideIcons.radio;

  // Updates & Releases
  static const IconData update = LucideIcons.cloudDownload;
  static const IconData verified = LucideIcons.badgeCheck;
  static const IconData cloudOff = LucideIcons.cloudOff;
  static const IconData wifiOff = LucideIcons.wifiOff;
  static const IconData rocket = LucideIcons.rocket;
  static const IconData packageCheck = LucideIcons.packageCheck;
  static const IconData shieldCheck = LucideIcons.shieldCheck;

  // Device Sync & QR
  static const IconData qrCode = LucideIcons.qrCode;
  static const IconData scanQr = LucideIcons.scanLine;
  static const IconData deviceSync = LucideIcons.arrowLeftRight;
  static const IconData shareDevice = LucideIcons.share2;
  static const IconData syncKey = LucideIcons.keyRound;
}
