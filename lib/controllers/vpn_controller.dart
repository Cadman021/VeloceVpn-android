import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/api_service.dart';
import '../services/custom_server.dart';
import '../services/models.dart';
import '../services/share_link_parser.dart';
import 'split_tunneling_controller.dart';

class NativeVpnState {
  const NativeVpnState({
    required this.sessionId,
    required this.configId,
    required this.starting,
    required this.running,
    required this.reconnecting,
    required this.stopping,
    required this.requestGeneration,
    required this.lastError,
    required this.lastRejectedSessionId,
    required this.lastRejectedReason,
  });

  factory NativeVpnState.fromMap(Map<String, dynamic> map) => NativeVpnState(
    sessionId: map['sessionId'] as String? ?? '',
    configId: map['configId'] as String? ?? '',
    starting: map['starting'] as bool? ?? false,
    running: map['running'] as bool? ?? false,
    reconnecting: map['reconnecting'] as bool? ?? false,
    stopping: map['stopping'] as bool? ?? false,
    requestGeneration: (map['requestGeneration'] as num?)?.toInt() ?? 0,
    lastError: map['lastError'] as String? ?? '',
    lastRejectedSessionId: map['lastRejectedSessionId'] as String? ?? '',
    lastRejectedReason: map['lastRejectedReason'] as String? ?? '',
  );

  final String sessionId;
  final String configId;
  final bool starting;
  final bool running;
  final bool reconnecting;
  final bool stopping;
  final int requestGeneration;
  final String lastError;
  final String lastRejectedSessionId;
  final String lastRejectedReason;

  bool get isIdle => !starting && !running && !reconnecting && !stopping;
}

class NativeVpnBridge {
  static const _channel = MethodChannel('com.cadman.veloce/control');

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
    final result = await _channel.invokeMethod<bool>('start', {
      'sessionId': sessionId,
      'configId': configId,
      'xrayConfigJson': jsonEncode(xrayConfig),
      'localSocksPort': localSocksPort,
      'splitEnabled': splitEnabled,
      'splitMode': splitMode,
      'selectedApps': selectedApps,
      'excludedIps': excludedIps,
    });
    return result ?? false;
  }

  Future<void> stop({String? sessionId}) {
    final args = <String, dynamic>{};
    if (sessionId != null) args['sessionId'] = sessionId;
    return _channel.invokeMethod('stop', args);
  }

  Future<void> cancelStart(String sessionId) =>
      _channel.invokeMethod('cancelStart', {'sessionId': sessionId});

  Future<NativeVpnState> state() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('state');
    return NativeVpnState.fromMap(result ?? const {});
  }

  Future<bool> status() async => (await state()).running;

  Future<bool> isNativeReconnecting() async => (await state()).reconnecting;

  Future<Map<String, dynamic>> diagnostics() async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'diagnostics',
    );
    return result ?? const {};
  }

  Future<int?> testPing(Map<String, dynamic> xrayConfig) async {
    final result = await _channel.invokeMethod<int>('testPing', {
      'xrayConfigJson': jsonEncode(xrayConfig),
    });
    return result;
  }

  Future<String?> loadCustomServers() =>
      _channel.invokeMethod<String>('loadCustomServers');

  Future<void> saveCustomServers(String payload) =>
      _channel.invokeMethod('saveCustomServers', {'json': payload});

  Future<void> clearCustomServers() =>
      _channel.invokeMethod('clearCustomServers');

  Future<void> clearStoredConfig() =>
      _channel.invokeMethod('clearStoredConfig');

  Future<void> setAutoConnectOnBoot(bool enabled) =>
      _channel.invokeMethod('setAutoConnectOnBoot', {'enabled': enabled});

  /// Sample of the tunnel counters. `source` is 1 when the counters came from
  /// Xray and 0 when native has no tunnel counter (the UI must then not show
  /// a speed instead of a misleading `0 B/s`).
  Future<Map<String, int>> speed() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('speed');
    return {
      'downBps': (result?['downBps'] as num?)?.toInt() ?? 0,
      'upBps': (result?['upBps'] as num?)?.toInt() ?? 0,
      'source': (result?['source'] as num?)?.toInt() ?? 0,
    };
  }
}

enum ConnStatus { disconnected, connecting, connected, reconnecting, switching }

/// نوع خطای قابل نمایش به کاربر در مرحله‌ی اتصال.
enum VpnErrorKind {
  configFailed,
  adblockFailed,
  permissionDenied,
  startFailed,
  stopFailed,
  reconnectFailed,
  emptyInclusiveSelection,
  unknown,
}

class VpnController extends ChangeNotifier with WidgetsBindingObserver {
  VpnController({
    ApiService? api,
    NativeVpnBridge? bridge,
    this.nativeStopTimeout = const Duration(seconds: 6),
  }) : api = api ?? ApiService(),
       bridge = bridge ?? NativeVpnBridge();

  final NativeVpnBridge bridge;
  final ApiService api;
  final Duration nativeStopTimeout;

