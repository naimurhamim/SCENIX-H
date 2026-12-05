import 'dart:js_interop';

import 'package:web/web.dart' as web;

Future<bool> downloadM3u(String filename, String content) async {
  try {
    final safeName = filename.replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
    final blob = web.Blob(
      [content.toJS].toJS,
      web.BlobPropertyBag(type: 'audio/x-mpegurl;charset=utf-8'),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = url;
    anchor.download = safeName.endsWith('.m3u') ? safeName : '$safeName.m3u';
    anchor.style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
    return true;
  } catch (_) {
    return false;
  }
}
