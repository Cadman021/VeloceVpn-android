import 'dart:convert';

/// Thrown when a share link cannot be turned into a safe Xray outbound.
class ShareLinkException implements Exception {
  const ShareLinkException(this.code);

  final String code;

  @override
  String toString() => 'ShareLinkException($code)';
}

enum ShareProtocol {
  vless('VLESS'),
  vmess('VMess'),
  trojan('Trojan'),
  shadowsocks('Shadowsocks');

  const ShareProtocol(this.label);

  final String label;

  String get id => name;
}

/// A validated share link and the Xray outbound it describes.
class ParsedShareLink {
  ParsedShareLink({
    required this.protocol,
    required this.host,
    required this.port,
    required this.name,
    required this.canonicalLink,
    required this.outbound,
  });

  final ShareProtocol protocol;
  final String host;
  final int port;
  final String name;
  final String canonicalLink;
  final Map<String, dynamic> outbound;

  /// Minimal config for `testPing`; the native builder adds everything else.
  Map<String, dynamic> buildConfig() => {
        'outbounds': [outbound],
      };
}

/// Parses VLESS, VMess, Trojan and Shadowsocks share links without touching
/// the network. Everything the app later hands to Xray is validated here.
class ShareLinkParser {
  static const int maxLinkLength = 4096;
  static const int maxImportCount = 200;

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  static final RegExp _hostPattern = RegExp(r'^[A-Za-z0-9._:-]+$');

  static const Set<String> _ssMethods = {
    'aes-128-gcm',
    'aes-256-gcm',
    'chacha20-poly1305',
    'chacha20-ietf-poly1305',
    'xchacha20-poly1305',
    'none',
    '2022-blake3-aes-128-gcm',
    '2022-blake3-aes-256-gcm',
    '2022-blake3-chacha20-poly1305',
  };

  static ParsedShareLink? tryParse(String raw) {
    try {
      return parse(raw);
    } on ShareLinkException {
      return null;
    } on FormatException {
      return null;
    }
  }

  static ParsedShareLink parse(String raw) {
    final input = raw.trim();
    if (input.isEmpty) throw const ShareLinkException('empty_link');
    if (input.length > maxLinkLength) {
      throw const ShareLinkException('link_too_long');
    }
    final lower = input.toLowerCase();
    if (lower.startsWith('vless://')) return _parseVless(input);
    if (lower.startsWith('vmess://')) return _parseVmess(input);
    if (lower.startsWith('trojan://')) return _parseTrojan(input);
    if (lower.startsWith('ss://')) return _parseShadowsocks(input);
    throw const ShareLinkException('unsupported_protocol');
  }

  /// Extracts supported links from a subscription body (plain or base64).
  static List<String> extractLinks(String body) {
    var text = body.trim();
    if (text.isEmpty) return const [];
    if (text.codeUnitAt(0) == 0xFEFF) text = text.substring(1);
    if (!text.contains('://')) {
      final decoded = _decodeBase64Flexible(text);
      if (decoded != null) {
        try {
          text = utf8.decode(decoded, allowMalformed: true);
        } catch (_) {
          return const [];
        }
      }
    }
    final links = <String>[];
    for (final line in const LineSplitter().convert(text)) {
      final value = line.trim();
      if (value.isEmpty || !value.contains('://')) continue;
      if (value.startsWith('//') || value.startsWith('#')) continue;
      if (!_isSupportedScheme(value)) continue;
      links.add(value);
      if (links.length >= maxImportCount) break;
    }
    return links;
  }

  static bool _isSupportedScheme(String value) {
    final lower = value.toLowerCase();
    return lower.startsWith('vless://') ||
        lower.startsWith('vmess://') ||
        lower.startsWith('trojan://') ||
        lower.startsWith('ss://');
  }

