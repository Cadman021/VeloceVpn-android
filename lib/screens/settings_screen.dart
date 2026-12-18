import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/update_controller.dart';
import '../controllers/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../services/update_service.dart';
import '../widgets/directional_chevron.dart';
import '../widgets/ms_icon.dart';
import '../widgets/veloce_widgets.dart';
import 'split_tunneling_screen.dart';

const String kGithubProfileUrl = 'https://github.com/Cadman021';
const String kPrivacyPolicyUrl =
    'https://github.com/Cadman021/VeloceVpn-android/blob/main/docs/privacy-policy.md';
const String kTermsOfServiceUrl =
    'https://github.com/Cadman021/VeloceVpn-android/blob/main/docs/terms-of-service.md';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeController>().colors;
    final themeController = context.watch<ThemeController>();
    final t = context.watch<I18n>();
    final vpn = context.watch<VpnController>();
    final update = context.watch<UpdateController>();

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          children: [
            VPageHeader(title: t.t('settings')),
            const SizedBox(height: 24),

            // ── Protection & Connection ──────────────────────────────
            VSectionLabel(t.t('sectionProtection')),
            const SizedBox(height: 8),
            VGroup(
              children: [
                _row(
                  colors,
                  label: t.t('adblock'),
                  subtitle: t.t('adblockDesc'),
                  trailing: VToggle(
                    value: vpn.adblockOn,
                    semanticLabel: t.t('adblock'),
                    onChanged: (v) => _setAdblock(v, vpn),
                  ),
                ),
                if (vpn.needsReconnect)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: _reconnectBanner(colors, t, vpn),
                  ),
                Consumer<SplitTunnelingController>(
                  builder: (context, splitController, child) {
                    final statusText = splitController.isEnabled
                        ? '${splitController.mode.toUpperCase()} '
                            '(${splitController.selectedPackages.length} ${t.t('appsCount')})'
                        : t.t('disabled');
                    return _linkRow(
                      colors,
                      label: t.t('splitTunneling'),
                      subtitle: statusText,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const SplitTunnelingScreen(),
                          ),
                        );
                      },
                    );
                  },
                ),
                _row(
                  colors,
                  label: t.t('autoConnectOnLaunch'),
                  subtitle: t.t('autoConnectOnLaunchDesc'),
                  trailing: VToggle(
                    value: vpn.autoConnectOnLaunch,
                    semanticLabel: t.t('autoConnectOnLaunch'),
                    onChanged: (v) =>
                        context.read<VpnController>().setAutoConnectOnLaunch(v),
                  ),
                ),
                _row(
                  colors,
                  label: t.t('autoConnectOnBoot'),
                  subtitle: t.t('autoConnectOnBootDesc'),
                  trailing: VToggle(
                    value: vpn.autoConnectOnBoot,
                    semanticLabel: t.t('autoConnectOnBoot'),
                    onChanged: (v) =>
                        context.read<VpnController>().setAutoConnectOnBoot(v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ── Appearance & Language ────────────────────────────────
            VSectionLabel(t.t('sectionAppearance')),
            const SizedBox(height: 8),
            VGroup(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(t.t('language'), style: AppText.bodyMd(colors.text)),
                      ),
                      _SelectBox<String>(
                        value: t.lang,
                        items: [
                          for (final l in kLanguages) (l.code, l.label),
                        ],
                        onChanged: (v) => context.read<I18n>().setLang(v),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(t.t('theme'), style: AppText.bodyMd(colors.text)),
                      ),
                      _ThemeSegmented(
                        isDark: themeController.isDark,
                        darkLabel: t.t('dark'),
                        lightLabel: t.t('light'),
                        onChanged: (dark) => themeController.setDark(dark),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),

            // ── Support & Legal ──────────────────────────────────────
            VSectionLabel(t.t('sectionLegal')),
            const SizedBox(height: 8),
            VGroup(
              children: [
                _linkRow(
                  colors,
                  label: t.t('checkForUpdates'),
                  subtitle: update.isChecking
                      ? t.t('checking')
                      : update.available != null
                          ? 'v${update.available!.version} ${t.t('updateAvailableShort')}'
                          : t.t('upToDate'),
                  subtitleColor: update.available != null ||
                          (!update.isChecking && update.error == null)
                      ? colors.tertiary
                      : null,
                  onTap: _checkUpdates,
                ),
                _linkRow(
                  colors,
                  label: t.t('diagnostics'),
                  subtitle: t.t('diagnosticsHint'),
                  onTap: _openDiagnostics,
                ),
                _linkRow(
                  colors,
                  label: t.t('privacyPolicy'),
                  onTap: () => _openLink(kPrivacyPolicyUrl),
                ),
                _linkRow(
                  colors,
                  label: t.t('termsOfService'),
                  onTap: () => _openLink(kTermsOfServiceUrl),
                ),
                _linkRow(
                  colors,
                  label: t.t('licenses'),
                  onTap: _openLicenses,
                ),
                _linkRow(
                  colors,
                  label: t.t('sourceCode'),
                  subtitle: 'AGPL-3.0',
                  onTap: () => _openLink(
                    'https://github.com/Cadman021/VeloceVpn-android',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 28),

            Center(
              child: Column(
                children: [
                  FutureBuilder<PackageInfo>(
                    future: _packageInfo,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData) {
                        return Text('v…', style: AppText.monoSm(colors.textMuted));
                      }
                      final info = snapshot.data!;
                      final build = info.buildNumber.isEmpty ? '' : ' (${info.buildNumber})';
                      return Text(
                        'v${info.version}$build',
                        style: AppText.monoSm(colors.textMuted),
                      );
                    },
                  ),
                  const SizedBox(height: 4),
                  InkWell(
                    onTap: () => _openLink(kGithubProfileUrl),
                    borderRadius: BorderRadius.circular(AppRadii.sm),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            t.t('poweredBy'),
                            style: AppText.bodySm(colors.textMuted).copyWith(
                              decoration: TextDecoration.underline,
                              decorationColor: colors.textMuted,
                            ),
                          ),
                          const SizedBox(width: 4),
                          MsIcon(Ms.openInNew, size: 12, color: colors.textMuted),
                        ],
                      ),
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

  Widget _row(
    AppColors colors, {
    required String label,
    required String subtitle,
    required Widget trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppText.bodyMd(colors.text)),
                const SizedBox(height: 4),
                Text(subtitle, style: AppText.bodySm(colors.textSecondary)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          trailing,
        ],
      ),
    );
  }

  Widget _reconnectBanner(AppColors colors, I18n t, VpnController vpn) {
    return VNoticeStrip(
      icon: Ms.info,
      color: colors.warning,
      message: t.t('reconnectToApply'),
      action: InkWell(
        onTap: () async {
          final ok = await vpn.reconnect(context.read<SplitTunnelingController>());
          if (!ok && mounted) {
            final t2 = context.read<I18n>();
            _showSnack(
              vpn.lastErrorKind == VpnErrorKind.stopFailed
                  ? t2.t('errStopFailed')
                  : t2.t('errStartFailed'),
            );
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Text(t.t('reconnect'), style: AppText.labelSm(colors.primary)),
        ),
      ),
    );
  }

  Widget _linkRow(
    AppColors colors, {
    required String label,
    String? subtitle,
    Color? subtitleColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: AppText.bodyMd(colors.text)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: AppText.bodySm(subtitleColor ?? colors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              DirectionalChevron(color: colors.textSecondary, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setAdblock(bool value, VpnController vpn) async {
    final wasConnected = vpn.status == ConnStatus.connected;
    await vpn.setAdblock(value);
    if (!wasConnected || !mounted) return;

    // Ad-block is part of the downloaded Xray config, so it only applies
    // after a reconnect. Do it immediately instead of silently keeping the
    // old config.
    final split = context.read<SplitTunnelingController>();
    final ok = await vpn.reconnect(split);
    if (!ok && mounted) {
      final t = context.read<I18n>();
      _showSnack(
        vpn.lastErrorKind == VpnErrorKind.stopFailed
            ? t.t('errStopFailed')
            : t.t('errStartFailed'),
      );
    }
  }

  Future<void> _checkUpdates() async {
    final update = context.read<UpdateController>();
    final t = context.read<I18n>();
    await update.check(force: true);
    if (!mounted) return;

    if (update.available != null) {
      _showUpdateDialog(update.available!);
      return;
    }
    if (update.error != null) {
      _showSnack(t.t('updateCheckFailed'));
      return;
    }
    _showSnack(t.t('upToDate'));
  }

  Future<void> _openDiagnostics() async {
    final vpn = context.read<VpnController>();
    final t = context.read<I18n>();
    final colors = context.read<ThemeController>().colors;
    Map<String, dynamic> native = const {};
    try {
      native = await vpn.bridge.diagnostics();
    } catch (e) {
      debugPrint('[Diagnostics] native snapshot unavailable: $e');
    }
    if (!mounted) return;

    String version = '?';
    String build = '';
    try {
      final info = await _packageInfo;
      version = info.version;
      build = info.buildNumber;
    } catch (_) {}

    String bytes(Object? value) {
      final n = value is num ? value.toInt() : 0;
      if (n < 1024) return '$n B';
      if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(1)} KB';
      return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
    }

    final lastError = (native['lastError'] as String?)?.trim() ?? '';
    final lastErrorLabel = lastError.isEmpty ? 'none' : lastError;
    final buildLabel = build.isEmpty ? '' : ' ($build)';
    final report = [
      'Veloce VPN diagnostics',
      'App version: $version$buildLabel',
      'Android SDK: ${native['androidSdk'] ?? '?'}',
      'ABI: ${native['abi'] ?? '?'}',
      'VPN running: ${native['running'] ?? '?'}',
      'Starting: ${native['starting'] ?? '?'}',
      'Reconnecting: ${native['reconnecting'] ?? '?'}',
      'Reconnect attempts: ${native['reconnectAttempts'] ?? '?'}',
      'Health failures: ${native['healthFailures'] ?? '?'}',
      'Tunnel stats available: ${native['statsAvailable'] ?? '?'}',
      'Tunnel down: ${bytes(native['totalDownBytes'])}',
      'Tunnel up: ${bytes(native['totalUpBytes'])}',
      'Last error: $lastErrorLabel',
    ].join('\n');

    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: colors.border),
        ),
        title: Text(t.t('diagnostics'), style: AppText.headlineMd(colors.text).copyWith(fontSize: 18)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 380),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: colors.border),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                report,
                style: AppText.monoSm(colors.textSecondary).copyWith(height: 1.45),
              ),
            ),
          ),
        ),
        actions: [
          VOutlineButton(
            label: t.t('later'),
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          VPrimaryButton(
            label: t.t('copy'),
            icon: Ms.contentCopy,
            expand: false,
            onPressed: () {
              Clipboard.setData(ClipboardData(text: report)).ignore();
              Navigator.of(dialogContext).pop();
              _showSnack(t.t('copied'));
            },
          ),
        ],
      ),
    );
  }

  void _showUpdateDialog(ReleaseInfo release) {
    final t = context.read<I18n>();
    final colors = context.read<ThemeController>().colors;
    final notes = release.notes.trim();

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: colors.border),
        ),
        title: Text(
          '${t.t('updateAvailable')} v${release.version}',
          style: AppText.headlineMd(colors.text).copyWith(fontSize: 18),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 300),
          child: SingleChildScrollView(
            child: SelectableText(
              notes.isEmpty ? t.t('updateAvailable') : notes,
              style: AppText.bodyMd(colors.textSecondary).copyWith(fontSize: 13, height: 1.45),
            ),
          ),
        ),
        actions: [
          VOutlineButton(
            label: t.t('later'),
            expand: false,
            onPressed: () => Navigator.of(dialogContext).pop(),
          ),
          VPrimaryButton(
            label: t.t('updateNow'),
            icon: Ms.download,
            expand: false,
            onPressed: () {
              Navigator.of(dialogContext).pop();
              _openLink(release.htmlUrl);
            },
          ),
        ],
      ),
    );
  }

  void _showSnack(String message) {
    final colors = context.read<ThemeController>().colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message, style: AppText.bodyMd(colors.text)),
        backgroundColor: colors.surfaceContainerHigh,
        behavior: SnackBarBehavior.floating,
      ));
  }

  Future<void> _openLicenses() async {
    String version = '';
    try {
      final info = await _packageInfo;
      version = info.version;
    } catch (_) {
      // Show the license page even if package metadata is unavailable.
    }
    if (!mounted) return;

    showLicensePage(
      context: context,
      applicationName: 'Veloce VPN',
      applicationVersion: version.isEmpty ? null : 'v$version',
      applicationLegalese: 'Copyright © 2026 Cadman — AGPL-3.0',
      applicationIcon: Padding(
        padding: const EdgeInsets.all(8),
        child: Image.asset(
          'assets/images/logo.png',
          width: 48,
          height: 48,
        ),
      ),
    );
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.parse(url);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        final colors = context.read<ThemeController>().colors;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(
              url,
              style: AppText.bodySm(colors.text),
            ),
            backgroundColor: colors.surfaceContainerHigh,
            behavior: SnackBarBehavior.floating,
          ));
      }
    } catch (e) {
      debugPrint('[Settings] open link failed: $e');
    }
  }
}


