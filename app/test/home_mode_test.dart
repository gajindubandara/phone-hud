import 'package:flutter_test/flutter_test.dart';
import 'package:hud/data/home_mode.dart';
import 'package:hud/data/topics.dart';

void main() {
  test('Now Playing follows the music; a tap wins until it starts or stops', () {
    final topics = Topics();
    final mode = HomeMode()..attach(topics, null); // no link: automatic
    expect(mode.showing, isFalse);

    topics.apply('media', {'active': true, 'playing': true});
    expect(mode.showing, isTrue); // music started

    mode.set(false); // the user wants the full clock
    expect(mode.showing, isFalse);

    topics.apply('media', {'active': false, 'playing': false});
    expect(mode.showing, isFalse); // stopped: back to automatic
    topics.apply('media', {'active': true, 'playing': true});
    expect(mode.showing, isTrue); // started again: Now Playing again

    topics.apply('media', {'playing': false}); // paused: kept for a while
    expect(mode.showing, isTrue);
  });
}
