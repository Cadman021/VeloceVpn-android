import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import 'ms_icon.dart';
import 'veloce_widgets.dart';

class UpdateBanner extends StatelessWidget {
  const UpdateBanner({
    super.key,
    required this.release,
    required this.onDismiss,
  });

  final ReleaseInfo release;
  final VoidCallback onDismiss;

  Future<void> _openRelease(BuildContext context) async {
    final uri = Uri.tryParse(release.htmlUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && context.mounted) {
        final colors = appColorsOf(context);
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(
              release.htmlUrl,
              style: AppText.bodySm(colors.text),
            ),
            backgroundColor: colors.surfaceContainerHigh,
            behavior: SnackBarBehavior.floating,
          ));
      }
    } catch (e) {
      debugPrint('[Update] could not open release page: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = appColorsOf(context);
    final t = context.watch<I18n>();

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VIconTile(
                icon: Ms.systemUpdateAlt,
                foreground: colors.primary,
                size: 36,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.t('updateAvailable'),
                      style: AppText.titleMd(colors.text).copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'v${release.version}',
                      style: AppText.monoSm(colors.secondary),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t.t('later'),
                icon: MsIcon(Ms.close, size: 18, color: colors.textMuted),
                onPressed: onDismiss,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              VOutlineButton(
                label: t.t('later'),
                expand: false,
                onPressed: onDismiss,
              ),
              const SizedBox(width: 8),
              VPrimaryButton(
                label: t.t('updateNow'),
                expand: false,
                icon: Ms.download,
                onPressed: () => _openRelease(context),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
