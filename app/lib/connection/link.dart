// The connection to the selected machine: find it (USB, Wi-Fi beacon, last address, typed address), connect over
// pinned HTTPS with the phone's key, sync the layout, keep one event stream open for the topics of the screen on
// display, and reconnect when it drops. Nothing runs while the app is paused (PERFORMANCE §3: no background work
// with the screen off).
//
// With two paired machines, a light check every 5 s (`GET /api/info`, on kept-alive connections) tells which are on
// and which one is at the other end of the USB cable; the selection rules of CONNECTION §4 run on its results.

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

/// A paired machine that answered lately, and how.
@immutable
class Seen {
  const Seen(this.address, this.at);
  final String address;
  final DateTime at;
  bool get usb => address == Link.usbAddress;
}

class Link extends ChangeNotifier {
  Link(this.prefs, this.layout, this.topics, this.paired)
      : manualAddress = prefs.getString('address') ?? '',
        machineId = prefs.getString('machineId') {
    if (machineId == null || !paired.containsKey(machineId)) machineId = paired.keys.firstOrNull ?? machineId;
    preferred = machineId;
    problem = paired.isEmpty ? LinkProblem.notPaired : LinkProblem.none;
    finder.onBeacon = _beacon;
  }

  static const usbAddress = '127.0.0.1:47801';
  static const watchEvery = Duration(seconds: 5);
  static const switchAfter = Duration(seconds: 8); // the selected one silent this long → the other one
  static const seenFor = Duration(seconds: 12); // a machine counts as on for this long after it answered
  static const appVersion = '0.10.2'; // keep equal to pubspec.yaml (a test checks)

  /// The selected computer's HUD version (from `/api/info`), once connected.
  String? agentVersion;

  /// The selected computer runs a HUD older than this app: it should be updated (ROADMAP phase 8).
  bool get agentOld => online && agentVersion != null && versionNewer(appVersion, agentVersion!);

  /// The computer's HUD knows the `game` topic (0.9.0): an older one refuses a stream that asks for it.
  bool get agentHasGame => agentVersion != null && !versionNewer('0.9.0', agentVersion!);

  /// The `discord` topic (0.9.1).
  bool get agentHasDiscord => agentVersion != null && !versionNewer('0.9.1', agentVersion!);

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

  /// The machine chosen last (tap in the switcher, USB plugged in): selected again whenever it is on.
  String? preferred;

