import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../../features/scanner/scanner_models.dart';
import 'api_client.dart';

/// One turn of the conversation sent as context (`ChatTurn`, VoiceAssistantModels.swift:61-65).
class ChatTurn {
  const ChatTurn(this.role, this.content);

  final String role; // 'user' | 'assistant'
  final String content;

  Map<String, String> toJson() => {'role': role, 'content': content};
}

/// Response of `POST /ai/chat` (Backend/ai.py `ChatResponse`).
class AssistantReply {
  const AssistantReply({
    required this.answer,
    required this.category,
    required this.isEmergency,
    this.action,
    this.languageCode,
  });

  final String answer;
  final String category;
  final bool isEmergency;
  final String? action;
  final String? languageCode;

  factory AssistantReply.fromJson(Map<String, dynamic> j) {
    final answer = (j['answer'] as String?)?.trim() ?? '';
    if (answer.isEmpty) {
      throw ApiException('The assistant returned an empty answer.');
    }
    final action = (j['action'] as String?)?.trim();
    return AssistantReply(
      answer: answer,
      category: (j['category'] as String?) ?? 'General Health',
      isEmergency: j['is_emergency'] as bool? ?? false,
      action: (action == null || action.isEmpty) ? null : action,
      languageCode: j['language_code'] as String?,
    );
  }
}

typedef SpokenTurn = ({String text, AssistantReply? reply});

/// An action the assistant asked for (`ToolCall`, Backend/agent.py).
class AgentToolCall {
  const AgentToolCall(this.id, this.name, this.arguments);
  final String id;
  final String name;
  final Map<String, dynamic> arguments;
}

/// One response of `POST /ai/agent`: either an [answer], or [toolCalls] to run and send back with
/// [assistantMessage].
class AgentStep {
  const AgentStep({
    this.answer,
    this.toolCalls = const [],
    this.assistantMessage,
    this.isEmergency = false,
    this.languageCode,
  });

  final String? answer;
  final List<AgentToolCall> toolCalls;
  final Map<String, dynamic>? assistantMessage;
  final bool isEmergency;
  final String? languageCode;

  factory AgentStep.fromJson(Map<String, dynamic> j) {
    final calls = [
      for (final c in (j['tool_calls'] as List?) ?? const [])
        if (c is Map<String, dynamic>)
          AgentToolCall(
            '${c['id']}',
            '${c['name']}',
            (c['arguments'] as Map?)?.cast<String, dynamic>() ?? {},
          ),
    ];
    final answer = (j['answer'] as String?)?.trim();
    if (calls.isEmpty && (answer == null || answer.isEmpty)) {
      throw ApiException('The assistant returned an empty answer.');
    }
    return AgentStep(
      answer: calls.isEmpty ? answer : null,
      toolCalls: calls,
      assistantMessage: (j['assistant_message'] as Map?)
          ?.cast<String, dynamic>(),
      isEmergency: j['is_emergency'] as bool? ?? false,
      languageCode: j['language_code'] as String?,
    );
  }
}

/// Client for the backend's AI proxy. The API keys stay on the server.
class AiApi {
  AiApi(this._client);

  final ApiClient _client;

  Future<AssistantReply> chat({
    required String question,
    required List<ChatTurn> history,
    required String languageCode,
  }) async {
    final json = await _client.postJson('/ai/chat', {
      'question': question,
      'history': [for (final t in history) t.toJson()],
      'language_code': languageCode,
    }, timeout: const Duration(seconds: 60));
    return AssistantReply.fromJson(json);
  }

  /// One round of the tool-calling assistant (`POST /ai/agent`).
  Future<AgentStep> agentStep({
    required List<Map<String, dynamic>> messages,
    required String languageCode,
    required DateTime now,
    required String userName,
    Map<String, dynamic>? snapshot,
  }) async {
    final body = <String, dynamic>{
      'messages': messages,
      'language_code': languageCode,
      'now': DateFormat('EEEE d MMM yyyy, HH:mm').format(now),
      'user_name': userName,
      'snapshot': ?snapshot,
    };
    const timeout = Duration(seconds: 60);
    for (final version in [8, 7, 6, 5, 4, 3, 2]) {
      body['action_version'] = version;
      try {
        final json = await _client.postJson(
          '/ai/agent',
          body,
          timeout: timeout,
        );
        return AgentStep.fromJson(json);
      } on ApiException catch (error) {
        if (version == 2 ||
            error.statusCode != 422 ||
            !error.message.contains('body.action_version:')) {
          rethrow;
        }
      }
    }
    throw StateError('No Ask Voice catalog version attempted.');
  }

  Future<String> transcribe(
    Uint8List audio, {
    String mimeType = 'audio/wav',
  }) async {
    final turn = await transcribeTurn(audio, mimeType: mimeType);
    return turn.text;
  }

  Future<SpokenTurn> transcribeTurn(
    Uint8List audio, {
    String mimeType = 'audio/wav',
    String? replyLanguageCode,
  }) async {
    final json = await _client.postJson('/ai/transcribe', {
      'audio_base64': base64Encode(audio),
      'mime_type': mimeType,
      'reply_language_code': ?replyLanguageCode,
    }, timeout: const Duration(seconds: 90));
    final text = (json['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) {
      throw ApiException('The assistant returned an empty transcript.');
    }
    final candidate = json['reply'];
    return (
      text: text,
      reply: candidate is Map<String, dynamic>
          ? AssistantReply.fromJson(candidate)
          : null,
    );
  }

  /// `POST /ai/prescription`: reads a photo of a prescription or a medicine box (Backend/vision.py).
  /// Two AI readers run on the server, so this can take up to about a minute.
  Future<PrescriptionScan> readPrescription(
    Uint8List image, {
    required String mimeType,
    String mode = 'prescription',
  }) async {
    final json = await _client.postJson('/ai/prescription', {
      'image_base64': base64Encode(image),
      'mime_type': mimeType,
      'mode': mode,
    }, timeout: const Duration(seconds: 150));
    return PrescriptionScan.fromJson(json);
  }
}
