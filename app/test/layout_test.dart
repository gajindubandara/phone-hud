// The phone must merge layout sections exactly like the agent (agent/tests/test_layout.py, test_winner_rules).

import 'package:flutter_test/flutter_test.dart' hide same;
import 'package:hud/data/topics.dart';
import 'package:hud/layout/layout_sync.dart';
import 'package:hud/layout/size_class.dart';
import 'package:hud/widgets/clock.dart' show formatDate;

Section sec(int rev, {String at = '2026-12-10T10:00:00Z', String by = 'a', Object? x}) =>
    {'revision': rev, 'updatedAt': at, 'updatedBy': by, 'x': ?x};

void main() {
  test('winner rules match the agent', () {
    expect(winner(sec(3), sec(2))['revision'], 3);
    expect(winner(sec(2), sec(3))['revision'], 3);
    final later = sec(2, at: '2026-12-10T11:00:00Z', x: 1);
    expect(identical(winner(sec(2, x: 2), later), later), isTrue);
    expect(identical(winner(later, sec(2, x: 2)), later), isTrue);
    final first = sec(2, by: 'a', x: 1);
    expect(identical(winner(sec(2, by: 'b', x: 2), first), first), isTrue);
    expect(identical(winner(first, sec(2, by: 'b', x: 2)), first), isTrue);
    final a = sec(2, x: 1), b = sec(2, x: 2);
    expect(identical(winner(a, b), winner(b, a)), isTrue);
  });

  test('a stamp without a time zone loses, as in Python', () {
    final good = sec(2, x: 1);
    final naive = sec(2, at: '2026-12-10T23:00:00', x: 2);
    expect(identical(winner(naive, good), good), isTrue);
    expect(identical(winner(good, naive), good), isTrue);
  });

  test('canonical JSON is Python\'s json.dumps(sort_keys=True, separators=(",", ":"))', () {
    expect(canon({'b': 1, 'a': [true, null, 'é'], 'c': {'z': 1.5, 'y': 'x'}}),
        '{"a":[true,null,"\\' 'u00e9"],"b":1,"c":{"y":"x","z":1.5}}');
    expect(same({'a': 1, 'b': 2}, {'b': 2, 'a': 1}), isTrue);
    expect(same({'a': 1}, null), isFalse);
  });

  test('size classes', () {
    expect(sizeClassOf(1, 1), SizeClass.xs);
    expect(sizeClassOf(2, 1), SizeClass.s);
    expect(sizeClassOf(1, 2), SizeClass.s);
    expect(sizeClassOf(2, 2), SizeClass.m);
    expect(sizeClassOf(4, 1), SizeClass.m);
    expect(sizeClassOf(4, 2), SizeClass.l);
    expect(sizeClassOf(2, 3), SizeClass.l);
    expect(sizeClassOf(4, 3), SizeClass.xl);
    expect(sizeClassOf(8, 4), SizeClass.xl);
  });

  test('topic events are patches, dicts one level down', () {
    final t = Topics();
    t.apply('media', {'title': 'A', 'can': {'play': true, 'next': true}});
    t.apply('media', {'can': {'next': false}, 'position': 3});
    expect(t['media'].value, {'title': 'A', 'can': {'play': true, 'next': false}, 'position': 3});
    t.apply('cpu', {'total': 10});
    t.apply('cpu', {'mhz': 2000}); // no new total: no new chart point
    t.apply('cpu', {'total': 20});
    expect(t.history('cpu').points, [10, 20]);
  });

  test('process names whose pid left the list are dropped', () {
    final t = Topics();
    t.apply('processes', {'rows': [[1, 0, 5], [2, 1, 6]], 'names': {'1': 'a.exe', '2': 'b.exe'}});
    t.apply('processes', {'rows': [[2, 1, 6], [3, 0, 1]], 'names': {'3': 'c.exe'}});
    expect(t['processes'].value['names'], {'2': 'b.exe', '3': 'c.exe'});
  });

  test('date formats from the registry', () {
    final d = DateTime(2026, 12, 10, 9, 5);
    expect(formatDate(d, 'EEE d MMMM'), 'Thu 10 December');
    expect(formatDate(d, 'EEEE d MMMM'), 'Thursday 10 December');
    expect(formatDate(d, 'd MMM yyyy'), '10 Dec 2026');
    expect(formatDate(d, 'yyyy-MM-dd'), '2026-12-10');
    expect(formatDate(d, 'dd/MM/yyyy'), '10/12/2026');
    expect(formatDate(d, 'MM/dd/yyyy'), '12/10/2026');
  });
}
