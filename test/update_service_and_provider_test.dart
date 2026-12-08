import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:scenix_h/app.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/providers/update_provider.dart';
import 'package:scenix_h/screens/settings_screen.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:scenix_h/services/update_installer.dart';
import 'package:scenix_h/services/update_service.dart';

class _StubTransport extends BdixTransport {
  @override
  Future<ProxyHealthResult> checkProxyHealth() async => const ProxyHealthResult(
        isConnected: true,
        isNativeIo: true,
        hasVlc: true,
      );

  @override
  Future<String?> getText(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
    int maxBytes = 1024 * 1024,
  }) async =>
      null;

  @override
  Future<dynamic> getJson(
    String url, {
    int timeoutMs = 10000,
    bool directIfCorsSupported = false,
  }) async =>
      null;

  @override
  Future<HeadResult?> headInfo(
    String url, {
    int timeoutMs = 6000,
  }) async =>
      null;

  @override
  Future<List<ProbeResult>> probeBatch(
    List<String> urls, {
    int timeoutMs = 2800,
  }) async =>
      urls
          .map(
            (u) => ProbeResult(
              url: u,
              isAlive: false,
              type: BdixServerType.offline,
              pingMs: 9999,
            ),
          )
          .toList();
}

String _sampleReleaseJson({
  String tagName = 'v1.2.0',
  String body =
      '## Highlights\n- Faster **CircleFTP** pagination with `infinite scroll`\n1. Added [GitHub Releases](https://github.com/naimurhamim/SCENIX-H/releases) auto-updater',
}) {
  return jsonEncode({
    'tag_name': tagName,
    'name': 'SCENIX-H $tagName',
    'html_url':
        'https://github.com/naimurhamim/SCENIX-H/releases/tag/$tagName',
    'body': body,
    'assets': [
      {
        'name': 'SCENIX-H-$tagName-armeabi-v7a.apk',
        'size': 28 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-armeabi-v7a.apk',
      },
      {
        'name': 'SCENIX-H-$tagName-arm64-v8a.apk',
        'size': 42 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-arm64-v8a.apk',
      },
      {
        'name': 'SCENIX-H-$tagName-universal.apk',
        'size': 95 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-universal.apk',
      },
      {
        'name': 'SCENIX-H-$tagName-windows-x64.zip',
        'size': 36 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-windows-x64.zip',
      },
      {
        'name': 'SCENIX-H-$tagName-Setup.exe',
        'size': 37 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-Setup.exe',
      },
    ],
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'SCENIX-H',
      packageName: 'com.scenixh.scenix_h',
      version: '1.0.5',
      buildNumber: '5',
      buildSignature: '',
    );
  });

  test('UpdateService.isNewerVersion compares semantic tags accurately', () {
    expect(UpdateService.isNewerVersion('v1.0.1', '1.0.0'), isTrue);
    expect(UpdateService.isNewerVersion('1.2.0', '1.0.0+1'), isTrue);
    expect(UpdateService.isNewerVersion('v2.0.0-beta', '1.9.9'), isTrue);
    expect(UpdateService.isNewerVersion('1.0.0', '1.0.0'), isFalse);
    expect(UpdateService.isNewerVersion('v1.0.0', '1.0.0+12'), isFalse);
    expect(UpdateService.isNewerVersion('0.9.9', '1.0.0'), isFalse);
  });

  test('UpdateService.fetchLatestUpdate selects ABI APK & Windows Setup.exe & ignores equal version',
      () async {
    final client = MockClient((req) async {
      expect(req.url.toString(), UpdateService.latestApiUrl);
      return http.Response(_sampleReleaseJson(tagName: 'v1.2.0'), 200);
    });

    final androidArm64 = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.0.5',
      platformOverride: TargetPlatform.android,
      isWebOverride: false,
      androidAbisOverride: const ['arm64-v8a', 'armeabi-v7a'],
    );
    expect(androidArm64, isNotNull);
    expect(androidArm64!.latestVersion, '1.2.0');
    expect(androidArm64.assetName, 'SCENIX-H-v1.2.0-arm64-v8a.apk');
    expect(androidArm64.downloadUrl.endsWith('arm64-v8a.apk'), isTrue);
    expect(androidArm64.formattedAssetSize, '42.0 MB');

    final androidUniversalFallback = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.0.5',
      platformOverride: TargetPlatform.android,
      isWebOverride: false,
      androidAbisOverride: const ['mips64'],
    );
    expect(
      androidUniversalFallback!.assetName,
      'SCENIX-H-v1.2.0-universal.apk',
    );

    final windowsInfo = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.0.5',
      platformOverride: TargetPlatform.windows,
      isWebOverride: false,
    );
    expect(windowsInfo, isNotNull);
    expect(windowsInfo!.assetName, 'SCENIX-H-v1.2.0-Setup.exe');
    expect(windowsInfo.downloadUrl.endsWith('.exe'), isTrue);

    final sameVersion = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.2.0',
      platformOverride: TargetPlatform.android,
      isWebOverride: false,
    );
    expect(sameVersion, isNull);

    final notFoundClient = MockClient((_) async => http.Response('{}', 404));
    final missing = await UpdateService.fetchLatestUpdate(
      client: notFoundClient,
      currentVersionOverride: '1.0.5',
    );
    expect(missing, isNull);
  });

  test('UpdateService.parseReleaseNotes strips markdown noise into styled blocks',
      () {
    final blocks = UpdateService.parseReleaseNotes(
      '## New Features\n- **Liquid Glass** & `specular` rim\n1. Check [Releases](https://example.com)',
    );
    expect(blocks.length, 3);
    expect(blocks[0].kind, ReleaseNoteKind.heading);
    expect(blocks[0].segments.first.text, 'New Features');

    expect(blocks[1].kind, ReleaseNoteKind.bullet);
    expect(blocks[1].segments.any((s) => s.bold && s.text == 'Liquid Glass'),
        isTrue);
    expect(blocks[1].segments.any((s) => s.code && s.text == 'specular'),
        isTrue);

    expect(blocks[2].kind, ReleaseNoteKind.numbered);
    expect(blocks[2].marker, '1.');
    expect(
      blocks[2].segments.map((s) => s.text).join(),
      'Check Releases',
    );
  });

  test('UpdateProvider manages silent checks, popup flag & up-to-date clear',
      () async {
    final client = MockClient(
      (_) async => http.Response(_sampleReleaseJson(tagName: 'v1.3.0'), 200),
    );
    final prov = UpdateProvider(
      httpClient: client,
      currentVersionOverride: '1.0.0',
    );
    await prov.init();
    expect(prov.hasUpdate, isFalse);
    expect(prov.shouldShowLaunchPopup, isFalse);

    await prov.checkSilently();
    expect(prov.hasUpdate, isTrue);
    expect(prov.shouldShowLaunchPopup, isTrue);
    expect(prov.availableUpdate!.latestVersion, '1.3.0');

    prov.markLaunchPopupShown();
    expect(prov.shouldShowLaunchPopup, isFalse);
    expect(prov.hasUpdate, isTrue);

    prov.markUpToDate();
    expect(prov.hasUpdate, isFalse);
    expect(prov.availableUpdate, isNull);
    prov.dispose();
  });

  test('UpdateProvider manages skipVersion, progress download, cancel, and auto-install',
      () async {
    final storage = StorageService();
    final client = MockClient(
      (_) async => http.Response(_sampleReleaseJson(tagName: 'v1.3.0'), 200),
    );
    var installedPath = '';
    var installOutcome = UpdateInstallOutcome.permissionRequired;

    final prov = UpdateProvider(
      storage: storage,
      httpClient: client,
      currentVersionOverride: '1.0.5',
      downloadHook: ({
        required url,
        required fileName,
        required onProgress,
        required isCancelled,
      }) async {
        onProgress(500, 1000);
        if (isCancelled()) return null;
        onProgress(1000, 1000);
        return 'C:/temp/$fileName';
      },
      installHook: (filePath) async {
        installedPath = filePath;
        return installOutcome;
      },
    );
    await prov.init();
    await prov.checkSilently();
    expect(prov.hasUpdate, isTrue);
    expect(prov.shouldShowLaunchPopup, isTrue);

    // Download + installer invocation (permissionRequired keeps downloaded path for retry).
    final firstOutcome = await prov.startInAppUpdate();
    expect(firstOutcome, UpdateInstallOutcome.permissionRequired);
    expect(prov.downloadProgress, 1.0);
    expect(installedPath, contains('SCENIX-H-v1.3.0'));
    expect(prov.downloadedFilePath, installedPath);

    installOutcome = UpdateInstallOutcome.launched;
    final retryOutcome = await prov.retryInstallDownloaded();
    expect(retryOutcome, UpdateInstallOutcome.launched);

    // Skipping version persists and suppresses launch popup on next startup.
    await prov.skipVersion('1.3.0');
    expect(prov.shouldShowLaunchPopup, isFalse);

    final secondSession = UpdateProvider(
      storage: storage,
      httpClient: client,
      currentVersionOverride: '1.0.5',
    );
    await secondSession.init();
    await secondSession.checkSilently();
    expect(secondSession.hasUpdate, isTrue);
    expect(secondSession.shouldShowLaunchPopup, isFalse);

    prov.dispose();
    secondSession.dispose();
  });

  testWidgets(
      'ScenixApp shows automatic update popup on launch and Download Update navigates directly to Settings Updates',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final mockClient = MockClient(
      (_) async => http.Response(_sampleReleaseJson(tagName: 'v1.2.0'), 200),
    );

    await tester.pumpWidget(
      ScenixApp(
        storage: StorageService(),
        transport: _StubTransport(),
        skipSplash: true,
        autoCheckUpdates: true,
        updateHttpClient: mockClient,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('New Update Available'), findsOneWidget);
    expect(find.text('v1.0.5'), findsOneWidget);
    expect(find.text('v1.2.0'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Skip This Version'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Download Update'), findsOneWidget);

    await tester.tap(find.text('Download Update'));
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('App Updates & Version'), findsOneWidget);
    expect(find.text('NEW v1.2.0'), findsOneWidget);
    expect(find.text('Update Now'), findsOneWidget);
  });
}
