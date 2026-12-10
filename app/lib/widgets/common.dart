// Shared pieces for the HUD widgets: access to the app's state, the tile frame, the chart painter and formatting.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/topics.dart';
import '../data/weather.dart';
import '../layout/layout_store.dart';
import '../layout/size_class.dart';
import '../layout/widget_registry.dart';

/// The app's state, handed down the tree.
class Hud extends InheritedWidget {
  const Hud({super.key, required this.link, required this.topics, required this.layout, required this.weather,
      required this.registry, required super.child});

  final Link link;
  final Topics topics;
  final LayoutStore layout;
  final Weather weather;
  final WidgetRegistry registry;

  static Hud of(BuildContext context) => context.getInheritedWidgetOfExactType<Hud>()!;

  @override
  bool updateShouldNotify(Hud old) => false; // the objects themselves notify
}

/// What a widget is given to draw itself.
class Cell {
  const Cell(this.id, this.settings, this.w, this.h);
  final String id;
  final Map<String, dynamic> settings;
  final int w, h; // grid cells
  SizeClass get size => sizeClassOf(w, h);

  bool flag(String key) => settings[key] == true;
  num number(String key, num fallback) => settings[key] is num ? settings[key] as num : fallback;
  String text(String key, String fallback) => settings[key] is String ? settings[key] as String : fallback;
}

const tileColor = Color(0xFF12161B);
const dimText = Color(0xFF6B7682);
const softText = Color(0xFFAAB4BE);

const cpuColor = Color(0xFF4FC3F7);
const memColor = Color(0xFFBA68C8);
const gpuColor = Color(0xFF81C784);
const downColor = Color(0xFF4DD0E1);
const upColor = Color(0xFFFFB74D);
const warnColor = Color(0xFFFF7043);
const okColor = Color(0xFF66BB6A);

class Tile extends StatelessWidget {
  const Tile({super.key, required this.child, this.padding = const EdgeInsets.all(8)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(color: tileColor, borderRadius: BorderRadius.all(Radius.circular(10))),
        child: Padding(padding: padding, child: child),
      );
}

/// Rebuilds when [topic]'s data changes; shows "—" dimmed while there is none (no machine connected).
class TopicView extends StatelessWidget {
  const TopicView({super.key, required this.topic, required this.builder, this.label});
  final String topic;
  final String? label;
  final Widget Function(BuildContext context, Map<String, dynamic> data) builder;

  @override
  Widget build(BuildContext context) {
    final t = Hud.of(context).topics[topic];
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) => t.has ? builder(context, t.value) : NoData(label: label),
    );
  }
}

class NoData extends StatelessWidget {
  const NoData({super.key, this.label});
  final String? label;

  @override
  Widget build(BuildContext context) {
    final l = label;
    // A short label scales with the tile; a long message wraps at a readable size instead of shrinking.
    if (l != null && l.length > 16) {
      return Center(
        child: Text(l, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: dimText, fontSize: 14)),
      );
    }
    return Center(
      child: FittedBox(
        child: Text(l == null ? '—' : '$l  —', style: const TextStyle(color: dimText, fontSize: 18)),
      ),
    );
  }
}

/// Text that grows or shrinks to fill its space.
class Fit extends StatelessWidget {
  const Fit(this.text, {super.key, this.style, this.align = Alignment.centerLeft});
  final String text;
  final TextStyle? style;
  final Alignment align;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.contain,
        alignment: align,
        child: Text(text, style: style, maxLines: 1),
      );
}

class Label extends StatelessWidget {
  const Label(this.text, {super.key, this.color = softText, this.size = 12});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontSize: size));
}

/// A 60-point line chart. It repaints straight from its histories, without rebuilding any widget.
class Spark extends StatelessWidget {
  const Spark(this.lines, {super.key, this.max});
  final List<(History, Color)> lines;
  final double? max; // fixed top (e.g. 100 for %), or null for the largest point

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _SparkPainter(lines, max), size: Size.infinite),
      );
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.lines, this.max) : super(repaint: Listenable.merge([for (final l in lines) l.$1]));
  final List<(History, Color)> lines;
  final double? max;

  @override
  void paint(Canvas canvas, Size size) {
    var top = max ?? 0;
    if (max == null) {
      for (final (h, _) in lines) {
        for (final p in h.points) {
          if (p > top) top = p;
        }
      }
      if (top <= 0) top = 1;
    }
    for (final (h, color) in lines) {
      final pts = h.points;
      if (pts.length < 2) continue;
      final dx = size.width / (h.length - 1);
      final x0 = size.width - (pts.length - 1) * dx;
      final path = Path();
      for (var i = 0; i < pts.length; i++) {
        final y = size.height - (pts[i].clamp(0, top) / top) * size.height;
        i == 0 ? path.moveTo(x0, y) : path.lineTo(x0 + i * dx, y);
      }
      final fill = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(x0, size.height)
        ..close();
      canvas.drawPath(fill, Paint()..color = color.withValues(alpha: 0.15));
      canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.lines != lines || old.max != max;
}

/// A thin bar, filled to [value] of 1.
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.color = cpuColor, this.height = 6});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: CustomPaint(painter: _BarPainter(value.clamp(0, 1).toDouble(), color)),
      );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.value, this.color);
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = const Color(0xFF242B33));
    if (value > 0) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * value, size.height), r), Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.value != value || old.color != color;
}

double num0(Object? v) => v is num ? v.toDouble() : 0;

String pct(Object? v) => v is num ? '${v.round()}%' : '—';

/// MB → "812 MB" / "7.9 GB".
String mb(Object? v) {
  if (v is! num) return '—';
  return v >= 1024 ? '${(v / 1024).toStringAsFixed(1)} GB' : '${v.round()} MB';
}

/// KB/s → "12 KB/s" / "3.4 MB/s".
String rate(Object? v) {
  if (v is! num) return '—';
  if (v >= 1024) return '${(v / 1024).toStringAsFixed(v >= 10240 ? 0 : 1)} MB/s';
  return '${v.round()} KB/s';
}

String duration(num secs) {
  final s = secs.round();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, ss = s % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(ss)}' : '$m:${two(ss)}';
}

Color heat(double c, double warn) => c >= warn ? warnColor : (c >= warn - 15 ? upColor : okColor);
