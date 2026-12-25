import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/scenix_strings.dart';
import '../providers/catalog_provider.dart';
import '../providers/library_provider.dart';
import '../providers/live_tv_provider.dart';
import '../providers/server_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/update_provider.dart';
import '../services/backup_service.dart';
import '../services/device_sync_service.dart';
import '../services/storage_service.dart';
import '../theme/scenix_icons.dart';
import '../theme/scenix_theme.dart';
import '../theme/scenix_tokens.dart';
import '../widgets/glass_surface.dart';

enum DeviceSyncTab { share, receive }

/// Apple Liquid Glass screen for cross-device Watchlist, History, Custom Servers,
/// Live TV & Settings syncing over local Wi-Fi via Camera QR Scan, Auto-Discover,
/// or 6-Digit Sync Code.
class DeviceSyncScreen extends StatefulWidget {
  const DeviceSyncScreen({
    super.key,
    this.initialTab = DeviceSyncTab.share,
  });

  final DeviceSyncTab initialTab;

  @override
  State<DeviceSyncScreen> createState() => _DeviceSyncScreenState();
}

class _DeviceSyncScreenState extends State<DeviceSyncScreen> {
  late DeviceSyncTab _tab;
  BackupImportMode _importMode = BackupImportMode.merge;
  bool _includeApiKeys = false;

  // Share tab state
  DeviceSyncHostSession? _hostSession;
  StreamSubscription<void>? _hostSub;
  bool _startingHost = false;
  String? _hostError;

