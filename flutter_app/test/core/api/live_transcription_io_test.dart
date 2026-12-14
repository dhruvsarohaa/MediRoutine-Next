import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mediroutine/core/api/live_transcription_io.dart';

void main() {
  test(
    'buffers microphone audio before connect and returns final text',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        expect(
          request.headers.value('Authorization'),
          'Bearer synthetic-token',
        );
        final socket = await WebSocketTransformer.upgrade(request);
        final audio = <List<int>>[];
        await for (final frame in socket) {
          if (frame == 'end') {
            expect(audio, [
              [0, 8],
              [0, 16],
            ]);
            socket.add('{"text":"Final reply transcript."}');
            break;
          }
          audio.add(frame as List<int>);
        }
        await socket.close();
      });
      final recording = openLiveTranscription(
        Uri.parse('ws://127.0.0.1:${server.port}'),
        () async => 'synthetic-token',
      )!;
      addTearDown(recording.cancel);
      recording.add(Uint8List.fromList([0, 8]));
      recording.add(Uint8List.fromList([0, 16]));
      expect(await recording.finish(), 'Final reply transcript.');
    },
  );

  test('leaves a redirect unfollowed', () async {
    final target = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => target.close(force: true));
    var received = false;
    target.listen((request) async {
      received = true;
      await request.response.close();
    });
    final source = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => source.close(force: true));
    source.listen((request) async {
      await request.response.redirect(
        Uri.parse('http://127.0.0.1:${target.port}'),
      );
    });
    final recording = openLiveTranscription(
      Uri.parse('ws://127.0.0.1:${source.port}'),
      () async => 'synthetic-token',
    )!;
    addTearDown(recording.cancel);
    expect(await recording.finish(), isNull);
    expect(received, isFalse);
  });
}
