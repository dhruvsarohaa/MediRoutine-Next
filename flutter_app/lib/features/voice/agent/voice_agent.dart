import 'dart:convert';

import '../../../core/api/ai_api.dart';
import '../../../core/api/api_client.dart';
import '../../../models/app_language.dart';
import 'agent_tools.dart';
import 'direct_voice_request.dart';
import '../../../core/i18n/language_manager.dart';

/// What one question produced.
class AgentOutcome {
  const AgentOutcome({
    required this.answer,
    required this.actions,
    this.isEmergency = false,
    this.languageCode,
  });

  final String answer;

  /// What was done or declined, for the voice history ("Marked Vitamin D3 as taken").
  final List<String> actions;
  final bool isEmergency;
  final String? languageCode;
}

/// The tool-calling loop: ask the backend, run the actions it asks for (confirming changes with the
/// user), send the results back, until it answers. At most [maxRounds] calls per question.
class VoiceAgent {
  VoiceAgent({
    required this.api,
    required this.tools,
    required this.confirm,
    this.maxRounds = 5,
  });

  final AiApi api;
  final AgentTools tools;

  /// Shows the question ("Mark Paracetamol as taken?") and returns the user's answer.
  final Future<bool> Function(String question) confirm;
  final int maxRounds;

  Future<AgentOutcome> ask({
    required String question,
    required List<ChatTurn> history,
    required String languageCode,
    required DateTime now,
    required String userName,
    bool Function()? isCurrent,
  }) async {
    final turnLanguage = AppLanguage.values.firstWhere(
      (language) => language.code == languageCode,
      orElse: () => tools.store.currentLanguage,
    );
    final messages = <Map<String, dynamic>>[
      for (final t in history)
        {'role': t.role, 'content': redactFamilyInvite(t.content)},
      {'role': 'user', 'content': redactFamilyInvite(question)},
    ];
    final actions = <String>[];
    tools.beginTurn();
    final local =
        tools.localVaultAction(question) ??
        tools.localFamilyAction(question) ??
        tools.localHealthAction(question);
    if (local != null) {
      final run = tools.isHealthAction(local.name)
          ? tools.runHealthAction
          : tools.isFamilyAction(local.name)
          ? tools.runFamilyAction
          : tools.runVaultAction;
      final result = await run(
        local.name,
        local.arguments,
        question: question,
        confirm: (prompt) =>
            confirm(LanguageManager.translate(prompt, turnLanguage)),
        isCurrent: () => isCurrent?.call() != false,
      );
      final revoked = result['revoked'] as int? ?? 0;
      final answer = switch (result) {
        {'error': final String message} => message,
        {'status': 'cancelled'} when revoked > 0 =>
          '$revoked QR links revoked before stopping.',
        {'status': 'cancelled'} => 'Cancelled',
        {'status': 'done'} => 'Done',
        {'status': 'revoked'} =>
          revoked == 1 ? 'QR link revoked.' : '$revoked QR links revoked.',
        _ => 'Opening the requested screen.',
      };
      return AgentOutcome(
        answer: LanguageManager.translate(answer, turnLanguage),
        actions: actions,
        languageCode: turnLanguage.code,
      );
    }
    for (var round = 0; round < maxRounds; round++) {
      final AgentStep step;
      try {
        step = await api.agentStep(
          messages: messages,
          languageCode: languageCode,
          now: now,
          userName: userName,
          // Read again each round so the assistant sees any saved change.
          snapshot: tools.snapshot(),
        );
      } on ApiException {
        if (actions.isEmpty && tools.openSheet == null && !tools.openedScreen) {
          rethrow;
        }
        break;
      }
      if (isCurrent?.call() == false) break;
      if (step.answer != null) {
        return AgentOutcome(
          answer: step.answer!,
          actions: actions,
          isEmergency: step.isEmergency,
          languageCode: step.languageCode,
        );
      }
      if (step.toolCalls.any(
        (call) => const {
          'add_medicine',
          'set_doses_taken',
          'refill_medicine',
        }.contains(call.name),
      )) {
        try {
          await loadMedicineEvidence(question);
        } on Object {
          // The usual confirmation is still available if a catalog cannot load.
        }
        if (isCurrent?.call() == false) break;
      }
      messages.add(step.assistantMessage!);
      for (final call in step.toolCalls) {
        if (isCurrent?.call() == false) break;
        Object? result;
        final mismatch = tools.profileMismatch(
          call.name,
          call.arguments,
          question,
        );
        if (mismatch != null) {
          result = mismatch;
        } else if (tools.isBenefitAction(call.name)) {
          final benefit = await tools.runBenefitAction(
            call.name,
            call.arguments,
            question: question,
            confirm: (prompt) =>
                confirm(LanguageManager.translate(prompt, turnLanguage)),
            isCurrent: () => isCurrent?.call() != false,
          );
          result = benefit;
          if (benefit['status'] == 'done') {
            actions.add(LanguageManager.translate('Done', turnLanguage));
          }
          if (isCurrent?.call() == false) break;
        } else if (tools.isHealthAction(call.name)) {
          final health = await tools.runHealthAction(
            call.name,
            call.arguments,
            question: question,
            confirm: (prompt) =>
                confirm(LanguageManager.translate(prompt, turnLanguage)),
            isCurrent: () => isCurrent?.call() != false,
          );
          result = health;
          if (health['status'] == 'done') {
            actions.add(LanguageManager.translate('Done', turnLanguage));
          }
          if (isCurrent?.call() == false) break;
        } else if (tools.isFamilyAction(call.name)) {
          result = await tools.runFamilyAction(
            call.name,
            call.arguments,
            question: question,
            confirm: (prompt) =>
                confirm(LanguageManager.translate(prompt, turnLanguage)),
            isCurrent: () => isCurrent?.call() != false,
          );
          if (isCurrent?.call() == false) break;
        } else if (tools.isVaultAction(call.name)) {
          result = await tools.runVaultAction(
            call.name,
            call.arguments,
            question: question,
            confirm: (prompt) =>
                confirm(LanguageManager.translate(prompt, turnLanguage)),
            isCurrent: () => isCurrent?.call() != false,
          );
          if (isCurrent?.call() == false) break;
        } else if (tools.isDoctorAction(call.name)) {
          result = await tools.runDoctorAction(
            call.name,
            call.arguments,
            question: question,
            language: turnLanguage.code.split('-').first,
            confirm: (prompt) =>
                confirm(LanguageManager.translate(prompt, turnLanguage)),
            isCurrent: () => isCurrent?.call() != false,
          );
          if (isCurrent?.call() == false) break;
        } else if (tools.needsConfirmation(call.name)) {
          final ask = tools.confirmation(call.name, call.arguments);
          if (ask == null) {
            result = tools.run(
              call.name,
              call.arguments,
            ); // reports the problem
          } else {
            final prompt = LanguageManager.translate(ask, turnLanguage);
            final accepted =
                tools.directlyAuthorized(call.name, call.arguments, question) ||
                await confirm(prompt);
            if (isCurrent?.call() == false) break;
            result = accepted
                ? tools.run(call.name, call.arguments)
                : {'status': 'cancelled by the user'};
            final action = prompt.replaceFirst(RegExp(r'\?$'), '');
            final status = LanguageManager.translate(
              !accepted
                  ? 'Cancelled'
                  : result is Map && result.containsKey('error')
                  ? 'Failed'
                  : 'Done',
              turnLanguage,
            );
            actions.add('$action (${status.toLowerCase()})');
          }
        } else {
          result = tools.run(call.name, call.arguments);
        }
        messages.add({
          'role': 'tool',
          'tool_call_id': call.id,
          'content': jsonEncode(result),
        });
      }
      if (isCurrent?.call() == false) break;
    }
    return AgentOutcome(
      answer: LanguageManager.translate(
        tools.openSheet != null || tools.openedScreen
            ? 'Opening the requested screen.'
            : actions.isEmpty
            ? 'Sorry, I could not finish that. Please try asking in a simpler way.'
            : actions.join('. '),
        turnLanguage,
      ),
      actions: actions,
      languageCode: languageCode,
    );
  }
}
