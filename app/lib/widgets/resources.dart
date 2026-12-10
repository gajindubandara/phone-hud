// Resource widgets: CPU, Memory, GPU, Temperatures, Disks, Network, Battery (AGENT §3.1 for the fields).

import 'package:material_ui/material_ui.dart';

import '../layout/size_class.dart';
import 'common.dart';

/// A title line, a big number, and (when there is room) a 60 s chart under it.
class _Meter extends StatelessWidget {
  const _Meter({required this.cell, required this.title, required this.value, this.detail = const [],
      this.chart, this.below});
  final Cell cell;
  final String title;
  final String value;
  final List<String> detail;
  final Widget? chart;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final size = cell.size;
    if (size == SizeClass.xs) {
      return Column(children: [
        Label(title, color: dimText, size: 11),
        Expanded(child: Fit(value, style: const TextStyle(color: Colors.white, fontSize: 60), align: Alignment.center)),
      ]);
    }
    final wide = cell.w > cell.h * 2; // e.g. 4×1: number and details side by side
    final head = Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(
        flex: 3,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Label(title, color: dimText, size: 12),
          Expanded(child: Fit(value, style: const TextStyle(color: Colors.white, fontSize: 60))),
        ]),
      ),
      if (detail.isNotEmpty)
        Expanded(
          flex: 3,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [for (final d in detail) Label(d, size: 12)],
          ),
        ),
    ]);
    if (size == SizeClass.s || wide && chart == null) return head;
    return Column(children: [
      Expanded(flex: 4, child: head),
      if (chart != null) ...[const SizedBox(height: 4), Expanded(flex: 4, child: chart!)],
      if (below != null) ...[const SizedBox(height: 4), below!],
    ]);
  }
}

String? _cpuTemp(Map<String, dynamic> temps) {
  final sensors = (temps['sensors'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  for (final s in sensors) {
    final n = '${s['name']}';
    if (n.contains('Package') || n.contains('Tctl') || n == 'CPU') return '${num0(s['c']).round()}°C';
  }
  return null;
}

class CpuWidget extends StatelessWidget {
  const CpuWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final temps = hud.topics['temps'];
    return Tile(
      child: TopicView(
        topic: 'cpu',
        label: 'CPU',
        builder: (context, d) => ListenableBuilder(
          listenable: temps,
          builder: (context, _) {
            final mhz = d['mhz'];
            final cores = (d['cores'] as List?)?.cast<num>() ?? const [];
            final temp = _cpuTemp(temps.value);
            final showCores = cell.flag('showCores') && cell.size >= SizeClass.l && cores.isNotEmpty;
            return _Meter(
              cell: cell,
              title: 'CPU',
              value: pct(d['total']),
              detail: [
                if (mhz is num && mhz > 0) '${(mhz / 1000).toStringAsFixed(2)} GHz',
                ?temp,
              ],
              chart: cell.settings['showChart'] != false
                  ? Spark([(hud.topics.history('cpu'), cpuColor)], max: 100)
                  : null,
              below: showCores ? _Cores(cores) : null,
            );
          },
        ),
      ),
    );
  }
}

class _Cores extends StatelessWidget {
  const _Cores(this.cores);
  final List<num> cores;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 22,
        child: CustomPaint(painter: _CoresPainter(cores), size: Size.infinite),
      );
}

class _CoresPainter extends CustomPainter {
  _CoresPainter(this.cores);
  final List<num> cores;

  @override
  void paint(Canvas canvas, Size size) {
    final n = cores.length;
    const gap = 2.0;
    final w = (size.width - gap * (n - 1)) / n;
    final back = Paint()..color = const Color(0xFF242B33);
    final fore = Paint()..color = cpuColor;
    for (var i = 0; i < n; i++) {
      final x = i * (w + gap);
      canvas.drawRect(Rect.fromLTWH(x, 0, w, size.height), back);
      final h = size.height * (cores[i].clamp(0, 100) / 100);
      canvas.drawRect(Rect.fromLTWH(x, size.height - h, w, h), fore);
    }
  }

  @override
  bool shouldRepaint(_CoresPainter old) => old.cores != cores;
}

