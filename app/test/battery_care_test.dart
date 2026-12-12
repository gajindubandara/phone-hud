import 'package:flutter_test/flutter_test.dart';
import 'package:hud/data/battery_care.dart';

void main() {
  test('heat level goes up at the limits and comes down only 2 degrees below the warning', () {
    HeatLevel at(HeatLevel now, double t) => nextHeat(now, t, warnC: 40, offC: 45);
    expect(at(HeatLevel.ok, 39.9), HeatLevel.ok);
    expect(at(HeatLevel.ok, 40), HeatLevel.warn);
    expect(at(HeatLevel.warn, 45), HeatLevel.hot);
    expect(at(HeatLevel.hot, 44), HeatLevel.warn);
    expect(at(HeatLevel.warn, 39), HeatLevel.warn); // not cool enough yet
    expect(at(HeatLevel.warn, 38), HeatLevel.warn);
    expect(at(HeatLevel.warn, 37.9), HeatLevel.ok);
    expect(at(HeatLevel.ok, 38.5), HeatLevel.ok); // never warned: no hold
  });

  test('charge reminder: unplug when charging high, plug in when low and not charging', () {
    String? r(int p, bool c) => chargeReminder(p, c, unplugAt: 80, plugAt: 50);
    expect(r(80, true), 'Unplug');
    expect(r(79, true), isNull);
    expect(r(50, false), 'Plug in');
    expect(r(51, false), isNull);
    expect(r(30, true), isNull); // charging up: fine
    expect(r(90, false), isNull); // on battery and high: fine
    expect(r(-1, true), isNull);
  });

  test('events survive a round trip through JSON', () {
    final e = BatteryEvent(DateTime(2026, 12, 12, 14, 32), 'off', 46.2, 83, true);
    final back = BatteryEvent.fromJson(e.toJson())!;
    expect(back.kind, 'off');
    expect(back.tempC, 46.2);
    expect(back.percent, 83);
    expect(back.charging, isTrue);
    expect(back.seen, isFalse);
    expect(BatteryEvent.fromJson('junk'), isNull);
  });
}
