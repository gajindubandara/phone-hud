// Resource widgets: CPU, Memory, GPU, Temperatures, Disks, Network, Battery (AGENT §3.1 for the fields), drawn as the
// user's mockup cards (2026-12-11): a coloured title, a big number with a mono detail, a tag, and a chart or bars.

import 'package:material_ui/material_ui.dart';

import '../layout/size_class.dart';
import 'common.dart';

TextStyle _big(double size) => TextStyle(
  color: Colors.white,
  fontSize: size,
  fontWeight: FontWeight.w700,
  fontFeatures: const [FontFeature.tabularFigures()],
  height: 1,
);

/// The mockup's data card. Tall: title, then the number with [sub] beside it, [tag] at the top right, and [body]
/// (or [chart]) filling the rest. One row high: title and number on the left, the chart on the right. 1×1: just the
/// number.
class _Card extends StatelessWidget {
  const _Card({
    required this.cell,
    required this.title,
    required this.color,
    required this.value,
    this.sub,
    this.tag,
    this.tagColor,
    this.chart,
    this.body,
  });
  final Cell cell;
  final String title;
  final Color color;
  final String value;
  final String? sub;
  final String? tag;
  final Color? tagColor;
  final Widget? chart;
  final Widget? body;

  @override
  Widget build(BuildContext context) {
    if (cell.size == SizeClass.xs) {
      return Column(
        children: [
          CardTitle(title, color, size: 10),
          Expanded(
            child: Fit(value, style: _big(60), align: Alignment.center),
          ),
        ],
      );
    }
    if (cell.h == 1) {
      final side = chart != null && cell.w >= 3;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CardTitle(title, color, size: 10),
                    if (sub != null && cell.w >= 3) ...[const SizedBox(width: 6), Flexible(child: Tag(sub!, color))],
                  ],
                ),
                const SizedBox(height: 4),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value, style: _big(26)),
                  ),
                ),
              ],
            ),
          ),
          if (side) ...[
            const SizedBox(width: 10),
            Expanded(
              flex: 4,
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: chart),
            ),
          ],
        ],
      );
    }
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              CardTitle(title, color),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(value, style: _big(cell.h >= 3 ? 40 : 30)),
                    if (sub != null) ...[
                      const SizedBox(width: 8),
                      Text(sub!, style: monoStyle.copyWith(fontSize: 11, color: color.withValues(alpha: 0.85))),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (tag != null) Tag(tag!, tagColor ?? color),
      ],
    );
    final under = body ?? chart;
    if (under == null || cell.size == SizeClass.s) return head;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        const SizedBox(height: 8),
        Expanded(child: under),
      ],
    );
  }
}

/// A small mono footnote line: left and right text.
class _Foot extends StatelessWidget {
  const _Foot(this.left, [this.right]);
  final String left;
  final String? right;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontFamily: mono, fontSize: 10, color: Color(0x80FFFFFF), height: 1.2);
    return Row(
      children: [
        Expanded(
          child: Text(left, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
        ),
        if (right != null) Text(right!, style: style.copyWith(color: const Color(0xBFFFFFFF))),
      ],
    );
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

/// The GPU's temperature from LibreHardwareMonitor, when NVIDIA's driver gives none (Intel, AMD).
String? _gpuTemp(Map<String, dynamic> temps) {
  final sensors = (temps['sensors'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  Map<String, dynamic>? any;
  for (final s in sensors) {
    final n = '${s['name']}';
    if (n == 'GPU Core') return '${num0(s['c']).round()}°C';
    if (any == null && n.startsWith('GPU')) any = s;
  }
  return any == null ? null : '${num0(any['c']).round()}°C';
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
            final chart = cell.settings['showChart'] != false
                ? Spark([(hud.topics.history('cpu'), cpuColor)], max: 100)
                : null;
            final showCores = cell.flag('showCores') && cell.h >= 2 && cores.isNotEmpty;
            return _Card(
              cell: cell,
              title: cell.h == 1 ? 'CPU Load' : 'CPU',
              color: cpuColor,
              value: pct(d['total']),
              sub: mhz is num && mhz > 0 ? '${(mhz / 1000).toStringAsFixed(2)} GHz' : null,
              tag: _cpuTemp(temps.value),
              tagColor: upColor,
              chart: chart,
              body: showCores
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: _Cores(cores)),
                        if (chart != null) ...[const SizedBox(width: 12), Expanded(flex: 2, child: chart)],
                      ],
                    )
                  : null,
            );
          },
        ),
      ),
    );
  }
}

