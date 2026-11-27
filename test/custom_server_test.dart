import 'package:flutter_test/flutter_test.dart';
import 'package:veloce_vpn/services/custom_server.dart';

const _uuid = '11111111-2222-3333-4444-555555555555';
const _link = 'vless://$_uuid@example.com:443?security=tls&type=ws&path=%2Fws#My%20Server';

void main() {
  test('builds a stable id from the canonical link', () {
    final first = CustomServer.fromLink(_link);
    final second = CustomServer.fromLink('  $_link  ');
    expect(first.id, startsWith(CustomServer.idPrefix));
    expect(first.id, second.id);
    expect(first.name, 'My Server');
    expect(first.host, 'example.com');
    expect(first.port, 443);
  });

  test('rebuilds the outbound from the stored link', () {
    final server = CustomServer.fromLink(_link);
    final restored = CustomServer.fromJson({'v': 1, 'link': server.link});
    expect(restored, isNotNull);
    expect(restored!.id, server.id);
    expect(restored.buildConfig()['outbounds'][0]['tag'], 'proxy');
  });

  test('drops entries that no longer parse', () {
    expect(CustomServer.fromJson({'link': 'vless://broken'}), isNull);
    expect(CustomServer.fromJson({'link': 42}), isNull);
    expect(CustomServer.fromJson(null), isNull);
  });
}