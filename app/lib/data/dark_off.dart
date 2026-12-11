// Screen off in the dark (layout `shared.phone.darkOff`, SCREENS-AND-WIDGETS §5): when the room has been dark for
// `minutes`, the screen turns off; the Android side (DarkOff.kt) watches the light and turns it on again when the
// light comes back. The countdown runs here, while HUD is on screen, and shows under the settings button.
//
// Dark: below `darkLux`; the screen comes on again above it (the user's choice, 2026-12-11). The countdown starts on the first dark reading, starts again on a touch, and stops
// once it has been light for a few seconds (a passing shadow or a phone screen nearby does not end it).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../layout/layout_store.dart';
import '../platform.dart';

class DarkOff extends ChangeNotifier {
  LayoutStore? _layout;
  bool _resumed = false;
  bool _listening = false;
  bool hasSensor = true;
  bool allowed = false;

  /// The latest reading, or null before the first one.
  double? lux;

  /// Seconds left before the screen goes off, while counting down.
  int? left;

  /// Counts light wake-ups; HUD's page listens and goes back to Home (the clock).
  final lightWakes = ValueNotifier<int>(0);

  Timer? _tick;
  DateTime? _lightSince;

  static const lightFor = Duration(seconds: 3);

  Map<String, dynamic> get _opts => (_layout?.phoneOptions['darkOff'] as Map<String, dynamic>?) ?? const {};
  bool get enabled => _opts['enabled'] == true;
  int get minutes => ((_opts['minutes'] as num?) ?? 5).toInt().clamp(1, 60);
  int get darkLux => ((_opts['darkLux'] as num?) ?? 3).toInt().clamp(1, 200);

  void attach(LayoutStore layout) {
    _layout = layout;
    onLux(_reading, woke: () => lightWakes.value++);
    layout.addListener(_apply);
  }

  void resume() {
    _resumed = true;
    _apply();
    darkOffAllowed().then((v) {
      if (v != allowed) {
        allowed = v;
        notifyListeners();
      }
    });
  }

  void pause() {
    _resumed = false;
    _apply();
  }

  /// The settings page shows the light now even while the feature is off, to help pick the dark level.
  bool _settingsOpen = false;
  set settingsOpen(bool v) {
    _settingsOpen = v;
    _apply();
  }

  void _apply() {
    final want = _resumed && (enabled || _settingsOpen);
    if (want != _listening) {
      _listening = want;
      lightListen(want).then((has) {
        if (want && has != hasSensor) {
          hasSensor = has;
          notifyListeners();
        }
      });
    }
    if (!_resumed || !enabled) _stop();
  }

  void _reading(double v) {
    lux = v;
    if (enabled && _resumed) {
      if (v < darkLux) {
        _lightSince = null;
        if (left == null) _start();
      } else {
        _lightSince ??= DateTime.now();
      }
    }
    notifyListeners();
  }

  /// A touch: someone is using the phone in the dark, so the countdown starts again.
  void touched() {
    if (left != null) {
      left = minutes * 60;
      notifyListeners();
    }
  }

  void _start() {
    left = minutes * 60;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
  }

  void _second() {
    final since = _lightSince;
    if (since != null && DateTime.now().difference(since) >= lightFor) return _stop(notify: true);
    final l = (left ?? 0) - 1;
    if (l > 0) {
      left = l;
      notifyListeners();
      return;
    }
    _stop(notify: true);
    screenOff(darkLux.toDouble()).then((ok) {
      if (!ok) debugPrint('dark: screen-off not allowed (permission missing)');
    });
  }

  void _stop({bool notify = false}) {
    _tick?.cancel();
    _tick = null;
    _lightSince = null;
    if (left != null) {
      left = null;
      notify = true;
    }
    if (notify) notifyListeners();
  }
}

final darkOff = DarkOff();

/// 272 → "4:32".
String countdownText(int secs) => '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
