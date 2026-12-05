import '../utils/media_filename_parser.dart';
import 'media_item.dart';

/// Lifecycle states for a multi-segment BDIX offline download task.
enum DownloadStatus {
  queued,
  probing,
  downloading,
  paused,
  completed,
  failed,
  canceled;

  String get label => switch (this) {
        DownloadStatus.queued => 'Queued',
        DownloadStatus.probing => 'Connecting…',
        DownloadStatus.downloading => 'Downloading',
        DownloadStatus.paused => 'Paused',
        DownloadStatus.completed => 'Completed',
        DownloadStatus.failed => 'Failed',
        DownloadStatus.canceled => 'Canceled',
      };
}

/// Strips Windows/macOS/Android forbidden path characters into a safe filename stem.
String sanitizeFilename(String input) {
  var cleaned = input
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  while (cleaned.endsWith('.') || cleaned.endsWith(' ')) {
    cleaned = cleaned.substring(0, cleaned.length - 1);
  }
  if (cleaned.length > 110) {
    cleaned = cleaned.substring(0, 110).trim();
  }
  return cleaned.isEmpty ? 'SCENIX_Video' : cleaned;
}

/// Extracts a safe video file extension from a BDIX URL, defaulting to `.mkv`.
String inferVideoExtension(String url) {
  final noQuery = url.split('?').first.split('#').first.toLowerCase();
  for (final ext in MediaFilenameParser.videoExtensions) {
    if (noQuery.endsWith(ext)) return ext;
  }
  return '.mkv';
}

/// Builds an organized relative path under the SCENIX-H download root:
/// - `Movies/<Title>/<Title>.<ext>`
/// - `Series/<Title>/Season <N>/<Title> - S01E01.<ext>`
/// - `Anime/<Title>/Season <N>/<Title> - S01E01.<ext>`
String buildOrganizedRelativePath({
  required String title,
  required MediaKind kind,
  required String streamUrl,
  int? seasonNumber,
  int? episodeNumber,
}) {
  final safeTitle = sanitizeFilename(title);
  final ext = inferVideoExtension(streamUrl);
  if (kind == MediaKind.movie && seasonNumber == null && episodeNumber == null) {
    return 'Movies/$safeTitle/$safeTitle$ext';
  }
  final rootFolder = kind == MediaKind.anime ? 'Anime' : 'Series';
  final s = seasonNumber ?? 1;
  final sPad = s.toString().padLeft(2, '0');
  if (episodeNumber != null) {
    final ePad = episodeNumber.toString().padLeft(2, '0');
    return '$rootFolder/$safeTitle/Season $s/$safeTitle - S${sPad}E$ePad$ext';
  }
  return '$rootFolder/$safeTitle/Season $s/$safeTitle$ext';
}

/// Splits [totalBytes] into contiguous inclusive byte-range segments for parallel
/// HTTP Range downloading when the file is large enough to benefit.
List<({int start, int end})> planDownloadSegments({
  required int totalBytes,
  int maxSegments = 6,
  int minSegmentBytes = 4 * 1024 * 1024,
}) {
  if (totalBytes <= 0) return const [];
  if (totalBytes < minSegmentBytes * 2 || maxSegments <= 1) {
    return [(start: 0, end: totalBytes - 1)];
  }
  final count = (totalBytes ~/ minSegmentBytes).clamp(1, maxSegments);
  final chunk = totalBytes ~/ count;
  final out = <({int start, int end})>[];
  var cursor = 0;
  for (var i = 0; i < count; i++) {
    final start = cursor;
    final end = (i == count - 1) ? totalBytes - 1 : cursor + chunk - 1;
    out.add((start: start, end: end));
    cursor = end + 1;
  }
  return out;
}

