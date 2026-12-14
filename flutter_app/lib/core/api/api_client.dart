import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'live_transcription.dart';
import 'live_transcription_stub.dart'
    if (dart.library.io) 'live_transcription_io.dart'
    as live;

/// Response of `GET /health` (Backend/server.py:168-170).
class HealthStatus {
  const HealthStatus({
    required this.status,
    required this.graphDb,
    required this.llmModel,
  });

  final String status;
  final String graphDb;
  final String llmModel;

  bool get isOk => status == 'ok';

  factory HealthStatus.fromJson(Map<String, dynamic> json) => HealthStatus(
    status: json['status'] as String? ?? '',
    graphDb: json['graph_db'] as String? ?? '',
    llmModel: json['llm_model'] as String? ?? '',
  );
}

/// A failed backend call. [statusCode] is null when the server could not be reached.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() =>
      statusCode == null ? message : 'HTTP $statusCode: $message';
}

/// The single HTTP client for the MediRoutine backend.
class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
    this.authToken,
  }) : baseUrl = baseUrl,
       configuredBaseUrl = baseUrl,
       _client = client ?? http.Client();

  /// Where the backend is. Changes at runtime when the laptop publishes a new tunnel address to the
  /// family (`config/backend`, tools/backend_tunnel.py).
  String baseUrl;
  final String configuredBaseUrl;

  /// Firebase ID token sent as `Authorization: Bearer ...` so a backend exposed through a tunnel only
  /// answers this app's signed-in users. Null: no header.
  Future<String?> Function()? authToken;
  String? Function()? authUserId;
  final Duration timeout;
  final http.Client _client;

  Future<HealthStatus> health() async {
    final json = await _getJson('/health');
    return HealthStatus.fromJson(json);
  }

  LiveTranscription? startLiveTranscription() {
    final server = Uri.parse(configuredBaseUrl);
    if (server.scheme != 'https' || server.host.isEmpty) return null;
    final path = server.path.replaceAll(RegExp(r'/+$'), '');
    final session = live.openLiveTranscription(
      server.replace(scheme: 'wss', path: '$path/ai/transcribe/live'),
      _token,
    );
    // The answer uses HTTPS after the transcript arrives on the socket.
    if (session != null) unawaited(_warmVoiceConnection());
    return session;
  }

  Future<void> _warmVoiceConnection() async {
    try {
      await health();
    } on ApiException {
      // The answer still uses the normal request and its usual error handling.
    }
  }

  /// `POST` a JSON body and return the JSON object response (used by the AI proxy, whose
  /// calls can take longer than the default [timeout]).
  Future<Map<String, dynamic>> postJson(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
    bool useConfiguredServer = false,
  }) => _getJson(
    path,
    requestBody: body,
    timeout: timeout,
    server: useConfiguredServer ? configuredBaseUrl : null,
  );

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? requestBody,
    Duration? timeout,
    String? server,
  }) async {
    final uri = Uri.parse(
      '${(server ?? baseUrl).replaceAll(RegExp(r'/+$'), '')}$path',
    );
    final limit = timeout ?? this.timeout;
    final token = await _token();
    final auth = {if (token != null) 'Authorization': 'Bearer $token'};
    final request = http.Request(requestBody == null ? 'GET' : 'POST', uri)
      ..headers.addAll(auth)
      ..followRedirects = false;
    if (requestBody != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(requestBody);
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(limit);
    } on TimeoutException {
      throw ApiException('Timed out after ${limit.inSeconds}s reaching $uri');
    } on http.ClientException catch (error) {
      throw ApiException('Could not reach $uri: ${error.message}');
    }

    // FastAPI sends `application/json` without a charset; always read it as UTF-8 (Hindi, Tamil, ...).
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    final Object? body = _decode(text);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        _errorDetail(body, text),
        statusCode: response.statusCode,
      );
    }
    if (body is! Map<String, dynamic>) {
      throw ApiException(
        'Unexpected response from $uri',
        statusCode: response.statusCode,
      );
    }
    return body;
  }

  Future<String?> _token() async {
    try {
      return await authToken?.call();
    } on Object {
      return null; // offline sign-in problems: let the request go and the server answer 401
    }
  }

  static Object? _decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// FastAPI sends `detail` as a string for raised HTTPExceptions and as a list of
  /// `{loc, msg, ...}` objects for validation errors (migration/01_api_contract.md §4).
  static String _errorDetail(Object? body, String raw) {
    if (body is Map<String, dynamic>) {
      final detail = body['detail'];
      if (detail is String) return detail;
      if (detail is List) {
        return detail
            .whereType<Map<String, dynamic>>()
            .map(
              (e) =>
                  '${(e['loc'] as List?)?.join('.') ?? ''}: ${e['msg'] ?? ''}',
            )
            .join('; ');
      }
    }
    return raw.length > 200 ? raw.substring(0, 200) : raw;
  }

  void close() => _client.close();
}
