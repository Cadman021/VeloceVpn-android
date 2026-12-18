import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../controllers/split_tunneling_controller.dart';
import '../controllers/vpn_controller.dart';
import '../services/custom_server.dart';
import '../services/models.dart';
import '../services/share_link_parser.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/ms_icon.dart';
import '../widgets/veloce_widgets.dart';

/// Manage user-supplied servers (share links or a subscription).
class MyServersScreen extends StatefulWidget {
  const MyServersScreen({super.key});

  @override
  State<MyServersScreen> createState() => _MyServersScreenState();
}

class _MyServersScreenState extends State<MyServersScreen> {
  final Map<String, int?> _pings = {};
  final Set<String> _testing = {};
  bool _busy = false;

  Future<void> _showAddDialog() async {
    if (_busy) return;
    final colors = context.read<ThemeController>().colors;
    final t = context.read<I18n>();
    final input = await showDialog<String>(
      context: context,
      builder: (_) => _AddServerDialog(colors: colors, t: t),
    );
    if (!mounted || input == null || input.trim().isEmpty) return;
    await _import(input.trim());
  }

  Future<void> _import(String input) async {
    final vpn = context.read<VpnController>();
    final t = context.read<I18n>();
    setState(() => _busy = true);
    try {
      final CustomServerImportResult result;
      final lower = input.toLowerCase();
      if (lower.startsWith('http://') || lower.startsWith('https://')) {
        result = await vpn.importSubscription(input);
      } else {
        final links = input
            .split(RegExp(r'\r?\n'))
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty);
        result = await vpn.importCustomServers(links);
      }
      if (!mounted) return;
      if (result.added > 0) {
        final message = result.added == 1
            ? t.t('serverAdded')
            : '${result.added} ${t.t('serversAdded')}';
        _showSnack(message);
      } else if (result.duplicates > 0 && result.failed == 0) {
        _showSnack(t.t('serverDuplicate'));
      } else {
        _showSnack(_messageFor(result.firstError, t));
      }
    } on ShareLinkException catch (e) {
      if (mounted) _showSnack(_messageFor(e.code, t));
    } catch (e) {
      if (mounted) _showSnack(_messageFor(e.toString(), t));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _messageFor(String? code, I18n t) {
    final value = (code ?? '').toLowerCase();
    if (value.contains('no_servers_found')) return t.t('noServersFound');
    if (value.contains('subscription') ||
        value.contains('socketexception') ||
        value.contains('timeoutexception') ||
        value.contains('clientexception') ||
        value.contains('handshake')) {
      return t.t('subscriptionFailed');
    }
    switch (value) {
      case 'unsupported_protocol':
      case 'unsupported_network':
      case 'unsupported_security':
      case 'unsupported_cipher':
      case 'unsupported_plugin':
        return t.t('unsupportedServer');
      case 'empty_link':
      case 'link_too_long':
      case 'invalid_link':
      case 'invalid_uuid':
      case 'invalid_host':
      case 'invalid_port':
      case 'invalid_password':
      case 'invalid_vmess_link':
      case 'invalid_reality_key':
      case 'invalid_ss_link':
        return t.t('invalidServerLink');
      default:
        return t.t('serverImportFailed');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    final colors = context.read<ThemeController>().colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: AppText.bodyMd(colors.text)),
          backgroundColor: colors.surfaceContainerHigh,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _test(CustomServer server) async {
    if (_testing.contains(server.id)) return;
    setState(() => _testing.add(server.id));
    final vpn = context.read<VpnController>();
    try {
      final ms = await vpn.pingLocation(server.id);
      if (!mounted) return;
      setState(() => _pings[server.id] = ms);
    } finally {
      if (mounted) setState(() => _testing.remove(server.id));
    }
  }

  Future<void> _select(CustomServer server) async {
    final vpn = context.read<VpnController>();
    final meta = SelectedLocationMeta(
      id: server.id,
      country: 'Custom',
      city: server.name,
      countryCode: 'xx',
      protocol: server.protocol.label,
    );
    final split = context.read<SplitTunnelingController>();
    final ok = await vpn.switchLocation(meta, split);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      _showSnack(switch (vpn.lastErrorKind) {
        VpnErrorKind.permissionDenied => context.read<I18n>().t(
          'errPermissionDenied',
        ),
        VpnErrorKind.emptyInclusiveSelection => context.read<I18n>().t(
          'errEmptyInclusive',
        ),
        VpnErrorKind.startFailed => context.read<I18n>().t('errStartFailed'),
        VpnErrorKind.stopFailed => context.read<I18n>().t('errStopFailed'),
        VpnErrorKind.adblockFailed => context.read<I18n>().t(
          'errAdblockConfig',
        ),
        _ => context.read<I18n>().t('errConfigFailed'),
      });
    }
  }

  Future<void> _delete(CustomServer server) async {
    final colors = context.read<ThemeController>().colors;
    final t = context.read<I18n>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.lg),
          side: BorderSide(color: colors.border),
        ),
        title: Text(
          t.t('deleteServerTitle'),
          style: AppText.headlineMd(colors.text).copyWith(fontSize: 18),
        ),
        content: Text(
          '${server.name}\n${t.t('deleteServerMessage')}',
          style: AppText.bodyMd(colors.textSecondary).copyWith(fontSize: 13),
        ),
        actions: [
          VOutlineButton(
            label: t.t('cancel'),
            expand: false,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          VPrimaryButton(
            label: t.t('delete'),
            icon: Ms.delete,
            expand: false,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final vpn = context.read<VpnController>();
    await vpn.removeCustomServer(server);
    if (!mounted) return;
    setState(() => _pings.remove(server.id));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeController>().colors;
    final t = context.watch<I18n>();
    final vpn = context.watch<VpnController>();
    final servers = vpn.customServers.reversed.toList(growable: false);

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
              child: VPageHeader(
                title: t.t('myServers'),
                leadingIcon: Ms.dns,
                actions: [
                  VIconButton(
                    icon: Ms.add,
                    tooltip: t.t('addServer'),
                    onPressed: _busy ? null : _showAddDialog,
                  ),
                ],
              ),
            ),
            if (_busy)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadii.full),
                  child: LinearProgressIndicator(
                    minHeight: 2,
                    color: colors.primaryContainer,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ),
              ),
            Expanded(
              child: servers.isEmpty
                  ? _buildEmpty(colors, t)
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  t.t('importedConfigs'),
                                  style: AppText.labelSm(colors.textSecondary),
                                ),
                              ),
                              Text(
                                '${servers.length} ${servers.length == 1 ? t.t('serverSingular') : t.t('serverPlural')}',
                                style: AppText.monoSm(colors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        for (var i = 0; i < servers.length; i++) ...[
                          if (i > 0) const SizedBox(height: 8),
                          _buildTile(servers[i], vpn, colors, t),
                        ],
                      ],
                    ),
            ),
            if (servers.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: VPrimaryButton(
                  label: t.t('addServerOrSubscription'),
                  icon: Ms.add,
                  onPressed: _busy ? null : _showAddDialog,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(AppColors colors, I18n t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
      child: Center(
        child: VEmptyPanel(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.border),
                ),
                child: Center(child: MsIcon(Ms.dns, size: 26, color: colors.textSecondary)),
              ),
              const SizedBox(height: 16),
              Text(
                t.t('noCustomServersTitle'),
                textAlign: TextAlign.center,
                style: AppText.titleMd(colors.text),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  t.t('noCustomServers'),
                  textAlign: TextAlign.center,
                  style: AppText.bodyMd(colors.textSecondary),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t.t('myServersDesc'),
                textAlign: TextAlign.center,
                style: AppText.bodySm(colors.textSecondary),
              ),
              const SizedBox(height: 20),
              VPrimaryButton(
                label: t.t('addServer'),
                icon: Ms.add,
                expand: false,
                onPressed: _showAddDialog,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTile(
    CustomServer server,
    VpnController vpn,
    AppColors colors,
    I18n t,
  ) {
    final selected = vpn.selectedMeta?.id == server.id;
    final active =
        vpn.connectedMeta?.id == server.id &&
        vpn.status == ConnStatus.connected;
    final ping = _pings[server.id];
    final testing = _testing.contains(server.id);

    return VCard(
      onTap: () => _select(server),
      borderColor: active ? colors.tertiary.withValues(alpha: 0.6) : colors.border,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          VBadge(server.protocol.label, color: selected ? colors.primary : colors.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        server.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.titleMd(selected ? colors.primary : colors.text),
                      ),
                    ),
                    if (active) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: colors.tertiary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(AppRadii.sm),
                          border: Border.all(color: colors.tertiary.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          t.t('active'),
                          style: AppText.labelSm(colors.tertiary).copyWith(fontSize: 10),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${server.host}:${server.port}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.monoSm(colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (ping != null && !testing)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 4),
              child: Text(
                '$ping ms',
                style: AppText.monoSm(
                  ping < 700
                      ? colors.tertiary
                      : ping < 1000
                          ? colors.secondary
                          : colors.error,
                ),
              ),
            ),
          _tileIcon(
            colors,
            testing ? null : Ms.speed,
            tooltip: t.t('pingServer'),
            color: colors.textSecondary,
            loading: testing,
            onTap: () => _test(server),
          ),
          _tileIcon(
            colors,
            Ms.delete,
            tooltip: t.t('delete'),
            color: colors.textSecondary,
            onTap: () => _delete(server),
          ),
        ],
      ),
    );
  }

  Widget _tileIcon(
    AppColors colors,
    IconData? icon, {
    required String tooltip,
    required Color color,
    VoidCallback? onTap,
    bool loading = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadii.sm),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: loading
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
                  )
                : MsIcon(icon!, size: 18, color: color),
          ),
        ),
      ),
    );
  }
}

