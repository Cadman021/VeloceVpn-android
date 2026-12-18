import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/i18n.dart';
import '../theme/theme_controller.dart';
import '../widgets/ms_icon.dart';
import 'home_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final vpn = context.read<VpnController>();

    // Do not hold the splash screen hostage to a slow/blocked network. The
    // preload keeps running in the background and Home/Locations update when
    // it finishes (or show the offline cache/retry state).
    await Future.wait([
      Future<void>.delayed(const Duration(milliseconds: 800)),
      vpn
          .preloadLocations()
          .timeout(const Duration(seconds: 2), onTimeout: () => false),
    ]);

    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, _, _) => const HomeScreen(),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeController>().colors;
    final t = context.watch<I18n>();

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: colors.card,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.border),
                    ),
                    child: Center(
                      child: MsIcon(
                        Ms.shield,
                        size: 40,
                        color: colors.primaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    t.t('appTitle'),
                    style: AppText.headlineLg(colors.text),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.t('tagline'),
                    style: AppText.monoSm(colors.textSecondary),
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 32,
              left: 24,
              right: 24,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.full),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: colors.border,
                  valueColor: AlwaysStoppedAnimation<Color>(colors.primaryContainer),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
