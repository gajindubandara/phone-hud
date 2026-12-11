import 'package:flutter_test/flutter_test.dart';
import 'package:hud/data/home_mode.dart';
import 'package:hud/data/topics.dart';

void main() {
  test('Now Playing follows the music; a tap wins until it starts or stops', () {
    final topics = Topics();
    final mode = HomeMode()..attach(topics, null); // no link: automatic
    expect(mode.showing, HomeView.clock);
    expect(mode.choices, [HomeView.clock]); // nothing going on: no toggle

    topics.apply('media', {'active': true, 'playing': true});
    expect(mode.showing, HomeView.music); // music started

    mode.set(HomeView.clock); // the user wants the full clock
    expect(mode.showing, HomeView.clock);

    topics.apply('media', {'active': false, 'playing': false});
    expect(mode.showing, HomeView.clock); // stopped: back to automatic
    topics.apply('media', {'active': true, 'playing': true});
    expect(mode.showing, HomeView.music); // started again: Now Playing again

    topics.apply('media', {'playing': false}); // paused: kept for a while
    expect(mode.showing, HomeView.music);
  });

  test('a game wins over music, and Home returns when it ends', () {
    final topics = Topics();
    final mode = HomeMode()..attach(topics, null);
    topics.apply('media', {'active': true, 'playing': true});
    topics.apply('game', {'active': true, 'name': 'Hades', 'since': 1765000000});
    expect(mode.showing, HomeView.game);
    expect(mode.choices, [HomeView.clock, HomeView.game, HomeView.music]);
    expect(mode.game.$1, 'Hades');

    mode.set(HomeView.music); // the user picks the player while gaming
    expect(mode.showing, HomeView.music);

    topics.apply('game', {'active': false});
    expect(mode.showing, HomeView.music); // game over: the music is still playing
    expect(mode.choices, [HomeView.clock, HomeView.music]);
  });

  test('voice comes after a game, before music, and stays a while after leaving', () {
    final topics = Topics();
    final mode = HomeMode()..attach(topics, null);
    topics.apply('media', {'active': true, 'playing': true});
    topics.apply('discord', {'state': 'voice', 'channel': 'general', 'people': []});
    expect(mode.showing, HomeView.voice);
    expect(mode.choices, [HomeView.clock, HomeView.voice, HomeView.music]);
    topics.apply('game', {'active': true, 'name': 'Hades'});
    expect(mode.showing, HomeView.game);
    topics.apply('game', {'active': false});
    expect(mode.showing, HomeView.voice);

    topics.apply('discord', {'state': 'idle', 'rejoin': true}); // left: Reconnect stays offered for a minute
    expect(mode.showing, HomeView.voice);
    topics.apply('discord', {'state': 'voice'});
    expect(mode.showing, HomeView.voice);
    topics.apply('discord', {'state': 'idle', 'rejoin': false}); // left from the computer, nothing to go back to
    expect(mode.showing, HomeView.music);
  });
}
