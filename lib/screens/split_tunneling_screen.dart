import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/ms_icon.dart';
import '../widgets/veloce_widgets.dart';
import 'ip_exclusions_screen.dart';

class SplitTunnelingScreen extends StatefulWidget {
  const SplitTunnelingScreen({super.key});

  @override
  State<SplitTunnelingScreen> createState() => _SplitTunnelingScreenState();
}

class _SplitTunnelingScreenState extends State<SplitTunnelingScreen> {
  String searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final controller = context.read<SplitTunnelingController>();
      controller.loadSettings().then((_) => controller.fetchApps());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SplitTunnelingController>();
    final i18n = context.watch<I18n>();
    final c = context.watch<ThemeController>().colors;

    final q = searchQuery.toLowerCase();
    final filteredApps = controller.allApps.where((app) {
      return app.name.toLowerCase().contains(q) ||
          app.packageName.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
              child: VPageHeader(title: i18n.t('splitTunneling')),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                children: [
                  // ── Master configuration group ────────────────────
                  VGroup(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        child: Row(
                          children: [
                            MsIcon(Ms.altRoute, size: 18, color: c.primary),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(i18n.t('splitTunneling'), style: AppText.bodyMd(c.text)),
                                  const SizedBox(height: 4),
                                  Text(
                                    i18n.t('splitTunnelingDesc'),
                                    style: AppText.bodySm(c.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            VToggle(
                              value: controller.isEnabled,
                              semanticLabel: i18n.t('splitTunneling'),
                              onChanged: (value) {
                                controller.toggleEnabled(value);
                                context.read<VpnController>().markSettingsChanged();
                              },
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(i18n.t('mode'), style: AppText.bodyMd(c.text)),
                            ),
                            _ModeSelect(
                              value: controller.mode,
                              exclusiveLabel: i18n.t('exclusive'),
                              inclusiveLabel: i18n.t('inclusive'),
                              onChanged: (val) {
                                controller.setMode(val);
                                context.read<VpnController>().markSettingsChanged();
                              },
                            ),
                          ],
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const IpExclusionsScreen()),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    i18n.t('ipExclusionsTitle'),
                                    style: AppText.bodyMd(c.text),
                                  ),
                                ),
                                Text(
                                  '${controller.excludedIpsDomains.length}',
                                  style: AppText.monoSm(c.textSecondary),
                                ),
                                const SizedBox(width: 8),
                                MsIcon(Ms.chevronRight, size: 18, color: c.textSecondary),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  if (controller.isEnabled &&
                      controller.mode == 'inclusive' &&
                      controller.selectedPackages.isEmpty) ...[
                    const SizedBox(height: 12),
                    VNoticeStrip(
                      icon: Ms.info,
                      color: c.error,
                      message: i18n.t('errEmptyInclusive'),
                    ),
                  ],

                  const SizedBox(height: 20),

                  // ── Apps section header ───────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            i18n.t('apps'),
                            style: AppText.labelSm(c.textSecondary),
                          ),
                        ),
                        Text(
                          i18n.t('showSystemApps'),
                          style: AppText.bodySm(c.textSecondary),
                        ),
                        const SizedBox(width: 8),
                        _MiniCheck(
                          value: controller.showSystemApps,
                          onChanged: (v) => controller.toggleShowSystemApps(v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  VSearchField(
                    controller: _searchController,
                    hint: i18n.t('searchApps'),
                    onChanged: (val) => setState(() => searchQuery = val),
                  ),
                  const SizedBox(height: 12),

                  if (controller.appsError != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: VNoticeStrip(
                        icon: Ms.error,
                        color: c.error,
                        message: i18n.t('errUnknown'),
                        action: InkWell(
                          onTap: controller.fetchApps,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            child: Text(i18n.t('retry'), style: AppText.labelSm(c.primary)),
                          ),
                        ),
                      ),
                    ),

                  if (controller.isLoadingApps)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      child: Center(child: CircularProgressIndicator(color: c.primary)),
                    )
                  else if (filteredApps.isEmpty)
                    VEmptyPanel(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          MsIcon(Ms.android, size: 26, color: c.textSecondary),
                          const SizedBox(height: 8),
                          Text(
                            i18n.t('noAppsFound'),
                            textAlign: TextAlign.center,
                            style: AppText.bodyMd(c.textSecondary),
                          ),
                        ],
                      ),
                    )
                  else
                    VCard(
                      padding: EdgeInsets.zero,
                      clip: true,
                      child: Column(
                        children: [
                          for (var i = 0; i < filteredApps.length; i++) ...[
                            if (i > 0) Container(height: 1, color: c.border),
                            _buildAppRow(filteredApps[i], controller, c),
                          ],
                        ],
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

  Widget _buildAppRow(AppInfo app, SplitTunnelingController controller, AppColors c) {
    final isSelected = controller.selectedPackages.contains(app.packageName);
    final tint = !controller.isEnabled
        ? c.textSecondary
        : isSelected
            ? c.primary
            : c.textSecondary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          controller.toggleAppSelection(app.packageName);
          context.read<VpnController>().markSettingsChanged();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: c.surfaceContainerHigh,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: app.icon != null
                    ? Image.memory(app.icon!, width: 32, height: 32, gaplessPlayback: true)
                    : Center(child: MsIcon(Ms.android, size: 16, color: tint)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  app.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyMd(c.text),
                ),
              ),
              const SizedBox(width: 12),
              _MiniCheck(
                value: isSelected,
                onChanged: (_) {
                  controller.toggleAppSelection(app.packageName);
                  context.read<VpnController>().markSettingsChanged();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 16px checkbox in the Carbon palette (coral fill when selected).
class _MiniCheck extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;

  const _MiniCheck({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    return Semantics(
      checked: value,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: AppMotion.state,
          curve: AppMotion.stateCurve,
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: value ? c.primaryContainer : c.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: value ? c.primaryContainer : c.border),
          ),
          child: value
              ? Center(child: MsIcon(Ms.check, size: 12, color: c.onAccent))
              : null,
        ),
      ),
    );
  }
}

/// Select box for the split-tunnel mode.
class _ModeSelect extends StatelessWidget {
  final String value;
  final String exclusiveLabel;
  final String inclusiveLabel;
  final ValueChanged<String> onChanged;

  const _ModeSelect({
    required this.value,
    required this.exclusiveLabel,
    required this.inclusiveLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = appColorsOf(context);
    final items = [('exclusive', exclusiveLabel), ('inclusive', inclusiveLabel)];
    final current = value == 'inclusive' ? inclusiveLabel : exclusiveLabel;
    return PopupMenuButton<String>(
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
          PopupMenuItem<String>(
            value: e.$1,
            height: 40,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: e.$1 == value ? MsIcon(Ms.check, size: 16, color: c.primary) : null,
                ),
                const SizedBox(width: 8),
                Text(
                  e.$2,
                  style: AppText.bodyMd(e.$1 == value ? c.primary : c.text),
                ),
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
            Text(current, style: AppText.bodySm(c.text)),
            const SizedBox(width: 4),
            MsIcon(Ms.expandMore, size: 16, color: c.textSecondary),
          ],
        ),
      ),
    );
  }
}
