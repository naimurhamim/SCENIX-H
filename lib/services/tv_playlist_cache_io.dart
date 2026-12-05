import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

String _stableCacheKey(String input) {
  // 64-bit FNV-1a hex hash for safe cross-platform cache filenames
  var hash = 0xcbf29ce484222325;
  for (final b in utf8.encode(input)) {
    hash ^= b;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

Future<Directory> _cacheDir() async {
  Directory base;
  try {
    base = await getTemporaryDirectory();
  } catch (_) {
    base = Directory.systemTemp;
  }
  final dir = Directory(p.join(base.path, 'scenix_tv_cache'));
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

Future<File> _cacheFileForUrl(String url) async {
  final dir = await _cacheDir();
  return File(p.join(dir.path, '${_stableCacheKey(url)}.m3u'));
}

Future<String?> readFreshRemoteCache(
  String url, {
  Duration ttl = const Duration(hours: 24),
}) async {
  try {
    final file = await _cacheFileForUrl(url);
    if (!await file.exists()) return null;
    final stat = await file.stat();
    if (DateTime.now().difference(stat.modified) >= ttl) {
      return null;
    }
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> writeRemoteCache(String url, String content) async {
  try {
    final file = await _cacheFileForUrl(url);
    final tmp = File('${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsString(content);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  } catch (_) {}
}

Future<void> deleteRemoteCache(String url) async {
  try {
    final file = await _cacheFileForUrl(url);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

Future<String> readLocalPlaylist(
  String rawPath, {
  required int maxBytes,
}) async {
  var pathStr = rawPath.trim();
  if ((pathStr.startsWith('"') && pathStr.endsWith('"')) ||
      (pathStr.startsWith("'") && pathStr.endsWith("'"))) {
    pathStr = pathStr.substring(1, pathStr.length - 1);
  }
  final file = File(pathStr);
  if (!await file.exists()) {
    throw FileSystemException('Playlist file not found', pathStr);
  }
  final len = await file.length();
  if (len > maxBytes) {
    throw const FormatException('Local playlist exceeds maximum 15MB size limit');
  }
  return file.readAsString();
}
