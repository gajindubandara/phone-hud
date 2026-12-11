// The phone's own battery for the top bar: read once a minute while HUD is on screen (main.dart resumes and pauses
// it), never in the background; the charger going in or out shows at once (Android tells HUD).

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform.dart';

class PhoneStatus extends ChangeNotifier {
  int percent = -1; // -1: unknown
  bool charging = false;
  Timer? _timer;
  bool _listening = false;

  void resume() {
    if (!_listening) {
      _listening = true;
      onPower((plugged) {
        charging = plugged;
        notifyListeners();
        // The level a moment later: Android's battery state catches up with the plug after a second or two.
        Timer(const Duration(seconds: 3), () => unawaited(_read()));
      });
    }
    _timer?.cancel();
    unawaited(_read());
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(_read()));
  }

  void pause() => _timer?.cancel();

  Future<void> _read() async {
    try {
      final (p, c) = await battery();
      if (p == percent && c == charging) return;
      percent = p;
      charging = c;
      notifyListeners();
    } catch (e) {
      debugPrint('battery: $e');
    }
  }
}

final phoneStatus = PhoneStatus();