  ConnStatus status = ConnStatus.disconnected;
  SelectedLocationMeta? selectedMeta;

  /// سروری که تونل واقعاً با آن بالا آمده است. ممکن است با [selectedMeta]
  /// فرق داشته باشد (مثلاً کاربر سرور جدید را انتخاب کرده ولی هنوز reconnect
  /// انجام نشده است).
  SelectedLocationMeta? connectedMeta;

  bool get hasActiveConnection => status != ConnStatus.disconnected;

  bool adblockOn = false;
  DateTime? connectedAt;

  /// آخرین خطای اتصال برای نمایش در UI (null یعنی خطایی نیست).
  VpnErrorKind? lastErrorKind;

  /// پیام اختیاری از لایه‌ی ناتیو (مثلاً دلیل شکست Xray).
  String? lastErrorDetail;

  /// اگر تنظیماتی مثل adblock یا split tunneling بعد از اتصال عوض شود،
  /// تا reconnect بعدی اعمال نمی‌شود.
  bool needsReconnect = false;

  /// اگر کانفیگ adblock در دسترس نبود و از کانفیگ عادی استفاده شد.
  bool adblockFallbackUsed = false;

  List<CountryGroup> cachedLocations = [];
  bool isLocationsLoaded = false;
  bool isLoadingLocations = false;
  bool loadFailed = false;

  /// لیست نمایش‌داده‌شده از کش محلی است و ممکن است قدیمی باشد.
  bool usingCachedLocations = false;

  final Set<String> favoriteIds = {};
  final List<SelectedLocationMeta> recentLocations = [];

  /// سرورهای شخصی کاربر (لینک‌های VLESS/VMess/Trojan/Shadowsocks).
  final List<CustomServer> customServers = [];

  bool autoConnectOnLaunch = false;
  bool autoConnectOnBoot = false;

  final _statusController = StreamController<ConnStatus>.broadcast();
  Stream<ConnStatus> get statusStream => _statusController.stream;

  static const int _localSocksPort = 10808;
  static const String _cachedCandidatesKey = 'cachedCandidatesV1';

  Timer? _statusTimer;
  bool _disposed = false;
  bool _launchAutoConnectUsed = false;
  bool _observerAdded = false;

  // Every connect/disconnect/switch runs through one serial queue. Enqueuing a
  // newer operation bumps the epoch, so stale work can no longer mutate state.
  Future<void> _operationTail = Future<void>.value();
  int _operationEpoch = 0;
  int? _runningOperationEpoch;
  String? _runningOperationSessionId;
  String? _activeSessionId;
  int _sessionCounter = 0;
  String? _lastStopError;
  String? _handledReconnectFailureSessionId;

  bool get _operationInFlight => _runningOperationEpoch != null;

  String? get activeSessionId => _activeSessionId;

