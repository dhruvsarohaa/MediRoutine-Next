import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediroutine/core/api/api_client.dart';

void main() {
  ApiClient clientReturning(
    http.Response response, {
    void Function(http.Request)? onRequest,
  }) {
    return ApiClient(
      baseUrl: 'http://localhost:8000/',
      client: MockClient((request) async {
        onRequest?.call(request);
        return response;
      }),
    );
  }

  test('health parses the real /health body captured in Phase 1', () async {
    late http.Request sent;
    final api = clientReturning(
      http.Response(
        '{"status":"ok","graph_db":"kuzu","llm_model":"gemini-3.8-flash"}',
        200,
      ),
      onRequest: (r) => sent = r,
    );

    final health = await api.health();

    expect(sent.method, 'GET');
    expect(
      sent.url.toString(),
      'http://localhost:8000/health',
    ); // trailing slash in baseUrl is trimmed
    expect(health.isOk, isTrue);
    expect(health.graphDb, 'kuzu');
    expect(health.llmModel, 'gemini-3.8-flash');
  });

  test('an authenticated request treats redirects as errors', () async {
    final api = ApiClient(
      baseUrl: 'https://backend.example',
      authToken: () async => 'synthetic-token',
      client: MockClient((request) async {
        expect(request.url.host, 'backend.example');
        expect(request.headers['authorization'], 'Bearer synthetic-token');
        expect(request.followRedirects, isFalse);
        return http.Response(
          '',
          307,
          headers: {'location': 'https://other.example'},
        );
      }),
    );
    await expectLater(
      api.postJson('/ai/chat', {'question': 'Synthetic test'}),
      throwsA(
        isA<ApiException>().having((e) => e.statusCode, 'statusCode', 307),
      ),
    );
  });

  test(
    'string detail from an HTTPException becomes the error message',
    () async {
      final api = clientReturning(
        http.Response('{"detail":"Graphiti search failed: "}', 502),
      );

      await expectLater(
        api.health(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 502)
              .having((e) => e.message, 'message', 'Graphiti search failed: '),
        ),
      );
    },
  );

  test('list detail from a validation error is flattened', () async {
    final api = clientReturning(
      http.Response(
        '{"detail":[{"type":"string_too_short","loc":["body","query"],"msg":"String should have at least 1 character"}]}',
        422,
      ),
    );

    await expectLater(
      api.health(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having(
              (e) => e.message,
              'message',
              'body.query: String should have at least 1 character',
            ),
      ),
    );
  });

  test('unreachable server reports no status code', () async {
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      client: MockClient(
        (_) async => throw http.ClientException('Connection refused'),
      ),
    );

    await expectLater(
      api.health(),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', isNull)
            .having(
              (e) => e.message,
              'message',
              contains('Connection refused'),
            ),
      ),
    );
  });

  test('slow server times out', () async {
    final api = ApiClient(
      baseUrl: 'http://localhost:8000',
      timeout: const Duration(milliseconds: 10),
      client: MockClient((_) => Completer<http.Response>().future),
    );

    await expectLater(
      api.health(),
      throwsA(
        isA<ApiException>().having(
          (e) => e.message,
          'message',
          contains('Timed out'),
        ),
      ),
    );
  });
}