class MemoryWidget extends StatelessWidget {
  const MemoryWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return Tile(
      child: TopicView(
        topic: 'memory',
        label: 'Memory',
        builder: (context, d) => _Meter(
          cell: cell,
          title: 'Memory',
          value: pct(d['pct']),
          detail: ['${mb(d['used'])} of', mb(d['total'])],
          chart: cell.settings['showChart'] != false ? Spark([(hud.topics.history('memory'), memColor)], max: 100) : null,
        ),
      ),
    );
  }
}

class GpuWidget extends StatelessWidget {
  const GpuWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return Tile(
      child: TopicView(
        topic: 'gpu',
        label: 'GPU',
        builder: (context, d) {
          final nv = (d['nv'] as List?)?.cast<Map<String, dynamic>>();
          final extras = <String>[];
          if (cell.settings['showExtras'] != false && nv != null && nv.isNotEmpty) {
            final g = nv.first;
            if (g['temp'] is num) extras.add('${(g['temp'] as num).round()}°C');
            if (g['power'] is num) extras.add('${(g['power'] as num).round()} W');
            if (g['fan'] is num) extras.add('fan ${(g['fan'] as num).round()}%');
          }
          final memUsed = nv != null && nv.isNotEmpty && nv.first['used'] is num ? nv.first['used'] : d['ded'];
          return _Meter(
            cell: cell,
            title: 'GPU',
            value: pct(d['load']),
            detail: [if (memUsed is num && memUsed > 0) mb(memUsed), ...extras],
            chart: cell.settings['showChart'] != false ? Spark([(hud.topics.history('gpu'), gpuColor)], max: 100) : null,
          );
        },
      ),
    );
  }
}

