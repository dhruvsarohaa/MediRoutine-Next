import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'live_transcription.dart';

LiveTranscription? openLiveTranscription(
  Uri uri,
  Future<String?> Function() token,
) => _RecordingSocket(uri, token);

class _RecordingSocket implements LiveTranscription {
  _RecordingSocket(Uri uri, Future<String?> Function() token) {
    unawaited(_connect(uri, token));
  }

  final _transcript = Completer<String?>();
  final _pending = <Uint8List>[];
  WebSocket? _socket;
  bool _ended = false;
  bool _closed = false;

  Future<void> _connect(Uri uri, Future<String?> Function() token) async {
    final client = _VoiceUpgradeClient();
    try {
      final bearer = await token();
      if (_closed) return;
      if (bearer == null || bearer.isEmpty) {
        cancel();
        return;
      }
      final socket = await WebSocket.connect(
        uri.toString(),
        headers: {'Authorization': 'Bearer $bearer'},
        customClient: client,
        compression: CompressionOptions.compressionOff,
      );
      if (_closed) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      socket.listen(
        _parse,
        onError: (Object _) => cancel(),
        onDone: cancel,
        cancelOnError: true,
      );
      for (final pcm in _pending) {
        socket.add(pcm);
      }
      _pending.clear();
      if (_ended) socket.add('end');
    } on Object {
      cancel();
    } finally {
      client.close();
    }
  }

  void _parse(dynamic event) {
    if (!_ended || _transcript.isCompleted || event is! String) return;
    try {
      final decoded = jsonDecode(event);
      final text = decoded is Map ? decoded['text'] : null;
      if (text is String && text.trim().isNotEmpty) {
        _transcript.complete(text.trim());
        cancel();
      }
    } on FormatException {
      cancel();
    }
  }

  @override
  void add(Uint8List pcm) {
    if (_closed || _ended || pcm.isEmpty) return;
    if (pcm.length > 32000 || pcm.length.isOdd) {
      cancel();
      return;
    }
    final socket = _socket;
    if (socket == null) {
      _pending.add(pcm);
    } else {
      socket.add(pcm);
    }
  }

  @override
  Future<String?> finish() async {
    if (!_closed && !_ended) {
      _ended = true;
      _socket?.add('end');
    }
    return _transcript.future.timeout(
      const Duration(milliseconds: 1600),
      onTimeout: () {
        cancel();
        return null;
      },
    );
  }

  @override
  void cancel() {
    if (_closed) return;
    _closed = true;
    _pending.clear();
    if (!_transcript.isCompleted) _transcript.complete(null);
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close());
  }
}

/// Dart uses openUrl for the WebSocket handshake. Close the upgrade client after
/// the connection is handed to the socket, and never forward the credential.
class _VoiceUpgradeClient implements HttpClient {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 3);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      (await _client.openUrl(method, url))..followRedirects = false;

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
