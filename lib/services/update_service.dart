import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/scenix_strings.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import 'update_installer.dart';

/// Metadata describing a newer GitHub Release available for SCENIX-H.
@immutable
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseName,
    required this.notes,
    required this.downloadUrl,
    required this.assetName,
    required this.assetSizeBytes,
    required this.releasePageUrl,
  });

  final String currentVersion;
  final String latestVersion;
  final String releaseName;
  final String notes;
  final String downloadUrl;
  final String assetName;
  final int? assetSizeBytes;
  final String releasePageUrl;

  String get formattedAssetSize {
    final bytes = assetSizeBytes;
    if (bytes == null || bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

/// Checks GitHub Releases for newer builds of SCENIX-H (Android APK & Windows x64),
/// compares semantic versions cleanly, and renders the Liquid Glass update dialog.
class UpdateService {
  static const String repoOwner = 'naimurhamim';
  static const String repoName = 'SCENIX-H';
  static const String repoUrl = 'https://github.com/$repoOwner/$repoName';
  static const String releasesUrl =
      'https://github.com/$repoOwner/$repoName/releases';
  static const String latestApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String fallbackVersion = '1.0.5';

  /// Compares two semantic version strings (e.g. "v1.2.0" vs "1.0.0+1").
  static bool isNewerVersion(String latestRaw, String currentRaw) {
    final latestParts = _parseVersionParts(latestRaw);
    final currentParts = _parseVersionParts(currentRaw);
    final maxLen = latestParts.length > currentParts.length
        ? latestParts.length
        : currentParts.length;

    for (var i = 0; i < maxLen; i++) {
      final l = i < latestParts.length ? latestParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static List<int> _parseVersionParts(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    cleaned = cleaned.split('+').first.split('-').first;
    if (cleaned.isEmpty) return const [0];
    return cleaned
        .split('.')
        .map((segment) => int.tryParse(segment.trim()) ?? 0)
        .toList();
  }

  /// Selects the best binary download asset matching the user's runtime OS
  /// and Android CPU ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `universal`).
  static ({String url, String name, int? sizeBytes})? pickDownloadAsset(
    List<dynamic> assets, {
    TargetPlatform? platformOverride,
    bool? isWebOverride,
    List<String> androidAbis = const [],
  }) {
    final isWeb = isWebOverride ?? kIsWeb;
    if (isWeb) return null;
    final platform = platformOverride ?? defaultTargetPlatform;

    ({String url, String name, int? sizeBytes})? extract(
      Map<String, dynamic> map,
    ) {
      final url = map['browser_download_url']?.toString().trim() ?? '';
      if (url.isEmpty) return null;
      final rawName = map['name']?.toString().trim() ?? '';
      final parsedSegments = Uri.tryParse(url)?.pathSegments ?? const [];
      final fallbackName =
          parsedSegments.isNotEmpty ? parsedSegments.last : 'SCENIX-H-release';
      final name = rawName.isNotEmpty ? rawName : fallbackName;
      final rawSize = map['size'];
      final size = rawSize is num ? rawSize.toInt() : null;
      return (url: url, name: name, sizeBytes: size);
    }

    final parsed = assets
        .whereType<Map>()
        .map((m) => extract(Map<String, dynamic>.from(m)))
        .whereType<({String url, String name, int? sizeBytes})>()
        .toList();

    if (platform == TargetPlatform.android) {
      final apks = parsed
          .where(
            (a) =>
                a.name.toLowerCase().endsWith('.apk') ||
                a.url.toLowerCase().endsWith('.apk'),
          )
          .toList();
      if (apks.isEmpty) return null;

      for (final rawAbi in androidAbis) {
        final abi = rawAbi.trim().toLowerCase();
        if (abi.isEmpty) continue;
        for (final apk in apks) {
          final hay = '${apk.name} ${apk.url}'.toLowerCase();
          if (hay.contains(abi)) {
            return apk;
          }
        }
      }

      for (final apk in apks) {
        final hay = '${apk.name} ${apk.url}'.toLowerCase();
        if (hay.contains('universal')) {
          return apk;
        }
      }

      return apks.first;
    }

    if (platform == TargetPlatform.windows) {
      for (final asset in parsed) {
        final lower = asset.name.toLowerCase();
        if (lower.endsWith('.exe') && lower.contains('setup')) {
          return asset;
        }
      }
      for (final asset in parsed) {
        if (asset.name.toLowerCase().endsWith('.exe') ||
            asset.url.toLowerCase().endsWith('.exe')) {
          return asset;
        }
      }
      for (final asset in parsed) {
        final lower = '${asset.name} ${asset.url}'.toLowerCase();
        if (lower.contains('windows') &&
            (asset.name.toLowerCase().endsWith('.zip') ||
                asset.url.toLowerCase().endsWith('.zip'))) {
          return asset;
        }
      }
      for (final asset in parsed) {
        if (asset.name.toLowerCase().endsWith('.zip') ||
            asset.url.toLowerCase().endsWith('.zip')) {
          return asset;
        }
      }
      return null;
    }

    return null;
  }

  static AppUpdateInfo? parseReleasePayload(
    String body, {
    required String currentVersion,
    TargetPlatform? platformOverride,
    bool? isWebOverride,
    List<String> androidAbis = const [],
  }) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final rawTag = (decoded['tag_name'] ?? '0.0.0').toString();
    final latestVersion = rawTag.replaceFirst(RegExp(r'^[vV]'), '');
    if (!isNewerVersion(latestVersion, currentVersion)) {
      return null;
    }

    final releaseNameRaw = (decoded['name'] ?? '').toString().trim();
    final releaseName =
        releaseNameRaw.isNotEmpty ? releaseNameRaw : 'SCENIX-H v$latestVersion';
    final releaseNotes =
        (decoded['body'] ?? 'New improvements and bug fixes included.')
            .toString();
    final releasePageUrl = (decoded['html_url'] ?? releasesUrl).toString();

    final assets =
        decoded['assets'] is List ? decoded['assets'] as List : const [];
    final picked = pickDownloadAsset(
      assets,
      platformOverride: platformOverride,
      isWebOverride: isWebOverride,
      androidAbis: androidAbis,
    );

    return AppUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      releaseName: releaseName,
      notes: releaseNotes,
      downloadUrl: picked?.url ?? releasePageUrl,
      assetName: picked?.name ?? '',
      assetSizeBytes: picked?.sizeBytes,
      releasePageUrl: releasePageUrl,
    );
  }

  static Future<String> getCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final ver = info.version.trim();
      if (ver.isNotEmpty) return ver;
    } catch (_) {
      // Fallback when platform channel is unavailable (e.g. headless widget tests).
    }
    return fallbackVersion;
  }

  /// Silently checks GitHub Releases and returns info only if a newer version exists.
  static Future<AppUpdateInfo?> fetchLatestUpdate({
    http.Client? client,
    String? currentVersionOverride,
    TargetPlatform? platformOverride,
    bool? isWebOverride,
    List<String>? androidAbisOverride,
  }) async {
    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    final currentVersion =
        currentVersionOverride ?? await getCurrentVersion();
    final effectivePlatform = platformOverride ?? defaultTargetPlatform;
    final abis = androidAbisOverride ??
        ((!kIsWeb && effectivePlatform == TargetPlatform.android)
            ? await UpdateInstaller.getSupportedAndroidAbis()
            : const <String>[]);

    try {
      final response = await httpClient
          .get(
            Uri.parse(latestApiUrl),
            headers: const {
              'Accept': 'application/vnd.github.v3+json',
              'User-Agent': 'SCENIX-H-Updater',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) return null;
      return parseReleasePayload(
        response.body,
        currentVersion: currentVersion,
        platformOverride: platformOverride,
        isWebOverride: isWebOverride,
        androidAbis: abis,
      );
    } catch (_) {
      return null;
    } finally {
      if (ownedClient) {
        httpClient.close();
      }
    }
  }

  /// Manual Settings check with loading indicator, status popup, and download CTA.
  static Future<void> checkForUpdate(
    BuildContext context, {
    http.Client? client,
    ValueChanged<AppUpdateInfo>? onUpdateFound,
    VoidCallback? onUpToDate,
    VoidCallback? onStartDownload,
    TargetPlatform? platformOverride,
  }) async {
    final c = context.scenix;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.xl),
          side: BorderSide(color: c.glassBorder),
        ),
        content: const Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(width: 16),
            Expanded(child: Text('Checking GitHub Releases for updates…')),
          ],
        ),
      ),
    );

    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    final currentVersion = await getCurrentVersion();
    final effectivePlatform = platformOverride ?? defaultTargetPlatform;
    final abis = (!kIsWeb && effectivePlatform == TargetPlatform.android)
        ? await UpdateInstaller.getSupportedAndroidAbis()
        : const <String>[];

    try {
      final response = await httpClient
          .get(
            Uri.parse(latestApiUrl),
            headers: const {
              'Accept': 'application/vnd.github.v3+json',
              'User-Agent': 'SCENIX-H-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();

      if (response.statusCode == 200) {
        final info = parseReleasePayload(
          response.body,
          currentVersion: currentVersion,
          platformOverride: platformOverride,
          androidAbis: abis,
        );

        if (info != null) {
          onUpdateFound?.call(info);
          await showUpdateAvailableDialog(
            context,
            info,
            onNavigateToUpdate: onStartDownload,
          );
        } else {
          onUpToDate?.call();
          await _showInfoDialog(
            context,
            title: ScenixStrings.of(context).upToDateTitle,
            message:
                'You are running the latest version of SCENIX-H (v$currentVersion).',
            icon: ScenixIcons.verified,
          );
        }
      } else if (response.statusCode == 404) {
        onUpToDate?.call();
        await _showInfoDialog(
          context,
          title: ScenixStrings.of(context).upToDateTitle,
          message:
              'You are running SCENIX-H v$currentVersion. No newer GitHub Releases have been published yet.',
          icon: ScenixIcons.verified,
        );
      } else {
        await _showInfoDialog(
          context,
          title: 'Update Check Failed',
          message:
              'Could not reach GitHub Releases (HTTP ${response.statusCode}).',
          icon: ScenixIcons.cloudOff,
        );
      }
    } catch (_) {
      if (!context.mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      await _showInfoDialog(
        context,
        title: 'Network Error',
        message:
            'Unable to check for updates right now. Please check your internet connection.',
        icon: ScenixIcons.wifiOff,
      );
    } finally {
      if (ownedClient) {
        httpClient.close();
      }
    }
  }

  /// Displays the Liquid Glass "New Update Available" dialog with version comparison,
  /// parsed release notes, asset badge, Skip option, and navigation/download CTA.
  static Future<void> showUpdateAvailableDialog(
    BuildContext context,
    AppUpdateInfo info, {
    VoidCallback? onNavigateToUpdate,
    VoidCallback? onSkipVersion,
  }) {
    final c = context.scenix;
    final tr = ScenixStrings.fromCode(
      () {
        try {
          return ScenixStrings.of(context).isBn ? 'bn' : 'en';
        } catch (_) {
          return 'en';
        }
      }(),
    );
    final textTheme = Theme.of(context).textTheme;
    final assetSize = info.formattedAssetSize;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.xl),
          side: BorderSide(color: c.glassBorder),
        ),
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: c.primarySoft,
                borderRadius: BorderRadius.circular(ScenixRadius.md),
              ),
              child: Icon(ScenixIcons.update, color: c.primary, size: 20),
            ),
            const SizedBox(width: ScenixSpacing.sm),
            Expanded(
              child: Text(
                tr.updateAvailableTitle,
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 380),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: ScenixSpacing.md,
                    vertical: ScenixSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: c.primarySoft,
                    borderRadius: BorderRadius.circular(ScenixRadius.md),
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'v${info.currentVersion}',
                        style: ScenixTheme.tabular(
                          textTheme.labelLarge?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(
                          ScenixIcons.arrowForward,
                          size: 16,
                          color: c.textSecondary,
                        ),
                      ),
                      Text(
                        'v${info.latestVersion}',
                        style: ScenixTheme.tabular(
                          textTheme.labelLarge?.copyWith(
                            color: c.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (info.assetName.isNotEmpty) ...[
                  const SizedBox(height: ScenixSpacing.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: ScenixSpacing.sm,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.accentCyanSoft,
                      borderRadius: BorderRadius.circular(ScenixRadius.sm),
                      border: Border.all(
                        color: c.accentCyan.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          ScenixIcons.downloadOffline,
                          size: 14,
                          color: c.accentCyan,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            assetSize.isNotEmpty
                                ? '${info.assetName}  •  $assetSize'
                                : info.assetName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ScenixTheme.tabular(
                              textTheme.labelSmall?.copyWith(
                                color: c.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: ScenixSpacing.md),
                Text(
                  'Release Notes',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: ScenixSpacing.xs),
                _ReleaseNotesView(markdown: info.notes),
              ],
            ),
          ),
        ),
        actions: [
          if (onSkipVersion != null)
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                onSkipVersion();
              },
              child: Text(tr.skipVersion),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr.later),
          ),
          if (onNavigateToUpdate == null &&
              info.downloadUrl != info.releasePageUrl)
            TextButton(
              onPressed: () async {
                final uri = Uri.tryParse(info.releasePageUrl);
                if (uri != null) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              },
              child: const Text('Release Page'),
            ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              if (onNavigateToUpdate != null) {
                onNavigateToUpdate();
                return;
              }
              final uri = Uri.tryParse(info.downloadUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(ScenixIcons.download, size: 18),
            label: Text(tr.downloadUpdate),
          ),
        ],
      ),
    );
  }

  static Future<void> _showInfoDialog(
    BuildContext context, {
    required String title,
    required String message,
    required IconData icon,
  }) {
    final c = context.scenix;
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.xl),
          side: BorderSide(color: c.glassBorder),
        ),
        title: Row(
          children: [
            Icon(icon, color: c.primary),
            const SizedBox(width: ScenixSpacing.sm),
            Expanded(child: Text(title)),
          ],
        ),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Parses GitHub release Markdown notes into structured, styled UI blocks.
  static List<ReleaseNoteBlock> parseReleaseNotes(String markdown) {
    final blocks = <ReleaseNoteBlock>[];
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    var inCodeFence = false;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.startsWith('```')) {
        inCodeFence = !inCodeFence;
        continue;
      }
      if (inCodeFence) {
        if (line.isNotEmpty) {
          blocks.add(
            ReleaseNoteBlock(
              kind: ReleaseNoteKind.paragraph,
              segments: [ReleaseNoteSegment(line, code: true)],
            ),
          );
        }
        continue;
      }
      if (line.isEmpty) continue;
      if (RegExp(r'^[-*_]{3,}$').hasMatch(line)) continue;

      final headingMatch = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line);
      if (headingMatch != null) {
        final content = headingMatch.group(1)!.trim();
        if (content.isNotEmpty) {
          blocks.add(
            ReleaseNoteBlock(
              kind: ReleaseNoteKind.heading,
              segments: _parseInlineSegments(content),
            ),
          );
        }
        continue;
      }

      final bulletMatch = RegExp(r'^(?:[-*+•])\s+(.*)$').firstMatch(line);
      if (bulletMatch != null) {
        final content = bulletMatch.group(1)!.trim();
        if (content.isNotEmpty) {
          blocks.add(
            ReleaseNoteBlock(
              kind: ReleaseNoteKind.bullet,
              segments: _parseInlineSegments(content),
            ),
          );
        }
        continue;
      }

      final numberedMatch = RegExp(r'^(\d+\.)\s+(.*)$').firstMatch(line);
      if (numberedMatch != null) {
        final marker = numberedMatch.group(1)!;
        final content = numberedMatch.group(2)!.trim();
        if (content.isNotEmpty) {
          blocks.add(
            ReleaseNoteBlock(
              kind: ReleaseNoteKind.numbered,
              marker: marker,
              segments: _parseInlineSegments(content),
            ),
          );
        }
        continue;
      }

      blocks.add(
        ReleaseNoteBlock(
          kind: ReleaseNoteKind.paragraph,
          segments: _parseInlineSegments(line),
        ),
      );
    }

    return blocks;
  }

  static List<ReleaseNoteSegment> _parseInlineSegments(String input) {
    final withLinksCleaned = input.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(([^)]+)\)'),
      (m) => m.group(1) ?? '',
    );

    final segments = <ReleaseNoteSegment>[];
    final tokenRegex = RegExp(
      r'(\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|\*([^*]+?)\*)',
    );
    var cursor = 0;

    for (final match in tokenRegex.allMatches(withLinksCleaned)) {
      if (match.start > cursor) {
        segments.add(
          ReleaseNoteSegment(withLinksCleaned.substring(cursor, match.start)),
        );
      }
      if (match.group(2) != null) {
        segments.add(ReleaseNoteSegment(match.group(2)!, bold: true));
      } else if (match.group(3) != null) {
        segments.add(ReleaseNoteSegment(match.group(3)!, bold: true));
      } else if (match.group(4) != null) {
        segments.add(ReleaseNoteSegment(match.group(4)!, code: true));
      } else if (match.group(5) != null) {
        segments.add(ReleaseNoteSegment(match.group(5)!, italic: true));
      }
      cursor = match.end;
    }

    if (cursor < withLinksCleaned.length) {
      segments.add(ReleaseNoteSegment(withLinksCleaned.substring(cursor)));
    }

    return segments.isEmpty ? [ReleaseNoteSegment(withLinksCleaned)] : segments;
  }
}

