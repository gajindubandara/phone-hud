// The paired computers: id, name, the key the agent gave this phone, and the certificate fingerprint pinned at
// pairing (SECURITY §2–4). Kept as one JSON text sealed with a Keystore key (MainActivity.kt), never in prefs.json.

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../platform.dart';

@immutable
class PairedMachine {
  const PairedMachine({required this.id, required this.name, required this.key, required this.fingerprint});

  final String id;
  final String name;
  final String key;
  final String fingerprint; // SHA-256 of the certificate, lowercase hex

  Map<String, String> toJson() => {'id': id, 'name': name, 'key': key, 'fp': fingerprint};

  static PairedMachine? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'], key = j['key'], fp = j['fp'];
    if (id is! String || name is! String || key is! String || fp is! String) return null;
    return PairedMachine(id: id, name: name, key: key, fingerprint: fp);
  }
}

/// "C68C 0322": the first 8 characters of the fingerprint, as the computer shows them.
String checkCode(String fingerprint) {
  final f = fingerprint.substring(0, 8).toUpperCase();
  return '${f.substring(0, 4)} ${f.substring(4)}';
}

class Secrets {
  static Future<Map<String, PairedMachine>> load() async {
    try {
      final text = await secretLoad();
      if (text == null) return {};
      final list = (jsonDecode(text) as Map)['machines'] as List;
      return {for (final m in list.map(PairedMachine.fromJson).whereType<PairedMachine>()) m.id: m};
    } catch (e) {
      debugPrint('paired computers unreadable: $e');
      return {};
    }
  }

  static Future<void> save(Map<String, PairedMachine> machines) =>
      secretSave(jsonEncode({'machines': [for (final m in machines.values) m.toJson()]}));
}
