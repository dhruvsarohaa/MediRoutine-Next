import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:record/record.dart';

/// Microphone access, behind an interface so the controller can be tested without a device.
abstract class VoiceRecorder {
  /// Starts streaming 16 kHz mono 16-bit PCM to [onData]. Returns false when the microphone
  /// permission was refused.
  Future<bool> start(void Function(Uint8List pcm) onData);

  Future<void> stop();
}

/// Uses `package:record` (7.1.2, verified on pub.dev: Android + web). Streaming PCM works on every
/// platform without file access.
class RecordPackageRecorder implements VoiceRecorder {
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;

  @override
  Future<bool> start(void Function(Uint8List pcm) onData) async {
    if (!await _recorder.hasPermission()) return false;
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );
    _sub = stream.listen(onData);
    return true;
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    if (await _recorder.isRecording()) await _recorder.stop();
  }
}

/// Text-to-speech, behind an interface for tests.
abstract class VoiceSpeaker {
  /// Speaks [text] in [languageCode] (e.g. `hi-IN`). Returns false when the device has no voice
  /// for that language (nothing is spoken then). [onDone] fires when speech ends or is stopped.
  Future<bool> speak(String text, String languageCode, void Function() onDone);

  Future<void> stop();

  Future<void> dispose();
}

class FlutterTtsSpeaker implements VoiceSpeaker {
  FlutterTts? _tts;
  Future<String?>? _voice;
  String? _requestedLanguage;

  /// Bind the engine and load the selected voice before processing the first turn.
  Future<String?> prepare(String languageCode) {
    final current = _voice;
    if (_requestedLanguage == languageCode && current != null) return current;
    _requestedLanguage = languageCode;
    return _voice = _prepareVoice(languageCode, current);
  }

  Future<String?> _prepareVoice(
    String languageCode,
    Future<String?>? previous,
  ) async {
    await previous;
    final tts = _tts ??= FlutterTts();
    try {
      final reported = (await tts.getLanguages) as List?;
      final languages = reported
          ?.map((tag) => tag.toString().replaceAll('_', '-'))
          .toList();
      if (languages == null) return null;
      final wanted = languageCode.toLowerCase();
      final base = wanted.split('-').first;
      final matching = languages.where(
        (tag) => tag.toLowerCase().split('-').first == base,
      );
      final locale =
          matching.where((tag) => tag.toLowerCase() == wanted).firstOrNull ??
          matching.firstOrNull;
      if (locale == null) return null;
      if (!await _setInstalledAndroidVoice(tts, locale) &&
          await tts.setLanguage(locale) == 0) {
        return null;
      }
      await tts.setSpeechRate(0.45);
      return locale;
    } on Exception {
      return null;
    }
  }

  Future<bool> _setInstalledAndroidVoice(FlutterTts tts, String locale) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final voices = await tts.getVoices.timeout(
        const Duration(milliseconds: 400),
      );
      if (voices is! List) return false;
      for (final voice in voices.whereType<Map>()) {
        final name = voice['name'];
        final tag = voice['locale'];
        final features = voice['features'];
        if (name is String &&
            tag is String &&
            tag.toLowerCase() == locale.toLowerCase() &&
            voice['network_required'] == '0' &&
            features is String &&
            !features.split('\t').contains('notInstalled')) {
          return await tts.setVoice({'name': name, 'locale': tag}) == 1;
        }
      }
    } on Exception {
      // Keep the platform's language selection when querying voices fails.
    }
    return false;
  }

  @override
  Future<bool> speak(
    String text,
    String languageCode,
    void Function() onDone,
  ) async {
    final voiceLocale = await prepare(languageCode);
    if (voiceLocale == null) {
      _voice = null;
      return false;
    }
    final tts = _tts!;
    // Opt-in release QA evidence from the device engine. Never log the spoken text.
    const tracePlayback = bool.fromEnvironment('VOICE_PLAYBACK_DIAGNOSTICS');
    if (tracePlayback) {
      tts.setStartHandler(() => debugPrint('VoicePlayback start $voiceLocale'));
    }
    tts.setCompletionHandler(() {
      if (tracePlayback) debugPrint('VoicePlayback completed $voiceLocale');
      onDone();
    });
    tts.setCancelHandler(onDone);
    tts.setErrorHandler((_) => onDone());
    return await tts.speak(text) != 0;
  }

  @override
  Future<void> stop() async => _tts?.stop();

  @override
  Future<void> dispose() async => _tts?.stop();
}
