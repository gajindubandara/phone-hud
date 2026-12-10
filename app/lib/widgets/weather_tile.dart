// Weather: from Open-Meteo through the phone's own cache (data/weather.dart).

import 'package:material_ui/material_ui.dart';

import '../data/weather.dart';
import '../layout/size_class.dart';
import 'common.dart';

IconData weatherIcon(int code, {bool day = true}) => switch (code) {
      0 || 1 => day ? Icons.wb_sunny : Icons.nightlight_round,
      2 => day ? Icons.wb_cloudy : Icons.cloud,
      3 => Icons.cloud,
      45 || 48 => Icons.dehaze,
      51 || 53 || 55 || 56 || 57 => Icons.grain,
      61 || 63 || 65 || 66 || 67 || 80 || 81 || 82 => Icons.water_drop,
      71 || 73 || 75 || 77 || 85 || 86 => Icons.ac_unit,
      95 || 96 || 99 => Icons.thunderstorm,
      _ => Icons.help_outline,
    };

class WeatherWidget extends StatelessWidget {
  const WeatherWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final w = Hud.of(context).weather;
    return Tile(
      child: ListenableBuilder(listenable: w, builder: (context, _) => _body(w)),
    );
  }

  Widget _body(Weather w) {
    if (!w.hasLocation) return const NoData(label: 'Weather: set a city in the editor');
    final d = w.data;
    if (!w.ready || d == null) return const NoData(label: 'Weather');
    final cur = d['current'] as Map<String, dynamic>;
    final code = (cur['weather_code'] as num).toInt();
    final day = cur['is_day'] != 0;
    final temp = '${num0(cur['temperature_2m']).round()}°';
    final daily = d['daily'] as Map<String, dynamic>;
    final hi = num0((daily['temperature_2m_max'] as List).first).round();
    final lo = num0((daily['temperature_2m_min'] as List).first).round();
    final size = cell.size;

    final now = Row(children: [
      Expanded(child: FittedBox(child: Icon(weatherIcon(code, day: day), color: upColor))),
      const SizedBox(width: 6),
      Expanded(flex: 2, child: Fit(temp, style: const TextStyle(color: Colors.white, fontSize: 80))),
    ]);
    if (size == SizeClass.xs) return now;

    final forecast = cell.text('forecast', 'hours');
    final showForecast = size >= SizeClass.l && forecast != 'none' || size == SizeClass.m && cell.w >= 4 && forecast != 'none';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        flex: 3,
        child: Row(children: [
          Expanded(flex: 3, child: now),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Label(weatherText(code), color: Colors.white, size: 15),
                Label('H $hi°  L $lo°'),
                if (size >= SizeClass.m && w.place != null) Label(w.place!, color: dimText),
              ],
            ),
          ),
        ]),
      ),
      if (showForecast) ...[
        const SizedBox(height: 4),
        Expanded(flex: 2, child: _forecast(d, forecast, cell.number('count', 4).toInt())),
      ],
    ]);
  }

  Widget _forecast(Map<String, dynamic> d, String kind, int count) {
    final items = <(String, int, String)>[];
    if (kind == 'days') {
      final daily = d['daily'] as Map<String, dynamic>;
      final times = (daily['time'] as List).cast<String>();
      for (var i = 1; i < times.length && items.length < count; i++) {
        final t = DateTime.parse(times[i]);
        items.add((const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1],
            (daily['weather_code'][i] as num).toInt(),
            '${num0(daily['temperature_2m_max'][i]).round()}°/${num0(daily['temperature_2m_min'][i]).round()}°'));
      }
    } else {
      final hourly = d['hourly'] as Map<String, dynamic>;
      final times = (hourly['time'] as List).cast<String>();
      final now = DateTime.now();
      for (var i = 0; i < times.length && items.length < count; i++) {
        final t = DateTime.parse(times[i]); // the location's local time, like the phone's
        if (!t.isAfter(now)) continue;
        items.add(('${t.hour.toString().padLeft(2, '0')}:00', (hourly['weather_code'][i] as num).toInt(),
            '${num0(hourly['temperature_2m'][i]).round()}°'));
      }
    }
    return Row(
      children: [
        for (final (label, code, temp) in items)
          Expanded(
            child: Column(children: [
              Expanded(child: Fit(label, style: const TextStyle(color: dimText, fontSize: 30), align: Alignment.center)),
              Expanded(flex: 2, child: FittedBox(child: Icon(weatherIcon(code), color: softText))),
              Expanded(child: Fit(temp, style: const TextStyle(color: Colors.white, fontSize: 30), align: Alignment.center)),
            ]),
          ),
      ],
    );
  }
}
