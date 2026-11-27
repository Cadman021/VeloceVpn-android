import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:veloce_vpn/services/config_signing.dart';

const _keyId = 'test';
const _payload = '{"xray_config":{"outbounds":[]}}';

Future<({Map<String, String> keys, SimpleKeyPair pair})> _testKey() async {
  final pair = await Ed25519().newKeyPairFromSeed(List<int>.filled(32, 7));
  final publicKey = await pair.extractPublicKey();
  return (
    keys: {_keyId: base64Encode(publicKey.bytes)},
    pair: pair,
  );
}

Future<String> _envelope(
  SimpleKeyPair pair,
  List<int> payload, {
  String keyId = _keyId,
  bool tamperSignature = false,
}) async {
  final message = <int>[...utf8.encode(kConfigSigningDomain), ...payload];
  final signature = await Ed25519().sign(message, keyPair: pair);
  final signatureBytes = signature.bytes.toList();
  if (tamperSignature) {
    signatureBytes[0] ^= 0xff;
  }
  final digest = await Sha256().hash(payload);
  return jsonEncode({
    'version': 1,
    'algorithm': 'ed25519',
    'key_id': keyId,
    'sha256': digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    'signature': base64Encode(signatureBytes),
  });
}

void main() {
  test('accepts a signature produced by the backend signer', () async {
    const verifier = ConfigSigningVerifier(publicKeys: {
      'test': 'A6EHv/POEL4dcN0Y50vAmWfk1jCbpQ1fHdyGZBJVMbg=',
    });
    await verifier.verify(
      payload: utf8.encode(_payload),
      signatureEnvelope: utf8.encode(
        '{"version":1,"algorithm":"ed25519","key_id":"test","sha256":"f1416ff659a28a59841ab67c266651b6b3b1dbb0b06354ebb404d14f89cb1be3","signature":"SoLTvsl+Vs+EM/vqOEJ1ohW2Q4nmBfEEFRkIKCULVkglQhfrUiy8Rxqlg7JqUICHCh9qlx2ZY9lYH8KcTB+DAQ=="}',
      ),
    );
  });

  test('accepts a correctly signed payload', () async {
    final testKey = await _testKey();
    final payload = utf8.encode(_payload);
    final verifier = ConfigSigningVerifier(publicKeys: testKey.keys);

    await verifier.verify(
      payload: payload,
      signatureEnvelope: utf8.encode(await _envelope(testKey.pair, payload)),
    );
  });

  test('rejects a modified payload', () async {
    final testKey = await _testKey();
    final payload = utf8.encode(_payload);
    final verifier = ConfigSigningVerifier(publicKeys: testKey.keys);

    await expectLater(
      verifier.verify(
        payload: utf8.encode('$_payload '),
        signatureEnvelope: utf8.encode(await _envelope(testKey.pair, payload)),
      ),
      throwsA(isA<ConfigSignatureException>()
          .having((e) => e.reason, 'reason', 'hash_mismatch')),
    );
  });

  test('rejects an unknown key id', () async {
    final testKey = await _testKey();
    final payload = utf8.encode(_payload);
    final verifier = ConfigSigningVerifier(publicKeys: testKey.keys);

    await expectLater(
      verifier.verify(
        payload: payload,
        signatureEnvelope:
            utf8.encode(await _envelope(testKey.pair, payload, keyId: 'other')),
      ),
      throwsA(isA<ConfigSignatureException>()
          .having((e) => e.reason, 'reason', 'unknown_key_id')),
    );
  });

  test('rejects a bad signature', () async {
    final testKey = await _testKey();
    final payload = utf8.encode(_payload);
    final verifier = ConfigSigningVerifier(publicKeys: testKey.keys);

    await expectLater(
      verifier.verify(
        payload: payload,
        signatureEnvelope: utf8.encode(
          await _envelope(testKey.pair, payload, tamperSignature: true),
        ),
      ),
      throwsA(isA<ConfigSignatureException>()
          .having((e) => e.reason, 'reason', 'invalid_signature')),
    );
  });

  test('rejects a malformed envelope', () async {
    final verifier = const ConfigSigningVerifier();
    await expectLater(
      verifier.verify(
        payload: utf8.encode(_payload),
        signatureEnvelope: utf8.encode('not json'),
      ),
      throwsA(isA<ConfigSignatureException>()
          .having((e) => e.reason, 'reason', 'malformed_envelope')),
    );
  });
}
