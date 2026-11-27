// Release gate: verify the signatures served by the production backend.
//
// This uses the same ConfigSigningVerifier as the app. It deliberately
// follows the first candidate's normal and ad-block configs; a missing
// sidecar (Cloudflare Pages returns an HTML fallback with status 200) or a
// key mismatch must fail before a release is published.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:veloce_vpn/services/config_signing.dart';

const String _baseUrl = 'https://api.honeyface.ir';
const Duration _timeout = Duration(seconds: 20);
const String _userAgent = 'VeloceVPN-release-gate/1.2.0';

final RegExp _safeId = RegExp(r'^[A-Za-z0-9._-]{1,128}$');

Future<http.Response> _get(http.Client client, String path) async {
  Object? lastError;
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final response = await client
          .get(
            Uri.parse('$_baseUrl$path'),
            headers: const {
              'Accept': 'application/json',
              'User-Agent': _userAgent,
            },
          )
          .timeout(_timeout);
      if (response.statusCode == 200) return response;
      lastError = 'HTTP ${response.statusCode}';
    } catch (error) {
      lastError = error;
    }
    if (attempt < 2) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
  throw StateError('GET $path failed after retries: $lastError');
}

Future<void> main() async {
  final client = http.Client();
  try {
    final candidates = await _get(client, '/api/v1/candidates.json');
    final decoded = jsonDecode(utf8.decode(candidates.bodyBytes));
    if (decoded is! Map || decoded['data'] is! List) {
      throw StateError('candidates response has an unexpected shape');
    }

    String? configId;
    for (final raw in decoded['data'] as List) {
      if (raw is! Map) continue;
      final id = raw['id'];
      if (id is String && _safeId.hasMatch(id) && !id.contains('..')) {
        configId = id;
        break;
      }
    }
    if (configId == null) {
      throw StateError('no valid config id in candidates response');
    }

    const verifier = ConfigSigningVerifier();
    for (final variant in ['', '.adblock']) {
      final path = '/api/v1/xray/$configId$variant.json';
      final config = await _get(client, path);
      final signature = await _get(client, '$path.sig');
      try {
        await verifier.verify(
          payload: config.bodyBytes,
          signatureEnvelope: signature.bodyBytes,
        );
      } catch (error) {
        throw StateError('signature verification failed for $path: $error');
      }

      final body = jsonDecode(utf8.decode(config.bodyBytes));
      if (body is! Map || body['xray_config'] is! Map) {
        throw StateError('config response has no xray_config: $path');
      }
      stdout.writeln(
        'verified ${variant.isEmpty ? 'normal' : 'adblock'} config '
        '(${config.bodyBytes.length} bytes)',
      );
    }
  } finally {
    client.close();
  }
}
