import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:veloce_vpn/services/share_link_parser.dart';

const _uuid = '11111111-2222-3333-4444-555555555555';

void main() {
  group('VLESS', () {
    test('parses a reality TCP link with vision flow', () {
      final link = 'vless://$_uuid@example.com:443?'
          'encryption=none&security=reality&sni=www.example.com&fp=chrome'
          '&pbk=publicKey123&sid=6ba85179e30d4fc2&spx=%2F&type=tcp'
          '&flow=xtls-rprx-vision#Reality%20Server';

      final parsed = ShareLinkParser.parse(link);
      final outbound = parsed.outbound;

      expect(parsed.protocol, ShareProtocol.vless);
      expect(parsed.host, 'example.com');
      expect(parsed.port, 443);
      expect(parsed.name, 'Reality Server');
      expect(outbound['protocol'], 'vless');
      final user = outbound['settings']['vnext'][0]['users'][0];
      expect(user['id'], _uuid);
      expect(user['flow'], 'xtls-rprx-vision');
      final stream = outbound['streamSettings'];
      expect(stream['network'], 'tcp');
      expect(stream['security'], 'reality');
      expect(stream['realitySettings']['publicKey'], 'publicKey123');
      expect(stream['realitySettings']['shortId'], '6ba85179e30d4fc2');
      expect(stream['realitySettings']['serverName'], 'www.example.com');
    });

    test('parses a websocket TLS link', () {
      final link = 'vless://$_uuid@example.com:443?'
          'security=tls&type=ws&host=cdn.example.com&path=%2Fws&sni=cdn.example.com#WS';
      final parsed = ShareLinkParser.parse(link);
      final stream = parsed.outbound['streamSettings'];
      expect(stream['network'], 'ws');
      expect(stream['tlsSettings']['serverName'], 'cdn.example.com');
      expect(stream['wsSettings']['path'], '/ws');
      expect(stream['wsSettings']['headers']['Host'], 'cdn.example.com');
    });

    test('rejects a malformed uuid', () {
      expect(
        () => ShareLinkParser.parse('vless://not-a-uuid@example.com:443'),
        throwsA(isA<ShareLinkException>().having((e) => e.code, 'code', 'invalid_uuid')),
      );
    });

    test('rejects reality without a public key', () {
      expect(
        () => ShareLinkParser.parse(
          'vless://$_uuid@example.com:443?security=reality&sni=a.com',
        ),
        throwsA(isA<ShareLinkException>()
            .having((e) => e.code, 'code', 'invalid_reality_key')),
      );
    });
  });

  group('VMess', () {
    test('parses a base64 json link', () {
      final payload = {
        'v': '2',
        'ps': 'My VMess',
        'add': 'vm.example.com',
        'port': '8443',
        'id': _uuid,
        'aid': '0',
        'scy': 'auto',
        'net': 'ws',
        'host': 'cdn.example.com',
        'path': '/ray',
        'tls': 'tls',
        'sni': 'cdn.example.com',
      };
      final link = 'vmess://${base64Encode(utf8.encode(jsonEncode(payload)))}';

      final parsed = ShareLinkParser.parse(link);
      expect(parsed.protocol, ShareProtocol.vmess);
      expect(parsed.name, 'My VMess');
      expect(parsed.host, 'vm.example.com');
      expect(parsed.port, 8443);

      final outbound = parsed.outbound;
      expect(outbound['protocol'], 'vmess');
      final user = outbound['settings']['vnext'][0]['users'][0];
      expect(user['id'], _uuid);
      expect(user['alterId'], 0);
      final stream = outbound['streamSettings'];
      expect(stream['network'], 'ws');
      expect(stream['security'], 'tls');
      expect(stream['wsSettings']['path'], '/ray');
    });

    test('rejects a non-base64 body', () {
      expect(
        () => ShareLinkParser.parse('vmess://@@@'),
        throwsA(isA<ShareLinkException>()),
      );
    });
  });

  group('Trojan', () {
    test('defaults to TLS and keeps the password', () {
      const link = 'trojan://p%40ss@t.example.com:443?sni=t.example.com#Trojan';
      final parsed = ShareLinkParser.parse(link);
      expect(parsed.protocol, ShareProtocol.trojan);
      expect(parsed.host, 't.example.com');
      final outbound = parsed.outbound;
      expect(outbound['settings']['servers'][0]['password'], 'p@ss');
      expect(outbound['streamSettings']['security'], 'tls');
      expect(outbound['streamSettings']['tlsSettings']['serverName'], 't.example.com');
    });
  });

  group('Shadowsocks', () {
    test('parses SIP002 userinfo', () {
      final userInfo = base64Encode(utf8.encode('aes-256-gcm:secret')).replaceAll('=', '');
      final parsed = ShareLinkParser.parse('ss://$userInfo@1.2.3.4:8388#SS');
      expect(parsed.protocol, ShareProtocol.shadowsocks);
      expect(parsed.host, '1.2.3.4');
      expect(parsed.port, 8388);
      final server = parsed.outbound['settings']['servers'][0];
      expect(server['method'], 'aes-256-gcm');
      expect(server['password'], 'secret');
    });

    test('parses the legacy fully encoded form', () {
      final encoded = base64Encode(utf8.encode('aes-128-gcm:pw@ss.example.com:8388'));
      final parsed = ShareLinkParser.parse('ss://$encoded#Legacy');
      expect(parsed.name, 'Legacy');
      expect(parsed.host, 'ss.example.com');
      expect(parsed.port, 8388);
    });

    test('rejects unsupported plugins', () {
      expect(
        () => ShareLinkParser.parse('ss://YWVzLTI1Ni1nY206cHc@1.2.3.4:8388?plugin=obfs-local'),
        throwsA(isA<ShareLinkException>()
            .having((e) => e.code, 'code', 'unsupported_plugin')),
      );
    });
  });

  group('Subscription extraction', () {
    test('decodes a base64 subscription into links', () {
      const vless = 'vless://$_uuid@example.com:443?security=tls&type=tcp#A';
      const trojan = 'trojan://pw@t.example.com:443#B';
      final body = base64Encode(utf8.encode('$vless\n$trojan\n'));
      final links = ShareLinkParser.extractLinks(body);
      expect(links, [vless, trojan]);
    });

    test('accepts a plain text subscription and ignores comments', () {
      const body = '# comment\n\nvless://$_uuid@example.com:443#A\n';
      final links = ShareLinkParser.extractLinks(body);
      expect(links, hasLength(1));
    });

    test('returns nothing for HTML error pages', () {
      expect(
        ShareLinkParser.extractLinks('<html><body>404</body></html>'),
        isEmpty,
      );
    });
  });

  test('oversized links are rejected', () {
    final link = 'vless://$_uuid@example.com:443#${'a' * 5000}';
    expect(
      () => ShareLinkParser.parse(link),
      throwsA(isA<ShareLinkException>().having((e) => e.code, 'code', 'link_too_long')),
    );
  });
}