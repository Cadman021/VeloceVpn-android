import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/ms_icon.dart';
import '../widgets/veloce_widgets.dart';

class IpExclusionsScreen extends StatefulWidget {
  const IpExclusionsScreen({super.key});

  @override
  State<IpExclusionsScreen> createState() => _IpExclusionsScreenState();
}

class _IpExclusionsScreenState extends State<IpExclusionsScreen> {
  final TextEditingController _textController = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  bool _isValid(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.contains(RegExp(r'\s'))) return false;

    // IPv4, optionally with a /prefix.
    final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(/(\d{1,2}))?$');
    final match = ipv4.firstMatch(value);
    if (match != null) {
      for (var i = 1; i <= 4; i++) {
        final octet = int.tryParse(match.group(i)!);
        if (octet == null || octet > 255) return false;
      }
      final prefix = match.group(6);
      if (prefix != null && (int.tryParse(prefix) ?? 33) > 32) return false;
      return true;
    }

    // IPv6 (Xray supports IP rules for it as well).
    if (value.contains(':') && RegExp(r'^[0-9a-fA-F:]+$').hasMatch(value)) {
      return true;
    }

    // Hostname / domain, optionally with a leading wildcard.
    return RegExp(r'^(\*\.)?([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}$').hasMatch(value);
  }

  void _add() {
    final value = _textController.text;
    if (!_isValid(value)) {
      setState(() => _invalid = true);
      return;
    }
    final controller = context.read<SplitTunnelingController>();
    controller.addIpExclusion(value);
    context.read<VpnController>().markSettingsChanged();
    _textController.clear();
    setState(() => _invalid = false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SplitTunnelingController>();
    final i18n = context.watch<I18n>();
    final colors = context.watch<ThemeController>().colors;
    final entries = controller.excludedIpsDomains;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
              child: VPageHeader(title: i18n.t('ipExclusionsTitle')),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // ── Helper card ─────────────────────────────
                        VCard(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MsIcon(Ms.altRoute, size: 18, color: colors.primary),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  i18n.t('ipExclusionsDesc'),
                                  style: AppText.bodyMd(colors.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // ── Entry form ──────────────────────────────
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    i18n.t('ipInputLabel'),
                                    style: AppText.labelSm(colors.textSecondary),
                                  ),
                                  const SizedBox(height: 4),
                                  VInput(
                                    controller: _textController,
                                    hint: i18n.t('ipHint'),
                                    autocorrect: false,
                                    textInputAction: TextInputAction.done,
                                    onSubmitted: (_) => _add(),
                                    onChanged: (_) {
                                      if (_invalid) setState(() => _invalid = false);
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 0),
                              child: VPrimaryButton(
                                label: i18n.t('add'),
                                icon: Ms.add,
                                expand: false,
                                pill: false,
                                onPressed: _add,
                              ),
                            ),
                          ],
                        ),
                        if (_invalid) ...[
                          const SizedBox(height: 8),
                          Text(
                            i18n.t('invalidIp'),
                            style: AppText.bodySm(colors.error),
                          ),
                        ],
                        const SizedBox(height: 16),

                        // ── Delete all ──────────────────────────────
                        VOutlineButton(
                          label: i18n.t('deleteAll'),
                          icon: Ms.delete,
                          foreground: colors.error,
                          onPressed: entries.isEmpty
                              ? null
                              : () {
                                  controller.clearAllIpExclusions();
                                  context.read<VpnController>().markSettingsChanged();
                                },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: entries.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            child: VEmptyPanel(
                              padding: const EdgeInsets.all(24),
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 48,
                                      height: 48,
                                      decoration: BoxDecoration(
                                        color: colors.surfaceContainerLow,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: colors.border),
                                      ),
                                      child: Center(
                                        child: MsIcon(Ms.lan, size: 22, color: colors.textSecondary),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      i18n.t('noExcludedIps'),
                                      textAlign: TextAlign.center,
                                      style: AppText.titleMd(colors.text),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      i18n.t('ipExclusionsEmptyHint'),
                                      textAlign: TextAlign.center,
                                      style: AppText.bodySm(colors.textSecondary),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            itemCount: entries.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final item = entries[index];
                              return VCard(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                child: Row(
                                  children: [
                                    MsIcon(Ms.lan, size: 16, color: colors.primary),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(item, style: AppText.monoMd(colors.text)),
                                    ),
                                    Tooltip(
                                      message: i18n.t('delete'),
                                      child: InkWell(
                                        onTap: () {
                                          controller.removeIpExclusion(item);
                                          context.read<VpnController>().markSettingsChanged();
                                        },
                                        borderRadius: BorderRadius.circular(AppRadii.sm),
                                        child: Padding(
                                          padding: const EdgeInsets.all(6),
                                          child: MsIcon(Ms.close, size: 16, color: colors.textSecondary),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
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
}
