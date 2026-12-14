import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/features/voice/voice_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'prepares the selected locale once and speaks each complete reply',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'getLanguages' ? ['en_US', 'en_IN', 'hi_IN'] : 1;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final speaker = FlutterTtsSpeaker();
      expect(await speaker.prepare('en-IN'), 'en-IN');
      expect(calls.map((call) => call.method), [
        'getLanguages',
        'setLanguage',
        'setSpeechRate',
      ]);

      const fullReply = 'The umbrella is for shade. The bicycle is for riding.';
      expect(await speaker.speak(fullReply, 'en-IN', () {}), isTrue);
      expect(calls.last.method, 'speak');
      expect(calls.last.arguments, fullReply);
      expect(calls.where((call) => call.method == 'setLanguage'), hasLength(1));

      expect(await speaker.speak('नमस्ते।', 'hi-IN', () {}), isTrue);
      expect(
        calls.where((call) => call.method == 'setLanguage').last.arguments,
        'hi-IN',
      );
    },
  );

  test('selects an installed Android voice for the exact locale', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('flutter_tts');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'getLanguages' => ['en-IN', 'hi-IN'],
        'getVoices' => [
          {
            'name': 'english-network',
            'locale': 'en-IN',
            'network_required': '1',
            'features': '',
          },
          {
            'name': 'english-available-to-download',
            'locale': 'en-IN',
            'network_required': '0',
            'features': 'notInstalled',
          },
          {
            'name': 'english-installed',
            'locale': 'en-IN',
            'network_required': '0',
            'features': '',
          },
        ],
        _ => 1,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final speaker = FlutterTtsSpeaker();
    expect(await speaker.prepare('en-IN'), 'en-IN');
    expect(calls.singleWhere((call) => call.method == 'setVoice').arguments, {
      'locale': 'en-IN',
      'name': 'english-installed',
    });
    expect(calls.where((call) => call.method == 'setLanguage'), isEmpty);

    expect(await speaker.prepare('hi-IN'), 'hi-IN');
    expect(
      calls.singleWhere((call) => call.method == 'setLanguage').arguments,
      'hi-IN',
    );
  });
}
