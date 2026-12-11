// Home's clock: Full Clock or Now Playing (the top bar's toggle). With "automatic" on (this phone's choice, the
// default), Home moves to Now Playing when the computer starts playing and back to the full clock 2 minutes after
// it stops (a short pause doesn't make the screen jump). A tap on the toggle wins until the music next starts or
// stops.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import 'topics.dart';

class HomeMode extends ChangeNotifier {
  static const _keep = Duration(minutes: 2);

  Link? _link;
  TopicData? _media;
  bool _playing = false; // playing now, or paused less than [_keep] ago
  Timer? _hide;
  bool? _override; // the user's tap, until the music starts or stops

  void attach(Topics topics, Link? link) {
    _link = link;
    _media = topics['media']..addListener(_update);
    _update();
  }

  /// Switch to Now Playing by itself when music starts.
  bool get automatic => _link?.nowPlaying ?? true;

  Future<void> setAutomatic(bool on) async {
    await _link?.setNowPlaying(on);
    _override = null;
    notifyListeners();
  }

  /// What Home shows now.
  bool get showing => _override ?? (automatic && _playing);

  /// Something is playing (or just paused) on the computer.
  bool get playing => _playing;

  /// A tap on the toggle.
  void set(bool nowPlaying) {
    _override = nowPlaying == (automatic && _playing) ? null : nowPlaying;
    notifyListeners();
  }

  void _update() {
    final t = _media!;
    final m = t.value;
    final active = t.has && m['active'] == true;
    final now = active && m['playing'] == true;
    if (now) {
      _hide?.cancel();
      _hide = null;
      _set(true);
    } else if (!active) {
      _hide?.cancel();
      _hide = null;
      _set(false);
    } else if (_playing && _hide == null) {
      _hide = Timer(_keep, () {
        _hide = null;
        _set(false);
      });
    }
  }

  void _set(bool playing) {
    if (playing == _playing) return;
    _playing = playing;
    _override = null; // the music started or stopped: back to automatic
    notifyListeners();
  }
}

final homeMode = HomeMode();