enum ReleaseNoteKind { heading, bullet, numbered, paragraph }

@immutable
class ReleaseNoteSegment {
  const ReleaseNoteSegment(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.code = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool code;
}

@immutable
class ReleaseNoteBlock {
  const ReleaseNoteBlock({
    required this.kind,
    required this.segments,
    this.marker,
  });

  final ReleaseNoteKind kind;
  final List<ReleaseNoteSegment> segments;
  final String? marker;
}

class _ReleaseNotesView extends StatelessWidget {
  const _ReleaseNotesView({required this.markdown});

  final String markdown;

  @override
  Widget build(BuildContext context) {
    final blocks = UpdateService.parseReleaseNotes(markdown);
    final c = context.scenix;
    final textTheme = Theme.of(context).textTheme;

    if (blocks.isEmpty) {
      return Text(
        'Bug fixes and performance improvements.',
        style: textTheme.bodySmall?.copyWith(color: c.textSecondary),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++)
          _buildBlock(blocks[i], c, textTheme, isFirst: i == 0),
      ],
    );
  }

  Widget _buildBlock(
    ReleaseNoteBlock block,
    ScenixColors c,
    TextTheme textTheme, {
    required bool isFirst,
  }) {
    final baseStyle = (block.kind == ReleaseNoteKind.heading
            ? textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              )
            : textTheme.bodySmall?.copyWith(
                color: c.textSecondary,
                height: 1.4,
              )) ??
        const TextStyle(fontSize: 13);

    final rich = Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          for (final seg in block.segments)
            TextSpan(
              text: seg.text,
              style: TextStyle(
                fontWeight: seg.bold ? FontWeight.w700 : null,
                fontStyle: seg.italic ? FontStyle.italic : null,
                fontFamily: seg.code ? 'monospace' : null,
                color: (seg.bold || seg.code) ? c.textPrimary : null,
                backgroundColor: seg.code ? c.surfaceSubtle : null,
              ),
            ),
        ],
      ),
    );

    if (block.kind == ReleaseNoteKind.heading) {
      return Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : ScenixSpacing.sm, bottom: 4),
        child: rich,
      );
    }

    if (block.kind == ReleaseNoteKind.bullet ||
        block.kind == ReleaseNoteKind.numbered) {
      final prefix =
          block.kind == ReleaseNoteKind.bullet ? '•' : (block.marker ?? '•');
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: block.kind == ReleaseNoteKind.bullet ? 14 : 22,
              child: Text(
                prefix,
                style: baseStyle.copyWith(
                  color: c.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(child: rich),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: rich,
    );
  }
}
