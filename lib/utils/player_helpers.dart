import 'dart:async';

import 'package:flutter/material.dart';

/// Video aspect ratio / crop modes matching MX Player's Fit / Crop / Stretch cycle.
enum PlayerAspectMode {
  fit('Fit to Screen', BoxFit.contain, null),
  crop('Crop / Fill', BoxFit.cover, null),
  stretch('Stretch', BoxFit.fill, null),
  ratio16x9('16:9 Cinema', BoxFit.contain, 16 / 9),
  ratio4x3('4:3 Classic', BoxFit.contain, 4 / 3);

  const PlayerAspectMode(this.label, this.boxFit, this.forcedAspectRatio);

  final String label;
  final BoxFit boxFit;
  final double? forcedAspectRatio;

  PlayerAspectMode next() {
    final idx = (index + 1) % PlayerAspectMode.values.length;
    return PlayerAspectMode.values[idx];
  }
}

/// Supported MX-style playback speed steps.
const List<double> kPlayerPlaybackSpeeds = [
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  1.75,
  2.0,
];

/// Formats a video duration as `MM:SS` or `H:MM:SS`.
String formatPlayerDuration(Duration d) {
  if (d.isNegative) return '00:00';
  final totalSec = d.inSeconds;
  final hours = totalSec ~/ 3600;
  final mins = (totalSec % 3600) ~/ 60;
  final secs = totalSec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${two(mins)}:${two(secs)}';
  }
  return '${two(mins)}:${two(secs)}';
}

/// Clamps volume in MX Player 0–200% range (101–200% = software audio boost).
double clampVolumeBoost(double value) => value.clamp(0.0, 200.0);

/// Clamps virtual brightness scrim level between 0.15 and 1.0.
double clampPlayerBrightness(double value) => value.clamp(0.15, 1.0);

/// Returns `true` when running natively on desktop OS platforms.
bool isDesktopPlayerPlatform(TargetPlatform platform, {bool isWeb = false}) =>
    !isWeb &&
    (platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux);

/// Manages desktop borderless fullscreen state around native window callbacks.
class DesktopFullscreenController {
  DesktopFullscreenController({
    required this.enabled,
    required Future<void> Function() onEnter,
    required Future<void> Function() onExit,
  }) : _onEnter = onEnter,
       _onExit = onExit;

  final bool enabled;
  final Future<void> Function() _onEnter;
  final Future<void> Function() _onExit;

  bool _isFullscreen = false;
  bool _transitioning = false;

  /// Whether borderless fullscreen mode is currently active.
  bool get isFullscreen => _isFullscreen;

  /// Enters borderless fullscreen once if enabled and not already fullscreen.
  Future<bool> enter() async {
    if (!enabled || _isFullscreen || _transitioning) return false;
    _transitioning = true;
    try {
      await _onEnter();
      _isFullscreen = true;
      return true;
    } finally {
      _transitioning = false;
    }
  }

  /// Exits borderless fullscreen if enabled and currently active.
  Future<bool> exit() async {
    if (!enabled || !_isFullscreen || _transitioning) return false;
    _transitioning = true;
    try {
      await _onExit();
      _isFullscreen = false;
      return true;
    } finally {
      _transitioning = false;
    }
  }

  /// Toggles borderless fullscreen and returns the resulting fullscreen state.
  Future<bool> toggle() async {
    if (!enabled) return false;
    if (_isFullscreen) {
      await exit();
    } else {
      await enter();
    }
    return _isFullscreen;
  }

  /// Consumes Escape key by exiting fullscreen when active; returns true if handled.
  bool handleEscape() {
    if (!enabled || !_isFullscreen) return false;
    unawaited(exit());
    return true;
  }

  /// Synchronously triggers exit if currently fullscreen (for dispose/back safety).
  void exitIfActive() {
    if (!enabled || !_isFullscreen) return;
    _isFullscreen = false;
    unawaited(_onExit());
  }
}
