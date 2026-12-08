import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/scenix_strings.dart';
import '../models/app_settings.dart';
import '../models/media_item.dart';
import '../providers/catalog_provider.dart';
import '../providers/download_provider.dart';
import '../providers/live_tv_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/update_provider.dart';
import '../services/update_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';
import 'catalog_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'live_tv_screen.dart';
import 'search_screen.dart';
import 'servers_screen.dart';
import 'settings_screen.dart';

/// Top-level Netflix + Glassmorphism shell adapting smoothly between
/// Chrome desktop sticky top navigation and mobile floating glass dock.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedTab = 0;
  bool _updateDialogOpen = false;

  Future<void> _showLaunchUpdatePopup(UpdateProvider updateProv) async {
    final info = updateProv.availableUpdate;
    if (info == null || _updateDialogOpen || !mounted) return;
    _updateDialogOpen = true;
    updateProv.markLaunchPopupShown();
    try {
      await UpdateService.showUpdateAvailableDialog(
        context,
        info,
        onNavigateToUpdate: () => _openSettings(focusUpdates: true),
        onSkipVersion: () => updateProv.skipVersion(info.latestVersion),
      );
    } finally {
      _updateDialogOpen = false;
    }
  }

  void _selectTab(int idx) {
    setState(() => _selectedTab = idx);
    if (idx == 4) {
      context.read<LiveTvProvider>().ensureLoaded(
            bdixServers: context.read<ServerProvider>().servers,
          );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrapData());
  }

  Future<void> _bootstrapData() async {
    if (!mounted) return;
    final serverProv = context.read<ServerProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final settings = context.read<SettingsProvider>().settings;

    if (serverProv.servers.isEmpty) {
      await serverProv.quickDiscoverIfEmpty(timeoutMs: settings.scanTimeoutMs);
    } else {
      unawaited(serverProv.verifyCachedNetworkReachability());
    }
    if (!mounted) return;
    if (serverProv.enabledCatalogServers.isNotEmpty &&
        (catalogProv.items.isEmpty || catalogProv.isCacheStale)) {
      final counts = await catalogProv.refreshCatalog(
        serverProv.servers,
        tmdbApiKey: settings.tmdbApiKey,
        omdbApiKey: settings.omdbApiKey,
        watchmodeApiKey: settings.watchmodeApiKey,
        enrichMissingPosters: settings.enrichMetadata,
      );
      await serverProv.updateServerCounts(counts);
    } else if (settings.tmdbApiKey.trim().isNotEmpty ||
        settings.watchmodeApiKey.trim().isNotEmpty) {
      unawaited(
        catalogProv.refreshDiscovery(
          tmdbApiKey: settings.tmdbApiKey,
          watchmodeApiKey: settings.watchmodeApiKey,
        ),
      );
    }
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
    );
  }

  void _openSettings({bool focusUpdates = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(focusUpdatesSection: focusUpdates),
      ),
    );
  }

  void _openGenreCatalog(String genre) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CatalogScreen(
          initialGenre: genre,
          titleOverride: genre,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;
    final serverProv = context.watch<ServerProvider>();
    final dlActiveCount = context.watch<DownloadProvider>().activeCount;
    final updateProv = context.watch<UpdateProvider?>();
    if (updateProv != null &&
        updateProv.shouldShowLaunchPopup &&
        !_updateDialogOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showLaunchUpdatePopup(updateProv);
      });
    }
    final themeMode = context.watch<SettingsProvider>().settings.themeMode;
    final themeIcon = switch (themeMode) {
      AppThemeMode.system => ScenixIcons.themeSystem,
      AppThemeMode.dark => ScenixIcons.themeDark,
      AppThemeMode.light => ScenixIcons.themeLight,
    };

    final tabs = <Widget>[
      HomeScreen(
        onGoToServers: () => _selectTab(6),
        onGoToMovies: () => _selectTab(1),
        onGoToSeries: () => _selectTab(2),
        onGoToAnime: () => _selectTab(3),
        onGoToLiveTv: () => _selectTab(4),
        onGoToLibrary: () => _selectTab(5),
        onExploreGenre: _openGenreCatalog,
      ),
      const CatalogScreen(kindFilter: MediaKind.movie),
      const CatalogScreen(kindFilter: MediaKind.series),
      const CatalogScreen(kindFilter: MediaKind.anime),
      const LiveTvScreen(),
      const LibraryScreen(),
      const ServersScreen(),
    ];

    final body = IndexedStack(
      index: _selectedTab,
      children: List.generate(
        tabs.length,
        (i) => TickerMode(enabled: _selectedTab == i, child: tabs[i]),
      ),
    );

    if (wide) {
      return CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
              _selectTab(0),
          const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
              _selectTab(1),
          const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
              _selectTab(2),
          const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
              _selectTab(3),
          const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
              _selectTab(4),
          const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
              _selectTab(5),
          const SingleActivator(LogicalKeyboardKey.digit7, control: true): () =>
              _selectTab(6),
        },
        child: Focus(
          autofocus: true,
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                event.logicalKey == LogicalKeyboardKey.slash &&
                FocusManager.instance.primaryFocus?.context?.widget
                    is! EditableText) {
              _openSearch();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
        extendBodyBehindAppBar: true,
        body: GlassBackdrop(
          child: Stack(
            children: [
              Positioned.fill(child: body),
            Positioned(
              top: 12,
              left: 20,
              right: 20,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: GlassContainer(
                    borderRadius: ScenixRadius.pill,
                    blur: 18,
                    elevated: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () => setState(() => _selectedTab = 0),
                          borderRadius: BorderRadius.circular(ScenixRadius.pill),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4),
                            child: ScenixLogoMark(
                              size: 34,
                              showWordmark: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _LiquidTopNavBar(
                            selectedTab: _selectedTab,
                            onSelect: _selectTab,
                            items: [
                              (label: tr.navHome, tabIndex: 0),
                              (label: tr.navMovies, tabIndex: 1),
                              (label: tr.navSeries, tabIndex: 2),
                              (label: tr.navAnime, tabIndex: 3),
                              (label: tr.navLiveTv, tabIndex: 4),
                              (
                                label: dlActiveCount > 0
                                    ? '${tr.navLibrary} ($dlActiveCount)'
                                    : tr.navLibrary,
                                tabIndex: 5,
                              ),
                              (label: tr.navServers, tabIndex: 6),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        GlassPillButton(
                          icon: ScenixIcons.radar,
                          label: '${serverProv.mediaCount} BDIX',
                          accentColor: c.success,
                          selected: serverProv.mediaCount > 0,
                          blur: 10,
                          onTap: () => _selectTab(6),
                        ),
                        const SizedBox(width: 8),
                        GlassCircleButton(
                          icon: ScenixIcons.search,
                          size: 38,
                          blur: 10,
                          tooltip: 'Search across BDIX',
                          onTap: _openSearch,
                        ),
                        const SizedBox(width: 8),
                        GlassCircleButton(
                          icon: themeIcon,
                          size: 38,
                          blur: 10,
                          tooltip: 'Theme: ${themeMode.label}',
                          onTap: () =>
                              context.read<SettingsProvider>().cycleThemeMode(),
                        ),
                        const SizedBox(width: 8),
                        GlassCircleButton(
                          icon: ScenixIcons.settings,
                          size: 38,
                          blur: 10,
                          tooltip: 'Settings',
                          badgeText:
                              (updateProv?.hasUpdate ?? false) ? 'NEW' : null,
                          onTap: _openSettings,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            ],
          ),
        ),
      ),
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: GlassBackdrop(
        child: Stack(
          children: [
            Column(
              children: [
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                    child: GlassContainer(
                      borderRadius: ScenixRadius.pill,
                      blur: 16,
                      elevated: true,
                      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: ScenixLogoMark(
                                  size: 30,
                                  showWordmark: true,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GlassCircleButton(
                            icon: themeIcon,
                            size: 34,
                            blur: 10,
                            tooltip: 'Theme: ${themeMode.label}',
                            onTap: () => context
                                .read<SettingsProvider>()
                                .cycleThemeMode(),
                          ),
                          const SizedBox(width: 6),
                          GlassCircleButton(
                            icon: ScenixIcons.search,
                            size: 34,
                            blur: 10,
                            tooltip: 'Search',
                            onTap: _openSearch,
                          ),
                          const SizedBox(width: 6),
                          GlassCircleButton(
                            icon: ScenixIcons.settings,
                            size: 34,
                            blur: 10,
                            tooltip: 'Settings',
                            badgeText:
                                (updateProv?.hasUpdate ?? false) ? 'NEW' : null,
                            onTap: _openSettings,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(child: body),
              ],
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 0,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Center(
                    child: _LiquidMobileDock(
                      selectedTab: _selectedTab,
                      onSelect: _selectTab,
                      items: [
                        (
                          icon: ScenixIcons.home,
                          label: tr.navHome,
                          tabIndex: 0,
                          badgeCount: 0,
                        ),
                        (
                          icon: ScenixIcons.movies,
                          label: tr.navMovies,
                          tabIndex: 1,
                          badgeCount: 0,
                        ),
                        (
                          icon: ScenixIcons.liveTv,
                          label: tr.navLiveTv,
                          tabIndex: 4,
                          badgeCount: 0,
                        ),
                        (
                          icon: ScenixIcons.library,
                          label: tr.navLibrary,
                          tabIndex: 5,
                          badgeCount: dlActiveCount,
                        ),
                        (
                          icon: ScenixIcons.radar,
                          label: tr.navServers,
                          tabIndex: 6,
                          badgeCount: serverProv.mediaCount,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiquidTopNavBar extends StatefulWidget {
  const _LiquidTopNavBar({
    required this.items,
    required this.selectedTab,
    required this.onSelect,
  });

  final List<({String label, int tabIndex})> items;
  final int selectedTab;
  final ValueChanged<int> onSelect;

  @override
  State<_LiquidTopNavBar> createState() => _LiquidTopNavBarState();
}

class _LiquidTopNavBarState extends State<_LiquidTopNavBar> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _itemKeys;
  double? _pillLeft;
  double? _pillWidth;
  double? _lastMaxWidth;

  @override
  void initState() {
    super.initState();
    _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(_LiquidTopNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      _itemKeys = List.generate(widget.items.length, (_) => GlobalKey());
    }
    _scheduleMeasure();
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final idx =
          widget.items.indexWhere((e) => e.tabIndex == widget.selectedTab);
      if (idx < 0 || idx >= _itemKeys.length) return;
      final stackBox =
          _stackKey.currentContext?.findRenderObject() as RenderBox?;
      final itemBox =
          _itemKeys[idx].currentContext?.findRenderObject() as RenderBox?;
      if (stackBox == null ||
          itemBox == null ||
          !stackBox.hasSize ||
          !itemBox.hasSize) {
        return;
      }
      final offset = itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
      if ((_pillLeft == null || (_pillLeft! - offset.dx).abs() > 0.5) ||
          (_pillWidth == null ||
              (_pillWidth! - itemBox.size.width).abs() > 0.5)) {
        setState(() {
          _pillLeft = offset.dx;
          _pillWidth = itemBox.size.width;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_lastMaxWidth != constraints.maxWidth) {
          _lastMaxWidth = constraints.maxWidth;
          _scheduleMeasure();
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Stack(
            key: _stackKey,
            clipBehavior: Clip.none,
            children: [
              if (_pillLeft != null && _pillWidth != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutBack,
                  left: _pillLeft!,
                  width: _pillWidth!,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ScenixRadius.pill),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.alphaBlend(
                              Colors.white.withValues(alpha: 0.16),
                              c.primary,
                            ),
                            c.primary,
                            c.primaryGradientEnd,
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.34),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: c.primary.withValues(
                              alpha: c.isDark ? 0.42 : 0.28,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(widget.items.length, (i) {
                  final item = widget.items[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: _TopNavLink(
                      key: _itemKeys[i],
                      label: item.label,
                      selected: widget.selectedTab == item.tabIndex,
                      showInlineFallbackPill: _pillLeft == null,
                      onTap: () => widget.onSelect(item.tabIndex),
                    ),
                  );
                }),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TopNavLink extends StatefulWidget {
  const _TopNavLink({
    super.key,
    required this.label,
    required this.selected,
    required this.showInlineFallbackPill,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool showInlineFallbackPill;
  final VoidCallback onTap;

  @override
  State<_TopNavLink> createState() => _TopNavLinkState();
}

class _TopNavLinkState extends State<_TopNavLink> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final inlineSelected = widget.selected && widget.showInlineFallbackPill;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          try {
            HapticFeedback.selectionClick();
          } catch (_) {}
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.95 : 1.0,
          duration: Duration(milliseconds: _pressed ? 90 : 220),
          curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ScenixRadius.pill),
              gradient: inlineSelected
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [c.primary, c.primaryGradientEnd],
                    )
                  : null,
              color: !widget.selected && _hovered
                  ? c.glassHighlight.withValues(alpha: c.isDark ? 0.10 : 0.45)
                  : null,
            ),
            child: Text(
              widget.label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: widget.selected
                        ? Colors.white
                        : (_hovered ? c.textPrimary : c.textSecondary),
                    fontWeight:
                        widget.selected ? FontWeight.w700 : FontWeight.w500,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LiquidMobileDock extends StatelessWidget {
  const _LiquidMobileDock({
    required this.items,
    required this.selectedTab,
    required this.onSelect,
  });

  final List<({IconData icon, String label, int tabIndex, int badgeCount})>
      items;
  final int selectedTab;
  final ValueChanged<int> onSelect;

  int _resolveActiveSlot() {
    if (selectedTab == 2 || selectedTab == 3) {
      return 1;
    }
    final idx = items.indexWhere((e) => e.tabIndex == selectedTab);
    return idx >= 0 ? idx : 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final activeSlot = _resolveActiveSlot();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: GlassContainer(
        borderRadius: 34,
        blur: 20,
        elevated: true,
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotWidth = constraints.maxWidth / items.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutBack,
                  left: activeSlot * slotWidth,
                  width: slotWidth,
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.alphaBlend(
                              Colors.white.withValues(alpha: 0.16),
                              c.primary,
                            ),
                            c.primary,
                            c.primaryGradientEnd,
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.34),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: c.primary.withValues(
                              alpha: c.isDark ? 0.44 : 0.28,
                            ),
                            blurRadius: 16,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: List.generate(items.length, (i) {
                    final item = items[i];
                    return Expanded(
                      child: _MobileDockItem(
                        icon: item.icon,
                        label: item.label,
                        selected: i == activeSlot,
                        badgeCount: item.badgeCount,
                        onTap: () => onSelect(item.tabIndex),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _MobileDockItem extends StatefulWidget {
  const _MobileDockItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badgeCount;

  @override
  State<_MobileDockItem> createState() => _MobileDockItemState();
}

class _MobileDockItemState extends State<_MobileDockItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: () {
        try {
          HapticFeedback.selectionClick();
        } catch (_) {}
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _pressed ? 0.91 : 1.0,
        duration: Duration(milliseconds: _pressed ? 90 : 250),
        curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AnimatedScale(
                    scale: widget.selected ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutBack,
                    child: Icon(
                      widget.icon,
                      size: 20,
                      color: widget.selected ? Colors.white : c.textSecondary,
                    ),
                  ),
                  if (widget.badgeCount > 0)
                    Positioned(
                      top: -4,
                      right: -11,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: widget.selected ? Colors.white : c.accentCyan,
                          borderRadius:
                              BorderRadius.circular(ScenixRadius.pill),
                        ),
                        child: Text(
                          widget.badgeCount > 99
                              ? '99+'
                              : '${widget.badgeCount}',
                          style: TextStyle(
                            color:
                                widget.selected ? c.primary : Colors.white,
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  widget.label,
                  maxLines: 1,
                  style: TextStyle(
                    color: widget.selected ? Colors.white : c.textSecondary,
                    fontSize: 10,
                    fontWeight:
                        widget.selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
