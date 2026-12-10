// The connection to the selected machine (one machine in phase 4): connect, sync the layout, keep one event
// stream open for the topics of the screen on display, and reconnect when it drops. Nothing runs while the app is
// paused (PERFORMANCE §3: no background work with the screen off).

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../prefs.dart';

import '../data/topics.dart';
import '../layout/layout_store.dart';
import 'agent_client.dart';

class Link extends ChangeNotifier {
  Link(this.prefs, this.layout, this.topics)
      : address = prefs.getString('address') ?? defaultAddress,
        machineId = prefs.getString('machineId');

  static const defaultAddress = '127.0.0.1:47801';
  static const appVersion = '0.1.0';

  final Prefs prefs;
  final LayoutStore layout;
  final Topics topics;

  String address;
  /// The selected machine: the one connected, or the last one seen (its screens still show while it is off).
  String? machineId;
  LinkState state = LinkState.offline;
  String? lastError;

  AgentClient? _client;
  StreamSubscription<StreamEvent>? _stream;
  Set<String> _streamTopics = const {};
  Set<String> _wanted = const {};
  Timer? _wantTimer;
  Timer? _retry;
  int _failures = 0;
  bool _paused = false;
  int _attempt = 0; // a newer attempt makes older ones give up

  AgentClient? get client => state == LinkState.online ? _client : null;
  bool get online => state == LinkState.online;

  void _set(LinkState s) {
    if (state == s) return;
    state = s;
    notifyListeners();
  }

  /// This phone's rotation choice: `layout` (as set in the editor), `auto`, `portrait` or `landscape`.
  String get rotation => prefs.getString('rotation') ?? 'layout';

  Future<void> setRotation(String r) async {
    await prefs.setString('rotation', r);
    notifyListeners();
  }

  Future<void> setAddress(String a) async {
    address = a.trim().isEmpty ? defaultAddress : a.trim();
    await prefs.setString('address', address);
    _drop(retry: false);
    _failures = 0;
    unawaited(connect());
  }

  Future<void> connect() async {
    if (_paused || state != LinkState.offline) return;
    _retry?.cancel();
    final attempt = ++_attempt;
    _set(LinkState.connecting);
    final c = AgentClient(address);
    try {
      final info = await c.getJson('/api/info');
      if (attempt != _attempt) return c.close();
      final id = info['id'] as String;
      if (id != machineId) {
        machineId = id;
        await prefs.setString('machineId', id);
      }
      await layout.syncWith(c);
      if (attempt != _attempt) return c.close();
      _client = c;
      _failures = 0;
      lastError = null;
      _set(LinkState.online);
      _openStream();
      unawaited(_hello(c));
    } catch (e) {
      c.close();
      if (attempt != _attempt) return;
      lastError = '$e';
      _set(LinkState.offline);
      _scheduleRetry();
    }
  }

  /// The phone's screen, so the editor draws its frame with the same shape (AGENT §1.1).
  Future<void> _hello(AgentClient c) async {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final size = view.physicalSize;
    try {
      await c.postJson('/api/phone/hello', {
        'width': size.width.round(),
        'height': size.height.round(),
        'pixelRatio': view.devicePixelRatio,
        'orientation': size.width > size.height ? 'landscape' : 'portrait',
        'appVersion': Link.appVersion,
      });
    } catch (e) {
      debugPrint('hello failed: $e'); // only the editor's frame shape depends on it
    }
  }

  void _scheduleRetry() {
    if (_paused) return;
    _retry?.cancel();
    final secs = [2, 3, 5, 10][_failures.clamp(0, 3)];
    _failures++;
    _retry = Timer(Duration(seconds: secs), connect);
  }

  /// The topics of the screen on display. Applied after 1 s, so fast swiping doesn't churn the stream.
  void want(Set<String> topics) {
    _wanted = topics;
    _wantTimer?.cancel();
    _wantTimer = Timer(const Duration(seconds: 1), () {
      if (online && !setEquals(_streamTopics, _streamSet())) _openStream();
    });
  }

  // The stream needs one topic; `system` (every 60 s) keeps `layout` events coming on a screen with no computer data.
  Set<String> _streamSet() => _wanted.isEmpty ? const {'system'} : _wanted;

  void _openStream() {
    final c = _client;
    if (c == null) return;
    _stream?.cancel();
    _streamTopics = _streamSet();
    _stream = c.events(_streamTopics).listen((e) {
      if (e.event == 'layout') {
        layout.refreshFrom(c).catchError((Object err) => debugPrint('layout refresh failed: $err'));
      } else {
        topics.apply(e.event, e.data);
      }
    }, onError: (Object e) {
      lastError = '$e';
      _drop(retry: true);
    }, cancelOnError: true);
  }

  void _drop({required bool retry}) {
    _attempt++;
    _stream?.cancel();
    _stream = null;
    _streamTopics = const {};
    _client?.close();
    _client = null;
    topics.clearAll();
    _set(LinkState.offline);
    if (retry) _scheduleRetry();
  }

  void pause() {
    _paused = true;
    _retry?.cancel();
    _wantTimer?.cancel();
    _drop(retry: false);
  }

  void resume() {
    _paused = false;
    _failures = 0;
    unawaited(connect());
  }

  @override
  void dispose() {
    pause();
    super.dispose();
  }
}