class TemperaturesWidget extends StatelessWidget {
  const TemperaturesWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    final gpu = hud.topics['gpu'];
    return Tile(
      child: TopicView(
        topic: 'temps',
        label: 'Temperatures',
        builder: (context, t) => ListenableBuilder(
          listenable: gpu,
          builder: (context, _) {
            final rows = _pick(t, gpu.value);
            if (rows.isEmpty) {
              return const NoData(label: 'No sensors (LibreHardwareMonitor not running)');
            }
            final warn = cell.number('warnAbove', 85).toDouble();
            if (cell.size == SizeClass.xs) {
              final (_, c) = rows.first;
              return Fit('${c.round()}°', style: TextStyle(color: heat(c, warn), fontSize: 60), align: Alignment.center);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Label('Temperatures', color: dimText, size: 12),
                const SizedBox(height: 2),
                for (final (name, c) in rows.take(cell.h * 3))
                  Expanded(
                    child: Row(children: [
                      Expanded(child: Label(name, size: 13)),
                      Text('${c.round()}°C',
                          style: TextStyle(color: heat(c, warn), fontSize: 14, fontWeight: FontWeight.w600)),
                    ]),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The chosen sensors, or automatically: CPU package, hottest core, GPUs, then the rest.
  List<(String, double)> _pick(Map<String, dynamic> temps, Map<String, dynamic> gpu) {
    final sensors = (temps['sensors'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final chosen = (cell.settings['sensors'] as List?)?.cast<String>() ?? const [];
    final out = <(String, double)>[];
    if (chosen.isNotEmpty) {
      for (final id in chosen) {
        for (final s in sensors) {
          if (s['id'] == id) out.add(('${s['name']}', num0(s['c'])));
        }
      }
      return out;
    }
    final used = <Map<String, dynamic>>{};
    for (final s in sensors) {
      final n = '${s['name']}';
      if (n.contains('Package') || n.contains('Tctl')) {
        out.add(('CPU', num0(s['c'])));
        used.add(s);
        break;
      }
    }
    Map<String, dynamic>? hottest;
    for (final s in sensors) {
      if ('${s['name']}'.startsWith('Core #') && (hottest == null || num0(s['c']) > num0(hottest['c']))) hottest = s;
    }
    if (hottest != null) out.add(('Hottest core', num0(hottest['c'])));
    for (final g in (gpu['nv'] as List?)?.cast<Map<String, dynamic>>() ?? const []) {
      if (g['temp'] is num) out.add(('GPU', num0(g['temp'])));
    }
    for (final s in sensors) {
      final n = '${s['name']}';
      if (used.contains(s) || n.startsWith('Core #') || n.contains('Distance')) continue;
      out.add((n, num0(s['c'])));
    }
    return out;
  }
}

class DisksWidget extends StatelessWidget {
  const DisksWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    return Tile(
      child: TopicView(
        topic: 'disks',
        label: 'Disks',
        builder: (context, d) {
          final pick = (cell.settings['drives'] as List?)?.cast<String>() ?? const [];
          final drives = ((d['drives'] as List?)?.cast<Map<String, dynamic>>() ?? const [])
              .where((x) => pick.isEmpty || pick.any((p) => '${x['mount']}'.toUpperCase().startsWith(p.toUpperCase())))
              .toList();
          var read = 0.0, write = 0.0;
          for (final io in (d['io'] as List?)?.cast<Map<String, dynamic>>() ?? const []) {
            read += num0(io['read']);
            write += num0(io['write']);
          }
          final shown = drives.take(cell.h <= 1 ? 1 : cell.h * 2).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Label('Disks', color: dimText, size: 12),
              const Spacer(),
              Label('R ${rate(read)}  W ${rate(write)}', size: 11),
            ]),
            for (final x in shown)
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Row(children: [
                    Label('${x['mount']}'.replaceAll(r'\', ''), color: Colors.white, size: 13),
                    const Spacer(),
                    Label('${num0(x['used']).round()} / ${num0(x['total']).round()} GB', size: 12),
                  ]),
                  const SizedBox(height: 3),
                  Bar(num0(x['total']) > 0 ? num0(x['used']) / num0(x['total']) : 0, color: memColor),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}

class NetworkWidget extends StatelessWidget {
  const NetworkWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    final hud = Hud.of(context);
    return Tile(
      child: TopicView(
        topic: 'network',
        label: 'Network',
        builder: (context, d) {
          final ip = cell.settings['showIp'] != false ? d['ip'] as String? : null;
          final speeds = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Fit('↓ ${rate(d['down'])}', style: const TextStyle(color: downColor, fontSize: 40))),
            Expanded(child: Fit('↑ ${rate(d['up'])}', style: const TextStyle(color: upColor, fontSize: 40))),
          ]);
          if (cell.size < SizeClass.m) return speeds;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Label('Network', color: dimText, size: 12),
              const Spacer(),
              if (ip != null) Label(ip, size: 11),
            ]),
            Expanded(flex: 3, child: speeds),
            if (cell.settings['showChart'] != false) ...[
              const SizedBox(height: 4),
              Expanded(
                flex: 3,
                child: Spark([(hud.topics.history('down'), downColor), (hud.topics.history('up'), upColor)]),
              ),
            ],
          ]);
        },
      ),
    );
  }
}

String _hm(num secs) {
  final m = secs ~/ 60;
  return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
}

class BatteryWidget extends StatelessWidget {
  const BatteryWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    return Tile(
      child: TopicView(
        topic: 'battery',
        label: 'Battery',
        builder: (context, d) {
          if (d['present'] != true) return const NoData(label: 'No battery');
          final p = num0(d['pct']);
          final plugged = d['plugged'] == true;
          final left = d['secsLeft'];
          final color = plugged ? okColor : (p <= 20 ? warnColor : Colors.white);
          final icon = Icon(plugged ? Icons.battery_charging_full : Icons.battery_std, color: color);
          if (cell.size == SizeClass.xs) {
            return Column(children: [
              Expanded(child: FittedBox(child: icon)),
              Expanded(child: Fit(pct(p), style: TextStyle(color: color, fontSize: 40), align: Alignment.center)),
            ]);
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [const Label('Battery', color: dimText, size: 12), const Spacer(), icon]),
            Expanded(child: Fit(pct(p), style: TextStyle(color: color, fontSize: 60))),
            Bar(p / 100, color: color),
            const SizedBox(height: 4),
            Label(plugged ? 'Plugged in' : (left is num ? '${_hm(left)} left' : 'On battery'), size: 12),
          ]);
        },
      ),
    );
  }
}