/// Persisted offline BDIX download item with live speed, byte counts, and segments.
class DownloadTask {
  const DownloadTask({
    required this.id,
    required this.title,
    required this.mediaKind,
    required this.streamUrl,
    required this.serverName,
    required this.relativePath,
    this.subtitleUrl,
    this.localFilePath,
    this.posterUrl,
    this.seasonNumber,
    this.episodeNumber,
    this.status = DownloadStatus.queued,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.speedBytesPerSec = 0.0,
    this.segmentCount = 1,
    this.errorMessage,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final MediaKind mediaKind;
  final String streamUrl;
  final String serverName;
  final String relativePath;
  final String? subtitleUrl;
  final String? localFilePath;
  final String? posterUrl;
  final int? seasonNumber;
  final int? episodeNumber;
  final DownloadStatus status;
  final int downloadedBytes;
  final int totalBytes;
  final double speedBytesPerSec;
  final int segmentCount;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime updatedAt;

  double get progressFraction {
    if (status == DownloadStatus.completed) return 1.0;
    if (totalBytes <= 0) return 0.0;
    return (downloadedBytes / totalBytes).clamp(0.0, 1.0);
  }

  bool get isActive =>
      status == DownloadStatus.queued ||
      status == DownloadStatus.probing ||
      status == DownloadStatus.downloading;

  bool get canPause => isActive;
  bool get canResume =>
      status == DownloadStatus.paused || status == DownloadStatus.failed;

  String get formattedProgress {
    final dl = MediaFilenameParser.formatByteSize(downloadedBytes) ?? '0 KB';
    if (totalBytes > 0) {
      final tot = MediaFilenameParser.formatByteSize(totalBytes) ?? '';
      return '$dl / $tot';
    }
    return dl;
  }

  String get formattedSpeed {
    if (speedBytesPerSec <= 0 || status != DownloadStatus.downloading) return '';
    if (speedBytesPerSec >= 1024 * 1024) {
      return '${(speedBytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(speedBytesPerSec / 1024).toStringAsFixed(0)} KB/s';
  }

  DownloadTask copyWith({
    String? id,
    String? title,
    MediaKind? mediaKind,
    String? streamUrl,
    String? serverName,
    String? relativePath,
    String? subtitleUrl,
    String? localFilePath,
    String? posterUrl,
    int? seasonNumber,
    int? episodeNumber,
    DownloadStatus? status,
    int? downloadedBytes,
    int? totalBytes,
    double? speedBytesPerSec,
    int? segmentCount,
    String? errorMessage,
    bool clearError = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DownloadTask(
      id: id ?? this.id,
      title: title ?? this.title,
      mediaKind: mediaKind ?? this.mediaKind,
      streamUrl: streamUrl ?? this.streamUrl,
      serverName: serverName ?? this.serverName,
      relativePath: relativePath ?? this.relativePath,
      subtitleUrl: subtitleUrl ?? this.subtitleUrl,
      localFilePath: localFilePath ?? this.localFilePath,
      posterUrl: posterUrl ?? this.posterUrl,
      seasonNumber: seasonNumber ?? this.seasonNumber,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      status: status ?? this.status,
      downloadedBytes: downloadedBytes ?? this.downloadedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      segmentCount: segmentCount ?? this.segmentCount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'mediaKind': mediaKind.name,
        'streamUrl': streamUrl,
        'serverName': serverName,
        'relativePath': relativePath,
        'subtitleUrl': subtitleUrl,
        'localFilePath': localFilePath,
        'posterUrl': posterUrl,
        'seasonNumber': seasonNumber,
        'episodeNumber': episodeNumber,
        'status': status.name,
        'downloadedBytes': downloadedBytes,
        'totalBytes': totalBytes,
        'speedBytesPerSec': speedBytesPerSec,
        'segmentCount': segmentCount,
        'errorMessage': errorMessage,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final kindStr = (json['mediaKind'] ?? 'movie').toString();
    final kind = MediaKind.values.firstWhere(
      (e) => e.name == kindStr,
      orElse: () => MediaKind.movie,
    );
    final statusStr = (json['status'] ?? 'paused').toString();
    final status = DownloadStatus.values.firstWhere(
      (e) => e.name == statusStr,
      orElse: () => DownloadStatus.paused,
    );
    return DownloadTask(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? 'Download').toString(),
      mediaKind: kind,
      streamUrl: (json['streamUrl'] ?? '').toString(),
      serverName: (json['serverName'] ?? 'BDIX Server').toString(),
      relativePath: (json['relativePath'] ?? '').toString(),
      subtitleUrl: json['subtitleUrl']?.toString(),
      localFilePath: json['localFilePath']?.toString(),
      posterUrl: json['posterUrl']?.toString(),
      seasonNumber: (json['seasonNumber'] as num?)?.toInt(),
      episodeNumber: (json['episodeNumber'] as num?)?.toInt(),
      status: status,
      downloadedBytes: (json['downloadedBytes'] as num?)?.toInt() ?? 0,
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      speedBytesPerSec: (json['speedBytesPerSec'] as num?)?.toDouble() ?? 0.0,
      segmentCount: (json['segmentCount'] as num?)?.toInt() ?? 1,
      errorMessage: json['errorMessage']?.toString(),
      createdAt: json['createdAt'] != null
          ? (DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? (DateTime.tryParse(json['updatedAt'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}
