// Live data from the connected machine (AGENT §3): one small notifier per topic, so an update repaints only the
// widgets that use it. The stream asks only for the topics of the screen on display (PERFORMANCE §3).

import 'package:flutter/foundation.dart';

/// One topic's latest state. Events are patches: a dict value is patched one level down, anything else replaced.
class TopicData extends ChangeNotifier {
  Map<String, dynamic> value = const {};

  bool get has => value.isNotEmpty;

  void patch(Map<String, dynamic> p) {
    final next = Map<String, dynamic>.of(value);
    p.forEach((k, v) {
      final old = next[k];
      next[k] = (v is Map<String, dynamic> && old is Map<String, dynamic>) ? {...old, ...v} : v;
    });
    value = next;
    notifyListeners();
  }

  void clear() {
    if (value.isEmpty) return;
    value = const {};
    notifyListeners();
  }
}

/// The last [length] readings of one number, for the 60 s charts.
class History extends ChangeNotifier {
  History([this.length = 60]);
  final int length;
  final List<double> points = [];

  void add(double v) {
    points.add(v);
    if (points.length > length) points.removeAt(0);
    notifyListeners();
  }

  void clear() {
    points.clear();
    notifyListeners();
  }
}

enum LinkState { offline, connecting, online }

class Topics {
  final Map<String, TopicData> _data = {};
  final Map<String, History> _hist = {};

  TopicData operator [](String topic) => _data.putIfAbsent(topic, TopicData.new);
  History history(String key) => _hist.putIfAbsent(key, History.new);

  void apply(String topic, Map<String, dynamic> patch) {
    final t = this[topic]..patch(patch);
    final v = t.value;
    switch (topic) {
      case 'cpu':
        if (patch.containsKey('total')) history('cpu').add(_d(v['total']));
      case 'memory':
        if (patch.containsKey('pct')) history('memory').add(_d(v['pct']));
      case 'gpu':
        if (patch.containsKey('load')) history('gpu').add(_d(v['load']));
      case 'network':
        // Both lines move together, one point per reading.
        if (patch.containsKey('down') || patch.containsKey('up')) {
          history('down').add(_d(v['down']));
          history('up').add(_d(v['up']));
        }
      case 'processes':
        // Names come only for new pids; drop those whose pid left the list.
        final rows = v['rows'];
        final names = v['names'];
        if (patch.containsKey('rows') && rows is List && names is Map<String, dynamic>) {
          final live = {for (final r in rows) '${(r as List)[0]}'};
          if (names.keys.any((k) => !live.contains(k))) {
            t.value = {...v, 'names': {for (final e in names.entries) if (live.contains(e.key)) e.key: e.value}};
          }
        }
    }
  }

  /// Not connected: widgets fall back to "—".
  void clearAll() {
    for (final t in _data.values) {
      t.clear();
    }
    for (final h in _hist.values) {
      h.clear();
    }
  }

  static double _d(Object? v) => v is num ? v.toDouble() : 0;
}
