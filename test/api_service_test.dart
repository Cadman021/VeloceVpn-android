import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:veloce_vpn/services/api_service.dart';
import 'package:veloce_vpn/services/config_signing.dart';

class _AcceptingVerifier extends ConfigSigningVerifier {
  const _AcceptingVerifier();

  @override
  Future<void> verify({
    required List<int> payload,
    required List<int> signatureEnvelope,
  }) async {}
}

class _RejectingVerifier extends ConfigSigningVerifier {
  const _RejectingVerifier();

  @override
  Future<void> verify({
    required List<int> payload,
    required List<int> signatureEnvelope,
  }) async {
    throw const ConfigSignatureException('invalid_signature');
  }
}

void main() {
  test('subscription accepts a response at the size limit', () async {
    final api = ApiService(
      client: MockClient((request) async {
        expect(request.headers['user-agent'], 'VeloceVPN/1.2');
        return http.Response('a' * (2 * 1024 * 1024), 200);
      }),
    );
    addTearDown(api.dispose);

    expect(
      (await api.fetchSubscription('https://example.test/sub')).length,
      2 * 1024 * 1024,
    );
  });

  test('subscription cancels oversized chunked responses', () async {
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    final api = ApiService(
      client: MockClient.streaming((_, _) async {
        // No Content-Length: the actual stream must also be bounded.
        body.add(List.filled(2 * 1024 * 1024, 97));
        body.add([98]);
        return http.StreamedResponse(body.stream, 200);
      }),
    );
    addTearDown(api.dispose);

    await expectLater(
      api.fetchSubscription('https://example.test/sub'),
      throwsA(isA<ApiResponseTooLarge>()),
    );
    expect(cancelled, isTrue);
    await body.close();
  });

  test(
    'subscription rejects excessive Content-Length without reading the body',
    () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final api = ApiService(
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            body.stream,
            200,
            contentLength: 3 * 1024 * 1024,
          ),
        ),
      );
      addTearDown(api.dispose);

      await expectLater(
        api.fetchSubscription('https://example.test/sub'),
        throwsA(isA<ApiResponseTooLarge>()),
      );
      expect(cancelled, isTrue);
      await body.close();
    },
  );

  test(
    'subscription timeout cancels a stalled body and aborts the request',
    () async {
      var cancelled = false;
      final aborted = Completer<void>();
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      final api = ApiService(
        requestTimeout: const Duration(milliseconds: 40),
        client: MockClient.streaming((request, _) async {
          (request as http.AbortableRequest).abortTrigger!.then(
            (_) => aborted.complete(),
          );
          return http.StreamedResponse(body.stream, 200);
        }),
      );
      addTearDown(api.dispose);

      await expectLater(
        api.fetchSubscription('https://example.test/sub'),
        throwsA(isA<TimeoutException>()),
      );
      await aborted.future;
      expect(cancelled, isTrue);
      await body.close();
    },
  );

  test(
    'subscription timeout also aborts before response headers arrive',
    () async {
      final aborted = Completer<void>();
      final api = ApiService(
        requestTimeout: const Duration(milliseconds: 40),
        client: MockClient.streaming((request, _) async {
          await (request as http.AbortableRequest).abortTrigger;
          aborted.complete();
          throw http.RequestAbortedException(request.url);
        }),
      );
      addTearDown(api.dispose);

      await expectLater(
        api.fetchSubscription('https://example.test/sub'),
        throwsA(isA<TimeoutException>()),
      );
      await aborted.future;
    },
  );

  test('oversized signature sidecar is not retried or accepted', () async {
    var signatureCalls = 0;
    final api = ApiService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('.sig')) {
          signatureCalls++;
          return http.Response('x' * 4097, 200);
        }
        return http.Response('{"xray_config":{"outbounds":[]}}', 200);
      }),
      configVerifier: const _AcceptingVerifier(),
    );
    addTearDown(api.dispose);

    await expectLater(
      api.fetchXrayConfig('test'),
      throwsA(isA<ApiResponseTooLarge>()),
    );
    expect(signatureCalls, 1);
  });

  test('candidates parsing skips malformed items and duplicate ids', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/v1/candidates.json');
      return http.Response(
        jsonEncode({
          'data': [
            {
              'id': 'tehran-1',
              'city': 'Tehran',
              'country': 'Iran',
              'country_code': 'IR',
              'config': 'ss://YWVzLTI1Ni1nY206cGFzcw==@1.2.3.4:443#T',
            },
            {
              'id': 42,
              'city': 'Berlin',
              'country': 'Germany',
              'country_code': 'DE',
            },
            {'city': 'No id'},
            {'id': 'tehran-1', 'city': 'Duplicate'},
            {'id': '../bad', 'city': 'Traversal'},
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final api = ApiService(client: client, baseUrls: ['https://example.test/']);
    addTearDown(api.dispose);

    final groups = await api.fetchCandidates();
    expect(groups.length, 2);

    final iran = groups.firstWhere((g) => g.countryCode == 'ir');
    expect(iran.countryName, 'Iran');
    expect(iran.locations.single.id, 'tehran-1');
    expect(iran.locations.single.protocol, 'Shadowsocks');

    final germany = groups.firstWhere((g) => g.countryCode == 'de');
    expect(germany.locations.single.id, '42');
    expect(germany.locations.single.protocol, isNull);
  });

  test('xray config is validated and cached', () async {
    var calls = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('.sig')) {
        return http.Response('{}', 200);
      }
      calls++;
      if (calls == 1) {
        return http.Response(
          jsonEncode({
            'xray_config': {'outbounds': []},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('server error', 500);
    });

    final api = ApiService(
      client: client,
      baseUrls: ['https://example.test'],
      configVerifier: const _AcceptingVerifier(),
    );
    addTearDown(api.dispose);

    final first = await api.fetchXrayConfig('abc_123');
    expect(first['outbounds'], isEmpty);

    // The second request fails; the last successful config is returned from
    // the in-memory cache instead of breaking a reconnect.
    final second = await api.fetchXrayConfig('abc_123');
    expect(second['outbounds'], isEmpty);
    expect(calls, greaterThanOrEqualTo(2));
  });

  test('missing xray variant reports its HTTP status', () async {
    final api = ApiService(
      client: MockClient((_) async => http.Response('not found', 404)),
      baseUrls: ['https://example.test'],
      configVerifier: const _AcceptingVerifier(),
    );
    addTearDown(api.dispose);

    await expectLater(
      api.fetchXrayConfig('abc_123', adblock: true),
      throwsA(
        isA<ApiHttpException>().having((e) => e.statusCode, 'statusCode', 404),
      ),
    );
  });

  test('xray config requires a signature sidecar', () async {
    final api = ApiService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('.sig')) {
          return http.Response('not found', 404);
        }
        return http.Response(
          jsonEncode({
            'xray_config': {'outbounds': []},
          }),
          200,
        );
      }),
      baseUrls: ['https://example.test'],
      configVerifier: const _AcceptingVerifier(),
    );
    addTearDown(api.dispose);

    await expectLater(
      api.fetchXrayConfig('abc_123'),
      throwsA(
        isA<ApiHttpException>().having(
          (e) => e.path,
          'path',
          '/api/v1/xray/abc_123.json.sig',
        ),
      ),
    );
  });

  test('xray config is rejected when signature verification fails', () async {
    final api = ApiService(
      client: MockClient((request) async {
        if (request.url.path.endsWith('.sig')) {
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode({
            'xray_config': {'outbounds': []},
          }),
          200,
        );
      }),
      baseUrls: ['https://example.test'],
      configVerifier: const _RejectingVerifier(),
    );
    addTearDown(api.dispose);

    await expectLater(
      api.fetchXrayConfig('abc_123'),
      throwsA(
        isA<ConfigSignatureException>().having(
          (e) => e.reason,
          'reason',
          'invalid_signature',
        ),
      ),
    );
  });

  test('unsafe config ids are rejected', () async {
    final api = ApiService(
      client: MockClient((_) async => http.Response('{}', 200)),
      baseUrls: ['https://example.test'],
      configVerifier: const _AcceptingVerifier(),
    );
    addTearDown(api.dispose);

    expect(() => api.fetchXrayConfig('../secret'), throwsA(isA<Exception>()));
  });
}
