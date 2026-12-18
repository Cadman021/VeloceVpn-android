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
  bool starting = false;
  bool stopping = false;
  String sessionId = '';
  String configId = '';
  int startCalls = 0;
  int stopCalls = 0;
  int cancelCalls = 0;
  Map<String, dynamic>? lastConfig;
  String? lastStopSessionId;
  String? savedCustomServers;
  Completer<bool>? startGate;
  bool ignoreStop = false;
  String lastError = '';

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
    startCalls++;
    lastConfig = xrayConfig;
    this.sessionId = sessionId;
    this.configId = configId;
    lastError = '';
    starting = true;
    stopping = false;
    final gate = startGate;
    if (gate != null) {
      final result = await gate.future;
      starting = false;
      running = result;
      return result;
    }
    running = startResult;
    starting = false;
    return startResult;
  }

  @override
  Future<void> stop({String? sessionId}) async {
    stopCalls++;
    lastStopSessionId = sessionId;
    if (sessionId != null && sessionId != this.sessionId) return;
    if (ignoreStop) return;
    running = false;
    starting = false;
    stopping = false;
  }

  @override
  Future<void> cancelStart(String sessionId) async {
    cancelCalls++;
    if (this.sessionId != sessionId) return;
    starting = false;
    running = false;
  }

  @override
  Future<NativeVpnState> state() async => NativeVpnState(
    sessionId: sessionId,
    configId: configId,
    starting: starting,
    running: running,
    reconnecting: reconnecting,
    stopping: stopping,
    requestGeneration: startCalls + stopCalls,
    lastError: lastError,
    lastRejectedSessionId: '',
    lastRejectedReason: '',
  );

  @override
  Future<bool> status() async => running;

  @override
  Future<bool> isNativeReconnecting() async => reconnecting;

  @override
  Future<Map<String, int>> speed() async => {'downBps': 1000, 'upBps': 500};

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

  test(
    'adblock server error does not fall back to the normal config',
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
    },
  );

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

  test(
    'adblock 404 still fails when the normal config is unavailable',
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
    },
  );

  test(
    'inclusive mode with no apps is rejected before starting Xray',
    () async {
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
    },
  );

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

  test(
    'reconnect failure persists through snapshots until acknowledged',
    () async {
      final bridge = _FakeBridge();
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);
      await vpn.selectLocation(meta);
      await vpn.connect(SplitTunnelingController());
      vpn.markSettingsChanged();
      bridge
        ..running = false
        ..reconnecting = true;
      await vpn.syncStatus();
      bridge
        ..reconnecting = false
        ..lastError = 'reconnect_failed';

      await vpn.syncStatus();
      expect(vpn.status, ConnStatus.disconnected);
      expect(vpn.connectedMeta, isNull);
      expect(vpn.needsReconnect, isFalse);
      expect(vpn.lastErrorKind, VpnErrorKind.reconnectFailed);
      await vpn.syncStatus();
      expect(vpn.lastErrorKind, VpnErrorKind.reconnectFailed);

      vpn.clearError();
      await vpn.syncStatus();
      expect(vpn.lastErrorKind, isNull);
    },
  );

  test(
    'opening Flutter after tile recovery fails surfaces the result',
    () async {
      final bridge = _FakeBridge()
        ..sessionId = 'tile-failed'
        ..configId = meta.id
        ..lastError = 'reconnect_failed';
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);

      await vpn.syncStatus();
      expect(vpn.lastErrorKind, VpnErrorKind.reconnectFailed);
      bridge
        ..sessionId = 'tile-retry'
        ..lastError = ''
        ..running = true;
      await vpn.syncStatus();
      expect(vpn.lastErrorKind, isNull);
      expect(vpn.status, ConnStatus.connected);
      expect(vpn.activeSessionId, 'tile-retry');
    },
  );

  test('choosing a new server acknowledges the old recovery failure', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);
    await vpn.selectLocation(meta);
    await vpn.connect(SplitTunnelingController());
    bridge
      ..running = false
      ..lastError = 'reconnect_failed';
    await vpn.syncStatus();
    expect(vpn.lastErrorKind, VpnErrorKind.reconnectFailed);

    const next = SelectedLocationMeta(
      id: 'berlin-1',
      country: 'Germany',
      city: 'Berlin',
      countryCode: 'de',
    );
    expect(await vpn.switchLocation(next, SplitTunnelingController()), isTrue);
    expect(vpn.selectedMeta?.id, next.id);
    expect(vpn.lastErrorKind, isNull);
    await vpn.syncStatus();
    expect(vpn.lastErrorKind, isNull);
  });

  test(
    'intentional disconnect during recovery has no failure result',
    () async {
      final bridge = _FakeBridge();
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);
      await vpn.selectLocation(meta);
      await vpn.connect(SplitTunnelingController());
      bridge
        ..running = false
        ..reconnecting = true;
      await vpn.syncStatus();

      bridge.reconnecting = false;
      await vpn.disconnect(waitForNative: true);
      await vpn.syncStatus();
      expect(vpn.status, ConnStatus.disconnected);
      expect(vpn.lastErrorKind, isNull);
    },
  );

  test(
    'another session cannot report a recovery failure for the active one',
    () async {
      final bridge = _FakeBridge();
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);
      await vpn.selectLocation(meta);
      await vpn.connect(SplitTunnelingController());
      bridge
        ..sessionId = 'old-session'
        ..running = false
        ..lastError = 'reconnect_failed';

      await vpn.syncStatus();
      await vpn.syncStatus();
      expect(vpn.lastErrorKind, isNull);
    },
  );

  test('custom server connects without the backend', () async {
    const link =
        'vless://11111111-2222-3333-4444-555555555555@example.com:443'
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
    const link =
        'vless://11111111-2222-3333-4444-555555555555@example.com:443'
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
  test(
    'rapid connect requests are serialized and stale starts ignored',
    () async {
      final bridge = _FakeBridge();
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);

      await vpn.selectLocation(meta);
      bridge.startGate = Completer<bool>();
      final first = vpn.connect(SplitTunnelingController());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bridge.startCalls, 1);

      final second = vpn.connect(SplitTunnelingController());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bridge.cancelCalls, 1);

      final gate = bridge.startGate!;
      bridge.startGate = null;
      gate.complete(true);

      expect(await first, isFalse);
      expect(await second, isTrue);
      expect(bridge.startCalls, 2);
      expect(vpn.status, ConnStatus.connected);
      expect(vpn.connectedMeta?.id, meta.id);
      expect(vpn.activeSessionId, bridge.sessionId);
      expect(
        bridge.stopCalls,
        0,
        reason: 'the stale start must not stop the new session',
      );
    },
  );

  test('rapid server switches keep only the newest target', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    await vpn.connect(SplitTunnelingController());
    expect(vpn.status, ConnStatus.connected);

    const berlin = SelectedLocationMeta(
      id: 'berlin-1',
      country: 'Germany',
      city: 'Berlin',
      countryCode: 'de',
    );
    const paris = SelectedLocationMeta(
      id: 'paris-1',
      country: 'France',
      city: 'Paris',
      countryCode: 'fr',
    );

    bridge.startGate = Completer<bool>();
    final berlinFuture = vpn.switchLocation(berlin, SplitTunnelingController());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bridge.startCalls, 2);

    final parisFuture = vpn.switchLocation(paris, SplitTunnelingController());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bridge.cancelCalls, greaterThan(0));

    final gate = bridge.startGate!;
    bridge.startGate = null;
    gate.complete(true);

    expect(await berlinFuture, isFalse);
    expect(await parisFuture, isTrue);
    expect(vpn.selectedMeta?.id, paris.id);
    expect(vpn.connectedMeta?.id, paris.id);
    expect(vpn.status, ConnStatus.connected);
  });

  test('stop timeout keeps connected state and reports stopFailed', () async {
    final bridge = _FakeBridge()..ignoreStop = true;
    final api = _FakeApi();
    final vpn = VpnController(
      api: api,
      bridge: bridge,
      nativeStopTimeout: const Duration(milliseconds: 80),
    );
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    await vpn.connect(SplitTunnelingController());
    final session = vpn.activeSessionId;
    expect(session, isNotNull);

    await vpn.disconnect(waitForNative: true);

    expect(vpn.lastErrorKind, VpnErrorKind.stopFailed);
    expect(vpn.status, ConnStatus.connected);
    expect(vpn.connectedMeta?.id, meta.id);
    expect(vpn.activeSessionId, session);
    expect(bridge.lastStopSessionId, session);
  });

  test('switch queued behind a failed connect still connects', () async {
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    await vpn.selectLocation(meta);
    bridge.startGate = Completer<bool>();
    final first = vpn.connect(SplitTunnelingController());
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(bridge.startCalls, 1);

    const berlin = SelectedLocationMeta(
      id: 'berlin-1',
      country: 'Germany',
      city: 'Berlin',
      countryCode: 'de',
    );
    // Captured while the first attempt is still connecting; by the time this
    // runs the failed attempt has already reset status to disconnected.
    final switched = vpn.switchLocation(berlin, SplitTunnelingController());

    final gate = bridge.startGate!;
    bridge.startGate = null;
    gate.complete(false);

    expect(await first, isFalse);
    expect(await switched, isTrue);
    expect(vpn.status, ConnStatus.connected);
    expect(vpn.connectedMeta?.id, berlin.id);
    expect(bridge.startCalls, 2);
  });

  test('syncStatus derives connectedMeta from the native config id', () async {
    const tileMeta = SelectedLocationMeta(
      id: 'tile-1',
      country: 'Netherlands',
      city: 'Amsterdam',
      countryCode: 'nl',
    );
    final bridge = _FakeBridge();
    final vpn = VpnController(api: _FakeApi(), bridge: bridge);
    addTearDown(vpn.dispose);

    await vpn.selectLocation(meta);
    bridge.running = true;
    bridge.sessionId = 'tile-session';
    bridge.configId = tileMeta.id;

    await vpn.syncStatus();

    expect(vpn.status, ConnStatus.connected);
    expect(vpn.connectedMeta?.id, tileMeta.id);
    expect(vpn.connectedMeta?.id, isNot(meta.id));
    expect(vpn.activeSessionId, 'tile-session');
  });

  test(
    'syncStatus notifies when native changes server without changing status',
    () async {
      final bridge = _FakeBridge();
      final api = _FakeApi();
      final vpn = VpnController(api: api, bridge: bridge);
      addTearDown(vpn.dispose);
      addTearDown(api.dispose);

      await vpn.selectLocation(meta);
      await vpn.connect(SplitTunnelingController());
      final previousTime = DateTime(2020);
      vpn.connectedAt = previousTime;
      var notifications = 0;
      vpn.addListener(() => notifications++);
      bridge
        ..configId = 'tile-next'
        ..sessionId = 'tile-next-session';

      await vpn.syncStatus();

      expect(vpn.status, ConnStatus.connected);
      expect(vpn.connectedMeta?.id, 'tile-next');
      expect(vpn.connectedAt, isNot(previousTime));
      expect(notifications, 1);
      await vpn.syncStatus();
      expect(notifications, 1);
    },
  );

  test('protocol label resolves from custom server, candidates and config', () async {
    SharedPreferences.setMockInitialValues({});
    final bridge = _FakeBridge();
    final api = _FakeApi();
    final vpn = VpnController(api: api, bridge: bridge);
    addTearDown(vpn.dispose);
    addTearDown(api.dispose);

    const publicMeta = SelectedLocationMeta(
      id: 'tehran-1',
      country: 'Iran',
      city: 'Tehran',
      countryCode: 'ir',
    );
    vpn
      ..isLocationsLoaded = true
      ..cachedLocations = [
        CountryGroup(
          countryName: 'Iran',
          countryCode: 'ir',
          locations: [
            CityLocation(
              id: 'tehran-1',
              city: 'Tehran',
              country: 'Iran',
              countryCode: 'ir',
              protocol: 'VMess',
            ),
          ],
        ),
      ];

    // Candidate metadata supplies the protocol for public servers.
    expect(vpn.protocolLabelForMeta(publicMeta), 'VMess');

    // Selecting without a protocol fills it in and persists it.
    await vpn.selectLocation(publicMeta);
    expect(vpn.selectedMeta?.protocol, 'VMess');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('protocol'), 'VMess');

    // Custom servers use their share-link protocol.
    final server = CustomServer.fromLink(
      'trojan://password@example.com:443?security=tls#Custom',
    );
    vpn.customServers.add(server);
    await vpn.selectCustomServer(server);
    expect(vpn.protocolLabelForMeta(vpn.selectedMeta), 'Trojan');
    expect(prefs.getString('protocol'), 'Trojan');
  });
}