  // Receive tab state
  DeviceSyncDiscovery? _discovery;
  StreamSubscription<List<DiscoveredSyncDevice>>? _discoverySub;
  List<DiscoveredSyncDevice> _nearbyDevices = const [];
  final TextEditingController _endpointCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();
  bool _syncing = false;
  String? _receiveStatus;
  bool _receiveError = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    if (_tab == DeviceSyncTab.share) {
      unawaited(_startShareSession());
    } else {
      unawaited(_startReceiveDiscovery());
    }
  }

  @override
  void dispose() {
    unawaited(_stopShareSession());
    unawaited(_stopReceiveDiscovery());
    _endpointCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _switchTab(DeviceSyncTab next) async {
    if (_tab == next) return;
    setState(() => _tab = next);
    if (next == DeviceSyncTab.share) {
      await _stopReceiveDiscovery();
      await _startShareSession();
    } else {
      await _stopShareSession();
      await _startReceiveDiscovery();
    }
  }

  Future<void> _startShareSession() async {
    if (!DeviceSyncService.isSupported) {
      setState(() {
        _hostError =
            'Local Wi-Fi Sync works on Android and Windows apps. Use JSON export on Web.';
      });
      return;
    }
    if (_startingHost || (_hostSession != null && !_hostSession!.isStopped)) {
      return;
    }
    setState(() {
      _startingHost = true;
      _hostError = null;
    });

    final storage = context.read<StorageService>();
    final appVer = context.read<UpdateProvider?>()?.currentVersion;
    try {
      final session = await DeviceSyncService.startHost(
        payloadBuilder: () => BackupService.exportBackupJson(
          storage,
          includeApiKeys: _includeApiKeys,
          appVersion: appVer,
        ),
      );
      if (!mounted) {
        await session.stop();
        return;
      }
      _hostSub?.cancel();
      _hostSub = session.changes.listen((_) {
        if (mounted) setState(() {});
      });
      setState(() {
        _hostSession = session;
        _startingHost = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _startingHost = false;
        _hostError = e.toString();
      });
    }
  }

  Future<void> _stopShareSession() async {
    await _hostSub?.cancel();
    _hostSub = null;
    final session = _hostSession;
    _hostSession = null;
    if (session != null) {
      await session.stop();
    }
  }

  Future<void> _startReceiveDiscovery() async {
    if (!DeviceSyncService.isSupported || _discovery != null) return;
    try {
      final disc = await DeviceSyncService.startDiscovery();
      if (!mounted) {
        await disc.dispose();
        return;
      }
      _discovery = disc;
      _nearbyDevices = disc.currentDevices;
      _discoverySub = disc.devicesStream.listen((list) {
        if (mounted) setState(() => _nearbyDevices = list);
      });
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _stopReceiveDiscovery() async {
    await _discoverySub?.cancel();
    _discoverySub = null;
    final disc = _discovery;
    _discovery = null;
    _nearbyDevices = const [];
    if (disc != null) {
      await disc.dispose();
    }
  }

  Future<void> _scanQrCode() async {
    final target = await Navigator.of(context).push<ParsedSyncTarget>(
      MaterialPageRoute<ParsedSyncTarget>(
        builder: (_) => const _QrScannerScreen(),
      ),
    );
    if (!mounted || target == null) return;
    _endpointCtrl.text = '${target.host}:${target.port}';
    _codeCtrl.text = DeviceSyncUri.formatCode(target.code);
    await _pullAndImport(
      host: target.host,
      port: target.port,
      code: target.code,
      label: target.deviceName ?? target.host,
    );
  }

  Future<void> _promptCodeForDiscovered(DiscoveredSyncDevice device) async {
    final codeCtrl = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = ctx.scenix;
        return AlertDialog(
          backgroundColor: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ScenixRadius.xl),
            side: BorderSide(color: c.glassBorder),
          ),
          title: Text('Connect to ${device.deviceName}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${device.endpoint}${device.codeHint.isNotEmpty ? ' • Code ${device.codeHint}' : ''}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: codeCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 9,
                decoration: const InputDecoration(
                  labelText: 'Enter 6-Digit Sync Code',
                  hintText: '482915',
                ),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(codeCtrl.text),
              child: const Text('Sync Now'),
            ),
          ],
        );
      },
    );
    codeCtrl.dispose();
    if (!mounted || entered == null || entered.trim().isEmpty) return;

    _endpointCtrl.text = device.endpoint;
    _codeCtrl.text = entered.trim();
    await _pullAndImport(
      host: device.host,
      port: device.port,
      code: entered,
      label: device.deviceName,
    );
  }

  Future<void> _connectManual() async {
    final parsed = DeviceSyncUri.parseEndpoint(_endpointCtrl.text);
    final cleanCode = DeviceSyncUri.normalizeCode(_codeCtrl.text);
    if (parsed == null) {
      setState(() {
        _receiveStatus =
            'Enter valid Device IP:Port (e.g. 192.168.1.12:51234).';
        _receiveError = true;
      });
      return;
    }
    if (cleanCode.length != 6) {
      setState(() {
        _receiveStatus = 'Enter the 6-digit sync code shown on the sender.';
        _receiveError = true;
      });
      return;
    }
    await _pullAndImport(
      host: parsed.host,
      port: parsed.port,
      code: cleanCode,
      label: parsed.host,
    );
  }

  Future<void> _pullAndImport({
    required String host,
    required int port,
    required String code,
    required String label,
  }) async {
    if (_syncing) return;
    final storage = context.read<StorageService>();
    final settingsProv = context.read<SettingsProvider>();
    final catalogProv = context.read<CatalogProvider>();
    final libraryProv = context.read<LibraryProvider>();
    final serverProv = context.read<ServerProvider>();
    final liveTvProv = context.read<LiveTvProvider>();
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      _syncing = true;
      _receiveError = false;
      _receiveStatus = 'Connecting to $label…';
    });

    try {
      final rawJson = await DeviceSyncService.fetchSyncPayload(
        host: host,
        port: port,
        code: code,
      );
      final summary = await BackupService.importBackupJson(
        storage,
        rawJson,
        mode: _importMode,
      );
      await Future.wait([
        settingsProv.init(),
        catalogProv.init(),
        libraryProv.init(),
        serverProv.init(),
        liveTvProv.init(),
      ]);
      if (!mounted) return;
      final msg =
          'Synced from $label: ${summary.watchlistCount} watchlist, ${summary.historyCount} history & ${summary.customUrlsCount} custom servers.';
      setState(() {
        _syncing = false;
        _receiveError = false;
        _receiveStatus = msg;
      });
      messenger.showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _receiveError = true;
        _receiveStatus = e.toString();
      });
    }
  }

  String _formatCountdown(int sec) {
    final s = sec < 0 ? 0 : sec;
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final rem = (s % 60).toString().padLeft(2, '0');
    return '$m:$rem';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final wide = MediaQuery.sizeOf(context).width >= ScenixLayout.wideBreakpoint;

    return Scaffold(
      body: GlassBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 920),
              child: ListView(
                padding: EdgeInsets.all(
                  wide ? ScenixSpacing.xl : ScenixSpacing.lg,
                ),
                children: [
                  Row(
                    children: [
                      GlassCircleButton(
                        icon: ScenixIcons.back,
                        tooltip: 'Back',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr.deviceSyncTitle,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Mode Selector Pills
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      GlassPillButton(
                        icon: ScenixIcons.shareDevice,
                        label: tr.shareThisDevice,
                        selected: _tab == DeviceSyncTab.share,
                        accentColor: c.primary,
                        onTap: () => _switchTab(DeviceSyncTab.share),
                      ),
                      GlassPillButton(
                        icon: DeviceSyncService.isQrCameraSupported
                            ? ScenixIcons.scanQr
                            : ScenixIcons.deviceSync,
                        label: tr.receiveSync,
                        selected: _tab == DeviceSyncTab.receive,
                        accentColor: c.accentCyan,
                        onTap: () => _switchTab(DeviceSyncTab.receive),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  if (_tab == DeviceSyncTab.share)
                    _buildShareTab(context)
                  else
                    _buildReceiveTab(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildShareTab(BuildContext context) {
    final c = context.scenix;
    final session = _hostSession;

    if (_hostError != null) {
      return GlassContainer(
        padding: const EdgeInsets.all(ScenixSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(ScenixIcons.error, color: c.warning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _hostError!,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GlassPillButton(
              icon: ScenixIcons.refresh,
              label: 'Retry',
              onTap: _startShareSession,
            ),
          ],
        ),
      );
    }

    if (_startingHost || session == null) {
      return const GlassContainer(
        padding: EdgeInsets.all(24),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            SizedBox(width: 14),
            Text('Starting local Wi-Fi sync server…'),
          ],
        ),
      );
    }

    if (session.isStopped) {
      return GlassContainer(
        padding: const EdgeInsets.all(ScenixSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sync session expired for security.',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _startShareSession,
              icon: const Icon(ScenixIcons.refresh),
              label: const Text('Start New Session'),
            ),
          ],
        ),
      );
    }

    final formattedCode = DeviceSyncUri.formatCode(session.code);
    final endpoint = '${session.activeHost}:${session.port}';

    return GlassContainer(
      padding: const EdgeInsets.all(ScenixSpacing.lg),
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(ScenixIcons.qrCode, color: c.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Scan QR or Enter Code on Other Device',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              DubSubBadge(
                label: 'EXPIRES ${_formatCountdown(session.remainingSeconds)}',
                isCyan: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Both devices must be on the same Wi-Fi. Shares Watchlist, Watch History, Custom BDIX Servers, Live TV & Settings directly over your LAN.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 18),

          if (session.lastSyncedAt != null) ...[
            GlassContainer(
              borderRadius: ScenixRadius.md,
              borderColor: c.accentCyan,
              fillColor: c.accentCyanSoft,
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Icon(ScenixIcons.checkCircle, color: c.accentCyan),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Synced successfully to another device!',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          Center(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: QrImageView(
                    data: session.syncUri,
                    version: QrVersions.auto,
                    size: 210,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Color(0xFF0A0B10),
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Color(0xFF0A0B10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  formattedCode,
                  style: ScenixTheme.tabular(
                    Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                        ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${session.deviceName} • $endpoint',
                  style: ScenixTheme.tabular(
                    Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: c.accentCyan),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    GlassPillButton(
                      icon: ScenixIcons.copy,
                      label: 'Copy Code',
                      onTap: () async {
                        await Clipboard.setData(
                          ClipboardData(text: session.code),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Copied 6-digit sync code.'),
                          ),
                        );
                      },
                    ),
                    GlassPillButton(
                      icon: ScenixIcons.copy,
                      label: 'Copy IP:Port',
                      onTap: () async {
                        await Clipboard.setData(ClipboardData(text: endpoint));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Copied $endpoint')),
                        );
                      },
                    ),
                    GlassPillButton(
                      icon: ScenixIcons.refresh,
                      label: 'New Code',
                      accentColor: c.primary,
                      onTap: session.regenerateCode,
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (session.availableHosts.length > 1) ...[
            const SizedBox(height: 18),
            Text(
              'Network Adapter IP',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: session.availableHosts.map((ip) {
                return GlassPillButton(
                  icon: ScenixIcons.wifiLive,
                  label: ip,
                  selected: ip == session.activeHost,
                  accentColor: c.accentCyan,
                  onTap: () => session.setActiveHost(ip),
                );
              }).toList(),
            ),
          ],

          const SizedBox(height: 14),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _includeApiKeys,
            onChanged: (v) => setState(() => _includeApiKeys = v),
            title: const Text('Include API keys (TMDB / OMDb / Watchmode)'),
            subtitle: const Text(
              'Leave OFF unless syncing to your own personal device.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReceiveTab(BuildContext context) {
    final c = context.scenix;
    final tr = ScenixStrings.of(context);
    final hasCamera = DeviceSyncService.isQrCameraSupported;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassContainer(
          padding: const EdgeInsets.all(ScenixSpacing.lg),
          elevated: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sync Mode',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  GlassPillButton(
                    icon: ScenixIcons.checkCircle,
                    label: 'Smart Merge (Recommended)',
                    selected: _importMode == BackupImportMode.merge,
                    accentColor: c.accentCyan,
                    onTap: () =>
                        setState(() => _importMode = BackupImportMode.merge),
                  ),
                  GlassPillButton(
                    icon: ScenixIcons.refresh,
                    label: 'Replace Local Data',
                    selected: _importMode == BackupImportMode.replace,
                    accentColor: c.primary,
                    onTap: () =>
                        setState(() => _importMode = BackupImportMode.replace),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _importMode == BackupImportMode.merge
                    ? 'Combines Watchlist, keeps the furthest Watch History timestamp, and merges Custom Servers from both devices.'
                    : 'Overwrites local Watchlist, History and Custom Servers with the incoming device snapshot.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),

              if (hasCamera)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _syncing ? null : _scanQrCode,
                    icon: const Icon(ScenixIcons.scanQr),
                    label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(tr.scanQrCode),
                    ),
                  ),
                )
              else
                GlassContainer(
                  borderRadius: ScenixRadius.md,
                  borderColor: c.accentCyan.withValues(alpha: 0.45),
                  fillColor: c.accentCyanSoft,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(ScenixIcons.info, color: c.accentCyan, size: 18),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'On Windows, connect by tapping a nearby device below or entering its IP:Port & 6-Digit Code. Mobile devices can scan your Windows QR code from the Share tab.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),

              if (_receiveStatus != null) ...[
                const SizedBox(height: 14),
                GlassContainer(
                  borderRadius: ScenixRadius.md,
                  borderColor: _receiveError ? c.danger : c.accentCyan,
                  fillColor: _receiveError ? c.primarySoft : c.accentCyanSoft,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(
                        _receiveError
                            ? ScenixIcons.error
                            : ScenixIcons.checkCircle,
                        color: _receiveError ? c.danger : c.accentCyan,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _receiveStatus!,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Nearby auto-discovered devices
        GlassContainer(
          padding: const EdgeInsets.all(ScenixSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(ScenixIcons.wifiLive, color: c.accentCyan, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Nearby Devices on Same Wi-Fi',
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (_syncing)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (_nearbyDevices.isEmpty)
                Text(
                  'Searching Wi-Fi… Open Share This Device on your other phone or PC.',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                for (final dev in _nearbyDevices)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassContainer(
                      borderRadius: ScenixRadius.md,
                      blur: 0,
                      onTap: _syncing
                          ? null
                          : () => _promptCodeForDiscovered(dev),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(ScenixIcons.deviceSync, color: c.primary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  dev.deviceName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${dev.endpoint}${dev.codeHint.isNotEmpty ? ' • Code ${dev.codeHint}' : ''}',
                                  style: ScenixTheme.tabular(
                                    Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          DubSubBadge(label: 'TAP TO SYNC', isCyan: true),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Manual IP:Port + 6-Digit Code fallback
        GlassContainer(
          padding: const EdgeInsets.all(ScenixSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(ScenixIcons.syncKey, color: c.primary, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'Manual Connect (IP:Port & 6-Digit Code)',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _endpointCtrl,
                decoration: const InputDecoration(
                  labelText: 'Sender IP & Port',
                  hintText: '192.168.1.12:51234',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '6-Digit Sync Code',
                  hintText: '482915',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _syncing ? null : _connectManual,
                icon: const Icon(ScenixIcons.deviceSync),
                label: Text(_syncing ? 'Syncing…' : 'Sync Now'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _QrScannerScreen extends StatefulWidget {
  const _QrScannerScreen();

  @override
  State<_QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<_QrScannerScreen> {
  final MobileScannerController _scannerCtrl = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  bool _torchOn = false;
  String? _scanBanner;

  @override
  void dispose() {
    _scannerCtrl.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      final parsed = DeviceSyncUri.parseSyncQr(raw);
      if (parsed != null) {
        _handled = true;
        Navigator.of(context).pop(parsed);
        return;
      }
      if (mounted) {
        setState(() {
          _scanBanner = 'Not a SCENIX-H Sync QR code.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.scenix;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _scannerCtrl,
            onDetect: _onDetect,
            errorBuilder: (ctx, err) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: GlassContainer(
                  borderRadius: ScenixRadius.xl,
                  blur: 16,
                  elevated: true,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(ScenixIcons.error, color: c.danger, size: 36),
                      const SizedBox(height: 12),
                      Text(
                        'Camera Permission Needed',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Allow Camera access for SCENIX-H in Android Settings or use the 6-Digit Code instead. (${err.errorCode.name})',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Use 6-Digit Code'),
                          ),
                          GlassPillButton(
                            icon: ScenixIcons.refresh,
                            label: 'Retry',
                            onTap: () => unawaited(_scannerCtrl.start()),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Centered Viewfinder Reticle
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: c.primary.withValues(alpha: 0.9),
                    width: 3,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: c.primary.withValues(alpha: 0.28),
                      blurRadius: 24,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Top HUD controls
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    GlassCircleButton(
                      icon: ScenixIcons.back,
                      tooltip: 'Back',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GlassContainer(
                        borderRadius: ScenixRadius.pill,
                        blur: 14,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: const Text(
                          'Point at SCENIX-H Sync QR',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    GlassCircleButton(
                      icon: ScenixIcons.bolt,
                      tooltip: 'Toggle Flash',
                      iconColor: _torchOn ? c.warning : null,
                      onTap: () async {
                        try {
                          await _scannerCtrl.toggleTorch();
                          if (mounted) {
                            setState(() => _torchOn = !_torchOn);
                          }
                        } catch (_) {}
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),

          if (_scanBanner != null)
            Positioned(
              bottom: 36,
              left: 24,
              right: 24,
              child: Center(
                child: GlassContainer(
                  borderRadius: ScenixRadius.pill,
                  blur: 14,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Text(
                    _scanBanner!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
