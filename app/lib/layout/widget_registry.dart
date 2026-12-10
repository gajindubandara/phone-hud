// The widget registry (SCREENS-AND-WIDGETS §8): assets/widgets.json, a copy of shared/widgets.json.

import 'dart:convert';

import 'package:flutter/services.dart';

class WidgetSpec {
  WidgetSpec(this.type, this.name, this.topics, this.defaults);
  final String type;
  final String name;
  final List<String> topics;
  final Map<String, dynamic> defaults;
}

class WidgetRegistry {
  WidgetRegistry(this.specs);
  final Map<String, WidgetSpec> specs;

  static Future<WidgetRegistry> load() async {
    final doc = jsonDecode(await rootBundle.loadString('assets/widgets.json')) as Map<String, dynamic>;
    final specs = <String, WidgetSpec>{};
    for (final w in (doc['widgets'] as List).cast<Map<String, dynamic>>()) {
      final type = w['type'] as String;
      specs[type] = WidgetSpec(
        type,
        w['name'] as String,
        (w['topics'] as List).cast<String>(),
        {for (final s in (w['settings'] as List).cast<Map<String, dynamic>>()) s['key'] as String: s['default']},
      );
    }
    return WidgetRegistry(specs);
  }

  List<String> topicsOf(String type) => specs[type]?.topics ?? const [];

  /// The widget's settings over the registry's defaults.
  Map<String, dynamic> settingsOf(Map<String, dynamic> widget) =>
      {...?specs[widget['type']]?.defaults, ...?(widget['settings'] as Map<String, dynamic>?)};
}
