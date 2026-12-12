// The phone's heat guard and charge reminder (layout `shared.phone.battery`, SCREENS-AND-WIDGETS §5).
//
// Heat: at `warnC` the screen dims and the top bar shows the temperature; at `offC` the screen turns off (device-admin
// lock, DarkOff.kt) and comes back by itself once the battery is 2 degrees below `warnC`. Charge: the top bar says
// "Unplug" at `unplugAt` % while charging and "Plug in" at `plugAt` % or less when not. HUD can't stop the charger.
//
// Every warning and shut-off is written to a small file (last 20) so the next time HUD is opened it can say what
// happened (the "While you were away" card, and the list in Settings). Reads come from PhoneStatus: once a minute
// while HUD is on screen, nothing in the background (PERFORMANCE §1.2).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../layout/layout_store.dart';
import '../platform.dart';
import 'phone_status.dart';

enum HeatLevel { ok, warn, hot }

/// The next heat level for a reading. Going down needs 2 degrees below the warning, so it doesn't flicker.
HeatLevel nextHeat(HeatLevel now, double t, {required int warnC, required int offC}) {
  if (t >= offC) return HeatLevel.hot;
  if (t >= warnC) return HeatLevel.warn;
  if (now != HeatLevel.ok && t >= warnC - 2) return HeatLevel.warn;
  return HeatLevel.ok;
}

/// "Unplug" or "Plug in" when the level asks for it, else null.
String? chargeReminder(int percent, bool charging, {required int unplugAt, required int plugAt}) {
  if (percent < 0) return null;
  if (charging && percent >= unplugAt) return 'Unplug';
  if (!charging && percent <= plugAt) return 'Plug in';
  return null;
}

class BatteryEvent {
  BatteryEvent(this.time, this.kind, this.tempC, this.percent, this.charging, {this.seen = false});

  final DateTime time;
  final String kind; // 'warn' | 'off' | 'hot' (too hot, but the screen could not be turned off)
  final double? tempC;
  final int percent;
  final bool charging;
  bool seen;

  String get title => switch (kind) {
    'warn' => 'Battery got warm: screen dimmed',
    'off' => 'Battery too hot: screen turned off',
    _ => 'Battery too hot (screen could not be turned off)',
  };

  String get detail =>
      '${tempC == null ? '' : '${tempC!.toStringAsFixed(1)} °C · '}$percent %${charging ? ' · charging' : ''}';

  Map<String, Object?> toJson() => {
    't': time.toUtc().toIso8601String(),
    'k': kind,
    'c': tempC,
    'p': percent,
    'ch': charging,
    's': seen,
  };

  static BatteryEvent? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = DateTime.tryParse('${j['t']}');
    if (t == null) return null;
    return BatteryEvent(
      t.toLocal(),
      '${j['k']}',
      (j['c'] as num?)?.toDouble(),
      (j['p'] as num?)?.toInt() ?? -1,
      j['ch'] == true,
      seen: j['s'] == true,
    );
  }
}

class BatteryCare extends ChangeNotifier {
  LayoutStore? _layout;
  PhoneStatus? _status;
  HeatLevel level = HeatLevel.ok;
  final List<BatteryEvent> events = [];
  DateTime? _lockedAt;
  File? _file;

  static const maxEvents = 20;

  Map<String, dynamic> get _opts => (_layout?.phoneOptions['battery'] as Map<String, dynamic>?) ?? const {};
  bool get heatOn => _opts['heat'] != false;
  int get warnC => ((_opts['warnC'] as num?) ?? 40).toInt().clamp(30, 50);
  int get offC => ((_opts['offC'] as num?) ?? 45).toInt().clamp(warnC + 1, 60);
  bool get reminderOn => _opts['reminder'] == true;
  int get unplugAt => ((_opts['unplugAt'] as num?) ?? 80).toInt().clamp(50, 100);
  int get plugAt => ((_opts['plugAt'] as num?) ?? 50).toInt().clamp(5, 80);

  /// The screen is dimmed for heat.
  bool get dim => heatOn && level != HeatLevel.ok;

  /// "Unplug" / "Plug in" for the top bar, or null.
  String? get reminder => !reminderOn || _status == null
      ? null
      : chargeReminder(_status!.percent, _status!.charging, unplugAt: unplugAt, plugAt: plugAt);

  List<BatteryEvent> get unseen => [for (final e in events) if (!e.seen) e];

  void attach(LayoutStore layout, PhoneStatus status) {
    _layout = layout;
    _status = status;
    status.addListener(_check);
    layout.addListener(_check);
  }

  Future<void> load() async {
    try {
      _file = File('${await appDir()}/battery_events.json');
      if (await _file!.exists()) {
        final list = jsonDecode(await _file!.readAsString());
        if (list is List) {
          events
            ..clear()
            ..addAll(list.map(BatteryEvent.fromJson).whereType<BatteryEvent>().take(maxEvents));
          notifyListeners();
        }
      }
    } catch (e) {
      debugPrint('battery events: $e');
    }
  }

  Future<void> _save() async {
    try {
      await _file?.writeAsString(jsonEncode([for (final e in events) e.toJson()]), flush: true);
    } catch (e) {
      debugPrint('battery events: $e');
    }
  }

  /// HUD is on screen again (the screen was off, or another app was in front): tell the page to show what's new.
  void resumed() {
    if (unseen.isNotEmpty) notifyListeners();
  }

  void markSeen() {
    var changed = false;
    for (final e in events) {
      if (!e.seen) {
        e.seen = true;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      _save();
    }
  }

  void clearEvents() {
    events.clear();
    notifyListeners();
    _save();
  }

  /// A warning happens in front of the screen (the top bar shows it), so it is logged as already seen; only a
  /// shut-off waits to be told on the next look.
  void _log(String kind, double t) {
    final s = _status!;
    events.insert(0, BatteryEvent(DateTime.now(), kind, t, s.percent, s.charging, seen: kind == 'warn'));
    if (events.length > maxEvents) events.removeRange(maxEvents, events.length);
    _save();
  }

  void _check() {
    final s = _status;
    final t = s?.tempC;
    var next = HeatLevel.ok;
    if (heatOn && t != null) next = nextHeat(level, t, warnC: warnC, offC: offC);
    final before = level;
    level = next;
    if (next == HeatLevel.hot && t != null) {
      // Lock the screen when it first gets too hot, and again every 2 minutes if someone wakes it while it still is
      // (the minute reading is the pause that lets them see the warning).
      final now = DateTime.now();
      if (_lockedAt == null || now.difference(_lockedAt!) > const Duration(minutes: 2)) {
        _lockedAt = now;
        final first = before != HeatLevel.hot;
        heatOff((warnC - 2).toDouble()).then((ok) {
          if (first) _log(ok ? 'off' : 'hot', t);
        });
      }
    } else if (next != HeatLevel.hot) {
      _lockedAt = null;
      if (next == HeatLevel.warn && before == HeatLevel.ok && t != null) _log('warn', t);
    }
    notifyListeners();
  }
}

final batteryCare = BatteryCare();
