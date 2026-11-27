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
    final controller = TextEditingController();

    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: colors.bgElevated,
        title: Text(
          t.t('addServer'),
          style: TextStyle(color: colors.text, fontSize: 18),
        ),
        content: StatefulBuilder(
          builder: (ctx, setDialogState) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 3,
                maxLines: 6,
                onChanged: (_) => setDialogState(() {}),
                style: TextStyle(color: colors.text, fontSize: 13),
                decoration: InputDecoration(
                  hintText: t.t('addServerHint'),
                  hintStyle: TextStyle(color: colors.textMuted, fontSize: 13),
                  filled: true,
                  fillColor: colors.bgElevated2,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: colors.border),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                t.t('addServerHelp'),
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = data?.text;
                    if (text == null || text.isEmpty) return;
                    controller.text = text;
                    controller.selection = TextSelection.collapsed(
                      offset: controller.text.length,
                    );
                    setDialogState(() {});
                  },
                  icon: const Icon(Icons.content_paste, size: 16),
                  label: Text(t.t('pasteFromClipboard')),
                ),
              ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              t.t('cancel'),
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.accent),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(
              controller.text.trim().toLowerCase().startsWith('http')
                  ? t.t('importSubscription')
                  : t.t('add'),
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    if (input == null || input.trim().isEmpty) return;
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
      ..showSnackBar(SnackBar(
        content: Text(message, style: TextStyle(color: colors.text)),
        backgroundColor: colors.bgElevated,
        behavior: SnackBarBehavior.floating,
      ));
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
    final active = vpn.status == ConnStatus.connected ||
        vpn.status == ConnStatus.connecting ||
        vpn.status == ConnStatus.reconnecting ||
        vpn.status == ConnStatus.switching;
    final meta = SelectedLocationMeta(
      id: server.id,
      country: 'Custom',
      city: server.name,
      countryCode: 'xx',
    );
    if (!active) {
      await vpn.selectLocation(meta);
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    final split = context.read<SplitTunnelingController>();
    final ok = await vpn.switchLocation(meta, split);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      _showSnack(switch (vpn.lastErrorKind) {
        VpnErrorKind.permissionDenied => context.read<I18n>().t('errPermissionDenied'),
        VpnErrorKind.emptyInclusiveSelection =>
          context.read<I18n>().t('errEmptyInclusive'),
        VpnErrorKind.startFailed => context.read<I18n>().t('errStartFailed'),
        VpnErrorKind.stopFailed => context.read<I18n>().t('errStopFailed'),
        VpnErrorKind.adblockFailed =>
          context.read<I18n>().t('errAdblockConfig'),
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
        backgroundColor: colors.bgElevated,
        title: Text(
          t.t('deleteServerTitle'),
          style: TextStyle(color: colors.text, fontSize: 17),
        ),
        content: Text(
          '${server.name}\n${t.t('deleteServerMessage')}',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.t('cancel'),
                style: TextStyle(color: colors.textSecondary)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.t('delete')),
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
      appBar: AppBar(
        backgroundColor: colors.bg,
        elevation: 0,
        titleSpacing: 0,
        title: Row(
          children: [
            Icon(Icons.dns_outlined, color: colors.text, size: 20),
            const SizedBox(width: 8),
            Text(
              t.t('myServers'),
              style: TextStyle(
                color: colors.text,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: t.t('addServer'),
            onPressed: _busy ? null : _showAddDialog,
            icon: Icon(Icons.add, color: colors.text),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                if (_busy) LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: servers.isEmpty
                      ? _buildEmpty(colors, t)
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                          itemCount: servers.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) => _buildTile(
                            servers[index],
                            vpn,
                            colors,
                            t,
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(AppColors colors, I18n t) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.dns_outlined, size: 56, color: colors.textMuted),
            const SizedBox(height: 16),
            Text(
              t.t('noCustomServers'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              t.t('myServersDesc'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textMuted, fontSize: 11),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: colors.accent),
              onPressed: _showAddDialog,
              icon: const Icon(Icons.add, size: 18),
              label: Text(t.t('addServer')),
            ),
          ],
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
    final active = selected && vpn.status == ConnStatus.connected;
    final ping = _pings[server.id];
    final testing = _testing.contains(server.id);

    return Material(
      color: colors.bgElevated,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _select(server),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  server.protocol.label,
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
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
                            style: TextStyle(
                              color: colors.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.check_circle,
                            size: 13,
                            color: colors.accent,
                          ),
                        ],
                        if (active) ...[
                          const SizedBox(width: 4),
                          Text(
                            t.t('active'),
                            style: TextStyle(
                              color: colors.success,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${server.host}:${server.port}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _test(server),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: testing
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        )
                      : Text(
                          ping == null ? '—' : '${ping}ms',
                          style: TextStyle(
                            color: ping == null
                                ? colors.textMuted
                                : ping < 700
                                    ? colors.success
                                    : ping < 1000
                                        ? colors.warning
                                        : colors.danger,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
              IconButton(
                tooltip: t.t('delete'),
                visualDensity: VisualDensity.compact,
                onPressed: () => _delete(server),
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}