import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veloce_vpn/controllers/split_tunneling_controller.dart';
import 'package:veloce_vpn/controllers/update_controller.dart';
import 'package:veloce_vpn/controllers/vpn_controller.dart';
import 'package:veloce_vpn/main.dart';
import 'package:veloce_vpn/screens/home_screen.dart';
import 'package:veloce_vpn/screens/locations_screen.dart';
import 'package:veloce_vpn/screens/my_servers_screen.dart';
import 'package:veloce_vpn/services/api_service.dart';
import 'package:veloce_vpn/services/custom_server.dart';
import 'package:veloce_vpn/services/models.dart';
import 'package:veloce_vpn/theme/i18n.dart';
import 'package:veloce_vpn/theme/theme_controller.dart';
import 'package:veloce_vpn/widgets/ms_icon.dart';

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
  int starts = 0;
  int stops = 0;

  /// 1 = Xray tunnel counters, 0 = no tunnel counter (native fallback).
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
    starts++;
    this.configId = configId;
    this.sessionId = sessionId;
    running = true;
    reconnecting = false;
    lastError = '';
    return true;
  }

  @override
  Future<void> stop({String? sessionId}) async {
    stops++;
    running = false;
    reconnecting = false;
  }

  @override
  Future<Map<String, int>> speed() async =>
      {'downBps': 0, 'upBps': 0, 'source': speedSource};
}

class _NoUpdates extends UpdateController {
  @override
  Future<void> check({bool force = false}) async {}
}

class _Vpn extends VpnController {
  _Vpn({required super.api, required super.bridge});

  int connectCalls = 0;
  bool connectImmediately = false;
  Future<bool>? selection;

  @override
  Future<bool> connect(SplitTunnelingController splitController) {
    connectCalls++;
    if (connectImmediately) {
      status = ConnStatus.connected;
      connectedMeta = selectedMeta;
      lastErrorKind = null;
      lastErrorDetail = null;
      notifyListeners();
      return Future.value(true);
    }
    return super.connect(splitController);
  }

  @override
  Future<bool> switchLocation(
    SelectedLocationMeta meta,
    SplitTunnelingController split,
  ) => selection = super.switchLocation(meta, split);
}

