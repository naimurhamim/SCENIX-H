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
        'name': 'SCENIX-H-$tagName-android.apk',
        'size': 42 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-android.apk',
      },
      {
        'name': 'SCENIX-H-$tagName-windows-x64.zip',
        'size': 36 * 1024 * 1024,
        'browser_download_url':
            'https://github.com/naimurhamim/SCENIX-H/releases/download/$tagName/SCENIX-H-$tagName-windows-x64.zip',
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
      version: '1.0.0',
      buildNumber: '1',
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

  test('UpdateService.fetchLatestUpdate selects platform binary & ignores equal version',
      () async {
    final client = MockClient((req) async {
      expect(req.url.toString(), UpdateService.latestApiUrl);
      return http.Response(_sampleReleaseJson(tagName: 'v1.2.0'), 200);
    });

    final androidInfo = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.0.0',
      platformOverride: TargetPlatform.android,
      isWebOverride: false,
    );
    expect(androidInfo, isNotNull);
    expect(androidInfo!.latestVersion, '1.2.0');
    expect(androidInfo.assetName, 'SCENIX-H-v1.2.0-android.apk');
    expect(androidInfo.downloadUrl.endsWith('.apk'), isTrue);
    expect(androidInfo.formattedAssetSize, '42.0 MB');

    final windowsInfo = await UpdateService.fetchLatestUpdate(
      client: client,
      currentVersionOverride: '1.0.0',
      platformOverride: TargetPlatform.windows,
      isWebOverride: false,
    );
    expect(windowsInfo, isNotNull);
    expect(windowsInfo!.assetName, 'SCENIX-H-v1.2.0-windows-x64.zip');
    expect(windowsInfo.downloadUrl.endsWith('.zip'), isTrue);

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
      currentVersionOverride: '1.0.0',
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

  testWidgets(
      'ScenixApp shows automatic update popup on launch, badges Settings, and displays update card',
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
    expect(find.text('v1.0.0'), findsOneWidget);
    expect(find.text('v1.2.0'), findsOneWidget);
    expect(find.text('Highlights'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Download Update'), findsOneWidget);

    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('New Update Available'), findsNothing);
    expect(find.text('NEW'), findsOneWidget);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('App Updates & Version'),
      450,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('App Updates & Version'), findsOneWidget);
    expect(find.text('NEW v1.2.0'), findsOneWidget);
    expect(find.text('Update to v1.2.0'), findsOneWidget);
  });
}
