import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:veloce_vpn/controllers/split_tunneling_controller.dart';
import 'package:veloce_vpn/controllers/vpn_controller.dart';
import 'package:veloce_vpn/services/api_service.dart';
import 'package:veloce_vpn/services/custom_server.dart';
import 'package:veloce_vpn/services/models.dart';

class _FakeApi extends ApiService {
  _FakeApi({this.normalError, this.adblockError});

  final Object? normalError;
  final Object? adblockError;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> fetchXrayConfig(
    String configId, {
    bool adblock = false,
  }) async {
    calls++;
    if (adblock && adblockError != null) throw adblockError!;
    if (!adblock && normalError != null) throw normalError!;
    return {
      'outbounds': [
        {'tag': 'proxy', 'protocol': 'freedom'},
      ],
    };
  }
}

class _FakeBridge extends NativeVpnBridge {
  _FakeBridge({this.startResult = true});

  bool startResult;
  bool running = false;
  bool reconnecting = false;
  int startCalls = 0;
  Map<String, dynamic>? lastConfig;
  String? savedCustomServers;

  @override
  Future<bool> start({
    required Map<String, dynamic> xrayConfig,
    required int localSocksPort,
    required bool splitEnabled,
    required String splitMode,
    required List<String> selectedApps,
    required List<String> excludedIps,
  }) async {
    startCalls++;
    lastConfig = xrayConfig;
    running = startResult;
    return startResult;
  }

  @override
  Future<void> stop() async {
    running = false;
  }

  @override
  Future<bool> status() async => running;

  @override
  Future<bool> isNativeReconnecting() async => reconnecting;

  @override
  Future<Map<String, int>> speed() async =>
      {'downBps': 1000, 'upBps': 500};

  @override
  Future<String?> loadCustomServers() async => savedCustomServers;

  @override
  Future<void> saveCustomServers(String payload) async {
    savedCustomServers = payload;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const meta = SelectedLocationMeta(
    id: 'tehran-1',
    country: 'Iran',
    city: 'Tehran',
    countryCode: 'ir',
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('connect succeeds and records the connected server', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isTrue);
    expect(vpn.status, ConnStatus.connected);
    expect(vpn.connectedMeta?.id, meta.id);
    expect(bridge.startCalls, 1);
  });

  test('config download failure is surfaced', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi(normalError: Exception('normal_missing'));
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isFalse);
    expect(vpn.status, ConnStatus.disconnected);
    expect(vpn.lastErrorKind, VpnErrorKind.configFailed);
    expect(bridge.startCalls, 0);
  });

  test('adblock 404 falls back and shows a persistent notice', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi(
      adblockError: const ApiHttpException(404, '/tehran-1.adblock.json'),
    );
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    vpn.adblockOn = true;
    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isTrue);
    expect(vpn.adblockFallbackUsed, isTrue);
    expect(vpn.status, ConnStatus.connected);
    expect(api.calls, 2);

    vpn.dismissAdblockFallback();
    expect(vpn.adblockFallbackUsed, isFalse);
  });

  test('adblock server error does not fall back to the normal config',
      () async {
    final bridge = _FakeBridge();
    final api = _FakeApi(
      adblockError: const ApiHttpException(500, '/tehran-1.adblock.json'),
    );
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    vpn.adblockOn = true;
    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isFalse);
    expect(vpn.status, ConnStatus.disconnected);
    expect(vpn.lastErrorKind, VpnErrorKind.adblockFailed);
    expect(vpn.adblockFallbackUsed, isFalse);
    expect(api.calls, 1);
    expect(bridge.startCalls, 0);
  });

  test('adblock timeout does not fall back to the normal config', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi(adblockError: TimeoutException('timeout'));
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    vpn.adblockOn = true;
    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isFalse);
    expect(vpn.lastErrorKind, VpnErrorKind.adblockFailed);
    expect(vpn.adblockFallbackUsed, isFalse);
    expect(api.calls, 1);
    expect(bridge.startCalls, 0);
  });

  test('adblock 404 still fails when the normal config is unavailable',
      () async {
    final bridge = _FakeBridge();
    final api = _FakeApi(
      adblockError: const ApiHttpException(404, '/tehran-1.adblock.json'),
      normalError: Exception('normal_missing'),
    );
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    vpn.adblockOn = true;
    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isFalse);
    expect(vpn.lastErrorKind, VpnErrorKind.configFailed);
    expect(vpn.adblockFallbackUsed, isFalse);
    expect(api.calls, 2);
    expect(bridge.startCalls, 0);
  });

  test('inclusive mode with no apps is rejected before starting Xray', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    final split = SplitTunnelingController()
      ..isEnabled = true
      ..mode = 'inclusive';
    await vpn.selectLocation(meta);
    final ok = await vpn.connect(split);

    expect(ok, isFalse);
    expect(vpn.lastErrorKind, VpnErrorKind.emptyInclusiveSelection);
    expect(bridge.startCalls, 0);
  });

  test('permission denial maps to permissionDenied', () async {
    final bridge = _FakeBridge(startResult: false);
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isFalse);
    expect(vpn.lastErrorKind, VpnErrorKind.permissionDenied);
  });

  test('syncStatus follows the native service', () async {
    final bridge = _FakeBridge();
    final vpn = VpnController(api: _FakeApi(), bridge: bridge);
    addTearDown(vpn.dispose);

    bridge.running = true;
    await vpn.syncStatus();
    expect(vpn.status, ConnStatus.connected);

    bridge.running = false;
    bridge.reconnecting = true;
    await vpn.syncStatus();
    expect(vpn.status, ConnStatus.reconnecting);

    bridge.reconnecting = false;
    await vpn.syncStatus();
    expect(vpn.status, ConnStatus.disconnected);
  });

  test('custom server connects without the backend', () async {
    const link = 'vless://11111111-2222-3333-4444-555555555555@example.com:443'
        '?security=tls&type=ws&path=%2Fws#Home';
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    final server = CustomServer.fromLink(link);
    vpn.customServers.add(server);
    await vpn.selectCustomServer(server);
    final ok = await vpn.connect(SplitTunnelingController());

    expect(ok, isTrue);
    expect(api.calls, 0);
    expect(bridge.startCalls, 1);
    expect(bridge.lastConfig?['outbounds'][0]['tag'], 'proxy');
  });

  test('importing custom servers skips duplicates and bad links', () async {
    const link = 'vless://11111111-2222-3333-4444-555555555555@example.com:443'
        '?security=tls&type=tcp#Home';
    final bridge = _FakeBridge();
    final vpn = VpnController(api: _FakeApi(), bridge: bridge);
    addTearDown(vpn.dispose);

    final result = await vpn.importCustomServers([link, link, 'not-a-link']);

    expect(result.added, 1);
    expect(result.duplicates, 1);
    expect(result.failed, 1);
    expect(vpn.customServers, hasLength(1));
    expect(bridge.savedCustomServers, contains('custom-'));
  });

  test('switching location disconnects and reconnects', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    await vpn.connect(SplitTunnelingController());
    expect(vpn.status, ConnStatus.connected);

    const next = SelectedLocationMeta(
      id: 'berlin-1',
      country: 'Germany',
      city: 'Berlin',
      countryCode: 'de',
    );
    final ok = await vpn.switchLocation(next, SplitTunnelingController());

    expect(ok, isTrue);
    expect(vpn.selectedMeta?.id, next.id);
    expect(vpn.connectedMeta?.id, next.id);
    expect(bridge.startCalls, 2);
  });
}
