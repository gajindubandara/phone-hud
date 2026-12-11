// Home's clock: Full Clock, Now Playing, Gaming or Voice (the top bar's toggle). With "automatic" on (this phone's
// choice, the default), Home moves to Gaming while a game is in front on the computer, else to Voice while you are
// in a Discord voice channel, else to Now Playing while music plays, and back to the full clock after: right away
// when the game ends, a minute after leaving the channel (time to tap Reconnect), 2 minutes after the music stops
// (a short pause doesn't make the screen jump). A tap on the toggle wins until one of them next starts or stops.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import 'topics.dart';

enum HomeView { clock, music, game, voice }

class HomeMode extends ChangeNotifier {
  static const _keep = Duration(minutes: 2);
  static const _keepVoice = Duration(minutes: 1);

  Link? _link;
  TopicData? _media, _game, _voiceTopic;
  bool _playing = false; // playing now, or paused less than [_keep] ago
  bool _gaming = false;
  bool _voice = false; // in a voice channel, or left it less than [_keepVoice] ago
  bool _inVoice = false;
  Timer? _hide, _hideVoice;
  HomeView? _override; // the user's tap, until a game or the music starts or stops

  void attach(Topics topics, Link? link) {
    _link = link;
    _media = topics['media']..addListener(_update);
    _game = topics['game']..addListener(_update);
    _voiceTopic = topics['discord']..addListener(_update);
    _update();
  }

  /// Switch by itself when a game or music starts.
  bool get automatic => _link?.nowPlaying ?? true;

  Future<void> setAutomatic(bool on) async {
    await _link?.setNowPlaying(on);
    _override = null;
    notifyListeners();
  }

  HomeView get _auto => !automatic
      ? HomeView.clock
      : _gaming
      ? HomeView.game
      : _voice
      ? HomeView.voice
      : _playing
      ? HomeView.music
      : HomeView.clock;

  /// What Home shows now.
  HomeView get showing {
    final o = _override;
    return o != null && choices.contains(o) ? o : _auto;
  }

  /// Something is playing (or just paused) on the computer.
  bool get playing => _playing;

  /// A game is running on the computer.
  bool get gaming => _gaming;

  /// The game, while one runs: (name, started at).
  (String, DateTime?) get game {
    final g = _game?.value ?? const {};
    final since = g['since'];
    return (
      '${g['name'] ?? 'Game'}',
      since is num ? DateTime.fromMillisecondsSinceEpoch(since.toInt() * 1000) : null,
    );
  }

  /// The views the toggle offers now (the full clock, and what is going on).
  List<HomeView> get choices => [
    HomeView.clock,
    if (_gaming) HomeView.game,
    if (_voice) HomeView.voice,
    if (_playing) HomeView.music,
  ];

  /// A tap on the toggle.
  void set(HomeView v) {
    _override = v == _auto ? null : v;
    notifyListeners();
  }

  void _update() {
    final g = _game!;
    final gaming = g.has && g.value['active'] == true;
    if (gaming != _gaming) {
      _gaming = gaming;
      _override = null; // a game started or ended: back to automatic
      notifyListeners();
    }
    final d = _voiceTopic!;
    final inVoice = d.has && d.value['state'] == 'voice';
    if (inVoice != _inVoice) {
      _inVoice = inVoice;
      _hideVoice?.cancel();
      _hideVoice = null;
      if (inVoice) {
        _setVoice(true);
      } else if (d.value['rejoin'] == true) {
        _hideVoice = Timer(_keepVoice, () {
          _hideVoice = null;
          _setVoice(false);
        });
      } else {
        _setVoice(false);
      }
    } else if (!d.has && _voice) {
      _hideVoice?.cancel();
      _hideVoice = null;
      _setVoice(false); // the computer went away
    }
    final t = _media!;
    final m = t.value;
    final active = t.has && m['active'] == true;
    final now = active && m['playing'] == true;
    if (now) {
      _hide?.cancel();
      _hide = null;
      _setPlaying(true);
    } else if (!active) {
      _hide?.cancel();
      _hide = null;
      _setPlaying(false);
    } else if (_playing && _hide == null) {
      _hide = Timer(_keep, () {
        _hide = null;
        _setPlaying(false);
      });
    }
  }

  void _setVoice(bool on) {
    if (on == _voice) return;
    _voice = on;
    _override = null;
    notifyListeners();
  }

  void _setPlaying(bool playing) {
    if (playing == _playing) return;
    _playing = playing;
    _override = null; // the music started or stopped: back to automatic
    notifyListeners();
  }
}

final homeMode = HomeMode();
