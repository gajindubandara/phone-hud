// The phone's own battery for the top bar: read once a minute while HUD is on screen (main.dart resumes and pauses
// it), never in the background.

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform.dart';

class PhoneStatus extends ChangeNotifier {
  int percent = -1; // -1: unknown
  bool charging = false;
  Timer? _timer;

  void resume() {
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
