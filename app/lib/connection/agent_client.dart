// Talking to one agent: JSON requests and the server-sent event stream (AGENT §1, §3.1).
//
// Phase 4 reaches the agent over USB (`adb reverse tcp:47801 tcp:47801`), so the address is 127.0.0.1 and the
// agent stays on loopback. Pairing and HTTPS come in phase 6.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class AgentError implements Exception {
  AgentError(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'AgentError($status): $message';
}

typedef StreamEvent = ({String event, Map<String, dynamic> data});

class AgentClient {
  AgentClient(this.address);

  /// host:port
  final String address;
  final http.Client _http = http.Client();
  static const timeout = Duration(seconds: 5);

  Uri uri(String path) => Uri.parse('http://$address$path');

  Map<String, dynamic> _decode(http.Response r) {
    final v = jsonDecode(r.body.isEmpty ? '{}' : r.body);
    return v is Map<String, dynamic> ? v : {'value': v};
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final r = await _http.get(uri(path)).timeout(timeout);
    if (r.statusCode != 200) throw AgentError(r.statusCode, r.body);
    return _decode(r);
  }

  /// (status, decoded body): callers decide what a non-200 means.
  Future<(int, Map<String, dynamic>)> postJson(String path, Object? body) async {
    final r = await _http
        .post(uri(path), headers: {'Content-Type': 'application/json'}, body: jsonEncode(body ?? {}))
        .timeout(const Duration(seconds: 10));
    return (r.statusCode, _decode(r));
  }

  Future<Uint8List?> getBytes(String path) async {
    final r = await _http.get(uri(path)).timeout(timeout);
    return r.statusCode == 200 ? r.bodyBytes : null;
  }

  void close() => _http.close();

  /// Opens `/api/stream` for [topics]; cancel the subscription to close it. The stream ends with an error when the
  /// connection drops, or when nothing (not even the keep-alive sent every 15 s) arrives for [silence].
  Stream<StreamEvent> events(Iterable<String> topics, {Duration silence = const Duration(seconds: 40)}) =>
      _EventReader(uri('/api/stream?topics=${topics.join(',')}'), silence).stream;
}

class _EventReader {
  _EventReader(this.url, this.silence) {
    _out = StreamController<StreamEvent>(onListen: _start, onCancel: _stop);
  }

  final Uri url;
  final Duration silence;
  late final StreamController<StreamEvent> _out;
  http.Client? _client;
  StreamSubscription<String>? _lines;
  Timer? _watchdog;
  String? _event;
  final _data = StringBuffer();

  Stream<StreamEvent> get stream => _out.stream;

  void _fail(Object e) {
    if (!_out.isClosed) {
      _out.addError(e);
      _out.close();
    }
    _stop();
  }

  void _kick() {
    _watchdog?.cancel();
    _watchdog = Timer(silence, () => _fail(AgentError(0, 'stream silent')));
  }

  Future<void> _start() async {
    final client = _client = http.Client();
    try {
      final req = http.Request('GET', url)..headers['Accept'] = 'text/event-stream';
      final resp = await client.send(req).timeout(AgentClient.timeout);
      if (resp.statusCode != 200) throw AgentError(resp.statusCode, await resp.stream.bytesToString());
      if (_client == null) return; // cancelled meanwhile
      _kick();
      _lines = resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_line, onError: _fail, onDone: () => _fail(AgentError(0, 'stream closed')), cancelOnError: true);
    } catch (e) {
      _fail(e);
    }
  }

  void _line(String line) {
    _kick();
    if (line.isEmpty) {
      final ev = _event;
      if (ev != null && _data.isNotEmpty) {
        try {
          final v = jsonDecode(_data.toString());
          if (v is Map<String, dynamic> && !_out.isClosed) _out.add((event: ev, data: v));
        } catch (_) {
          // A broken event is skipped; the next reading repairs the state.
        }
      }
      _event = null;
      _data.clear();
    } else if (line.startsWith('event:')) {
      _event = line.substring(6).trim();
    } else if (line.startsWith('data:')) {
      if (_data.isNotEmpty) _data.write('\n');
      _data.write(line.substring(5).trimLeft());
    } // `:` comments and `retry:` need nothing
  }

  void _stop() {
    _watchdog?.cancel();
    _watchdog = null;
    _lines?.cancel();
    _lines = null;
    _client?.close();
    _client = null;
  }
}
