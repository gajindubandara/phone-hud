// Talking to one agent: JSON requests and the server-sent event stream (AGENT §1, §3.1), over HTTPS with the
// computer's certificate pinned (SECURITY §4): only a certificate whose SHA-256 matches the one stored at pairing is
// accepted; the system's trusted roots play no part. Every request carries the phone's key.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

class AgentError implements Exception {
  AgentError(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => 'AgentError($status): $message';
}

/// The computer's certificate is not the one pinned at pairing: someone else answers, or the computer made a new
/// certificate. Either way the phone must pair again.
class IdentityChanged implements Exception {
  @override
  String toString() => "This computer's identity changed: pair again";
}

/// The certificate fingerprint this connection accepts. With [fingerprint] null (pairing), the first certificate
/// seen is accepted and kept, so every later request on the client goes to that same computer.
class Pin {
  Pin([this.fingerprint]);
  String? fingerprint;
  bool mismatch = false;

  /// The certificate refused last: another paired computer's (just not the one asked for), or a stranger's.
  String? presented;

  bool accept(X509Certificate cert) {
    final fp = sha256.convert(cert.der).toString();
    if (fingerprint == null) {
      fingerprint = fp;
      return true;
    }
    if (fp == fingerprint) return true;
    mismatch = true;
    presented = fp;
    return false;
  }
}

typedef StreamEvent = ({String event, Map<String, dynamic> data});

class AgentClient {
  AgentClient(this.address, {required this.pin, this.key}) {
    _http = _newHttp();
  }

  /// host:port
  final String address;
  final Pin pin;
  final String? key;
  late final http.Client _http;
  static const timeout = Duration(seconds: 5);

  http.Client _newHttp() {
    final hc = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 4)
      ..idleTimeout = const Duration(seconds: 30) // shorter than the agent's 65 s keep-alive (__main__.py)
      ..badCertificateCallback = (cert, host, port) => pin.accept(cert);
    return IOClient(hc);
  }

  Map<String, String> get _auth => {if (key != null) 'Authorization': 'Bearer $key'};

  Uri uri(String path) => Uri.parse('https://$address$path');

  /// A TLS failure caused by the pin becomes [IdentityChanged]; anything else passes through.
  Future<T> _guard<T>(Future<T> f) async {
    try {
      return await f;
    } on HandshakeException {
      if (pin.mismatch) throw IdentityChanged();
      rethrow;
    } on http.ClientException {
      if (pin.mismatch) throw IdentityChanged();
      rethrow;
    }
  }

  Map<String, dynamic> _decode(http.Response r) {
    final v = jsonDecode(r.body.isEmpty ? '{}' : r.body);
    return v is Map<String, dynamic> ? v : {'value': v};
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final r = await _guard(_http.get(uri(path), headers: _auth).timeout(timeout));
    if (r.statusCode != 200) throw AgentError(r.statusCode, r.body);
    return _decode(r);
  }

  /// (status, decoded body): callers decide what a non-200 means.
  Future<(int, Map<String, dynamic>)> postJson(String path, Object? body) async {
    final r = await _guard(_http
        .post(uri(path), headers: {..._auth, 'Content-Type': 'application/json'}, body: jsonEncode(body ?? {}))
        .timeout(const Duration(seconds: 10)));
    if (r.statusCode == 401 && path != '/api/pair') throw AgentError(401, r.body); // not paired (any more)
    return (r.statusCode, _decode(r));
  }

  Future<Uint8List?> getBytes(String path) async {
    final r = await _guard(_http.get(uri(path), headers: _auth).timeout(timeout));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }

  void close() => _http.close();

  /// Opens `/api/stream` for [topics]; cancel the subscription to close it. The stream ends with an error when the
  /// connection drops, or when nothing (not even the keep-alive sent every 15 s) arrives for [silence].
  Stream<StreamEvent> events(Iterable<String> topics, {Duration silence = const Duration(seconds: 40)}) =>
      _EventReader(uri('/api/stream?topics=${topics.join(',')}'), silence, _newHttp, _auth).stream;
}

class _EventReader {
  _EventReader(this.url, this.silence, this.makeClient, this.headers) {
    _out = StreamController<StreamEvent>(onListen: _start, onCancel: _stop);
  }

  final Uri url;
  final Duration silence;
  final http.Client Function() makeClient;
  final Map<String, String> headers;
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
    final client = _client = makeClient();
    try {
      final req = http.Request('GET', url)
        ..headers.addAll(headers)
        ..headers['Accept'] = 'text/event-stream';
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
