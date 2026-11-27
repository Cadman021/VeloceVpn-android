import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Public Ed25519 keys for centrally published Xray configs.
///
/// Each value is the raw 32-byte public key, base64 encoded. The backend
/// selects a key with the `key_id` field in the detached signature. Keep old
/// keys here while rotating so configs signed before the rotation still work.
const Map<String, String> kConfigSigningPublicKeys = {
  'v1': 'zlWYw6pzW1l4jg/RcWHTbXuhloq0CdF+R4JLhBbH7tU=',
};

/// Domain separator signed together with the exact response body.
const String kConfigSigningDomain = 'veloce-xray-config-v1\n';

const int _signatureVersion = 1;
const String _signatureAlgorithm = 'ed25519';
const int _maxConfigBytes = 2_000_000;
const int _maxSignatureBytes = 4_096;
const int _ed25519PublicKeyBytes = 32;
const int _ed25519SignatureBytes = 64;

final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

/// Thrown when a downloaded Xray config cannot be authenticated.
class ConfigSignatureException implements Exception {
  const ConfigSignatureException(this.reason);

  final String reason;

  @override
  String toString() => 'config_signature_$reason';
}

/// Verifies the detached signature served next to an Xray config.
class ConfigSigningVerifier {
  const ConfigSigningVerifier({this.publicKeys = kConfigSigningPublicKeys});

  final Map<String, String> publicKeys;

  Future<void> verify({
    required List<int> payload,
    required List<int> signatureEnvelope,
  }) async {
    if (payload.isEmpty || payload.length > _maxConfigBytes) {
      throw const ConfigSignatureException('invalid_payload_size');
    }
    if (signatureEnvelope.isEmpty ||
        signatureEnvelope.length > _maxSignatureBytes) {
      throw const ConfigSignatureException('invalid_signature_size');
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(
        utf8.decode(signatureEnvelope, allowMalformed: false),
      );
    } on FormatException {
      throw const ConfigSignatureException('malformed_envelope');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ConfigSignatureException('malformed_envelope');
    }

    if (decoded['version'] != _signatureVersion ||
        decoded['algorithm'] != _signatureAlgorithm) {
      throw const ConfigSignatureException('unsupported_version');
    }

    final keyId = decoded['key_id'];
    if (keyId is! String || keyId.isEmpty) {
      throw const ConfigSignatureException('missing_key_id');
    }
    final encodedPublicKey = publicKeys[keyId];
    if (encodedPublicKey == null) {
      throw const ConfigSignatureException('unknown_key_id');
    }

    final expectedHashHex = decoded['sha256'];
    if (expectedHashHex is! String ||
        !_sha256HexPattern.hasMatch(expectedHashHex)) {
      throw const ConfigSignatureException('invalid_hash');
    }
    final encodedSignature = decoded['signature'];
    if (encodedSignature is! String) {
      throw const ConfigSignatureException('invalid_signature');
    }

    final publicKeyBytes = _decodeBase64(encodedPublicKey);
    if (publicKeyBytes.length != _ed25519PublicKeyBytes) {
      throw const ConfigSignatureException('invalid_public_key');
    }
    final signatureBytes = _decodeBase64(encodedSignature);
    if (signatureBytes.length != _ed25519SignatureBytes) {
      throw const ConfigSignatureException('invalid_signature');
    }

    final digest = await Sha256().hash(payload);
    final expectedHash = _decodeHex(expectedHashHex);
    if (!_constantTimeEquals(digest.bytes, expectedHash)) {
      throw const ConfigSignatureException('hash_mismatch');
    }

    final message = BytesBuilder(copy: false)
      ..add(utf8.encode(kConfigSigningDomain))
      ..add(payload);
    final signature = Signature(
      signatureBytes,
      publicKey: SimplePublicKey(
        publicKeyBytes,
        type: KeyPairType.ed25519,
      ),
    );

    bool valid;
    try {
      valid = await Ed25519().verify(
        message.takeBytes(),
        signature: signature,
      );
    } catch (_) {
      throw const ConfigSignatureException('invalid_signature');
    }
    if (!valid) {
      throw const ConfigSignatureException('invalid_signature');
    }
  }

  static Uint8List _decodeBase64(String value) {
    try {
      return base64Decode(value);
    } on FormatException {
      throw const ConfigSignatureException('invalid_base64');
    }
  }

  static Uint8List _decodeHex(String value) {
    final result = Uint8List(value.length ~/ 2);
    for (var i = 0; i < result.length; i++) {
      result[i] = int.parse(value.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }
}
