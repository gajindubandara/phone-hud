// Weather (AGENT §2.5): the phone asks Open-Meteo directly every 15 minutes (no key; only the coordinates are
// sent), and keeps the last answer in its folder so weather shows with no computer and no network.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../platform.dart';

class Weather extends ChangeNotifier {
  static const every = Duration(minutes: 15);

  Map<String, dynamic>? _loc; // {name, lat, lon, units} from the layout
  Map<String, dynamic>? data; // Open-Meteo's answer
  DateTime? fetched;
  String? _key; // which location [data] is for
  File? _file;
  Timer? _timer;
  bool _paused = false;

  String? get place => _loc?['name'] as String?;
  bool get imperial => _loc?['units'] == 'imperial';
  bool get hasLocation => _loc != null;
  bool get ready => data != null && _key == _keyOf(_loc);

  static String? _keyOf(Map<String, dynamic>? l) => l == null ? null : '${l['lat']},${l['lon']},${l['units']}';

  Future<void> load() async {
    final dir = await appDir();
    _file = File('$dir/weather.json');
    try {
      if (await _file!.exists()) {
        final c = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        _key = c['key'] as String?;
        fetched = DateTime.fromMillisecondsSinceEpoch(c['fetched'] as int);
        data = c['data'] as Map<String, dynamic>;
      }
    } catch (e) {
      debugPrint('weather cache unreadable: $e');
    }
  }

  /// From the layout's `shared.weather` (null: no location set yet).
  void setLocation(Map<String, dynamic>? loc) {
    if (_keyOf(loc) == _keyOf(_loc) && loc?['name'] == _loc?['name']) return;
    _loc = loc == null ? null : Map.of(loc);
    notifyListeners();
    _schedule(due: !ready);
  }

  void pause() {
    _paused = true;
    _timer?.cancel();
  }

  void resume() {
    _paused = false;
    _schedule(due: false);
  }

  void _schedule({required bool due}) {
    _timer?.cancel();
    if (_paused || _loc == null) return;
    var wait = Duration.zero;
    if (!due && ready && fetched != null) {
      final age = DateTime.now().difference(fetched!);
      if (age < every) wait = every - age;
    }
    _timer = Timer(wait, _fetch);
  }

  Future<void> _fetch() async {
    final loc = _loc;
    if (loc == null || _paused) return;
    final key = _keyOf(loc)!;
    final q = {
      'latitude': '${loc['lat']}',
      'longitude': '${loc['lon']}',
      'current': 'temperature_2m,weather_code,is_day',
      'hourly': 'temperature_2m,weather_code',
      'daily': 'weather_code,temperature_2m_max,temperature_2m_min',
      'timezone': 'auto',
      'forecast_days': '7',
      'forecast_hours': '24',
      if (loc['units'] == 'imperial') 'temperature_unit': 'fahrenheit',
    };
    var next = every;
    try {
      final r = await http.get(Uri.https('api.open-meteo.com', '/v1/forecast', q)).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw HttpException('weather ${r.statusCode}');
      final d = jsonDecode(r.body) as Map<String, dynamic>;
      if (_keyOf(_loc) == key) {
        data = d;
        _key = key;
        fetched = DateTime.now();
        notifyListeners();
        await _file?.writeAsString(jsonEncode({'key': key, 'fetched': fetched!.millisecondsSinceEpoch, 'data': d}));
      }
    } catch (e) {
      debugPrint('weather fetch failed: $e');
      next = const Duration(minutes: 5);
    }
    if (!_paused) {
      _timer?.cancel();
      _timer = Timer(next, _fetch);
    }
  }
}

/// WMO weather code → short description.
String weatherText(int code) => switch (code) {
      0 => 'Clear',
      1 => 'Mostly clear',
      2 => 'Partly cloudy',
      3 => 'Cloudy',
      45 || 48 => 'Fog',
      51 || 53 || 55 || 56 || 57 => 'Drizzle',
      61 || 63 || 66 => 'Rain',
      65 || 67 => 'Heavy rain',
      71 || 73 || 75 || 77 => 'Snow',
      80 || 81 || 82 => 'Showers',
      85 || 86 => 'Snow showers',
      95 || 96 || 99 => 'Thunderstorm',
      _ => '—',
    };
