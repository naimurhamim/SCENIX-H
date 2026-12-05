import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:scenix_h/app.dart';
import 'package:scenix_h/models/app_settings.dart';
import 'package:scenix_h/models/bdix_server.dart';
import 'package:scenix_h/providers/settings_provider.dart';
import 'package:scenix_h/services/bdix_transport.dart';
import 'package:scenix_h/services/storage_service.dart';
import 'package:scenix_h/theme/scenix_icons.dart';
import 'package:scenix_h/theme/scenix_theme.dart';
import 'package:scenix_h/theme/scenix_tokens.dart';
import 'package:scenix_h/widgets/glass_surface.dart';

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
  }) async {
    return urls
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
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('AppSettings serializes themeMode and defaults safely to system', () {
    const defaultCfg = AppSettings();
    expect(defaultCfg.themeMode, AppThemeMode.system);

    for (final mode in AppThemeMode.values) {
      final encoded = AppSettings(themeMode: mode).toJson();
      final decoded = AppSettings.fromJson(encoded);
      expect(decoded.themeMode, mode);
    }

    final legacy = AppSettings.fromJson(const {'uiLanguage': 'bn'});
    expect(legacy.themeMode, AppThemeMode.system);

    final invalid = AppSettings.fromJson(const {'themeMode': 'neon'});
    expect(invalid.themeMode, AppThemeMode.system);
  });

  test('SettingsProvider.setThemeMode and cycleThemeMode follow system -> light -> dark -> system',
      () async {
    final prov = SettingsProvider(
      storage: StorageService(),
      transport: _StubTransport(),
    );
    await prov.init();
    expect(prov.settings.themeMode, AppThemeMode.system);

    await prov.cycleThemeMode();
    expect(prov.settings.themeMode, AppThemeMode.light);

    await prov.cycleThemeMode();
    expect(prov.settings.themeMode, AppThemeMode.dark);

    await prov.cycleThemeMode();
    expect(prov.settings.themeMode, AppThemeMode.system);

    await prov.setThemeMode(AppThemeMode.light);
    expect(prov.settings.themeMode, AppThemeMode.light);
  });

  testWidgets(
      'ScenixTheme dark and light expose ScenixColors with expected brightness and Crimson primary',
      (tester) async {
    final darkTheme = ScenixTheme.dark();
    final lightTheme = ScenixTheme.light();

    final darkColors = darkTheme.extension<ScenixColors>();
    final lightColors = lightTheme.extension<ScenixColors>();

    expect(darkColors, isNotNull);
    expect(lightColors, isNotNull);
    expect(darkColors!.isDark, isTrue);
    expect(lightColors!.isDark, isFalse);
    expect(darkColors.primary, const Color(0xFFE50914));
    expect(lightColors.primary, const Color(0xFFD90416));
    await tester.pumpAndSettle();
  });

  testWidgets('Floating glass widgets render cleanly in both Dark and Light Crimson themes',
      (tester) async {
    var tapped = 0;

    for (final theme in [ScenixTheme.dark(), ScenixTheme.light()]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: GlassBackdrop(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlassCircleButton(
                      icon: ScenixIcons.search,
                      tooltip: 'Search',
                      onTap: () => tapped++,
                    ),
                    const SizedBox(height: 12),
                    GlassPillButton(
                      icon: ScenixIcons.movies,
                      label: 'Movies',
                      selected: true,
                      blur: 12,
                      onTap: () => tapped++,
                    ),
                    const SizedBox(height: 12),
                    ScenixPrimaryButton(
                      icon: ScenixIcons.play,
                      label: 'Play Now',
                      onTap: () => tapped++,
                    ),
                    const SizedBox(height: 12),
                    const Wrap(
                      spacing: 8,
                      children: [
                        DubSubBadge(label: 'DUBBED'),
                        DubSubBadge(label: 'SUBTITLED', isCyan: true),
                        DubSubBadge(label: 'ON IMAGE', onImage: true),
                        DubSubBadge(
                          label: 'WATCHED',
                          icon: ScenixIcons.check,
                          isCyan: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Movies'), findsOneWidget);
      expect(find.text('Play Now'), findsOneWidget);
      expect(find.text('DUBBED'), findsOneWidget);

      await tester.tap(find.text('Play Now'));
      await tester.pump();
    }

    expect(tapped, 2);
  });

  testWidgets(
      'ScenixApp mobile floating header & dock render cleanly and cycle theme modes',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ScenixApp(
        storage: StorageService(),
        transport: _StubTransport(),
        skipSplash: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(ScenixIcons.themeSystem), findsOneWidget);
    await tester.tap(find.byIcon(ScenixIcons.themeSystem));
    await tester.pumpAndSettle();

    expect(find.byIcon(ScenixIcons.themeLight), findsOneWidget);
    await tester.tap(find.byIcon(ScenixIcons.themeLight));
    await tester.pumpAndSettle();

    expect(find.byIcon(ScenixIcons.themeDark), findsOneWidget);
  });

  testWidgets(
      'ScenixTheme pairs Outfit display, Plus Jakarta Sans UI, Hind Siliguri Bengali fallback & tabular figures',
      (tester) async {
    for (final theme in [ScenixTheme.dark(), ScenixTheme.light()]) {
      expect(theme.textTheme.headlineMedium?.fontFamily, contains('Outfit'));
      expect(theme.textTheme.titleLarge?.fontFamily, contains('Outfit'));
      expect(
        theme.textTheme.bodyMedium?.fontFamily,
        contains('PlusJakartaSans'),
      );
      expect(
        theme.textTheme.bodyMedium?.fontFamilyFallback?.any(
          (f) => f.toLowerCase().contains('hindsiliguri') || f == 'Hind Siliguri',
        ),
        isTrue,
      );
    }

    final display = ScenixTheme.displayStyle(fontSize: 24);
    expect(display.fontFamily, contains('Outfit'));
    expect(
      display.fontFamilyFallback?.any(
        (f) => f.toLowerCase().contains('hindsiliguri') || f == 'Hind Siliguri',
      ),
      isTrue,
    );

    final tabularStyle = ScenixTheme.tabular(const TextStyle(fontSize: 12));
    expect(
      tabularStyle.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: ScenixTheme.dark(),
        home: const SizedBox.shrink(),
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Liquid Glass tactile buttons & container fire callbacks and settle cleanly after spring & sheen animations',
      (tester) async {
    var boxTaps = 0;
    var circleTaps = 0;
    var pillTaps = 0;
    var primaryTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: ScenixTheme.dark(),
        home: Scaffold(
          body: GlassBackdrop(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassContainer(
                    padding: const EdgeInsets.all(14),
                    onTap: () => boxTaps++,
                    child: const Text('Tactile Card'),
                  ),
                  const SizedBox(height: 12),
                  GlassCircleButton(
                    icon: ScenixIcons.settings,
                    tooltip: 'Settings',
                    onTap: () => circleTaps++,
                  ),
                  const SizedBox(height: 12),
                  GlassPillButton(
                    icon: ScenixIcons.movies,
                    label: 'Filter Pill',
                    onTap: () => pillTaps++,
                  ),
                  const SizedBox(height: 12),
                  ScenixPrimaryButton(
                    icon: ScenixIcons.play,
                    label: 'Watch Hero',
                    onTap: () => primaryTaps++,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.text('Tactile Card'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(ScenixIcons.settings));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filter Pill'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch Hero'));
    await tester.pumpAndSettle();

    expect(boxTaps, 1);
    expect(circleTaps, 1);
    expect(pillTaps, 1);
    expect(primaryTaps, 1);
  });

  testWidgets(
      'HomeShell sliding liquid nav capsule switches tabs cleanly on desktop (1280x800) & mobile dock (390x844)',
      (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final size in const [Size(1280, 800), Size(390, 844)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ScenixApp(
          key: ValueKey(size),
          storage: StorageService(),
          transport: _StubTransport(),
          skipSplash: true,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Movies').last);
      await tester.pumpAndSettle();
      expect(find.text('All Genres'), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Library').last);
      await tester.pumpAndSettle();
      expect(find.text('My Library & Downloads'), findsOneWidget);

      await tester.tap(find.text('Live TV').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Live TV & IPTV Hub'), findsOneWidget);

      await tester.ensureVisible(find.text('Servers').last);
      await tester.tap(find.text('Servers').last);
      await tester.pumpAndSettle();
      expect(find.text('BDIX ISP Server Scanner'), findsOneWidget);
    }
  });
}
