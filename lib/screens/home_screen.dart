import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/update_controller.dart';
import '../controllers/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/country_flag.dart';
import '../widgets/directional_chevron.dart';
import '../widgets/update_banner.dart';
import 'locations_screen.dart';
import 'my_servers_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  StreamSubscription<void>? _speedSub;
  int _downBps = 0;
  int _upBps = 0;

  /// Xray reported at least one tunnel sample for the current session. Until
  /// then the numbers mean "no counter yet", not "no traffic".
  bool _speedAvailable = false;
  bool _isResumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSpeedPolling();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final vpn = context.read<VpnController>();
      await vpn.syncStatus();
      if (!mounted) return;
      unawaited(context.read<UpdateController>().check());
      if (vpn.consumeLaunchAutoConnect()) {
        await vpn.connect(context.read<SplitTunnelingController>());
        _showConnectResult();
      }
    });
  }

  void _startSpeedPolling() {
    _speedSub = Stream.periodic(const Duration(seconds: 1)).listen((_) async {
      if (!mounted || !_isResumed) return;
      final vpn = context.read<VpnController>();
      if (vpn.status == ConnStatus.connected) {
        try {
          final sp = await vpn.getSpeed();
          if (!mounted) return;
          setState(() {
            _downBps = sp['downBps'] ?? 0;
            _upBps = sp['upBps'] ?? 0;
            _speedAvailable = (sp['source'] ?? 0) == 1;
          });
        } catch (_) {
          // Ignore speed errors while connected.
        }
      } else if (_downBps != 0 || _upBps != 0 || _speedAvailable) {
        setState(() {
          _downBps = 0;
          _upBps = 0;
          _speedAvailable = false;
        });
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isResumed = state == AppLifecycleState.resumed;
    if (_isResumed) {
      context.read<VpnController>().syncStatus();
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _speedSub?.cancel();
    super.dispose();
  }

  String _formatSpeed(int bps) {
    if (!_speedAvailable) return context.read<I18n>().t('speedUnavailable');
    if (bps < 1024) return '$bps B/s';
    if (bps < 1024 * 1024) return '${(bps / 1024).toStringAsFixed(1)} KB/s';
    return '${(bps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  Future<void> _togglePower() async {
    unawaited(HapticFeedback.mediumImpact().catchError((_) {}));

    final vpn = context.read<VpnController>();
    if (vpn.hasActiveConnection) {
      await vpn.disconnect(waitForNative: true);
      unawaited(HapticFeedback.lightImpact().catchError((_) {}));
      _showConnectResult();
      return;
    }

    if (vpn.selectedMeta == null) {
      final res = await Navigator.of(
        context,
      ).push<bool>(MaterialPageRoute(builder: (_) => const LocationsScreen()));
      if (res == true && mounted) {
        final splitController = context.read<SplitTunnelingController>();
        await context.read<VpnController>().connect(splitController);
        _showConnectResult();
      }
    } else {
      final splitController = context.read<SplitTunnelingController>();
      await context.read<VpnController>().connect(splitController);
      _showConnectResult();
    }
  }

  Future<void> _reconnect() async {
    final vpn = context.read<VpnController>();
    final split = context.read<SplitTunnelingController>();
    await vpn.reconnect(split);
    _showConnectResult();
  }

  /// خطای آخرین تلاش اتصال را نشان می‌دهد.
  void _showConnectResult() {
    if (!mounted) return;
    final vpn = context.read<VpnController>();
    final t = context.read<I18n>();

    if (vpn.lastErrorKind != null) {
      final kind = vpn.lastErrorKind!;
      final String message;
      switch (kind) {
        case VpnErrorKind.configFailed:
          message = vpn.lastErrorDetail == 'custom_server_missing'
              ? t.t('customServerMissing')
              : t.t('errConfigFailed');
          break;
        case VpnErrorKind.adblockFailed:
          message = t.t('errAdblockConfig');
          break;
        case VpnErrorKind.permissionDenied:
          message = t.t('errPermissionDenied');
          break;
        case VpnErrorKind.startFailed:
          final reason = (vpn.lastErrorDetail ?? '').trim();
          message = reason.isEmpty
              ? t.t('errStartFailed')
              : '${t.t('errStartFailed')} ($reason)';
          break;
        case VpnErrorKind.stopFailed:
          message = t.t('errStopFailed');
          break;
        case VpnErrorKind.reconnectFailed:
          // This failure remains visible in the recovery card until retry or
          // explicit dismissal, including after periodic native snapshots.
          return;
        case VpnErrorKind.emptyInclusiveSelection:
          message = t.t('errEmptyInclusive');
          break;
        case VpnErrorKind.unknown:
          message = t.t('errUnknown');
          break;
      }
      vpn.clearError();
      _showSnack(message);
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final colors = context.read<ThemeController>().colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: TextStyle(color: colors.text)),
          backgroundColor: colors.bgElevated,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeController>().colors;
    final t = context.watch<I18n>();
    final vpn = context.watch<VpnController>();
    final update = context.watch<UpdateController>();

    final isConn = vpn.status == ConnStatus.connected;
    final isConnecting = vpn.status == ConnStatus.connecting;
    final isReconnecting = vpn.status == ConnStatus.reconnecting;
    final isSwitching = vpn.status == ConnStatus.switching;
    final isBusy = isConnecting || isReconnecting || isSwitching;
    final displayedMeta = vpn.hasActiveConnection
        ? vpn.connectedMeta ?? vpn.selectedMeta
        : vpn.selectedMeta;
    final displayedCustom = vpn.customServerById(displayedMeta?.id);
    final selectionDiffers =
        vpn.hasActiveConnection &&
        vpn.connectedMeta != null &&
        vpn.selectedMeta != null &&
        vpn.connectedMeta!.id != vpn.selectedMeta!.id;

    return Scaffold(
      backgroundColor: colors.bg,
      appBar: AppBar(
        backgroundColor: colors.bg,
        elevation: 0,
        title: Text(
          t.t('appTitle'),
          style: TextStyle(color: colors.text, fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.dns_outlined, color: colors.text),
            tooltip: t.t('myServers'),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const MyServersScreen())),
          ),
          IconButton(
            icon: Icon(Icons.settings_outlined, color: colors.text),
            tooltip: t.t('settings'),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 32)
                      .clamp(0, double.infinity)
                      .toDouble(),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (update.available != null)
                      UpdateBanner(
                        release: update.available!,
                        onDismiss: () => update.dismiss(),
                      ),

                    // ── کارت انتخاب لوکیشن ────────────────────────────────
                    InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const LocationsScreen(),
                        ),
                      ),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: colors.bgElevated,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: colors.border),
                        ),
                        child: Row(
                          children: [
                            if (displayedCustom != null)
                              Icon(
                                Icons.dns_outlined,
                                color: colors.accent,
                                size: 24,
                              )
                            else if (displayedMeta != null)
                              CountryFlag(
                                countryCode: displayedMeta.countryCode,
                                width: 28,
                                height: 20,
                              )
                            else
                              Icon(
                                Icons.public,
                                color: colors.accent,
                                size: 24,
                              ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    displayedCustom != null
                                        ? displayedCustom.name
                                        : displayedMeta != null
                                        ? _locationName(
                                            displayedMeta.country,
                                            displayedMeta.city,
                                          )
                                        : t.t('selectLocation'),
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    displayedCustom != null
                                        ? t.t('customServer')
                                        : displayedMeta != null
                                        ? t.t('clickToChoose')
                                        : t.t('selectLocation'),
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            DirectionalChevron(color: colors.textSecondary),
                          ],
                        ),
                      ),
                    ),

                    if (selectionDiffers) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${t.t('nextConnection')}: '
                        '${vpn.selectedCustomServer?.name ?? _locationName(vpn.selectedMeta!.country, vpn.selectedMeta!.city)}',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],

                    if (vpn.adblockFallbackUsed && isConn) ...[
                      const SizedBox(height: 10),
                      _buildAdblockFallbackBanner(colors, t, vpn),
                    ],

                    if (vpn.needsReconnect) ...[
                      const SizedBox(height: 10),
                      _buildReconnectBanner(colors, t),
                    ],

                    if (vpn.lastErrorKind == VpnErrorKind.reconnectFailed) ...[
                      const SizedBox(height: 10),
                      _buildRecoveryBanner(colors, t, vpn),
                    ],

                    const SizedBox(height: 40),

                    // ── دکمه مرکزی Power ────────────────────────────────
                    Center(
                      child: Semantics(
                        button: true,
                        label: isConn
                            ? t.t('disconnect')
                            : isBusy
                            ? t.t('cancel')
                            : t.t('connect'),
                        child: GestureDetector(
                          onTap: _togglePower,
                          child: Container(
                            width: 170,
                            height: 170,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.bgElevated,
                              border: Border.all(
                                color: isConn
                                    ? colors.success
                                    : (isBusy ? colors.warning : colors.border),
                                width: 4,
                              ),
                              boxShadow: isConn
                                  ? [
                                      BoxShadow(
                                        color: colors.success.withValues(
                                          alpha: 0.3,
                                        ),
                                        blurRadius: 30,
                                        spreadRadius: 5,
                                      ),
                                    ]
                                  : [],
                            ),
                            child: Center(
                              child: isBusy
                                  ? SizedBox(
                                      width: 60,
                                      height: 60,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 4,
                                        color: colors.warning,
                                      ),
                                    )
                                  : Icon(
                                      Icons.power_settings_new_rounded,
                                      size: 70,
                                      color: isConn
                                          ? colors.success
                                          : colors.textMuted,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        isConn
                            ? t.t('connected')
                            : isSwitching
                            ? t.t('switching')
                            : isReconnecting
                            ? t.t('reconnecting')
                            : isConnecting
                            ? t.t('connecting')
                            : t.t('disconnected'),
                        style: TextStyle(
                          color: isReconnecting
                              ? colors.warning
                              : isConn
                              ? colors.success
                              : colors.textSecondary,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                    const SizedBox(height: 40),

                    // ── متریک زنده سرعت دانلود و آپلود ───────────────────
                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 20,
                      ),
                      decoration: BoxDecoration(
                        color: colors.bgElevated,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.border),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.arrow_downward_rounded,
                                color: colors.accent,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.t('download'),
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    _formatSpeed(_downBps),
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Container(width: 1, height: 28, color: colors.border),
                          Row(
                            children: [
                              Icon(
                                Icons.arrow_upward_rounded,
                                color: colors.accent3,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    t.t('upload'),
                                    style: TextStyle(
                                      color: colors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    _formatSpeed(_upBps),
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String _locationName(String country, String city) =>
      [country, city].where((part) => part.isNotEmpty).join(' - ');

  Widget _buildRecoveryBanner(AppColors colors, I18n t, VpnController vpn) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.bgElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.warning),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.t('errReconnectFailed'),
              style: TextStyle(color: colors.text, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: _togglePower,
                  child: Text(t.t('retry')),
                ),
                TextButton(
                  onPressed: vpn.clearError,
                  child: Text(t.t('dismiss')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdblockFallbackBanner(
    AppColors colors,
    I18n t,
    VpnController vpn,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.shield_outlined, color: colors.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t.t('adblockUnavailable'),
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            tooltip: t.t('dismiss'),
            icon: Icon(Icons.close_rounded, color: colors.textMuted, size: 16),
            onPressed: vpn.dismissAdblockFallback,
          ),
        ],
      ),
    );
  }

  Widget _buildReconnectBanner(AppColors colors, I18n t) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.bgElevated2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.warning.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: colors.warning, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t.t('reconnectToApply'),
              style: TextStyle(color: colors.textSecondary, fontSize: 11),
            ),
          ),
          TextButton(onPressed: _reconnect, child: Text(t.t('reconnect'))),
        ],
      ),
    );
  }
}