void main() {
  late _Api api;
  late _Bridge bridge;
  late _Vpn vpn;
  late _NoUpdates update;

  const old = SelectedLocationMeta(
    id: 'old',
    country: 'France',
    city: 'Paris',
    countryCode: 'fr',
  );
  const next = SelectedLocationMeta(
    id: 'next',
    country: 'Germany',
    city: 'Berlin',
    countryCode: 'de',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    api = _Api();
    bridge = _Bridge();
    vpn = _Vpn(api: api, bridge: bridge);
    update = _NoUpdates();
  });

  tearDown(() {
    vpn.dispose();
    api.dispose();
    update.dispose();
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      VeloceApp(
        themeController: ThemeController(),
        i18n: I18n(),
        vpn: vpn,
        split: SplitTunnelingController(),
        update: update,
        home: page,
      ),
    );
    await tester.pump();
  }

  testWidgets('home hides the speed when native has no tunnel counter', (
    tester,
  ) async {
    await vpn.selectLocation(old);
    vpn
      ..status = ConnStatus.connected
      ..connectedMeta = old;
    bridge
      ..configId = old.id
      ..sessionId = 'live-session'
      ..running = true
      ..speedSource = 0;

    await show(tester, const HomeScreen());
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();

    // A missing counter must never be rendered as real 0 B/s traffic.
    expect(find.text('n/a'), findsNWidgets(2));
    expect(find.text('0 B/s'), findsNothing);

    bridge.speedSource = 1;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('0 B/s'), findsNWidgets(2));
    expect(find.text('n/a'), findsNothing);
  });

  testWidgets('locations switch the native tunnel while reconnecting', (
    tester,
  ) async {
    await vpn.selectLocation(old);
    bridge
      ..configId = old.id
      ..sessionId = 'old-session'
      ..reconnecting = true;
    await vpn.syncStatus();
    vpn
      ..isLocationsLoaded = true
      ..cachedLocations = [
        CountryGroup(
          countryName: next.country,
          countryCode: next.countryCode,
          locations: [
            CityLocation(
              id: next.id,
              city: next.city,
              country: next.country,
              countryCode: next.countryCode,
            ),
          ],
        ),
      ];

    await show(tester, const LocationsScreen());
    await tester.tap(find.text('Germany'));
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.text('Berlin'));
      await vpn.selection;
    });
    await tester.pumpAndSettle();

    expect(bridge.stops, 1);
    expect(bridge.starts, 1);
    expect(bridge.configId, next.id);
    expect(vpn.connectedMeta?.id, next.id);
    expect(vpn.status, ConnStatus.connected);
  });

  testWidgets('home shows the actual tunnel and labels the next selection', (
    tester,
  ) async {
    await vpn.selectLocation(next);
    bridge
      ..configId = old.id
      ..sessionId = 'old-session'
      ..running = true;
    vpn.recentLocations.add(old);

    await show(tester, const HomeScreen());

    // Veloce Carbon home shows the active location as "Country · City".
    expect(find.text('France · Paris'), findsOneWidget);
    expect(find.text('Next connection: Germany - Berlin'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home shows the protocol of the selected config', (
    tester,
  ) async {
    // 1. Custom server: protocol comes from its share link.
    final server = CustomServer.fromLink(
      'vless://11111111-2222-3333-4444-555555555555@example.com:443?security=tls#My',
    );
    vpn.customServers.add(server);
    await vpn.selectCustomServer(server);
    await show(tester, const HomeScreen());
    await tester.pump();
    expect(find.textContaining('VLESS · '), findsOneWidget);
    expect(find.textContaining('Xray · '), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());

    // 2. Public server: protocol comes from the candidate metadata (the
    //    backend's share link inside candidates.json).
    vpn
      ..isLocationsLoaded = true
      ..cachedLocations = [
        CountryGroup(
          countryName: next.country,
          countryCode: next.countryCode,
          locations: [
            CityLocation(
              id: next.id,
              city: next.city,
              country: next.country,
              countryCode: next.countryCode,
              protocol: 'Shadowsocks',
            ),
          ],
        ),
      ];
    await vpn.selectLocation(
      const SelectedLocationMeta(
        id: 'next',
        country: 'Germany',
        city: 'Berlin',
        countryCode: 'de',
      ),
    );
    await show(tester, const HomeScreen());
    await tester.pump();
    expect(find.textContaining('Shadowsocks · '), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('custom server active badge follows connectedMeta', (
    tester,
  ) async {
    final active = CustomServer.fromLink(
      'trojan://test-password@active.example:443?security=tls#Active',
    );
    final selected = CustomServer.fromLink(
      'trojan://test-password@next.example:443?security=tls#Next',
    );
    vpn.customServers.addAll([active, selected]);
    await vpn.selectCustomServer(selected);
    bridge
      ..configId = active.id
      ..sessionId = 'active-session'
      ..running = true;
    await vpn.syncStatus();

    await show(tester, const MyServersScreen());

    final activeRow = find
        .ancestor(of: find.text('Active'), matching: find.byType(InkWell))
        .last;
    final nextRow = find
        .ancestor(of: find.text('Next'), matching: find.byType(InkWell))
        .last;
    expect(
      find.descendant(of: activeRow, matching: find.text('ACTIVE')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: nextRow, matching: find.text('ACTIVE')),
      findsNothing,
    );
  });

  testWidgets(
    'closing and reopening add-server dialog keeps the screen alive',
    (tester) async {
      await show(tester, const MyServersScreen());

      await tester.tap(find.text('Add server').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Paste a share link or subscription URL'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('My Servers'), findsOneWidget);
      expect(find.text('Add server'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Add server').first);
      await tester.pumpAndSettle();
      expect(
        find.text('Paste a share link or subscription URL'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final dismissal in ['back', 'barrier']) {
    testWidgets(
      'add-server dialog survives $dismissal dismissal after typing',
      (tester) async {
        await show(tester, const MyServersScreen());
        await tester.tap(find.text('Add server').first);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField),
          'https://example.com/sub',
        );
        await tester.pump();
        expect(find.text('Import subscription'), findsOneWidget);

        if (dismissal == 'back') {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tapAt(const Offset(5, 5));
        }
        await tester.pumpAndSettle();
        expect(find.text('My Servers'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Add server').first);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('clipboard completion after add-server dismissal is ignored', (
    tester,
  ) async {
    final clipboard = Completer<Map<String, dynamic>?>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return clipboard.future;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await show(tester, const MyServersScreen());
    await tester.tap(find.text('Add server').first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate((w) => w is MsIcon && w.data == Ms.contentPaste),
    );
    await tester.pump();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    clipboard.complete({'text': 'https://example.com/sub'});
    await tester.pumpAndSettle();

    expect(find.text('My Servers'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('failed recovery stays visible and retry starts a connection', (
    tester,
  ) async {
    await vpn.selectLocation(old);
    bridge
      ..running = true
      ..configId = old.id
      ..sessionId = 'initial-session';
    await vpn.syncStatus();
    await show(tester, const HomeScreen());
    bridge
      ..running = false
      ..lastError = 'reconnect_failed';
    await vpn.syncStatus();
    await tester.pump();

    final message = I18n().t('errReconnectFailed');
    expect(find.text(message), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    await vpn.syncStatus();
    await tester.pump();
    expect(find.text(message), findsOneWidget);

    vpn.connectImmediately = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(vpn.connectCalls, 1);
    expect(vpn.status, ConnStatus.connected);
    expect(find.text(message), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('dismissed recovery stays hidden after native polling', (
    tester,
  ) async {
    bridge
      ..sessionId = 'tile-failed'
      ..lastError = 'reconnect_failed';
    await show(tester, const HomeScreen());
    await tester.pump();
    expect(find.text(I18n().t('errReconnectFailed')), findsOneWidget);

    await tester.tap(find.text('Dismiss'));
    await tester.pump();
    await vpn.syncStatus();
    await tester.pump();
    expect(find.text(I18n().t('errReconnectFailed')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
