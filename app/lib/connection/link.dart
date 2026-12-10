// The connection to the selected machine: find it (USB, Wi-Fi beacon, last address, typed address), connect over
// pinned HTTPS with the phone's key, sync the layout, keep one event stream open for the topics of the screen on
// display, and reconnect when it drops. Nothing runs while the app is paused (PERFORMANCE §3: no background work
// with the screen off). One selected machine for now; the switcher between two comes in phase 7.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../data/topics.dart';
import '../layout/layout_store.dart';
import '../prefs.dart';
import 'agent_client.dart';
import 'finder.dart';
import 'secrets.dart';

/// Why the phone isn't connected, when it is something the user must act on.
enum LinkProblem { none, notPaired, identityChanged }

class Link extends ChangeNotifier {
  Link(this.prefs, this.layout, this.topics, this.paired)
      : manualAddress = prefs.getString('address') ?? '',
        machineId = prefs.getString('machineId') {
    if (machineId == null || !paired.containsKey(machineId)) machineId = paired.keys.firstOrNull ?? machineId;
    problem = paired.isEmpty ? LinkProblem.notPaired : LinkProblem.none;
    finder.onBeacon = _beacon;
  }

  static const usbAddress = '127.0.0.1:47801';
  static const appVersion = '0.1.0';

  final Prefs prefs;
  final LayoutStore layout;
  final Topics topics;
  final Map<String, PairedMachine> paired;
  final Finder finder = Finder();

  /// Typed in the advanced settings: tried after USB, the beacon and the last address.
  String manualAddress;

  /// The address in use (or last used): 127.0.0.1 means the USB cable.
  String address = usbAddress;

  /// The selected machine: the one connected, or the last one seen (its screens still show while it is off).
  String? machineId;
  LinkState state = LinkState.offline;
  LinkProblem problem = LinkProblem.none;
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
  bool get viaUsb => address == usbAddress || address.startsWith('localhost');
  PairedMachine? get machine => paired[machineId];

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

  Future<void> setManualAddress(String a) async {
    manualAddress = a.trim();
    await prefs.setString('address', manualAddress);
    reconnect();
  }

  void reconnect() {
    _drop(retry: false);
    _failures = 0;
    unawaited(connect());
  }

  /// A computer paired on the pairing page: keep it, select it and connect.
  Future<void> adopt(PairedMachine m, String address) async {
    paired[m.id] = m;
    await Secrets.save(paired);
    if (address != usbAddress) await prefs.setString('addr.${m.id}', address);
    machineId = m.id;
    await prefs.setString('machineId', m.id);
    problem = LinkProblem.none;
    notifyListeners();
    reconnect();
  }

  /// Forget a computer on this phone (the computer still lists the phone until it is removed there).
  Future<void> forget(String id) async {
    paired.remove(id);
    await Secrets.save(paired);
    if (machineId == id) {
      _drop(retry: false);
      machineId = paired.keys.firstOrNull;
      if (machineId != null) await prefs.setString('machineId', machineId!);
      problem = LinkProblem.none;
    }
    if (paired.isEmpty) problem = LinkProblem.notPaired;
    notifyListeners();
    if (paired.isNotEmpty) reconnect();
  }

  List<String> _candidates(String id) => <String>{
        usbAddress,
        if (finder.found[id] != null) finder.found[id]!.address,
        if (prefs.getString('addr.$id') case final a? when a.isNotEmpty) a,
        if (manualAddress.isNotEmpty) manualAddress,
      }.toList();

  Future<void> connect() async {
    if (_paused || state != LinkState.offline) return;
    _retry?.cancel();
    final m = machine;
    if (m == null) {
      problem = LinkProblem.notPaired;
      notifyListeners();
      return; // nothing to connect to: the pairing page (with the finder) is the way on
    }
    final attempt = ++_attempt;
    _set(LinkState.connecting);
    var changed = false;
    for (final addr in _candidates(m.id)) {
      final c = AgentClient(addr, pin: Pin(m.fingerprint), key: m.key);
      try {
        final info = await c.getJson('/api/info');
        if (attempt != _attempt) return c.close();
        if (info['id'] != m.id) {
          c.close(); // another computer answers there (e.g. the other one on the USB cable)
          continue;
        }
        await layout.syncWith(c); // the first request that needs the key
        if (attempt != _attempt) return c.close();
        address = addr;
        if (addr != usbAddress && prefs.getString('addr.${m.id}') != addr) {
          await prefs.setString('addr.${m.id}', addr);
        }
        _client = c;
        _failures = 0;
        lastError = null;
        problem = LinkProblem.none;
        _set(LinkState.online);
        _openStream();
        unawaited(_hello(c));
        return;
      } on IdentityChanged {
        c.close();
        changed = true;
      } on AgentError catch (e) {
        c.close();
        if (attempt != _attempt) return;
        if (e.status == 401) return _unpaired(m);
        lastError = '$e';
      } catch (e) {
        c.close();
        if (attempt != _attempt) return;
        lastError = '$e';
      }
    }
    if (attempt != _attempt) return;
    if (changed) {
      problem = LinkProblem.identityChanged;
      lastError = '${IdentityChanged()}';
    } else {
      finder.probe(); // its address may have changed: ask the network (the sweep at most every 30 s)
    }
    _set(LinkState.offline);
    notifyListeners();
    _scheduleRetry();
  }

  /// The computer no longer knows this phone's key (removed in the editor): forget it, show "not paired".
  Future<void> _unpaired(PairedMachine m) async {
    debugPrint('${m.name} refused the key: not paired any more');
    _drop(retry: false);
    paired.remove(m.id);
    await Secrets.save(paired);
    problem = paired.isEmpty ? LinkProblem.notPaired : LinkProblem.none;
    lastError = '${m.name} removed this phone';
    if (paired.isNotEmpty) {
      machineId = paired.keys.first;
      reconnect();
    }
    notifyListeners();
  }

  /// A beacon from the selected machine while offline: try now instead of waiting for the retry timer.
  void _beacon(Found f) {
    if (f.id == machineId && state == LinkState.offline && !_paused && problem != LinkProblem.identityChanged) {
      _failures = 0;
      unawaited(connect());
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
      final m = machine;
      if (e is AgentError && e.status == 401 && m != null) {
        unawaited(_unpaired(m));
      } else {
        _drop(retry: true);
      }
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
    unawaited(finder.stop());
  }

  void resume() {
    _paused = false;
    _failures = 0;
    unawaited(finder.start());
    unawaited(connect());
  }

  @override
  void dispose() {
    pause();
    finder.dispose();
    super.dispose();
  }
}
