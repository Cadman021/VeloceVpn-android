// Renders every redesigned screen to PNG for visual review against the
// Veloce Carbon design files. Skipped unless SCREENSHOTS_DIR is set, e.g.:
//
//   SCREENSHOTS_DIR=.tmp/shots flutter test test/design_screenshots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veloce_vpn/controllers/split_tunneling_controller.dart';
import 'package:veloce_vpn/controllers/update_controller.dart';
import 'package:veloce_vpn/controllers/vpn_controller.dart';
import 'package:veloce_vpn/main.dart';
import 'package:veloce_vpn/screens/home_screen.dart';
import 'package:veloce_vpn/screens/locations_screen.dart';
import 'package:veloce_vpn/screens/my_servers_screen.dart';
import 'package:veloce_vpn/screens/settings_screen.dart';
import 'package:veloce_vpn/screens/split_tunneling_screen.dart';
import 'package:veloce_vpn/services/api_service.dart';
import 'package:veloce_vpn/services/custom_server.dart';
import 'package:veloce_vpn/services/models.dart';
import 'package:veloce_vpn/theme/i18n.dart';
import 'package:veloce_vpn/theme/theme_controller.dart';

class _Api extends ApiService {
  @override
  Future<Map<String, dynamic>> fetchXrayConfig(
    String configId, {
    bool adblock = false,
  }) async => {'outbounds': <dynamic>[]};
}

class _Bridge extends NativeVpnBridge {
  String configId = '';
  String sessionId = '';
  bool running = false;
  bool reconnecting = false;
  String lastError = '';
  int speedSource = 1;

  @override
  Future<NativeVpnState> state() async => NativeVpnState.fromMap({
    'configId': configId,
    'sessionId': sessionId,
    'running': running,
    'reconnecting': reconnecting,
    'lastError': lastError,
  });

  @override
  Future<bool> start({
    required String sessionId,
    required String configId,
    required Map<String, dynamic> xrayConfig,
    required int localSocksPort,
    required bool splitEnabled,
    required String splitMode,
    required List<String> selectedApps,
    required List<String> excludedIps,
  }) async {
    this.configId = configId;
    this.sessionId = sessionId;
    running = true;
    return true;
  }

  @override
  Future<void> stop({String? sessionId}) async {
    running = false;
  }

  @override
  Future<Map<String, int>> speed() async =>
      {'downBps': 534, 'upBps': 79, 'source': speedSource};

}

class _NoUpdates extends UpdateController {
  @override
  Future<void> check({bool force = false}) async {}
}

Future<void> _loadFonts() async {
  // flutter test passes --use-test-fonts, which makes the engine treat every
  // unregistered family as Ahem. Register our families plus Roboto (theme
  // default) so rendered glyphs are real.
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File(file).readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await load('Outfit', ['assets/fonts/Outfit-600.ttf', 'assets/fonts/Outfit-700.ttf']);
  await load('Geist', [
    'assets/fonts/Geist-400.ttf',
    'assets/fonts/Geist-500.ttf',
    'assets/fonts/Geist-600.ttf',
  ]);
  await load('Geist Mono', ['assets/fonts/GeistMono-500.ttf']);
  await load('MaterialSymbolsOutlined', [
    'assets/fonts/MaterialSymbolsOutlined-400.ttf',
  ]);
  // Regional-indicator flags (Noto Color Emoji) for the CountryFlag widget.
}

