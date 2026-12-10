// The phone's few own settings (address, rotation, last machine) in a small JSON file in the app's folder.
// Replaces shared_preferences, which brings a JNI library and Android DataStore for three strings.

import 'dart:convert';
import 'dart:io';

import 'platform.dart';

class Prefs {
  Prefs._(this._file, this._values);

  final File _file;
  final Map<String, String> _values;

  static Future<Prefs> load() async {
    final file = File('${await appDir()}/prefs.json');
    var values = <String, String>{};
    try {
      if (await file.exists()) values = (jsonDecode(await file.readAsString()) as Map).cast<String, String>();
    } catch (_) {
      // Unreadable: start with the defaults.
    }
    return Prefs._(file, values);
  }

  String? getString(String key) => _values[key];

  Future<void> setString(String key, String value) async {
    _values[key] = value;
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_values));
    await tmp.rename(_file.path);
  }
}
