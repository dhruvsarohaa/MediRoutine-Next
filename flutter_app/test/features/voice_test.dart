import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mediroutine/core/api/ai_api.dart';
import 'package:mediroutine/core/api/api_client.dart';
import 'package:mediroutine/core/api/live_transcription.dart';
import 'package:mediroutine/features/voice/voice_assistant_controller.dart';
import 'package:mediroutine/features/voice/voice_assistant_sheet.dart';
import 'package:mediroutine/features/voice/voice_logic.dart';
import 'package:mediroutine/features/voice/voice_platform.dart';
import 'package:mediroutine/models/app_language.dart';
import 'package:mediroutine/models/voice_interaction.dart';
import 'package:mediroutine/store/app_store.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeApi extends AiApi {
  FakeApi() : super(ApiClient(baseUrl: 'http://fake'));

  final questions = <String>[];
  final histories = <List<ChatTurn>>[];
  final languages = <String>[];
  final transcribed = <Uint8List>[];
  Object? chatError;
  Object? transcribeError;
  AssistantReply? spokenReply;
  Future<AssistantReply>? pendingChat;
  String transcript = 'Can I take paracetamol?';
  AssistantReply reply = const AssistantReply(
    answer: 'Yes, with food.',
    category: 'Drug Interaction',
    isEmergency: false,
    action: 'Ask your pharmacist',
    languageCode: 'en-IN',
  );

  @override
  Future<AssistantReply> chat({
    required String question,
    required List<ChatTurn> history,
    required String languageCode,
  }) async {
    questions.add(question);
    histories.add(history);
    languages.add(languageCode);
    if (chatError != null) throw chatError!;
    final pending = pendingChat;
    if (pending != null) return pending;
    return reply;
  }

  @override
  Future<SpokenTurn> transcribeTurn(
    Uint8List audio, {
    String mimeType = 'audio/wav',
    String? replyLanguageCode,
  }) async {
    transcribed.add(audio);
    if (transcribeError != null) throw transcribeError!;
    return (text: transcript, reply: spokenReply);
  }
}

class FakeRecorder implements VoiceRecorder {
  bool granted = true;
  bool started = false;
  int stops = 0;
  void Function(Uint8List)? onData;

  @override
  Future<bool> start(void Function(Uint8List pcm) cb) async {
    if (!granted) return false;
    started = true;
    onData = cb;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  void emit(int amplitude, {int samples = 160}) {
    final bytes = ByteData(samples * 2);
    for (var i = 0; i < samples; i++) {
      bytes.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
    }
    onData!(bytes.buffer.asUint8List());
  }
}

class FakeSpeaker implements VoiceSpeaker {
  bool hasVoice = true;
  final spoken = <(String, String)>[];
  void Function()? done;
  int stops = 0;

  @override
  Future<bool> speak(
    String text,
    String languageCode,
    void Function() onDone,
  ) async {
    if (!hasVoice) return false;
    spoken.add((text, languageCode));
    done = onDone;
    return true;
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> dispose() async {}
}

class FakeLiveTranscription implements LiveTranscription {
  FakeLiveTranscription(this.text);
  final String? text;
  final chunks = <Uint8List>[];
  bool cancelled = false;