void main() {
  var fontsLoaded = false;
  final outDir = Platform.environment['SCREENSHOTS_DIR'];
  final boundaryKey = GlobalKey();

  late _Api api;
  late _Bridge bridge;
  late VpnController vpn;
  late _NoUpdates update;

  const paris = SelectedLocationMeta(
    id: 'fr-1',
    country: 'France',
    city: 'Paris #1',
    countryCode: 'fr',
  );
  const tokyo = SelectedLocationMeta(
    id: 'jp-1',
    country: 'Japan',
    city: 'Tokyo #2',
    countryCode: 'jp',
    protocol: 'VLESS',
  );

  setUpAll(() async {});

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _Api();
    bridge = _Bridge();
    vpn = VpnController(api: api, bridge: bridge);
    update = _NoUpdates();
  });

  tearDown(() {
    vpn.dispose();
    update.dispose();
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.runAsync(() async {
      if (!fontsLoaded) {
        await _loadFonts();
        fontsLoaded = true;
        // ignore: avoid_print
        print('FONTS LOADED OK');
      }
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: VeloceApp(
          themeController: ThemeController(),
          i18n: I18n(),
          vpn: vpn,
          split: SplitTunnelingController(),
          update: update,
          home: page,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await tester.pump(const Duration(milliseconds: 250));
    // Fonts were loaded inside runAsync; pump once more so the rasterizer
    // picks up the newly registered family.
    await tester.pump();
    await tester.runAsync(() async {
      if (!fontsLoaded) {
        await _loadFonts();
        fontsLoaded = true;
        // ignore: avoid_print
        print('FONTS LOADED OK');
      }
      final boundary =
          boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      // ignore: avoid_print
      print('SHOT $name ${DateTime.now().millisecondsSinceEpoch} ${data?.lengthInBytes}');
          final dir = Directory(outDir!);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(
        data!.buffer.asUint8List(),
      );
    });
  }

  void seedLocations() {
    vpn
      ..isLocationsLoaded = true
      ..cachedLocations = [
        CountryGroup(
          countryName: 'Albania',
          countryCode: 'al',
          locations: [
            CityLocation(id: 'al-1', city: 'Tirana #1', country: 'Albania', countryCode: 'al'),
          ],
        ),
        CountryGroup(
          countryName: 'Australia',
          countryCode: 'au',
          locations: [
            CityLocation(id: 'au-1', city: 'Sydney #1', country: 'Australia', countryCode: 'au', protocol: 'Shadowsocks', ping: 3254),
            CityLocation(id: 'au-2', city: 'Sydney #2', country: 'Australia', countryCode: 'au', ping: 838),
            CityLocation(id: 'au-3', city: 'Sydney #3', country: 'Australia', countryCode: 'au')
              ..unreachable = true,
          ],
        ),
        CountryGroup(
          countryName: 'Germany',
          countryCode: 'de',
          locations: [
            CityLocation(id: 'de-1', city: 'Frankfurt #3', country: 'Germany', countryCode: 'de', ping: 42),
            CityLocation(id: 'de-2', city: 'Berlin #1', country: 'Germany', countryCode: 'de', ping: 61),
          ],
        ),
      ];
  }

  testWidgets('render screens', (tester) async {
    if (outDir == null) return;
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    // ── Disconnected home ──────────────────────────────────────────
    seedLocations();
    await vpn.selectLocation(paris);
    await tester.runAsync(_loadFonts);
    await show(tester, const HomeScreen());
    await tester.pump(const Duration(milliseconds: 50));
    await shot(tester, 'home_disconnected');
    await tester.pumpWidget(const SizedBox.shrink());

    // ── Connected home ─────────────────────────────────────────────
    await vpn.selectLocation(tokyo);
    bridge
      ..configId = tokyo.id
      ..sessionId = 'session'
      ..running = true;
    vpn
      ..status = ConnStatus.connected
      ..connectedMeta = tokyo;
    final t0 = DateTime.now();
    await show(tester, const HomeScreen());
    vpn.connectedAt = t0.subtract(const Duration(seconds: 138));
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'home_connected');
    await tester.pumpWidget(const SizedBox.shrink());
    vpn
      ..status = ConnStatus.disconnected
      ..connectedMeta = null;

    // ── Locations (Australia expanded) ─────────────────────────────
    await show(tester, const LocationsScreen());
    await tester.runAsync(() async => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.tap(find.text('Australia'));
    await tester.pump();
    await shot(tester, 'locations');
    await tester.pumpWidget(const SizedBox.shrink());

    // ── Settings ───────────────────────────────────────────────────
    await show(tester, const SettingsScreen());
    await shot(tester, 'settings');
    await tester.pumpWidget(const SizedBox.shrink());

    // ── Split tunneling ────────────────────────────────────────────
    await show(tester, const SplitTunnelingScreen());
    await shot(tester, 'split_tunneling');
    await tester.pumpWidget(const SizedBox.shrink());

    // ── My servers ─────────────────────────────────────────────────
    await show(tester, const MyServersScreen());
    await shot(tester, 'my_servers_empty');
    await tester.pumpWidget(const SizedBox.shrink());

    vpn.customServers.add(
      CustomServer.fromLink(
        'vless://11111111-2222-3333-4444-555555555555@165.231.104.218:8443?security=tls&sni=example.com&type=ws&path=%2F#AetrisVPN%20t.me%2Frjsxrd',
      ),
    );
    await show(tester, const MyServersScreen());
    await shot(tester, 'my_servers');
    await tester.pumpWidget(const SizedBox.shrink());

    // ── Light theme: home ──────────────────────────────────────────
    final theme = ThemeController();
    await theme.setDark(false);
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: VeloceApp(
          themeController: theme,
          i18n: I18n(),
          vpn: vpn,
          split: SplitTunnelingController(),
          update: update,
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    await shot(tester, 'home_light');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
