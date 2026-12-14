import 'dart:typed_data';

abstract interface class LiveTranscription {
  void add(Uint8List pcm);
  Future<String?> finish();
  void cancel();
}