class _AddServerDialog extends StatefulWidget {
  const _AddServerDialog({required this.colors, required this.t});

  final AppColors colors;
  final I18n t;

  @override
  State<_AddServerDialog> createState() => _AddServerDialogState();
}

class _AddServerDialogState extends State<_AddServerDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    setState(() {
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(offset: text.length);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final t = widget.t;
    final isSubscription = _controller.text.trim().toLowerCase().startsWith('http');
    return AlertDialog(
      backgroundColor: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        side: BorderSide(color: colors.border),
      ),
      title: Text(
        t.t('addServer'),
        style: AppText.headlineMd(colors.text).copyWith(fontSize: 18),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            VInput(
              controller: _controller,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              hint: t.t('addServerHint'),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Text(
              t.t('addServerHelp'),
              style: AppText.bodySm(colors.textSecondary),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _paste,
                icon: MsIcon(Ms.contentPaste, size: 16, color: colors.primary),
                label: Text(t.t('pasteFromClipboard'), style: AppText.labelSm(colors.primary)),
                style: TextButton.styleFrom(
                  backgroundColor: colors.surfaceContainerHigh,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.full),
                    side: BorderSide(color: colors.border),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        VOutlineButton(
          label: t.t('cancel'),
          expand: false,
          onPressed: () => Navigator.of(context).pop(),
        ),
        VPrimaryButton(
          label: isSubscription ? t.t('importSubscription') : t.t('add'),
          expand: false,
          onPressed: () => Navigator.of(context).pop(_controller.text),
        ),
      ],
    );
  }
}
