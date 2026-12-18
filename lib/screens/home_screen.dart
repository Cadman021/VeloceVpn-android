import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/update_controller.dart';
import '../controllers/vpn_controller.dart';
import '../services/custom_server.dart';
import '../services/models.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/country_flag.dart';
import '../widgets/directional_chevron.dart';
import '../widgets/ms_icon.dart';
import '../widgets/update_banner.dart';
import '../widgets/veloce_widgets.dart';
import 'locations_screen.dart';
import 'my_servers_screen.dart';
import 'settings_screen.dart';
import 'split_tunneling_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  Timer? _clockTimer;
  late final AnimationController _pulse;
  int _elapsedSeconds = 0;
  bool _timerOn = false;
  ConnStatus _status = ConnStatus.disconnected;
  bool _wasBusy = false;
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
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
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

  /// A single periodic 1-second timer drives both the session clock and the
  /// busy pulse. It only runs while connecting or connected, so an idle home
  /// screen schedules no frames.
  void _ensureTimer(bool needed) {
    if (needed && !_timerOn) {
      _timerOn = true;
      _clockTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _onClockTick(),
      );
    } else if (!needed && _timerOn) {
      _timerOn = false;
      _clockTimer?.cancel();
      _clockTimer = null;
    }
  }

  void _onClockTick() {
    if (!mounted) return;
    final vpn = context.read<VpnController>();
    final status = vpn.status;
    final busy =
        status == ConnStatus.connecting ||
        status == ConnStatus.reconnecting ||
        status == ConnStatus.switching;
    final elapsed = status == ConnStatus.connected && vpn.connectedAt != null
        ? DateTime.now().difference(vpn.connectedAt!).inSeconds.clamp(0, 359999)
        : 0;
    if (status == _status && elapsed == _elapsedSeconds && busy == _wasBusy) {
      return;
    }
    setState(() {
      _status = status;
      _wasBusy = busy;
      _elapsedSeconds = elapsed;
    });
  }

  void _syncPulse(bool busy) {
    if (busy) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else if (_pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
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
    if (_isResumed && mounted) {
      context.read<VpnController>().syncStatus();
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clockTimer?.cancel();
    _timerOn = false;
    _pulse.dispose();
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

  String _fmtClock(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}';
  }

  String _protocolLabel(VpnController vpn) {
    final meta = vpn.hasActiveConnection
        ? vpn.connectedMeta ?? vpn.selectedMeta
        : vpn.selectedMeta;
    final custom = vpn.customServerById(meta?.id);
    if (custom != null) return custom.protocol.label;
    return 'Xray';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeController>().colors;
    final t = context.watch<I18n>();
    final vpn = context.watch<VpnController>();
    final update = context.watch<UpdateController>();
    final split = context.watch<SplitTunnelingController>();

    final isConn = vpn.status == ConnStatus.connected;
    final isConnecting = vpn.status == ConnStatus.connecting;
    final isReconnecting = vpn.status == ConnStatus.reconnecting;
    final isSwitching = vpn.status == ConnStatus.switching;
    final isBusy = isConnecting || isReconnecting || isSwitching;
    final needsTimer = isBusy || isConn;
    if (_timerOn != needsTimer) _ensureTimer(needsTimer);
    if (_status != vpn.status || _wasBusy != isBusy) {
      _status = vpn.status;
      _wasBusy = isBusy;
      if (vpn.connectedAt != null && isConn) {
        _elapsedSeconds = DateTime.now()
            .difference(vpn.connectedAt!)
            .inSeconds
            .clamp(0, 359999);
      } else if (!isConn) {
        _elapsedSeconds = 0;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncPulse(_wasBusy);
      });
    }
    final displayedMeta = vpn.hasActiveConnection
        ? vpn.connectedMeta ?? vpn.selectedMeta
        : vpn.selectedMeta;
    final displayedCustom = vpn.customServerById(displayedMeta?.id);
    final displayedPing = () {
      final id = displayedMeta?.id;
      if (id == null) return null;
      for (final g in vpn.cachedLocations) {
        for (final l in g.locations) {
          if (l.id == id) return l.ping;
        }
      }
      return null;
    }();
    final selectionDiffers =
        vpn.hasActiveConnection &&
        vpn.connectedMeta != null &&
        vpn.selectedMeta != null &&
        vpn.connectedMeta!.id != vpn.selectedMeta!.id;
    final tint = colors.tertiary;

    final statusLabel = isConn
        ? t.t('connected')
        : isSwitching
        ? t.t('switching')
        : isReconnecting
        ? t.t('reconnecting')
        : isConnecting
        ? t.t('connecting')
        : t.t('disconnected');
    final statusColor = isConn
        ? tint
        : isBusy
        ? colors.warning
        : colors.textSecondary;
    final hero = isConn
        ? t.t('heroEncrypted')
        : isBusy
        ? t.t('heroConnecting')
        : t.t('heroExposed');
    var protoLine = '${_protocolLabel(vpn)} · ${t.t('statusReady')}';
    if (isConn) {
      protoLine = '${_protocolLabel(vpn)} · ${_fmtClock(_elapsedSeconds)}';
    } else if (isBusy) {
      protoLine = '${_protocolLabel(vpn)} · $statusLabel';
    }
    final locationTitle = displayedCustom != null
        ? displayedCustom.name
        : displayedMeta != null
        ? '${displayedMeta.country} · ${displayedMeta.city}'
        : t.t('selectLocation');
    final locationSubtitle = isConn
        ? t.t('clickToSwitch')
        : t.t('clickToChoose');

    final notices = <Widget>[
      if (update.available != null) ...[
        UpdateBanner(
          release: update.available!,
          onDismiss: () => update.dismiss(),
        ),
        const SizedBox(height: 12),
      ],
      if (vpn.adblockFallbackUsed && isConn) ...[
        VNoticeStrip(
          icon: Ms.shield,
          color: colors.warning,
          message: t.t('adblockUnavailable'),
          onDismiss: vpn.dismissAdblockFallback,
          dismissTooltip: t.t('dismiss'),
        ),
        const SizedBox(height: 12),
      ],
      if (vpn.needsReconnect) ...[
        VNoticeStrip(
          icon: Ms.info,
          color: colors.warning,
          message: t.t('reconnectToApply'),
          action: _miniAction(t.t('reconnect'), colors.primary, _reconnect),
        ),
        const SizedBox(height: 12),
      ],
      if (vpn.lastErrorKind == VpnErrorKind.reconnectFailed) ...[
        _buildRecoveryBanner(colors, t, vpn),
        const SizedBox(height: 12),
      ],
    ];

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxHeight < 700;
            // Notices (update, reconnect, recovery) are rare and may make the
            // screen taller; allow the whole page to scroll then instead of
            // forcing the pinned layout into a short viewport.
            if (notices.isNotEmpty && compact) {
              return SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: _buildTopBar(colors, t, active: isConn),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...notices,
                          const SizedBox(height: 12),
                          _buildStatusHeader(
                            colors,
                            t,
                            statusLabel: statusLabel,
                            statusColor: statusColor,
                            hero: hero,
                            protoLine: protoLine,
                            compact: true,
                          ),
                          const SizedBox(height: 16),
                          _buildConnectSwitch(
                            colors,
                            t,
                            isConn: isConn,
                            isBusy: isBusy,
                            statusLabel: statusLabel,
                          ),
                          const SizedBox(height: 14),
                          _buildTelemetry(
                            colors,
                            t,
                            isConn: isConn,
                            compact: true,
                          ),
                          const SizedBox(height: 8),
                          _buildQuickActions(
                            colors,
                            t,
                            vpn,
                            split,
                            compact: true,
                          ),
                          const SizedBox(height: 12),
                          _buildLocationSelector(
                            colors,
                            t,
                            title: locationTitle,
                            subtitle: locationSubtitle,
                            displayedMeta: displayedMeta,
                            displayedCustom: displayedCustom,
                            pingMs: displayedPing,
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: _buildTopBar(colors, t, active: isConn),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (notices.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Column(children: notices),
                          ),
                        // Status header + connect switch stay pinned so the
                        // primary action never needs scrolling.
                        Padding(
                          padding: EdgeInsets.only(top: compact ? 12 : 20),
                          child: _buildStatusHeader(
                            colors,
                            t,
                            statusLabel: statusLabel,
                            statusColor: statusColor,
                            hero: hero,
                            protoLine: protoLine,
                            compact: compact,
                          ),
                        ),
                        SizedBox(height: compact ? 16 : 24),
                        _buildConnectSwitch(
                          colors,
                          t,
                          isConn: isConn,
                          isBusy: isBusy,
                          statusLabel: statusLabel,
                        ),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, inner) {
                              final topGap = compact ? 14.0 : 20.0;
                              final bottomGap = compact ? 8.0 : 12.0;
                              return LayoutBuilder(
                                builder: (context, viewport) {
                                  // Natural heights (compact and regular) of
                                  // the telemetry row + quick-action row.
                                  final cardsHeight = compact ? 146.0 : 180.0;
                                  final free =
                                      inner.maxHeight -
                                      topGap -
                                      bottomGap -
                                      cardsHeight;
                                  // Split spare space into gaps: a bit above
                                  // the telemetry row and a little more
                                  // between the two rows, matching the design
                                  // rhythm. Never stretches the cards.
                                  final topExtra = free > 0 ? free * 0.30 : 0.0;
                                  final midExtra = free > 0 ? free * 0.22 : 0.0;
                                  final bottomExtra = free > 0
                                      ? free * 0.20
                                      : 0.0;
                                  final block = Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _buildTelemetry(
                                        colors,
                                        t,
                                        isConn: isConn,
                                        compact: compact,
                                      ),
                                      SizedBox(
                                        height: (compact ? 8 : 12) + midExtra,
                                      ),
                                      _buildQuickActions(
                                        colors,
                                        t,
                                        vpn,
                                        split,
                                        compact: compact,
                                      ),
                                    ],
                                  );
                                  if (free > 0) {
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        top: topGap + topExtra,
                                        bottom: bottomGap + bottomExtra,
                                      ),
                                      child: block,
                                    );
                                  }
                                  return SingleChildScrollView(
                                    padding: EdgeInsets.only(
                                      top: topGap,
                                      bottom: bottomGap,
                                    ),
                                    child: block,
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        if (selectionDiffers)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              '${t.t('nextConnection')}: '
                              '${vpn.selectedCustomServer?.name ?? _locationName(vpn.selectedMeta!.country, vpn.selectedMeta!.city)}',
                              style: AppText.bodySm(colors.textSecondary),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _buildLocationSelector(
                            colors,
                            t,
                            title: locationTitle,
                            subtitle: locationSubtitle,
                            displayedMeta: displayedMeta,
                            displayedCustom: displayedCustom,
                            pingMs: displayedPing,
                            compact: compact,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _miniAction(String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(label, style: AppText.labelSm(color)),
      ),
    );
  }

  Widget _buildTopBar(AppColors c, I18n t, {bool active = false}) {
    return Row(
      children: [
        CustomPaint(
          size: const Size(24, 24),
          painter: _ShieldMarkPainter(isDark: c.isDark, active: active),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            t.t('appTitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.headlineMd(c.text),
          ),
        ),
        VIconButton(
          icon: Ms.dns,
          tooltip: t.t('myServers'),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const MyServersScreen())),
        ),
        const SizedBox(width: 8),
        VIconButton(
          icon: Ms.tune,
          tooltip: t.t('settings'),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
      ],
    );
  }

  Widget _buildStatusHeader(
    AppColors c,
    I18n t, {
    required String statusLabel,
    required Color statusColor,
    required String hero,
    required String protoLine,
    bool compact = false,
  }) {
    final active = statusColor == c.tertiary;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(AppRadii.full),
            border: Border.all(color: active ? c.tertiary : c.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(statusLabel, style: AppText.labelSm(statusColor)),
            ],
          ),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          hero,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: compact
              ? AppText.displayMd(
                  c.text,
                  mobile: true,
                ).copyWith(fontSize: 24, height: 30 / 24)
              : AppText.displayMd(c.text, mobile: true),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          protoLine,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppText.monoMd(c.textSecondary),
        ),
      ],
    );
  }

  Widget _buildConnectSwitch(
    AppColors c,
    I18n t, {
    required bool isConn,
    required bool isBusy,
    required String statusLabel,
  }) {
    final border = isConn ? c.tertiary : c.border;
    final circleBg = isConn
        ? c.tertiaryContainer
        : isBusy
        ? c.warning
        : c.primaryContainer;
    final circleFg = isConn
        ? (c.isDark ? c.onTertiaryContainer : c.onTertiary)
        : isBusy
        ? c.onPrimaryContainer
        : c.onAccent;
    final label = isConn
        ? t.t('disconnect')
        : isBusy
        ? t.t('cancel')
        : t.t('connectToVpn');
    final trailing = isConn
        ? Text(t.t('activeShort'), style: AppText.labelSm(c.tertiary))
        : isBusy
        ? Text(statusLabel, style: AppText.labelSm(c.warning))
        : DirectionalArrow(color: c.textSecondary, size: 18);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Semantics(
          button: true,
          label: isConn
              ? t.t('disconnect')
              : isBusy
              ? t.t('cancel')
              : t.t('connect'),
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final pulse = isBusy ? 0.35 + 0.65 * _pulse.value : 1.0;
              return Material(
                color: c.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.full),
                  side: BorderSide(color: border),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _togglePower,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: circleBg,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: isBusy
                                ? Opacity(
                                    opacity: pulse,
                                    child: MsIcon(
                                      Ms.powerSettingsNew,
                                      size: 22,
                                      color: circleFg,
                                    ),
                                  )
                                : MsIcon(
                                    Ms.powerSettingsNew,
                                    size: 22,
                                    color: circleFg,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.titleMd(c.text),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: trailing,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTelemetry(
    AppColors c,
    I18n t, {
    required bool isConn,
    bool compact = false,
  }) {
    Widget cell({
      required IconData icon,
      required String label,
      required String value,
      Color? iconColor,
      Color? valueColor,
    }) {
      return Expanded(
        child: VCard(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              VIconTile(
                icon: icon,
                foreground: iconColor ?? c.textSecondary,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label, style: AppText.labelSm(c.textSecondary)),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.monoMd(
                        valueColor ?? (isConn ? c.text : c.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cell(
            icon: Ms.arrowDownward,
            label: t.t('download'),
            value: _formatSpeed(_downBps),
            iconColor: isConn ? c.tertiary : c.textSecondary,
          ),
          const SizedBox(width: 12),
          cell(
            icon: Ms.arrowUpward,
            label: t.t('upload'),
            value: _formatSpeed(_upBps),
            iconColor: isConn ? c.secondary : c.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions(
    AppColors c,
    I18n t,
    VpnController vpn,
    SplitTunnelingController split, {
    bool compact = false,
  }) {
    final pad = EdgeInsets.all(compact ? 12 : 16);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: VCard(
              padding: pad,
              onTap: () => vpn.setAdblock(!vpn.adblockOn),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      MsIcon(Ms.shield, size: 18, color: c.secondary),
                      const Spacer(),
                      VToggle(
                        value: vpn.adblockOn,
                        semanticLabel: t.t('adblock'),
                        onChanged: (v) => vpn.setAdblock(v),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  Text(
                    t.t('adblock'),
                    style: AppText.titleMd(c.text)
                        .copyWith(fontSize: compact ? 14 : 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    vpn.adblockOn ? t.t('dnsFilterOn') : t.t('dnsFilterOff'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm(c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: VCard(
              padding: pad,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SplitTunnelingScreen()),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      MsIcon(Ms.altRoute, size: 18, color: c.primary),
                      const Spacer(),
                      Text(
                        split.isEnabled ? split.mode : t.t('off'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.monoSm(c.textSecondary),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  Text(
                    t.t('splitTunnel'),
                    style: AppText.titleMd(c.text)
                        .copyWith(fontSize: compact ? 14 : 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    t.t('appRouting'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodySm(c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocationSelector(
    AppColors c,
    I18n t, {
    required String title,
    required String subtitle,
    required SelectedLocationMeta? displayedMeta,
    required CustomServer? displayedCustom,
    int? pingMs,
    bool compact = false,
  }) {
    return VCard(
      padding: EdgeInsets.all(compact ? 12 : 16),
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const LocationsScreen())),
      child: Row(
        children: [
          if (displayedCustom != null)
            VIconTile(icon: Ms.dns, foreground: c.primary)
          else if (displayedMeta != null)
            CountryFlag(
              countryCode: displayedMeta.countryCode,
              width: 36,
              height: 24,
            )
          else
            CountryFlag(countryCode: '', width: 36, height: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd(c.text)
                            .copyWith(fontSize: compact ? 14 : 16),
                      ),
                    ),
                    if (pingMs != null && displayedCustom == null) ...[
                      const SizedBox(width: 8),
                      Text(
                        '$pingMs ms',
                        style: AppText.monoSm(
                          pingMs < 700
                              ? c.tertiary
                              : pingMs < 1000
                              ? c.secondary
                              : c.error,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodySm(c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          DirectionalChevron(color: c.textSecondary, size: 18),
        ],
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
          color: colors.card,
          borderRadius: BorderRadius.circular(AppRadii.lg),
          border: Border.all(color: colors.warning),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t.t('errReconnectFailed'),
              style: AppText.bodySm(colors.textSecondary),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                VPrimaryButton(
                  label: t.t('retry'),
                  expand: false,
                  icon: Ms.refresh,
                  onPressed: _togglePower,
                ),
                const SizedBox(width: 8),
                VOutlineButton(
                  label: t.t('dismiss'),
                  expand: false,
                  onPressed: vpn.clearError,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Shield-with-chevron brand mark from the home screen header: coral by default
/// and emerald when the tunnel is active.
class _ShieldMarkPainter extends CustomPainter {
  final bool isDark;
  final bool active;

  const _ShieldMarkPainter({required this.isDark, required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24.0;
    final color = active
        ? (isDark ? const Color(0xFF64DCA0) : const Color(0xFF006A43))
        : (isDark ? const Color(0xFFFF516A) : const Color(0xFFB90538));
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * scale
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final shield = Path()
      ..moveTo(12 * scale, 2 * scale)
      ..lineTo(4 * scale, 5.5 * scale)
      ..lineTo(4 * scale, 11.5 * scale)
      ..cubicTo(
        4 * scale,
        16.8 * scale,
        7.4 * scale,
        21.6 * scale,
        12 * scale,
        23 * scale,
      )
      ..cubicTo(
        16.6 * scale,
        21.6 * scale,
        20 * scale,
        16.8 * scale,
        20 * scale,
        11.5 * scale,
      )
      ..lineTo(20 * scale, 5.5 * scale)
      ..close();
    canvas.drawPath(shield, stroke);
    final chevron = Path()
      ..moveTo(9 * scale, 10 * scale)
      ..lineTo(12 * scale, 15.5 * scale)
      ..lineTo(15 * scale, 10 * scale);
    canvas.drawPath(chevron, stroke);
  }

  @override
  bool shouldRepaint(_ShieldMarkPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.active != active;
}
