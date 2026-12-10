// Wi-Fi discovery (CONNECTION §2): listen for the agents' beacons on UDP 47802 and send a probe when starting, so
// a computer answers at once. Runs only while HUD is on screen, with Android's multicast lock held.
//
// Some networks (Wi-Fi repeaters, "client isolation" for broadcasts) drop broadcast packets in both directions,
// while direct packets still pass. So a probe also goes directly to every address of the phone's own /24 network
// (254 packets of 23 bytes, about 6 KB), at most every 30 s and only while looking; agents answer each probe
// directly.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../platform.dart';

@immutable
class Found {
  const Found(this.id, this.name, this.address, this.seen);
  final String id;
  final String name;
  final String address; // ip:port
  final DateTime seen;
}

class Finder extends ChangeNotifier {
  static const port = 47802;
  static const _probe = '{"app":"hud","probe":1}';
  static const forgetAfter = Duration(seconds: 15); // 5 missed beacons; a computer found by sweeping is re-probed
  static const sweepEvery = Duration(seconds: 30);

  final Map<String, Found> found = {};
  RawDatagramSocket? _socket;
  Timer? _sweep;
  bool _running = false;
  DateTime? _swept;

  /// Called with each beacon (new or repeated), so the link can reconnect at once when its computer turns up.
  void Function(Found)? onBeacon;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    try {
      await setMulticast(true);
      final s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port, reuseAddress: true);
      if (!_running) {
        s.close();
        return;
      }
      _swept = null;
      s.broadcastEnabled = true;
      _socket = s;
      s.listen((e) {
        if (e == RawSocketEvent.read) {
          final d = s.receive();
          if (d != null) _packet(d);
        }
      });
      probe();
      _sweep = Timer.periodic(const Duration(seconds: 5), (_) => _forgetOld());
    } catch (e) {
      debugPrint('discovery unavailable: $e'); // the remembered or typed address still works
    }
  }

  /// Ask every computer to answer now: a broadcast, plus the direct sweep when it is due (or [sweep] forces it).
  void probe({bool sweep = false}) {
    final s = _socket;
    if (s == null) return;
    final data = utf8.encode(_probe);
    try {
      s.send(data, InternetAddress('255.255.255.255'), port);
    } catch (e) {
      debugPrint('probe failed: $e');
    }
    final now = DateTime.now();
    if (sweep || _swept == null || now.difference(_swept!) >= sweepEvery) {
      _swept = now;
      unawaited(_sweepNetwork(s, data));
    }
  }

  Future<void> _sweepNetwork(RawDatagramSocket s, List<int> data) async {
    try {
      final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final i in ifs) {
        if (!i.name.startsWith('wlan')) continue; // Wi-Fi only (not mobile data or the USB tether)
        for (final a in i.addresses) {
          final b = a.rawAddress;
          if (a.isLoopback || a.isLinkLocal || b.length != 4) continue;
          for (var h = 1; h < 255; h++) {
            if (h == b[3] || !identical(s, _socket)) continue;
            s.send(data, InternetAddress.fromRawAddress(Uint8List.fromList([b[0], b[1], b[2], h])), port);
          }
        }
      }
    } catch (e) {
      debugPrint('sweep failed: $e');
    }
  }

  void _packet(Datagram d) {
    if (d.data.length > 512) return;
    try {
      final m = jsonDecode(utf8.decode(d.data));
      if (m is! Map || m['app'] != 'hud' || m['probe'] != null) return;
      final id = m['id'], name = m['name'], p = m['port'];
      if (id is! String || name is! String || p is! int || p <= 0 || p > 65535 || id.length > 64) return;
      final f = Found(id, name.length > 40 ? name.substring(0, 40) : name, '${d.address.address}:$p', DateTime.now());
      final old = found[id];
      found[id] = f;
      if (old == null || old.address != f.address || old.name != f.name) notifyListeners();
      onBeacon?.call(f);
    } catch (_) {
      // Not ours.
    }
  }

  void _forgetOld() {
    final now = DateTime.now();
    // Computers found only by the sweep send no beacons that reach us: keep asking them (a few packets).
    for (final f in found.values) {
      if (now.difference(f.seen) > const Duration(seconds: 6)) {
        try {
          final parts = f.address.split(':');
          _socket?.send(utf8.encode(_probe), InternetAddress(parts[0]), port);
        } catch (_) {}
      }
    }
    final before = found.length;
    found.removeWhere((_, f) => now.difference(f.seen) > forgetAfter);
    if (found.length != before) notifyListeners();
  }

  Future<void> stop() async {
    _running = false;
    _sweep?.cancel();
    _socket?.close();
    _socket = null;
    found.clear();
    try {
      await setMulticast(false);
    } catch (_) {}
  }
}