/// One rounded bar per logical core (the mockup's "equalizer").
class _Cores extends StatelessWidget {
  const _Cores(this.cores);
  final List<num> cores;

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _CoresPainter(cores), size: Size.infinite);
}

class _CoresPainter extends CustomPainter {
  _CoresPainter(this.cores);
  final List<num> cores;

  @override
  void paint(Canvas canvas, Size size) {
    final n = cores.length;
    final gap = n > 16 ? 2.0 : 4.0;
    final w = (size.width - gap * (n - 1)) / n;
    final r = Radius.circular(w.clamp(0, 6) / 2);
    final back = Paint()..color = const Color(0x12FFFFFF);
    for (var i = 0; i < n; i++) {
      final x = i * (w + gap);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, w, size.height), r), back);
      final load = cores[i].clamp(0, 100) / 100;
      final h = (size.height * load).clamp(2.0, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, w, h), r),
        Paint()..color = cpuColor.withValues(alpha: 0.45 + 0.55 * load),
      );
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
        builder: (context, d) {
          final used = num0(d['used']), total = num0(d['total']);
          final chart = cell.settings['showChart'] != false
              ? Spark([(hud.topics.history('memory'), memColor)], max: 100)
              : null;
          return _Card(
            cell: cell,
            title: cell.h == 1 ? 'Memory' : 'RAM & Memory',
            color: memColor,
            value: pct(d['pct']),
            sub: '${gb(used)} / ${gb(total)} GB',
            chart: chart,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (chart != null) ...[Expanded(child: chart), const SizedBox(height: 8)] else const Spacer(),
                Bar(total > 0 ? used / total : 0, color: memColor),
                const SizedBox(height: 5),
                _Foot('Used ${gb(used)} GB', 'Free ${gb(total - used)} GB'),
              ],
            ),
          );
        },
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
    final temps = hud.topics['temps'];
    return Tile(
      child: TopicView(
        topic: 'gpu',
        label: 'GPU',
        builder: (context, d) => ListenableBuilder(
          listenable: temps,
          builder: (context, _) {
            final nv = (d['nv'] as List?)?.cast<Map<String, dynamic>>();
            final g = nv != null && nv.isNotEmpty ? nv.first : null;
            final extras = cell.settings['showExtras'] != false && g != null;
            final memUsed = g != null && g['used'] is num ? g['used'] : d['ded'];
            final chart = cell.settings['showChart'] != false
                ? Spark([(hud.topics.history('gpu'), gpuColor)], max: 100)
                : null;
            final foot = [
              if (extras && g['power'] is num) '${(g['power'] as num).round()} W',
              if (extras && g['fan'] is num) 'fan ${(g['fan'] as num).round()}%',
            ];
            return _Card(
              cell: cell,
              title: 'GPU',
              color: gpuColor,
              value: pct(d['load']),
              sub: memUsed is num && memUsed > 0 ? '${mb(memUsed)} VRAM' : null,
              tag: extras && g['temp'] is num ? '${(g['temp'] as num).round()}°C' : _gpuTemp(temps.value),
              tagColor: upColor,
              chart: chart,
              body: foot.isEmpty || chart == null
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: chart),
                        const SizedBox(height: 6),
                        _Foot(foot.join('  ·  ')),
                      ],
                    ),
            );
          },
        ),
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
            if (rows.isEmpty) return const NoData(label: 'No temperature sensors');
            final warn = cell.number('warnAbove', 85).toDouble();
            if (cell.size == SizeClass.xs) {
              final (_, c) = rows.first;
              return Fit(
                '${c.round()}°',
                style: _big(60).copyWith(color: heat(c, warn)),
                align: Alignment.center,
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CardTitle('Temperatures', upColor),
                const SizedBox(height: 4),
                for (final (name, c) in rows.take(cell.h * 3))
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(child: Label(name, size: 13)),
                        Text(
                          '${c.round()}°C',
                          style: monoStyle.copyWith(color: heat(c, warn), fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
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

/// Storage: read and write speed, then the system drive's space (more drives on taller cards).
class DisksWidget extends StatelessWidget {
  const DisksWidget(this.cell, {super.key});
  final Cell cell;

  @override
  Widget build(BuildContext context) {
    return Tile(
      child: TopicView(
        topic: 'disks',
        label: 'Storage',
        builder: (context, d) {
          final pick = (cell.settings['drives'] as List?)?.cast<String>() ?? const [];
          final drives =
              ((d['drives'] as List?)?.cast<Map<String, dynamic>>() ?? const [])
                  .where(
                    (x) => pick.isEmpty || pick.any((p) => '${x['mount']}'.toUpperCase().startsWith(p.toUpperCase())),
                  )
                  .toList()
                ..sort((a, b) {
                  // The system drive (C:) first, then by letter.
                  final ma = '${a['mount']}'.toUpperCase(), mb = '${b['mount']}'.toUpperCase();
                  if (ma.startsWith('C') != mb.startsWith('C')) return ma.startsWith('C') ? -1 : 1;
                  return ma.compareTo(mb);
                });
          var read = 0.0, write = 0.0;
          for (final io in (d['io'] as List?)?.cast<Map<String, dynamic>>() ?? const []) {
            read += num0(io['read']);
            write += num0(io['write']);
          }
          final speeds = Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'R  '),
                TextSpan(
                  text: rate(read),
                  style: const TextStyle(color: diskColor),
                ),
                const TextSpan(text: '    W  '),
                TextSpan(
                  text: rate(write),
                  style: const TextStyle(color: fuchsiaColor),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: monoStyle.copyWith(fontSize: cell.h >= 2 ? 13 : 11, fontWeight: FontWeight.w600),
          );
          final shown = drives.take(cell.h <= 1 ? 1 : cell.h).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(child: CardTitle('Storage', diskColor)),
                  if (cell.h >= 2 && drives.length > 1) Tag('${drives.length} drives', diskColor),
                ],
              ),
              SizedBox(height: cell.h >= 2 ? 6 : 3),
              speeds,
              const Spacer(),
              for (final x in shown) ...[
                Bar(num0(x['total']) > 0 ? num0(x['used']) / num0(x['total']) : 0, color: diskColor, to: fuchsiaColor),
                const SizedBox(height: 4),
                _Foot(
                  '${_driveName(x)} · ${_size(x['used'])} / ${_size(x['total'])}',
                  num0(x['total']) > 0 ? '${(num0(x['used']) / num0(x['total']) * 100).round()}%' : null,
                ),
                if (x != shown.last) const SizedBox(height: 8),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _driveName(Map<String, dynamic> x) {
    final m = '${x['mount']}'.replaceAll(r'\', '');
    return m.toUpperCase().startsWith('C') ? 'System ($m)' : m;
  }

  /// GB → "684 GB" / "1.0 TB".
  static String _size(Object? v) {
    final g = num0(v);
    return g >= 1000 ? '${(g / 1024).toStringAsFixed(1)} TB' : '${g.round()} GB';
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
          final chart = cell.settings['showChart'] != false
              ? Spark([(hud.topics.history('down'), downColor), (hud.topics.history('up'), netUpColor)])
              : null;
          final big = cell.h >= 2;
          final speeds = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '↓ ${rate(d['down'])}',
                    style: const TextStyle(color: downColor),
                  ),
                  const TextSpan(text: '    '),
                  TextSpan(
                    text: '↑ ${rate(d['up'])}',
                    style: const TextStyle(color: netUpColor),
                  ),
                ],
              ),
              style: monoStyle.copyWith(fontSize: big ? 18 : 13, fontWeight: FontWeight.w600),
            ),
          );
          if (cell.size == SizeClass.xs) {
            return Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Fit('↓ ${rate(d['down'])}', style: monoStyle.copyWith(color: downColor, fontSize: 30)),
                Fit('↑ ${rate(d['up'])}', style: monoStyle.copyWith(color: netUpColor, fontSize: 30)),
              ],
            );
          }
          final title = Row(
            children: [
              const CardTitle('Network', downColor),
              if (ip != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    ip,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle.copyWith(fontSize: 10, color: const Color(0x66FFFFFF)),
                  ),
                ),
              ],
            ],
          );
          if (!big) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 6), speeds],
                  ),
                ),
                if (chart != null && cell.w >= 3) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 4,
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: chart),
                  ),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              const SizedBox(height: 6),
              speeds,
              if (chart != null) ...[const SizedBox(height: 8), Expanded(child: chart)],
            ],
          );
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
          final color = plugged ? okColor : (p <= 20 ? warnColor : (p <= 35 ? upColor : okColor));
          return _Card(
            cell: cell,
            title: 'Battery',
            color: color,
            value: pct(p),
            tag: plugged ? 'charging' : null,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Spacer(),
                Bar(p / 100, color: color),
                const SizedBox(height: 5),
                _Foot(plugged ? 'Plugged in' : (left is num ? '${_hm(left)} left' : 'On battery')),
              ],
            ),
          );
        },
      ),
    );
  }
}