  static ParsedShareLink _parseVless(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null) throw const ShareLinkException('invalid_link');
    final id = _normalizeUuid(uri.userInfo);
    if (!_uuidPattern.hasMatch(id)) {
      throw const ShareLinkException('invalid_uuid');
    }
    final host = _normalizeHost(uri.host);
    final port = _portOr(uri, 443);
    final q = uri.queryParameters;
    final network = _normalizeNetwork(q['type']);
    final security = _normalizeSecurity(q['security']);
    final serverName = _firstNonEmpty([q['sni'], q['host'], host]);
    final stream = _streamSettings(
      network: network,
      security: security,
      address: host,
      serverName: serverName,
      fingerprint: q['fp'],
      alpn: _splitAlpn(q['alpn']),
      publicKey: q['pbk'],
      shortId: q['sid'],
      spiderX: q['spx'],
      path: q['path'],
      hostHeader: q['host'],
      serviceName: q['serviceName'],
    );
    final user = <String, dynamic>{'id': id, 'encryption': 'none'};
    final flow = (q['flow'] ?? '').trim();
    if (flow.isNotEmpty && network == 'tcp') user['flow'] = flow;
    final outbound = <String, dynamic>{
      'tag': 'proxy',
      'protocol': 'vless',
      'settings': {
        'vnext': [
          {
            'address': host,
            'port': port,
            'users': [user],
          },
        ],
      },
      'streamSettings': stream,
    };
    return ParsedShareLink(
      protocol: ShareProtocol.vless,
      host: host,
      port: port,
      name: _nameFor(uri, ShareProtocol.vless, host, port),
      canonicalLink: raw,
      outbound: outbound,
    );
  }

  static ParsedShareLink _parseVmess(String raw) {
    var body = raw.substring('vmess://'.length).trim();
    var decoded = _decodeBase64Flexible(body);
    if (decoded == null) {
      try {
        body = Uri.decodeFull(body);
      } catch (_) {
        throw const ShareLinkException('invalid_vmess_link');
      }
      decoded = _decodeBase64Flexible(body);
    }
    if (decoded == null) {
      throw const ShareLinkException('invalid_vmess_link');
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(decoded, allowMalformed: true));
    } catch (_) {
      throw const ShareLinkException('invalid_vmess_link');
    }
    if (json is! Map) throw const ShareLinkException('invalid_vmess_link');
    final map = Map<String, dynamic>.from(json);

    String field(String key) => (map[key]?.toString() ?? '').trim();

    final id = _normalizeUuid(field('id'));
    if (!_uuidPattern.hasMatch(id)) {
      throw const ShareLinkException('invalid_uuid');
    }
    final host = _normalizeHost(field('add'));
    final port = int.tryParse(field('port')) ?? 0;
    _checkPort(port);
    final alterId = int.tryParse(field('aid')) ?? 0;
    final security = field('scy').isEmpty ? 'auto' : field('scy');
    final network = _normalizeNetwork(field('net'));
    final tls = field('tls').toLowerCase();
    final tlsOn = tls == 'tls' || tls == 'reality';
    final serverName = _firstNonEmpty([field('sni'), field('host'), host]);
    final stream = _streamSettings(
      network: network,
      security: tlsOn ? 'tls' : 'none',
      address: host,
      serverName: serverName,
      fingerprint: field('fp'),
      alpn: _splitAlpn(field('alpn')),
      path: field('path'),
      hostHeader: field('host'),
      serviceName: field('path'),
    );
    final outbound = <String, dynamic>{
      'tag': 'proxy',
      'protocol': 'vmess',
      'settings': {
        'vnext': [
          {
            'address': host,
            'port': port,
            'users': [
              {
                'id': id,
                'alterId': alterId,
                'security': security,
              },
            ],
          },
        ],
      },
      'streamSettings': stream,
    };
    final name = field('ps');
    return ParsedShareLink(
      protocol: ShareProtocol.vmess,
      host: host,
      port: port,
      name: name.isEmpty ? 'VMess $host:$port' : name,
      canonicalLink: raw,
      outbound: outbound,
    );
  }

  static ParsedShareLink _parseTrojan(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null) throw const ShareLinkException('invalid_link');
    final password = _decoded(uri.userInfo);
    if (password.isEmpty || password.length > 512) {
      throw const ShareLinkException('invalid_password');
    }
    final host = _normalizeHost(uri.host);
    final port = _portOr(uri, 443);
    final q = uri.queryParameters;
    final network = _normalizeNetwork(q['type']);
    final security = _normalizeSecurity(q['security'], defaultTls: true);
    final stream = _streamSettings(
      network: network,
      security: security,
      address: host,
      serverName: _firstNonEmpty([q['sni'], q['peer'], q['host'], host]),
      fingerprint: q['fp'],
      alpn: _splitAlpn(q['alpn']),
      publicKey: q['pbk'],
      shortId: q['sid'],
      spiderX: q['spx'],
      path: q['path'],
      hostHeader: q['host'],
      serviceName: q['serviceName'],
    );
    final outbound = <String, dynamic>{
      'tag': 'proxy',
      'protocol': 'trojan',
      'settings': {
        'servers': [
          {
            'address': host,
            'port': port,
            'password': password,
          },
        ],
      },
      'streamSettings': stream,
    };
    return ParsedShareLink(
      protocol: ShareProtocol.trojan,
      host: host,
      port: port,
      name: _nameFor(uri, ShareProtocol.trojan, host, port),
      canonicalLink: raw,
      outbound: outbound,
    );
  }

  static ParsedShareLink _parseShadowsocks(String raw) {
    var rest = raw.substring('ss://'.length).trim();
    var name = '';
    final hashIndex = rest.indexOf('#');
    if (hashIndex >= 0) {
      name = _decoded(rest.substring(hashIndex + 1));
      rest = rest.substring(0, hashIndex);
    }
    var query = '';
    final queryIndex = rest.indexOf('?');
    if (queryIndex >= 0) {
      query = rest.substring(queryIndex + 1);
      rest = rest.substring(0, queryIndex);
    }
    if (query.toLowerCase().contains('plugin=')) {
      throw const ShareLinkException('unsupported_plugin');
    }
    if (rest.isEmpty) throw const ShareLinkException('invalid_link');

    String method;
    String password;
    String hostPort;
    if (rest.contains('@')) {
      final at = rest.lastIndexOf('@');
      final userInfo = rest.substring(0, at);
      hostPort = rest.substring(at + 1);
      final decodedUser = _decodeBase64Flexible(userInfo);
      final credentials = decodedUser == null
          ? _decoded(userInfo)
          : utf8.decode(decodedUser, allowMalformed: true);
      final split = credentials.indexOf(':');
      if (split <= 0 || split == credentials.length - 1) {
        throw const ShareLinkException('invalid_ss_link');
      }
      method = credentials.substring(0, split).toLowerCase();
      password = credentials.substring(split + 1);
    } else {
      final decoded = _decodeBase64Flexible(rest);
      if (decoded == null) throw const ShareLinkException('invalid_ss_link');
      final credentials = utf8.decode(decoded, allowMalformed: true).trim();
      final at = credentials.lastIndexOf('@');
      if (at <= 0) throw const ShareLinkException('invalid_ss_link');
      final split = credentials.indexOf(':');
      if (split <= 0) throw const ShareLinkException('invalid_ss_link');
      method = credentials.substring(0, split).toLowerCase();
      password = credentials.substring(split + 1, at);
      hostPort = credentials.substring(at + 1);
    }

    if (!_ssMethods.contains(method)) {
      throw const ShareLinkException('unsupported_cipher');
    }
    if (password.isEmpty || password.length > 512) {
      throw const ShareLinkException('invalid_password');
    }
    final hostPortMatch = RegExp(r'^\[?([0-9A-Za-z._:-]+?)\]?:(\d{1,5})$')
        .firstMatch(hostPort);
    if (hostPortMatch == null) {
      throw const ShareLinkException('invalid_link');
    }
    final host = _normalizeHost(hostPortMatch.group(1)!);
    final port = int.tryParse(hostPortMatch.group(2) ?? '') ?? 0;
    _checkPort(port);

    final outbound = <String, dynamic>{
      'tag': 'proxy',
      'protocol': 'shadowsocks',
      'settings': {
        'servers': [
          {
            'address': host,
            'port': port,
            'method': method,
            'password': password,
          },
        ],
      },
    };
    return ParsedShareLink(
      protocol: ShareProtocol.shadowsocks,
      host: host,
      port: port,
      name: name.isEmpty ? 'Shadowsocks $host:$port' : name,
      canonicalLink: raw,
      outbound: outbound,
    );
  }

  static Map<String, dynamic> _streamSettings({
    required String network,
    required String security,
    required String address,
    String? serverName,
    String? fingerprint,
    List<String> alpn = const [],
    String? publicKey,
    String? shortId,
    String? spiderX,
    String? path,
    String? hostHeader,
    String? serviceName,
  }) {
    final stream = <String, dynamic>{
      'network': network,
      'security': security,
    };

    final sni = _firstNonEmpty([serverName, hostHeader, address]);
    if (security == 'tls') {
      final tls = <String, dynamic>{
        'serverName': sni,
        'allowInsecure': false,
      };
      if ((fingerprint ?? '').isNotEmpty) tls['fingerprint'] = fingerprint;
      if (alpn.isNotEmpty) tls['alpn'] = alpn;
      stream['tlsSettings'] = tls;
    } else if (security == 'reality') {
      if ((publicKey ?? '').isEmpty) {
        throw const ShareLinkException('invalid_reality_key');
      }
      stream['realitySettings'] = <String, dynamic>{
        'serverName': sni,
        'fingerprint': (fingerprint ?? '').isEmpty ? 'chrome' : fingerprint,
        'publicKey': publicKey,
        'shortId': shortId ?? '',
        'spiderX': (spiderX ?? '').isEmpty ? '/' : spiderX,
      };
    }

    switch (network) {
      case 'ws':
        final ws = <String, dynamic>{'path': _firstNonEmpty([path, '/'])};
        final host = _firstNonEmpty([hostHeader, address]);
        if (host.isNotEmpty) ws['headers'] = {'Host': host};
        stream['wsSettings'] = ws;
        break;
      case 'grpc':
        stream['grpcSettings'] = {
          'serviceName': (serviceName ?? path ?? '').trim(),
        };
        break;
      case 'httpupgrade':
        stream['httpupgradeSettings'] = {
          'path': _firstNonEmpty([path, '/']),
          'host': _firstNonEmpty([hostHeader, address]),
        };
        break;
      case 'xhttp':
        stream['xhttpSettings'] = {
          'path': _firstNonEmpty([path, '/']),
          'host': _firstNonEmpty([hostHeader, address]),
        };
        break;
      case 'h2':
        stream['httpSettings'] = {
          'path': _firstNonEmpty([path, '/']),
          'host': [_firstNonEmpty([hostHeader, address])],
        };
        break;
    }
    return stream;
  }

  static String _normalizeNetwork(String? raw) {
    final value = (raw ?? 'tcp').trim().toLowerCase();
    switch (value) {
      case '':
      case 'tcp':
      case 'raw':
        return 'tcp';
      case 'ws':
      case 'websocket':
        return 'ws';
      case 'grpc':
      case 'gun':
        return 'grpc';
      case 'httpupgrade':
        return 'httpupgrade';
      case 'xhttp':
      case 'splithttp':
        return 'xhttp';
      case 'h2':
      case 'http':
        return 'h2';
      default:
        throw const ShareLinkException('unsupported_network');
    }
  }

  static String _normalizeSecurity(String? raw, {bool defaultTls = false}) {
    final value = (raw ?? '').trim().toLowerCase();
    if (value.isEmpty) return defaultTls ? 'tls' : 'none';
    if (value == 'tls' || value == 'xtls') return 'tls';
    if (value == 'reality') return 'reality';
    if (value == 'none') return 'none';
    throw const ShareLinkException('unsupported_security');
  }

  static String _normalizeUuid(String value) {
    final trimmed = value.trim();
    if (RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(trimmed)) {
      return '${trimmed.substring(0, 8)}-${trimmed.substring(8, 12)}-'
          '${trimmed.substring(12, 16)}-${trimmed.substring(16, 20)}-'
          '${trimmed.substring(20)}';
    }
    return trimmed;
  }

  static String _normalizeHost(String raw) {
    var host = raw.trim();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    if (host.isEmpty || host.length > 253) {
      throw const ShareLinkException('invalid_host');
    }
    if (!_hostPattern.hasMatch(host)) {
      throw const ShareLinkException('invalid_host');
    }
    if (host.startsWith('.') || host.endsWith('.') || host.contains('..')) {
      throw const ShareLinkException('invalid_host');
    }
    return host;
  }

  static int _portOr(Uri uri, int fallback) {
    final port = uri.hasPort ? uri.port : fallback;
    _checkPort(port);
    return port;
  }

  static void _checkPort(int port) {
    if (port < 1 || port > 65535) {
      throw const ShareLinkException('invalid_port');
    }
  }

  static String _nameFor(
    Uri uri,
    ShareProtocol protocol,
    String host,
    int port,
  ) {
    final fragment = _decoded(uri.fragment).trim();
    if (fragment.isNotEmpty) return fragment;
    return '${protocol.label} $host:$port';
  }

  static String _decoded(String value) {
    if (!value.contains('%')) return value;
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }

  static String _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      final trimmed = (value ?? '').trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
    return '';
  }

  static List<String> _splitAlpn(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  static List<int>? _decodeBase64Flexible(String value) {
    var text = value.trim().replaceAll(RegExp(r'\s'), '');
    if (text.isEmpty) return null;
    text = text.replaceAll('-', '+').replaceAll('_', '/');
    final remainder = text.length % 4;
    if (remainder == 1) return null;
    if (remainder > 0) text = text.padRight(text.length + (4 - remainder), '=');
    try {
      return base64Decode(text);
    } catch (_) {
      return null;
    }
  }
}