  String _newSessionId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_sessionCounter++}';

  bool _isCurrent(int epoch) => !_disposed && epoch == _operationEpoch;

  Future<void> initPreferences() async {
    WidgetsBinding.instance.addObserver(this);
    _observerAdded = true;
    final prefs = await SharedPreferences.getInstance();

    final id = prefs.getString('selectedConfigId');
    if (id != null) {
      selectedMeta = SelectedLocationMeta(
        id: id,
        country: prefs.getString('countryName') ?? '',
        city: prefs.getString('cityName') ?? '',
        countryCode: prefs.getString('countryCode') ?? '',
        protocol: prefs.getString('protocol') ?? _protocolFromCandidates(id),
      );
    }
    adblockOn = prefs.getBool('adblockEnabled') ?? false;

    final favList = prefs.getStringList('favoriteConfigIds') ?? [];
    favoriteIds.addAll(favList);

    final recentRaw = prefs.getStringList('recentLocationsList') ?? [];
    recentLocations.clear();
    for (final str in recentRaw) {
      try {
        recentLocations.add(SelectedLocationMeta.fromJson(jsonDecode(str)));
      } catch (_) {
        // Ignore a corrupt preference entry instead of failing app startup.
      }
    }

    autoConnectOnLaunch = prefs.getBool('autoConnectOnLaunch') ?? false;
    autoConnectOnBoot = prefs.getBool('autoConnectOnBoot') ?? false;
    await _loadCustomServers();

    // The Quick Settings tile can start/stop the tunnel while Flutter is
    // closed. Keep the Dart state in sync with the native service.
    await syncStatus();
    _startStatusTimer();
  }

  void _startStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => syncStatus(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      syncStatus();
      _startStatusTimer();
    } else {
      // No need to poll the platform channel while the app is in the
      // background; the service keeps running independently.
      _statusTimer?.cancel();
      _statusTimer = null;
    }
  }

  Future<bool> preloadLocations({bool force = false}) async {
    if (isLocationsLoaded && !force && cachedLocations.isNotEmpty) return true;
    if (isLoadingLocations && !force) return false;

    isLoadingLocations = true;
    notifyListeners();

    try {
      final groups = await api.fetchCandidates();
      cachedLocations = groups;
      isLocationsLoaded = true;
      loadFailed = false;
      usingCachedLocations = false;
      await _saveCachedCandidates(groups);
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('[Preload Locations Error]: $e');
      final cached = await _readCachedCandidates();
      if (cached != null && cached.isNotEmpty) {
        cachedLocations = cached;
        isLocationsLoaded = true;
        loadFailed = false;
        usingCachedLocations = true;
        notifyListeners();
        return true;
      }
      loadFailed = true;
      usingCachedLocations = false;
      return false;
    } finally {
      isLoadingLocations = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _saveCachedCandidates(List<CountryGroup> groups) async {
    try {
      final flat = <Map<String, dynamic>>[];
      for (final group in groups) {
        for (final loc in group.locations) {
          flat.add(loc.toJson());
        }
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedCandidatesKey, jsonEncode(flat));
    } catch (e) {
      debugPrint('[Cache Locations] save failed: $e');
    }
  }

  Future<List<CountryGroup>?> _readCachedCandidates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cachedCandidatesKey);
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;

      final grouped = <String, CountryGroup>{};
      for (final item in decoded) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = map['id'];
        final countryCode = map['countryCode'];
        if (id is! String || countryCode is! String) continue;
        final loc = CityLocation.fromJson(map);
        grouped.putIfAbsent(
          countryCode,
          () => CountryGroup(
            countryName: loc.country,
            countryCode: countryCode,
            locations: [],
          ),
        );
        grouped[countryCode]!.locations.add(loc);
      }
      return grouped.values.toList()
        ..sort((a, b) => a.countryName.compareTo(b.countryName));
    } catch (e) {
      debugPrint('[Cache Locations] read failed: $e');
      return null;
    }
  }

  Future<void> toggleFavorite(String configId) async {
    if (favoriteIds.contains(configId)) {
      favoriteIds.remove(configId);
    } else {
      favoriteIds.add(configId);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('favoriteConfigIds', favoriteIds.toList());
    notifyListeners();
  }

  Future<void> _recordRecent(SelectedLocationMeta meta) async {
    recentLocations.removeWhere((r) => r.id == meta.id);
    recentLocations.insert(0, meta);
    if (recentLocations.length > 5) {
      recentLocations.removeRange(5, recentLocations.length);
    }
    final prefs = await SharedPreferences.getInstance();
    final list = recentLocations.map((r) => jsonEncode(r.toJson())).toList();
    await prefs.setStringList('recentLocationsList', list);
  }

  Future<void> selectLocation(SelectedLocationMeta meta) async {
    // Fill the protocol from the candidate list or the custom server when the
    // caller only knows id/location.
    final protocol = meta.protocol ?? protocolLabelForMeta(meta);
    selectedMeta = protocol == null || protocol == meta.protocol
        ? meta
        : SelectedLocationMeta(
            id: meta.id,
            country: meta.country,
            city: meta.city,
            countryCode: meta.countryCode,
            protocol: protocol,
          );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selectedConfigId', meta.id);
    await prefs.setString('countryName', meta.country);
    await prefs.setString('cityName', meta.city);
    await prefs.setString('countryCode', meta.countryCode);
    final p = selectedMeta?.protocol;
    if (p != null && p.isNotEmpty) {
      await prefs.setString('protocol', p);
    } else {
      await prefs.remove('protocol');
    }
    notifyListeners();
  }

  /// Protocol label for a server selected straight from the candidate list.
  String? _protocolFromCandidates(String id) {
    for (final group in cachedLocations) {
      for (final loc in group.locations) {
        if (loc.id == id) return loc.protocol;
      }
    }
    return null;
  }

  /// Display label of the config type for [meta]: custom servers use their
  /// share-link protocol; public servers use the backend candidate metadata
  /// (or the last resolved protocol for the active connection).
  String? protocolLabelForMeta(SelectedLocationMeta? meta) {
    if (meta == null) return null;
    final custom = customServerById(meta.id);
    if (custom != null) return custom.protocol.label;
    if (meta.protocol != null && meta.protocol!.isNotEmpty) return meta.protocol;
    return _protocolFromCandidates(meta.id) ?? _resolvedProtocols[meta.id];
  }

  /// Protocol labels learned from downloaded configs (e.g. when the candidate
  /// list did not carry a share link for the server).
  final Map<String, String> _resolvedProtocols = {};

  static const Map<String, String> _outboundProtocolLabels = {
    'vless': 'VLESS',
    'vmess': 'VMess',
    'trojan': 'Trojan',
    'shadowsocks': 'Shadowsocks',
  };

  /// Remembers the protocol of a downloaded public config and propagates it
  /// to the active selection so the home screen can show it.
  void _rememberProtocol(String id, Map<String, dynamic> config) {
    final label = _protocolFromConfig(config);
    if (label == null) return;
    _resolvedProtocols[id] = label;
    if (selectedMeta?.id == id && selectedMeta?.protocol != label) {
      final meta = selectedMeta!;
      selectedMeta = SelectedLocationMeta(
        id: meta.id,
        country: meta.country,
        city: meta.city,
        countryCode: meta.countryCode,
        protocol: label,
      );
    }
  }

  String? _protocolFromConfig(Map<String, dynamic> config) {
    final outbounds = config['outbounds'];
    if (outbounds is! List) return null;
    for (final outbound in outbounds) {
      if (outbound is! Map) continue;
      if (outbound['tag'] != null && outbound['tag'] != 'proxy') continue;
      final p = outbound['protocol']?.toString().toLowerCase();
      if (p != null && _outboundProtocolLabels.containsKey(p)) {
        return _outboundProtocolLabels[p];
      }
    }
    return null;
  }

  /// Runs [operation] after every previously queued transition. A newer
  /// enqueue invalidates the older epoch and cancels its native startup, so
  /// rapid connect/switch taps cannot interleave start/stop calls.
  Future<T> _enqueue<T>({
    required Future<T> Function(int epoch) operation,
    required T cancelled,
  }) {
    final epoch = ++_operationEpoch;
    final previous = _operationTail;
    final previousEpoch = _runningOperationEpoch;
    final previousSession = _runningOperationSessionId;
    final completer = Completer<T>();

    _operationTail = () async {
      try {
        await previous;
      } catch (_) {
        // A failed operation must not poison the queue.
      }
      if (!_isCurrent(epoch)) {
        completer.complete(cancelled);
        return;
      }
      _runningOperationEpoch = epoch;
      try {
        completer.complete(await operation(epoch));
      } catch (e, stack) {
        completer.completeError(e, stack);
      } finally {
        if (_runningOperationEpoch == epoch) {
          _runningOperationEpoch = null;
          _runningOperationSessionId = null;
        }
      }
    }();
    _operationTail = _operationTail.catchError((_) {});

    if (previousEpoch != null && previousEpoch != epoch) {
      final sessionId = previousSession;
      if (sessionId != null) {
        // The native side ignores this unless that exact session is still
        // starting; a session that already connected is left alone.
        unawaited(bridge.cancelStart(sessionId).catchError((_) {}));
      }
    }
    return completer.future;
  }

  /// انتخاب لوکیشن جدید در حالی که تونل فعال است: اتصال فعلی را می‌بندد،
  /// انتخاب جدید را ذخیره می‌کند و با همان تنظیمات دوباره وصل می‌شود.
  Future<bool> switchLocation(
    SelectedLocationMeta meta,
    SplitTunnelingController split,
  ) {
    // Captured now, not when the queued operation starts: if an earlier
    // attempt fails while this request waits, this one must still try.
    final wasActive = hasActiveConnection;
    return _enqueue(
      cancelled: false,
      operation: (epoch) async {
        await selectLocation(meta);
        if (!_isCurrent(epoch)) return false;
        if (lastErrorKind == VpnErrorKind.reconnectFailed) clearError();
        if (!wasActive) return true;

        _setStatus(ConnStatus.switching);
        if (!await _stopNative(epoch, waitForNative: true)) {
          if (_isCurrent(epoch)) _failStop();
          return false;
        }
        if (!_isCurrent(epoch)) return false;
        return _connectInternal(split, epoch);
      },
    );
  }

  Future<bool> reconnect(SplitTunnelingController split) {
    return _enqueue(
      cancelled: false,
      operation: (epoch) async {
        if (!_isCurrent(epoch) || selectedMeta == null) return false;
        final wasActive =
            status == ConnStatus.connected ||
            status == ConnStatus.connecting ||
            status == ConnStatus.reconnecting ||
            status == ConnStatus.switching;
        _setStatus(ConnStatus.switching);
        if (wasActive && !await _stopNative(epoch, waitForNative: true)) {
          if (_isCurrent(epoch)) _failStop();
          return false;
        }
        if (!_isCurrent(epoch)) return false;
        return _connectInternal(split, epoch);
      },
    );
  }

  /// بعد از تغییر تنظیماتی که فقط با reconnect اعمال می‌شوند صدا زده می‌شود.
  void markSettingsChanged() {
    if (status == ConnStatus.connected ||
        status == ConnStatus.connecting ||
        status == ConnStatus.reconnecting) {
      needsReconnect = true;
      notifyListeners();
    }
  }

  Future<void> pingLocationsInParallel(
    List<CityLocation> locs, {
    int concurrency = 4,
    required void Function(CityLocation) onProgress,
  }) async {
    int cursor = 0;
    Future<void> worker() async {
      while (!_disposed && cursor < locs.length) {
        final currentIdx = cursor++;
        final loc = locs[currentIdx];
        final ms = await pingLocation(loc.id);
        if (_disposed) return;
        loc.ping = ms;
        loc.unreachable = (ms == null);
        onProgress(loc);
      }
    }

    final workerCount = concurrency.clamp(1, locs.isEmpty ? 1 : locs.length);
    final workers = List.generate(workerCount, (_) => worker());
    await Future.wait(workers);
    if (!_disposed) notifyListeners();
  }

  CityLocation? getOptimalLocation() {
    CityLocation? best;
    for (final group in cachedLocations) {
      for (final loc in group.locations) {
        if (loc.ping != null && loc.ping! > 0 && !loc.unreachable) {
          if (best == null || loc.ping! < (best.ping ?? 99999)) {
            best = loc;
          }
        }
      }
    }
    return best;
  }

  /// متد اتصال که تنظیمات SplitTunnelingController را به لایه ناتیو ارسال می‌کند
  Future<bool> connect(SplitTunnelingController splitController) {
    return _enqueue(
      cancelled: false,
      operation: (epoch) => _connectInternal(splitController, epoch),
    );
  }

  Future<bool> _connectInternal(
    SplitTunnelingController splitController,
    int epoch,
  ) async {
    if (!_isCurrent(epoch) || selectedMeta == null) return false;
    if (status == ConnStatus.connected && _activeSessionId != null) return true;

    final target = selectedMeta!;
    lastErrorKind = null;
    lastErrorDetail = null;
    adblockFallbackUsed = false;

    if (splitController.isEnabled &&
        splitController.mode == 'inclusive' &&
        splitController.selectedPackages.isEmpty) {
      _fail(VpnErrorKind.emptyInclusiveSelection, null);
      return false;
    }

    final sessionId = _newSessionId();
    _activeSessionId = sessionId;
    _runningOperationSessionId = sessionId;
    _setStatus(ConnStatus.connecting);

    var usedAdblockFallback = false;
    try {
      Map<String, dynamic> xrayConfig;
      final custom = customServerById(target.id);
      if (target.id.startsWith(CustomServer.idPrefix)) {
        // A custom server carries its own outbound; the backend only serves
        // the shared server list. Ad-block is not available for these.
        if (custom == null) {
          _fail(VpnErrorKind.configFailed, 'custom_server_missing');
          return false;
        }
        xrayConfig = custom.buildConfig();
      } else {
        try {
          xrayConfig = await api.fetchXrayConfig(target.id, adblock: adblockOn);
          _rememberProtocol(target.id, xrayConfig);
        } on ApiHttpException catch (e) {
          debugPrint('[Connect] config download failed: $e');
          if (!_isCurrent(epoch)) return false;
          if (!adblockOn) {
            _fail(VpnErrorKind.configFailed, null);
            return false;
          }

          // Only a missing AdBlock variant is safe to replace with the normal
          // config. Abort on timeouts, network errors and other HTTP failures
          // so the tunnel never silently loses ad filtering.
          if (e.statusCode != 404) {
            _fail(VpnErrorKind.adblockFailed, 'http_${e.statusCode}');
            return false;
          }

          try {
            xrayConfig = await api.fetchXrayConfig(target.id);
            usedAdblockFallback = true;
          } catch (fallbackError) {
            debugPrint('[Connect] adblock fallback failed: $fallbackError');
            if (!_isCurrent(epoch)) return false;
            _fail(VpnErrorKind.configFailed, null);
            return false;
          }
        } catch (e) {
          debugPrint('[Connect] adblock config download failed: $e');
          if (!_isCurrent(epoch)) return false;
          if (!adblockOn) {
            _fail(VpnErrorKind.configFailed, null);
            return false;
          }
          _fail(VpnErrorKind.adblockFailed, 'network');
          return false;
        }
      }

      if (!_isCurrent(epoch)) return false;
      final ok = await bridge.start(
        sessionId: sessionId,
        configId: target.id,
        xrayConfig: xrayConfig,
        localSocksPort: _localSocksPort,
        splitEnabled: splitController.isEnabled,
        splitMode: splitController.mode,
        selectedApps: splitController.selectedPackages,
        excludedIps: splitController.excludedIpsDomains,
      );
      if (!_isCurrent(epoch)) return false;

      if (ok) {
        status = ConnStatus.connected;
        connectedMeta = target;
        connectedAt = DateTime.now();
        needsReconnect = false;
        adblockFallbackUsed = usedAdblockFallback;
        await _recordRecent(target);
        if (!_isCurrent(epoch)) return false;
        lastErrorKind = null;
        lastErrorDetail = null;
        _statusController.add(status);
        notifyListeners();
        return true;
      }

      // کاربر مجوز VPN را رد کرده است (ناتیو در این حالت false برمی‌گرداند).
      _fail(VpnErrorKind.permissionDenied, null);
      return false;
    } on PlatformException catch (e) {
      debugPrint('[Connect] native error ${e.code}: ${e.message}');
      if (!_isCurrent(epoch)) return false;
      final startFailure =
          e.code == 'vpn_start_failed' ||
          e.code == 'vpn_start_superseded' ||
          e.code == 'vpn_start_timeout';
      _fail(
        startFailure ? VpnErrorKind.startFailed : VpnErrorKind.unknown,
        e.message,
      );
      return false;
    } catch (e) {
      debugPrint('[Connect Error]: $e');
      if (!_isCurrent(epoch)) return false;
      _fail(VpnErrorKind.unknown, e.toString());
      return false;
    }
  }

  void _fail(VpnErrorKind kind, String? detail) {
    lastErrorKind = kind;
    lastErrorDetail = detail;
    _activeSessionId = null;
    status = ConnStatus.disconnected;
    connectedMeta = null;
    connectedAt = null;
    needsReconnect = false;
    adblockFallbackUsed = false;
    _statusController.add(status);
    if (!_disposed) notifyListeners();
  }

  /// Acknowledge a displayed error without replaying it on the next snapshot.
  void clearError() {
    if (lastErrorKind == null) return;
    lastErrorKind = null;
    lastErrorDetail = null;
    notifyListeners();
  }

  /// پنهان کردن هشدار fallback پس از این‌که کاربر آن را دید.
  void dismissAdblockFallback() {
    if (!adblockFallbackUsed) return;
    adblockFallbackUsed = false;
    notifyListeners();
  }

  Future<void> disconnect({bool waitForNative = false}) async {
    await _enqueue<bool>(
      cancelled: false,
      operation: (epoch) =>
          _disconnectInternal(epoch, waitForNative: waitForNative),
    );
  }

  Future<bool> _disconnectInternal(
    int epoch, {
    required bool waitForNative,
  }) async {
    if (!_isCurrent(epoch)) return false;
    final sessionId = _activeSessionId;
    final alreadyIdle =
        sessionId == null &&
        status != ConnStatus.connected &&
        status != ConnStatus.reconnecting &&
        status != ConnStatus.switching;
    if (alreadyIdle) {
      _setDisconnected();
      return true;
    }

    if (!await _stopNative(epoch, waitForNative: waitForNative)) {
      if (_isCurrent(epoch)) _failStop();
      return false;
    }
    if (!_isCurrent(epoch)) return false;
    _setDisconnected();
    return true;
  }

  /// Sends a stop targeted at the session that owns the tunnel. Returns false
  /// for a native error, a stale-session rejection, or a stop that did not
  /// finish within [nativeStopTimeout].
  Future<bool> _stopNative(int epoch, {required bool waitForNative}) async {
    final sessionId = _activeSessionId;
    _lastStopError = null;
    try {
      await bridge.stop(sessionId: sessionId);
    } catch (e) {
      debugPrint('[Disconnect] native stop failed: $e');
      _lastStopError = e.toString();
      return false;
    }
    if (!_isCurrent(epoch)) return false;
    if (!waitForNative) return true;

    final stopped = await _waitForNativeStopped();
    if (!stopped) _lastStopError = 'timeout';
    return stopped;
  }

  Future<bool> _waitForNativeStopped() async {
    final deadline = DateTime.now().add(nativeStopTimeout);
    while (DateTime.now().isBefore(deadline)) {
      if (_disposed) return false;
      try {
        final state = await bridge.state();
        if (!state.starting &&
            !state.running &&
            !state.reconnecting &&
            !state.stopping) {
          return true;
        }
      } catch (e) {
        debugPrint('[Disconnect] native state failed: $e');
        return false;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return false;
  }

  void _setStatus(ConnStatus next) {
    if (status == next) return;
    status = next;
    _statusController.add(next);
    if (!_disposed) notifyListeners();
  }

  void _setDisconnected() {
    _activeSessionId = null;
    final changed =
        status != ConnStatus.disconnected ||
        connectedMeta != null ||
        connectedAt != null ||
        lastErrorKind != null;
    status = ConnStatus.disconnected;
    connectedMeta = null;
    connectedAt = null;
    needsReconnect = false;
    adblockFallbackUsed = false;
    lastErrorKind = null;
    lastErrorDetail = null;
    if (changed) {
      _statusController.add(status);
      if (!_disposed) notifyListeners();
    }
  }

  /// The tunnel is still up (or may be); keep the connected session visible and
  /// report the failed stop instead of silently pretending it disconnected.
  void _failStop() {
    lastErrorKind = VpnErrorKind.stopFailed;
    lastErrorDetail = _lastStopError;
    if (status == ConnStatus.switching || status == ConnStatus.connecting) {
      status = ConnStatus.connected;
    }
    _statusController.add(status);
    if (!_disposed) notifyListeners();
  }

  /// وضعیت native را می‌خواند تا start/stop از tile یا notification هم در
  /// UI منعکس شود. این متد به‌صورت دوره‌ای هم اجرا می‌شود.
  Future<void> syncStatus() async {
    if (_disposed || _operationInFlight) return;
    final NativeVpnState state;
    try {
      state = await bridge.state();
    } catch (_) {
      return;
    }
    if (_disposed || _operationInFlight) return;

    if (state.running || state.reconnecting) {
      final previousSession = _activeSessionId;
      final previousConfig = connectedMeta?.id;
      _activeSessionId = state.sessionId.isEmpty ? null : state.sessionId;
      connectedMeta = _metaForConfigId(state.configId);
      final sessionChanged =
          previousSession != _activeSessionId ||
          previousConfig != connectedMeta?.id;
      final recovered = lastErrorKind == VpnErrorKind.reconnectFailed;
      if (recovered) {
        lastErrorKind = null;
        lastErrorDetail = null;
      }
      if (sessionChanged) connectedAt = null;
      connectedAt ??= DateTime.now();
      final next = state.running
          ? ConnStatus.connected
          : ConnStatus.reconnecting;
      if (status != next) {
        _setStatus(next);
      } else if (sessionChanged || recovered) {
        notifyListeners();
      }
      return;
    }

    if (state.starting) {
      _activeSessionId = state.sessionId.isEmpty ? null : state.sessionId;
      if (lastErrorKind == VpnErrorKind.reconnectFailed) {
        lastErrorKind = null;
        lastErrorDetail = null;
      }
      if (status != ConnStatus.connecting) {
        _setStatus(ConnStatus.connecting);
      }
      return;
    }

    // stopping is a transient state: keep the current status until native
    // actually becomes idle, then fall through on the next tick.
    if (state.stopping) return;

    if (state.lastError == 'reconnect_failed' &&
        state.sessionId.isNotEmpty &&
        state.sessionId != _handledReconnectFailureSessionId) {
      _handledReconnectFailureSessionId = state.sessionId;
      // Also recover the result when Flutter opens after the tile's session
      // has already exhausted its retries. Ignore another session's error.
      if (_activeSessionId == null || state.sessionId == _activeSessionId) {
        _fail(VpnErrorKind.reconnectFailed, null);
        return;
      }
    }
    if (hasActiveConnection) _setDisconnected();
  }

  SelectedLocationMeta? _metaForConfigId(String configId) {
    if (configId.isEmpty) return connectedMeta;
    if (selectedMeta?.id == configId) return selectedMeta;
    for (final server in customServers) {
      if (server.id == configId) {
        return SelectedLocationMeta(
          id: server.id,
          country: 'Custom',
          city: server.name,
          countryCode: 'xx',
          protocol: server.protocol.label,
        );
      }
    }
    for (final recent in recentLocations) {
      if (recent.id == configId) return recent;
    }
    for (final group in cachedLocations) {
      for (final location in group.locations) {
        if (location.id == configId) {
          return SelectedLocationMeta(
            id: location.id,
            country: location.country,
            city: location.city,
            countryCode: location.countryCode,
            protocol: location.protocol,
          );
        }
      }
    }
    if (connectedMeta?.id == configId) return connectedMeta;
    // The tile can start a config that is no longer in the cached list; show
    // the real config id rather than guessing the currently selected server.
    return SelectedLocationMeta(
      id: configId,
      country: '',
      city: configId,
      countryCode: '',
    );
  }

  Future<int?> pingLocation(String configId) async {
    final Map<String, dynamic> xrayConfig;
    final custom = customServerById(configId);
    if (configId.startsWith(CustomServer.idPrefix)) {
      if (custom == null) return null;
      xrayConfig = custom.buildConfig();
    } else {
      try {
        xrayConfig = await api.fetchXrayConfig(configId);
      } catch (e) {
        debugPrint('[Ping] fetchXrayConfig failed for $configId: $e');
        return null;
      }
    }
    try {
      final ms = await bridge
          .testPing(xrayConfig)
          .timeout(const Duration(seconds: 20));
      if (ms == null) {
        debugPrint(
          '[Ping] testPing returned null for $configId (see logcat VelocePing for reason)',
        );
      }
      return ms;
    } catch (e) {
      debugPrint('[Ping] testPing failed for $configId: $e');
      return null;
    }
  }

  Future<Map<String, int>> getSpeed() {
    if (status != ConnStatus.connected) {
      return Future.value({'downBps': 0, 'upBps': 0, 'source': 0});
    }
    return bridge.speed();
  }

  CustomServer? customServerById(String? id) {
    if (id == null) return null;
    for (final server in customServers) {
      if (server.id == id) return server;
    }
    return null;
  }

  CustomServer? get selectedCustomServer => customServerById(selectedMeta?.id);

  CustomServer? get connectedCustomServer =>
      customServerById(connectedMeta?.id);

  /// Imports share links, skipping duplicates and reporting the first error.
  Future<CustomServerImportResult> importCustomServers(
    Iterable<String> links,
  ) async {
    var added = 0;
    var duplicates = 0;
    var failed = 0;
    String? firstError;
    final known = customServers.map((server) => server.link).toSet();

    for (final raw in links) {
      if (added >= ShareLinkParser.maxImportCount) {
        failed++;
        firstError ??= 'too_many_links';
        continue;
      }
      try {
        final server = CustomServer.fromLink(raw);
        if (!known.add(server.link)) {
          duplicates++;
          continue;
        }
        customServers.add(server);
        added++;
      } on ShareLinkException catch (e) {
        failed++;
        firstError ??= e.code;
      } catch (_) {
        failed++;
        firstError ??= 'invalid_link';
      }
    }

    if (added > 0) {
      await _persistCustomServers();
      notifyListeners();
    }
    return CustomServerImportResult(
      added: added,
      duplicates: duplicates,
      failed: failed,
      firstError: firstError,
    );
  }

  /// Downloads a subscription and imports every supported link it contains.
  Future<CustomServerImportResult> importSubscription(String url) async {
    final body = await api.fetchSubscription(url);
    final links = ShareLinkParser.extractLinks(body);
    if (links.isEmpty) {
      throw const ShareLinkException('no_servers_found');
    }
    return importCustomServers(links);
  }

  Future<void> selectCustomServer(CustomServer server) => selectLocation(
    SelectedLocationMeta(
      id: server.id,
      country: 'Custom',
      city: server.name,
      countryCode: 'xx',
      protocol: server.protocol.label,
    ),
  );

  Future<void> removeCustomServer(CustomServer server) async {
    final wasSelected = selectedMeta?.id == server.id;
    final wasConnected = connectedMeta?.id == server.id;
    final active =
        status == ConnStatus.connected ||
        status == ConnStatus.connecting ||
        status == ConnStatus.reconnecting ||
        status == ConnStatus.switching;
    if (active && (wasSelected || wasConnected)) {
      await disconnect(waitForNative: true);
      if (lastErrorKind == VpnErrorKind.stopFailed) {
        // Keep the server and the connected session intact; removing its
        // config while the tunnel is still up would leave a ghost connection.
        notifyListeners();
        return;
      }
    }

    customServers.removeWhere((item) => item.id == server.id);
    final prefs = await SharedPreferences.getInstance();
    if (wasSelected) {
      selectedMeta = null;
      await prefs.remove('selectedConfigId');
      await prefs.remove('countryName');
      await prefs.remove('cityName');
      await prefs.remove('countryCode');
    }
    final hadRecent = recentLocations.any((item) => item.id == server.id);
    recentLocations.removeWhere((item) => item.id == server.id);
    if (hadRecent) {
      await prefs.setStringList(
        'recentLocationsList',
        recentLocations.map((item) => jsonEncode(item.toJson())).toList(),
      );
    }
    if (favoriteIds.remove(server.id)) {
      await prefs.setStringList('favoriteConfigIds', favoriteIds.toList());
    }
    if (wasSelected || wasConnected) {
      // The tile/boot receiver reconnect from an encrypted copy of the last
      // config. Deleting a server must also delete that copy.
      try {
        await bridge.clearStoredConfig();
      } catch (e) {
        debugPrint('[CustomServers] clearing stored config failed: $e');
      }
    }
    try {
      await _persistCustomServers();
    } catch (e) {
      debugPrint('[CustomServers] persist after delete failed: $e');
    }
    notifyListeners();
  }

  Future<void> _persistCustomServers() async {
    final payload = jsonEncode(
      customServers.map((server) => server.toJson()).toList(growable: false),
    );
    await bridge.saveCustomServers(payload);
  }

  Future<void> _loadCustomServers() async {
    try {
      final raw = await bridge.loadCustomServers();
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final restored = <CustomServer>[];
      final seen = <String>{};
      for (final item in decoded) {
        final server = CustomServer.fromJson(item);
        if (server != null && seen.add(server.id)) restored.add(server);
      }
      customServers
        ..clear()
        ..addAll(restored);
    } catch (e) {
      debugPrint('[CustomServers] load failed: $e');
    }
  }

  /// یکی از اتصال‌های خودکار فقط در اولین ورود به Home اجرا می‌شود.
  bool consumeLaunchAutoConnect() {
    if (_launchAutoConnectUsed) return false;
    _launchAutoConnectUsed = true;
    if (!autoConnectOnLaunch) return false;
    if (selectedMeta == null) return false;
    return status == ConnStatus.disconnected;
  }

  Future<void> setAutoConnectOnLaunch(bool value) async {
    autoConnectOnLaunch = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('autoConnectOnLaunch', value);
    notifyListeners();
  }

  Future<void> setAutoConnectOnBoot(bool value) async {
    autoConnectOnBoot = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('autoConnectOnBoot', value);
    try {
      await bridge.setAutoConnectOnBoot(value);
    } catch (e) {
      debugPrint('[AutoConnect] native update failed: $e');
    }
    notifyListeners();
  }

  Future<void> setAdblock(bool value) async {
    adblockOn = value;
    needsReconnect = status == ConnStatus.connected;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('adblockEnabled', value);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_observerAdded) WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _statusController.close();
    super.dispose();
  }
}
