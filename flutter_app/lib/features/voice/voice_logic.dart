import 'dart:typed_data';

/// `EmergencyDetector` (VoiceAssistantModels.swift:185-197): a deterministic safety net that does
/// not depend on any model. Same phrase list as the backend (`Backend/ai.py`).
class EmergencyDetector {
  const EmergencyDetector._();

  static const phrases = [
    'chest pain',
    'heart attack',
    "can't breathe",
    'cannot breathe',
    'trouble breathing',
    'difficulty breathing',
    'shortness of breath',
    'unconscious',
    'fainted',
    'stroke',
    'heavy bleeding',
    'bleeding heavily',
    'overdose',
    'suicide',
    'kill myself',
    'seizure',
    'सीने में दर्द',
    'सांस नहीं',
    'साँस नहीं',
    'बेहोश',
    'दिल का दौरा',
    'आत्महत्या',
    'खून बह',
  ];

  static bool contains(String text) {
    final lower = text.toLowerCase();
    return phrases.any(lower.contains);
  }
}

/// Wraps raw 16 kHz mono 16-bit little-endian PCM in a WAV container (the format the backend and
/// both providers accept), so no file access is needed on any platform.
Uint8List pcm16ToWav(Uint8List pcm, {int sampleRate = 16000}) {
  const channels = 1;
  const bitsPerSample = 16;
  final byteRate = sampleRate * channels * bitsPerSample ~/ 8;
  final header = ByteData(44);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, channels, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, byteRate, Endian.little);
  header.setUint16(32, channels * bitsPerSample ~/ 8, Endian.little);
  header.setUint16(34, bitsPerSample, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  final out = BytesBuilder(copy: false)
    ..add(header.buffer.asUint8List())
    ..add(pcm);
  return out.toBytes();
}

/// Peak absolute sample (of 32767) in a chunk of 16-bit little-endian PCM.
int peakAmplitude(Uint8List pcm) {
  var peak = 0;
  final view = ByteData.sublistView(pcm);
  for (var i = 0; i + 1 < pcm.length; i += 2) {
    final v = view.getInt16(i, Endian.little).abs();
    if (v > peak) peak = v;
  }
  return peak;
}

/// Decides when a recording ends, from the microphone level only (the Swift `WAVWriter` +
/// `SpeechService` timers). Times are seconds since the recording started.
class RecordingMonitor {
  /// Peak below which a recording is treated as silence (WAVWriter.speechThreshold).
  static const speechThreshold = 500;

  /// Higher bar used to decide the user is still talking (WAVWriter.endOfSpeechThreshold).
  static const endOfSpeechThreshold = 1200;
  static const quietSecondsToStop = 1.8;
  static const noSpeechSecondsToStop = 10.0;
  static const maxRecordingSeconds = 45.0;

  int peak = 0;
  double? lastLoudAt;

  bool get hadSpeech => peak >= speechThreshold;

  void onChunk(int chunkPeak, double elapsed) {
    if (chunkPeak > peak) peak = chunkPeak;
    if (chunkPeak >= endOfSpeechThreshold) lastLoudAt = elapsed;
  }

  /// True when the recording should stop now.
  bool shouldStop(double elapsed) {
    if (elapsed >= maxRecordingSeconds) return true;
    final loud = lastLoudAt;
    if (loud == null) return elapsed >= noSpeechSecondsToStop;
    return elapsed - loud >= quietSecondsToStop - 1e-9; // tolerate float error
  }
}