/// Compact select box from the Carbon settings design (12px radius, tonal
/// fill, hairline border, chevron).
class _SelectBox<T> extends StatelessWidget {
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  const _SelectBox({required this.value, required this.items, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final current = items.firstWhere((e) => e.$1 == value, orElse: () => items.first);
    return PopupMenuButton<T>(
      initialValue: value,
      color: c.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.md),
        side: BorderSide(color: c.border),
      ),
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final e in items)
          PopupMenuItem<T>(
            value: e.$1,
            height: 40,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: e.$1 == value
                      ? MsIcon(Ms.check, size: 16, color: c.primary)
                      : null,
                ),
                const SizedBox(width: 8),
                Text(e.$2, style: AppText.bodyMd(e.$1 == value ? c.primary : c.text)),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
        height: 34,
        decoration: BoxDecoration(
          color: c.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppRadii.md),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(current.$2, style: AppText.bodySm(c.text)),
            const SizedBox(width: 4),
            MsIcon(Ms.expandMore, size: 16, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// Theme mode segmented control (Dark / Light) from the settings design.
class _ThemeSegmented extends StatelessWidget {
  final bool isDark;
  final String darkLabel;
  final String lightLabel;
  final ValueChanged<bool> onChanged;

  const _ThemeSegmented({
    required this.isDark,
    required this.darkLabel,
    required this.lightLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    Widget tab(bool dark, IconData icon, String label) {
      final active = isDark == dark;
      final fg = active ? c.onAccent : c.textSecondary;
      return Semantics(
        selected: active,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(dark),
          child: AnimatedContainer(
            duration: AppMotion.state,
            curve: AppMotion.stateCurve,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: active ? c.primaryContainer : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadii.full),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MsIcon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
                Text(label, style: AppText.labelSm(fg)),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.full),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tab(true, Ms.darkMode, darkLabel),
          const SizedBox(width: 4),
          tab(false, Ms.lightMode, lightLabel),
        ],
      ),
    );
  }
}