  @override
  void add(Uint8List pcm) => chunks.add(pcm);
  @override
  Future<String?> finish() async => text;
  @override
  void cancel() => cancelled = true;
}

void main() {
  group('voice logic', () {
    test('pcm16ToWav writes a valid 16 kHz mono 16-bit header', () {
      final pcm = Uint8List.fromList(List.generate(100, (i) => i));
      final wav = pcm16ToWav(pcm);
      final v = ByteData.sublistView(wav);
      expect(wav.length, 144);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
      expect(v.getUint32(4, Endian.little), 36 + 100);
      expect(v.getUint16(20, Endian.little), 1);
      expect(v.getUint16(22, Endian.little), 1);
      expect(v.getUint32(24, Endian.little), 16000);
      expect(v.getUint32(28, Endian.little), 32000);
      expect(v.getUint16(34, Endian.little), 16);
      expect(v.getUint32(40, Endian.little), 100);
      expect(wav.sublist(44), pcm);
    });

    test('peakAmplitude reads signed 16-bit samples', () {
      final b = ByteData(6)
        ..setInt16(0, 100, Endian.little)
        ..setInt16(2, -900, Endian.little)
        ..setInt16(4, 300, Endian.little);
      expect(peakAmplitude(b.buffer.asUint8List()), 900);
      expect(peakAmplitude(Uint8List(0)), 0);
    });

    test('RecordingMonitor: speech thresholds and stop rules', () {
      var m = RecordingMonitor();
      m.onChunk(499, 1);
      expect(m.hadSpeech, isFalse);
      m.onChunk(500, 2);
      expect(m.hadSpeech, isTrue);
      expect(
        m.lastLoudAt,
        isNull,
      ); // 500 is speech but below the "still talking" bar
      m.onChunk(1199, 3);
      expect(m.lastLoudAt, isNull);
      m.onChunk(1200, 4);
      expect(m.lastLoudAt, 4);
      expect(m.shouldStop(5.79), isFalse);
      expect(
        m.shouldStop(5.8),
        isTrue,
      ); // 1.8 s of quiet after the last loud sound

      m = RecordingMonitor();
      expect(m.shouldStop(9.99), isFalse);
      expect(m.shouldStop(10), isTrue); // nothing said within 10 s

      m = RecordingMonitor()..onChunk(5000, 44);
      expect(m.shouldStop(44.5), isFalse);
      expect(m.shouldStop(45), isTrue); // hard cap even while still talking
    });

    test(
      'EmergencyDetector catches English and Hindi, not ordinary questions',
      () {
        for (final t in [
          'I have CHEST PAIN',
          "can't breathe",
          'मुझे सीने में दर्द है',
          'वह बेहोश हो गया',
        ]) {
          expect(EmergencyDetector.contains(t), isTrue, reason: t);
        }
        for (final t in [
          'Can I take paracetamol with metformin?',
          'What should I eat?',
        ]) {
          expect(EmergencyDetector.contains(t), isFalse, reason: t);
        }
      },
    );
  });

  group('AiApi', () {
    test('chat posts the expected JSON and parses the reply', () async {
      late http.Request seen;
      final client = MockClient((request) async {
        seen = request;
        return http.Response(
          jsonEncode({
            'answer': ' Hi ',
            'category': 'Diet',
            'is_emergency': false,
            'action': '',
            'language_code': 'hi-IN',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = AiApi(ApiClient(baseUrl: 'http://h:8000/', client: client));
      final r = await api.chat(
        question: 'क्या मैं दवा ले सकता हूँ?',
        history: const [ChatTurn('user', 'a'), ChatTurn('assistant', 'b')],
        languageCode: 'hi-IN',
      );
      expect(seen.method, 'POST');
      expect(seen.url.toString(), 'http://h:8000/ai/chat');
      final body = jsonDecode(utf8.decode(seen.bodyBytes)) as Map;
      expect(body['question'], 'क्या मैं दवा ले सकता हूँ?');
      expect(body['language_code'], 'hi-IN');
      expect(body['history'], [
        {'role': 'user', 'content': 'a'},
        {'role': 'assistant', 'content': 'b'},
      ]);
      expect(seen.headers['Content-Type'], contains('application/json'));
      expect(r.answer, 'Hi');
      expect(r.action, isNull); // empty action becomes null
      expect(r.languageCode, 'hi-IN');
    });

    test(
      'transcribe sends base64 audio; server errors surface their detail',
      () async {
        var call = 0;
        final client = MockClient((request) async {
          call++;
          if (call == 1) {
            final body = jsonDecode(request.body) as Map;
            expect(base64Decode(body['audio_base64'] as String), [1, 2, 3]);
            expect(body['mime_type'], 'audio/wav');
            // Like FastAPI: UTF-8 bytes, `application/json` with no charset.
            return http.Response.bytes(
              utf8.encode(jsonEncode({'text': ' नमस्ते '})),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response(
            jsonEncode({
              'detail': 'The assistant is unavailable right now. boom',
            }),
            502,
          );
        });
        final api = AiApi(ApiClient(baseUrl: 'http://h', client: client));
        expect(await api.transcribe(Uint8List.fromList([1, 2, 3])), 'नमस्ते');
        expect(
          () => api.transcribe(Uint8List.fromList([1])),
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'message',
              contains('boom'),
            ),
          ),
        );
      },
    );

    test('an empty answer is an error', () {
      expect(
        () => AssistantReply.fromJson({'answer': '  '}),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('VoiceAssistantController', () {
    late FakeApi api;
    late FakeRecorder rec;
    late FakeSpeaker speaker;
    late List<VoiceHealthInteraction> saved;
    late DateTime now;
    late VoiceAssistantController c;

    VoiceAssistantController make({
      AppLanguage language = AppLanguage.english,
      bool speak = true,
      LiveTranscription? Function()? startLiveTranscription,
    }) => VoiceAssistantController(
      api: api,
      recorder: rec,
      speaker: speaker,
      language: language,
      onInteraction: saved.add,
      clock: () => now,
      autoSpeakReplies: speak,
      startLiveTranscription: startLiveTranscription,
    );

    setUp(() {
      api = FakeApi();
      rec = FakeRecorder();
      speaker = FakeSpeaker();
      saved = [];
      now = DateTime(2026, 11, 3, 10);
      c = make();
    });

    tearDown(() => c.dispose());

    test('typed question: thinks, records the interaction, speaks in the reply language, then idles', () async {
      c = make(language: AppLanguage.hindi);
      api.reply = const AssistantReply(
        answer: 'ठीक है',
        category: 'Diet',
        isEmergency: false,
        languageCode: 'hi-IN',
      );
      await c.ask('  क्या मैं दवा ले सकता हूँ?  ');
      expect(api.questions, ['क्या मैं दवा ले सकता हूँ?']);
      expect(api.languages, ['hi-IN']);
      expect(saved.single.spokenAnswer, 'ठीक है');
      expect(saved.single.category, 'Diet');
      expect(saved.single.timestamp, now);
      expect(speaker.spoken.single, ('ठीक है', 'hi-IN'));
      expect(c.state, VoiceState.speaking);
      speaker.done!();
      expect(c.state, VoiceState.idle);
      expect(c.reply, 'ठीक है');
    });

    test(
      'Hindi question uses English for both the requested and spoken reply',
      () async {
        c = make(language: AppLanguage.english);
        api.reply = const AssistantReply(
          answer: 'Open your profile.',
          category: 'General Health',
          isEmergency: false,
          languageCode: 'hi-IN',
        );
        await c.ask('प्रोफ़ाइल कैसे खोलूँ?');
        expect(api.questions.single, 'प्रोफ़ाइल कैसे खोलूँ?');
        expect(api.languages.single, 'en-IN');
        expect(speaker.spoken.single, ('Open your profile.', 'en-IN'));
      },
    );

    test(
      'switching languages keeps an in-flight reply in its requested voice',
      () async {
        c = make(language: AppLanguage.hindi);
        final hindiReply = Completer<AssistantReply>();
        api.pendingChat = hindiReply.future;
        final turn = c.ask('Hello');
        await Future<void>.delayed(Duration.zero);
        expect(api.languages, ['hi-IN']);

        c.language = AppLanguage.tamil;
        hindiReply.complete(
          const AssistantReply(
            answer: 'नमस्ते',
            category: 'General Health',
            isEmergency: false,
            languageCode: 'hi-IN',
          ),
        );
        await turn;
        expect(speaker.spoken.last, ('नमस्ते', 'hi-IN'));

        api.pendingChat = null;
        api.reply = const AssistantReply(
          answer: 'வணக்கம்',
          category: 'General Health',
          isEmergency: false,
          languageCode: 'ta-IN',
        );
        await c.ask('Hello again');
        expect(api.languages, ['hi-IN', 'ta-IN']);
        expect(speaker.spoken.last, ('வணக்கம்', 'ta-IN'));
      },
    );

    test('blank question is ignored', () async {
      await c.ask('   ');
      expect(api.questions, isEmpty);
      expect(c.state, VoiceState.idle);
    });

    test('autoSpeak off: answer is saved and nothing is spoken', () async {
      c = make(speak: false);
      await c.ask('hello');
      expect(saved, hasLength(1));
      expect(speaker.spoken, isEmpty);
      expect(c.state, VoiceState.idle);
    });

    test(
      'no installed voice: answer is kept, a notice explains, no speech',
      () async {
        speaker.hasVoice = false;
        await c.ask('hello');
        expect(saved, hasLength(1));
        expect(c.state, VoiceState.idle);
        expect(c.notice, contains('No voice for this language'));
      },
    );

    test('server failure shows the message and saves nothing', () async {
      api.chatError = ApiException('HTTP 502: boom', statusCode: 502);
      await c.ask('hello');
      expect(c.state, VoiceState.failed);
      expect(
        c.errorMessage,
        'The assistant is unavailable right now. HTTP 502: boom',
      );
      expect(saved, isEmpty);
    });

    test(
      'server failure with an emergency phrase still says call 112',
      () async {
        api.chatError = ApiException('Could not reach http://x');
        await c.ask('I have chest pain');
        expect(saved.single.isEmergencyWarning, isTrue);
        expect(saved.single.category, 'Emergency');
        expect(saved.single.spokenAnswer, contains('112'));
        expect(c.state, VoiceState.speaking);
      },
    );

    test('emergency is forced even if the model misses it', () async {
      await c.ask('My father has chest pain');
      final i = saved.single;
      expect(i.isEmergencyWarning, isTrue);
      expect(i.category, 'Emergency');
      expect(i.spokenAnswer, endsWith('Please call 112 for emergency help.'));
    });

    test(
      'history sent to the server is capped at the last 8 exchanges',
      () async {
        for (var n = 0; n < 12; n++) {
          await c.ask('question $n');
          speaker.done!();
        }
        expect(api.histories.first, isEmpty);
        expect(api.histories.last, hasLength(16));
        expect(api.histories.last.first.content, 'question 3');
        c.clearConversation();
        await c.ask('again');
        expect(api.histories.last, isEmpty);
      },
    );

    test('permission denied fails with a clear message', () async {
      rec.granted = false;
      await c.startListening();
      expect(c.state, VoiceState.failed);
      expect(c.errorMessage, contains('Microphone permission is required'));
    });

    test(
      'recording: speech then quiet stops, sends a WAV, answers and speaks',
      () async {
        await c.startListening();
        expect(c.state, VoiceState.listening);
        now = now.add(const Duration(seconds: 1));
        rec.emit(4000);
        now = now.add(const Duration(milliseconds: 1800));
        await Future<void>.delayed(
          const Duration(milliseconds: 250),
        ); // let the 200 ms ticker fire
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(api.transcribed, hasLength(1));
        expect(
          String.fromCharCodes(api.transcribed.single.sublist(0, 4)),
          'RIFF',
        );
        expect(c.transcript, 'Can I take paracetamol?');
        expect(api.questions, ['Can I take paracetamol?']);
        expect(saved, hasLength(1));
        expect(rec.stops, greaterThan(0));
      },
    );

    test(
      'a direct spoken reply skips chat and plays the complete text',
      () async {
        const answer = 'Blue umbrella. Silver bicycle. The test is complete.';
        api.transcript = 'Read three sentences.';
        api.spokenReply = const AssistantReply(
          answer: answer,
          category: 'General Health',
          isEmergency: false,
          languageCode: 'en-IN',
        );
        await c.startListening();
        rec.onData!(Uint8List.fromList([0, 16]));
        await c.finishListening();
        expect(api.questions, isEmpty);
        expect(saved.single.userQuestion, api.transcript);
        expect(speaker.spoken.single, (answer, 'en-IN'));
        expect(c.state, VoiceState.speaking);
        speaker.done!();
        expect(c.state, VoiceState.idle);
      },
    );

    for (final text in <String?>['A streamed question.', null]) {
      test(
        'recording uses the final live transcript or falls back to WAV ($text)',
        () async {
          final live = FakeLiveTranscription(text);
          c.dispose();
          c = make(startLiveTranscription: () => live);
          await c.startListening();
          rec.onData!(Uint8List.fromList([0, 16]));
          await c.finishListening();
          expect(live.chunks, hasLength(1));
          expect(live.cancelled, isTrue);
          expect(api.transcribed, hasLength(text == null ? 1 : 0));
          expect(api.questions, [text ?? api.transcript]);
          expect(speaker.spoken.single.$1, api.reply.answer);
        },
      );
    }

    test('recording of only silence is never sent for transcription', () async {
      await c.startListening();
      rec.emit(100);
      await c.finishListening();
      expect(c.state, VoiceState.failed);
      expect(c.errorMessage, "I didn't hear anything. Please try again.");
      expect(api.transcribed, isEmpty);
    });

    test('transcription failure asks the user to type instead', () async {
      api.transcribeError = ApiException('boom');
      await c.startListening();
      rec.emit(4000);
      await c.finishListening();
      expect(c.state, VoiceState.failed);
      expect(c.errorMessage, contains('type your question'));
      expect(api.questions, isEmpty);
    });

    test(
      'mic toggle: listening stops and answers; speaking stops speech',
      () async {
        c.toggleListening();
        await Future<void>.delayed(Duration.zero);
        expect(c.state, VoiceState.listening);
        rec.emit(4000);
        c.toggleListening(); // stop
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(api.questions, isNotEmpty);
        expect(c.state, VoiceState.speaking);
        c.toggleListening(); // stop speaking
        await Future<void>.delayed(Duration.zero);
        expect(c.state, VoiceState.idle);
      },
    );

    test('cancel returns to idle and ignores late results', () async {
      await c.startListening();
      await c.cancel();
      expect(c.state, VoiceState.idle);
      expect(rec.stops, greaterThan(0));
    });
  });

  group('store and sheet', () {
    late AppStore store;
    late FakeApi api;
    late FakeRecorder rec;
    late FakeSpeaker speaker;

    Future<VoiceAssistantController> pump(
      WidgetTester tester, {
      bool includeDemoData = false,
    }) async {
      SharedPreferences.setMockInitialValues({});
      store = AppStore(
        await SharedPreferences.getInstance(),
        clock: () => DateTime(2026, 10, 27, 14, 7),
      )..load(includeDemoData: includeDemoData);
      api = FakeApi();
      rec = FakeRecorder();
      speaker = FakeSpeaker();
      final c = VoiceAssistantController(
        api: api,
        recorder: rec,
        speaker: speaker,
        language: store.currentLanguage,
        onInteraction: store.addVoiceInteraction,
        clock: () => DateTime(2026, 11, 3),
      );
      addTearDown(c.dispose);
      tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AppStore>.value(value: store),
            Provider<ApiClient>.value(value: ApiClient(baseUrl: 'http://fake')),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: GestureDetector(
                    key: const Key('open'),
                    onTap: () => showVoiceAssistant(context, controller: c),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      return c;
    }

    test(
      'upgrade removes persisted sample chats and keeps real chats',
      () async {
        SharedPreferences.setMockInitialValues({});
        final s = AppStore(
          await SharedPreferences.getInstance(),
          clock: () => DateTime(2026, 10, 27),
        )..load(includeDemoData: true);
        expect(s.voiceInteractions, hasLength(3));
        expect(s.voiceInteractions.every((i) => i.isSample), isTrue);
        s.addVoiceInteraction(
          VoiceHealthInteraction(
            userQuestion: 'q',
            spokenAnswer: 'a',
            category: 'Diet',
          ),
        );
        expect(s.voiceInteractions.first.userQuestion, 'q');
        expect(s.voiceInteractions.first.isSample, isFalse);
        final reloaded = AppStore(
          await SharedPreferences.getInstance(),
          clock: () => DateTime(2026, 10, 27),
        )..load();
        expect(reloaded.voiceInteractions.single.userQuestion, 'q');
        final previewReload = AppStore(await SharedPreferences.getInstance())
          ..load(includeDemoData: true);
        expect(previewReload.voiceInteractions.single.userQuestion, 'q');
      },
    );

    testWidgets(
      'shows the medical disclaimer, suggested questions and sample chats',
      (tester) async {
        await pump(tester, includeDemoData: true);
        expect(find.text('Ask by Voice'), findsOneWidget);
        expect(find.textContaining('not medical advice'), findsOneWidget);
        expect(find.byKey(const Key('voice-chip-0')), findsOneWidget);
        expect(
          find.text('Can I take Paracetamol with Metformin?'),
          findsWidgets,
        );
        expect(find.text('SAMPLE'), findsNWidgets(3));
        expect(find.text('Action: Take Metformin with food'), findsOneWidget);
        expect(find.text('Missed Dose'), findsOneWidget);
      },
    );

    testWidgets('tapping a suggested question asks it and adds a bubble', (
      tester,
    ) async {
      await pump(tester);
      expect(store.voiceInteractions, isEmpty);
      expect(find.text('SAMPLE'), findsNothing);
      await tester.tap(find.byKey(const Key('voice-chip-0')));
      await tester.pump();
      await tester.pump();
      expect(api.questions, ['Can I take Paracetamol with Metformin?']);
      expect(
        store.voiceInteractions.first.userQuestion,
        'Can I take Paracetamol with Metformin?',
      );
      expect(store.voiceInteractions.first.isSample, isFalse);
      expect(find.text('Speaking...'), findsOneWidget);
    });

    testWidgets(
      'replaces the mic with Send for a draft and accepts keyboard submit',
      (tester) async {
        await pump(tester);
        final mic = find.byKey(const Key('voice-mic'));
        final send = find.byKey(const Key('voice-send'));
        final input = find.byKey(const Key('voice-input'));
        expect(mic, findsOneWidget);
        expect(send, findsNothing);
        await tester.enterText(input, '   ');
        await tester.pump();
        expect(mic, findsOneWidget);
        expect(send, findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.send);
        expect(api.questions, isEmpty);
        await tester.enterText(input, 'Is it safe at night?');
        await tester.pump();
        expect(mic, findsNothing);
        expect(send, findsOneWidget);
        await tester.tap(send);
        await tester.pump();
        await tester.pump();
        expect(api.questions, ['Is it safe at night?']);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        expect(find.byTooltip('Stop'), findsOneWidget);
        speaker.done!();
        await tester.pump();
        expect(find.byTooltip('Ask by Voice'), findsOneWidget);
        await tester.enterText(input, 'Can I take it with food?');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pump();
        expect(api.questions, [
          'Is it safe at night?',
          'Can I take it with food?',
        ]);
      },
    );

    testWidgets('keyboard leaves the input and Send visible and tappable', (
      tester,
    ) async {
      await pump(tester);
      tester.view.physicalSize = const Size(1080, 2392);
      await tester.enterText(find.byKey(const Key('voice-input')), 'Hello');
      tester.view.viewInsets = const FakeViewPadding(bottom: 880);
      await tester.pumpAndSettle();
      final keyboardTop = (2392 - 880) / tester.view.devicePixelRatio;
      for (final key in ['voice-input', 'voice-send']) {
        final control = find.byKey(Key(key));
        expect(tester.getRect(control).bottom, lessThanOrEqualTo(keyboardTop));
        expect(control.hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byKey(const Key('voice-send')));
      await tester.pump();
      expect(api.questions, ['Hello']);
    });
    testWidgets('mic shows listening status and waveform, then stop answers', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('voice-mic')));
      await tester.pump();
      await tester.pump();
      expect(
        find.text('Listening to your voice... Speak clearly'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('voice-waveform')), findsOneWidget);
      expect(find.byTooltip('Stop'), findsOneWidget);
      rec.emit(4000);
      await tester.tap(find.byKey(const Key('voice-mic')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(api.transcribed, hasLength(1));
      expect(find.byKey(const Key('voice-waveform')), findsNothing);
      expect(
        store.voiceInteractions.first.userQuestion,
        'Can I take paracetamol?',
      );
      expect(
        speaker.spoken.single.$1,
        store.voiceInteractions.first.spokenAnswer,
      );
      expect(find.byTooltip('Stop'), findsOneWidget);
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(find.byTooltip('Ask by Voice'), findsOneWidget);
    });

    testWidgets(
      'failure message is shown; permission denial explains how to continue',
      (tester) async {
        await pump(tester);
        rec.granted = false;
        await tester.tap(find.byKey(const Key('voice-mic')));
        await tester.pump();
        await tester.pump();
        expect(
          find.textContaining('Microphone permission is required'),
          findsOneWidget,
        );
        api.chatError = ApiException(
          'HTTP 503: No AI provider is configured on the server.',
        );
        await tester.enterText(find.byKey(const Key('voice-input')), 'hello');
        await tester.pump();
        await tester.tap(find.byKey(const Key('voice-send')));
        await tester.pump();
        await tester.pump();
        expect(
          find.textContaining('The assistant is unavailable right now'),
          findsOneWidget,
        );
      },
    );

    testWidgets('Close dismisses the sheet', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('voice-close')));
      await tester.pumpAndSettle();
      expect(find.text('Ask by Voice'), findsNothing);
    });

    testWidgets('the app language is what the server is asked to answer in', (
      tester,
    ) async {
      await pump(tester);
      store.currentLanguage = AppLanguage.tamil;
      await tester.pump();
      await tester.tap(find.byKey(const Key('voice-chip-0')));
      await tester.pump();
      await tester.pump();
      expect(api.languages, ['ta-IN']);
    });
  });
}