  /// Paired machines that answered lately, other than through the open connection.
  final Map<String, Seen> seen = {};
  String? _usbId; // the machine at the other end of the cable, if any
  bool _usbKnown = false; // false until the first look after start: a cable already in is not "plugged in"
  Timer? _watch;
  bool _watching = false;
  DateTime? _offlineSince;
  bool _everOnline = false;
  final Map<String, AgentClient> _probes = {};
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
    if (s == LinkState.online) {
      _offlineSince = null;
      _everOnline = true;
    } else {
      _offlineSince ??= DateTime.now();
    }
    notifyListeners();
  }

  /// The machines that are on now, selected one included: what the switcher shows.
  List<String> get machinesOn {
    final now = DateTime.now();
    return [
      for (final id in paired.keys)
        if ((id == machineId && online) || (seen[id] != null && now.difference(seen[id]!.at) < seenFor)) id,
    ];
  }

  /// How a machine is reached now: 'USB', 'Wi-Fi', or null if it is off.
  String? via(String id) {
    if (id == machineId && online) return viaUsb ? 'USB' : 'Wi-Fi';
    final s = seen[id];
    if (s == null || DateTime.now().difference(s.at) >= seenFor) return null;
    return s.usb ? 'USB' : 'Wi-Fi';
  }

  /// A tap in the switcher.
  Future<void> choose(String id) async {
    if (!paired.containsKey(id)) return;
    preferred = id;
    await prefs.setString('machineId', id);
    _switchTo(id);
  }

  void _switchTo(String id) {
    if (id == machineId && state != LinkState.offline) return;
    debugPrint('selecting ${paired[id]?.name}');
    machineId = id;
    problem = LinkProblem.none;
    _drop(retry: false);
    _offlineSince = DateTime.now();
    _failures = 0;
    notifyListeners();
    unawaited(connect());
  }

  /// Home's clock makes room for the music bar while the computer plays ("Now Playing", the default) or not ("Full
  /// Clock"): this phone's choice, kept.
  bool get nowPlaying => prefs.getString('homeMode') != 'clock';

  Future<void> setNowPlaying(bool on) async {
    await prefs.setString('homeMode', on ? 'music' : 'clock');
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
    machineId = preferred = m.id;
    await prefs.setString('machineId', m.id);
    problem = LinkProblem.none;
    notifyListeners();
    reconnect();
  }

  /// Forget a computer on this phone (the computer still lists the phone until it is removed there).
  Future<void> forget(String id) async {
    paired.remove(id);
    seen.remove(id);
    _probes.remove(id)?.close();
    await Secrets.save(paired);
    if (preferred == id) preferred = paired.keys.firstOrNull;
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
        agentVersion = info['version'] as String?;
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
        // Another paired machine answering there (the cable moved, an address now another's) is not a changed
        // identity: this one is just not there.
        if (!_isPaired(c.pin.presented)) changed = true;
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

  bool _isPaired(String? fingerprint) => paired.values.any((m) => m.fingerprint == fingerprint);

  /// The computer no longer knows this phone's key (removed in the editor): forget it, show "not paired".
  Future<void> _unpaired(PairedMachine m) async {
    debugPrint('${m.name} refused the key: not paired any more');
    _drop(retry: false);
    paired.remove(m.id);
    seen.remove(m.id);
    await Secrets.save(paired);
    problem = paired.isEmpty ? LinkProblem.notPaired : LinkProblem.none;
    lastError = '${m.name} removed this phone';
    if (preferred == m.id) preferred = paired.keys.firstOrNull;
    if (paired.isNotEmpty) {
      machineId = paired.keys.first;
      reconnect();
    }
    notifyListeners();
  }

  // --- which machines are on (CONNECTION §4) ------------------------------------------------------------------

  Future<void> _check() async {
    if (_watching || _paused || paired.isEmpty) return;
    _watching = true;
    try {
      // Who is at the other end of the USB cable? (Skipped while the open connection is that cable.)
      String? usb;
      if (online && viaUsb) {
        usb = machineId;
      } else {
        usb = await _probeUsb();
      }
      final plugged = _usbKnown && usb != null && usb != _usbId;
      _usbId = usb;
      _usbKnown = true;
      if (usb != null) seen[usb] = Seen(usbAddress, DateTime.now());

      // The other paired machines, on their Wi-Fi addresses.
      for (final m in paired.values) {
        if (m.id == usb || (m.id == machineId && online)) continue;
        final addr = finder.found[m.id]?.address ?? prefs.getString('addr.${m.id}');
        if (addr == null || addr.isEmpty) continue;
        if (await _probe(m, addr)) seen[m.id] = Seen(addr, DateTime.now());
      }
      if (_paused) return;
      _decide(plugged ? usb : null);
      notifyListeners(); // dots and buttons in the switcher
    } finally {
      _watching = false;
    }
  }

  /// The selection rules: USB plugged in → that machine (once); the chosen one back → it; the selected one silent
  /// for 8 s (or never reached since start) → another one that is on.
  void _decide(String? plugged) {
    final on = machinesOn;
    if (plugged != null && plugged == machineId && online && !viaUsb) {
      debugPrint('cable reaches ${paired[plugged]?.name}: moving the connection to it');
      return reconnect(); // the cable comes first in _candidates
    }
    if (plugged != null && plugged != machineId) {
      preferred = plugged;
      unawaited(prefs.setString('machineId', plugged));
      return _switchTo(plugged);
    }
    if (preferred != null && preferred != machineId && on.contains(preferred)) return _switchTo(preferred!);
    final since = _offlineSince;
    if (online || since == null) return;
    if (on.contains(machineId)) return; // it answers: the connection is on its way
    if (_everOnline && DateTime.now().difference(since) < switchAfter) return;
    final other = on.where((id) => id != machineId).firstOrNull;
    if (other != null) _switchTo(other);
  }

  /// `/api/info` on the cable without knowing who answers: trusted only if the certificate is one paired with.
  Future<String?> _probeUsb() async {
    final c = AgentClient(usbAddress, pin: Pin()); // records whatever certificate is there
    try {
      final info = await c.getJson('/api/info').timeout(const Duration(seconds: 3));
      final m = paired[info['id']];
      return m != null && m.fingerprint == c.pin.fingerprint ? m.id : null;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  Future<bool> _probe(PairedMachine m, String addr) async {
    var c = _probes[m.id];
    if (c == null || c.address != addr) {
      c?.close();
      c = _probes[m.id] = AgentClient(addr, pin: Pin(m.fingerprint), key: m.key);
    }
    try {
      final info = await c.getJson('/api/info').timeout(const Duration(seconds: 3));
      return info['id'] == m.id;
    } catch (_) {
      _probes.remove(m.id)?.close();
      return false;
    }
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

  /// Sends a change made on the phone (the theme) to the computer now; offline, the next connection does.
  Future<void> syncLayout() async {
    final c = client;
    if (c == null) return;
    try {
      await layout.syncWith(c);
    } catch (e) {
      debugPrint('layout sync failed: $e');
    }
  }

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
    _watch?.cancel();
    _drop(retry: false);
    for (final c in _probes.values) {
      c.close();
    }
    _probes.clear();
    seen.clear();
    _usbId = null;
    _usbKnown = false;
    unawaited(finder.stop());
  }

  void resume() {
    _paused = false;
    _failures = 0;
    _everOnline = false;
    _offlineSince = DateTime.now();
    // The last chosen machine first (CONNECTION §4: app start).
    if (preferred != null && paired.containsKey(preferred)) machineId = preferred;
    unawaited(finder.start());
    unawaited(connect());
    _watch?.cancel();
    _watch = Timer.periodic(watchEvery, (_) => unawaited(_check()));
    Timer(const Duration(seconds: 2), () => unawaited(_check())); // a first look soon after start
  }

  @override
  void dispose() {
    pause();
    finder.dispose();
    super.dispose();
  }
}

/// "1.2.3" newer than "1.2.0"? Missing or non-numeric parts count as 0.
bool versionNewer(String a, String b) {
  List<int> parts(String v) => [for (final p in v.split('+').first.split('.')) int.tryParse(p) ?? 0];
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}
