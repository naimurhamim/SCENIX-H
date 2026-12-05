import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:media_kit/media_kit.dart';

import 'app.dart';
import 'services/bdix_transport.dart';
import 'services/http_overrides.dart';
import 'services/storage_service.dart';

void main() {
  LucideIcons.forceCompileTimeTreeShaking();
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSize = 250;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 120 * 1024 * 1024;
  MediaKit.ensureInitialized();
  configureNativeHttpOverrides();
  runApp(
    ScenixApp(
      storage: StorageService(),
      transport: BdixTransport(),
    ),
  );
}
