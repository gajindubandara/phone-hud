// Shared pieces for the HUD widgets: access to the app's state, the look (colours, glass card, pills), the chart
// painter and formatting.

import 'package:material_ui/material_ui.dart';

import '../connection/link.dart';
import '../data/topics.dart';
import '../data/weather.dart';
import '../layout/layout_store.dart';
import '../layout/size_class.dart';
import '../layout/widget_registry.dart';

/// The app's state, handed down the tree.
class Hud extends InheritedWidget {
  const Hud({
    super.key,
    required this.link,
    required this.topics,
    required this.layout,
    required this.weather,
    required this.registry,
    required super.child,
  });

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

// The look (the user's mockup, 2026-12-11): near-black background, "glass" cards (a faint white fill and a thin
// white border, no blur: blur is heavy on the phone's GPU), pills, Inter for text and JetBrains Mono for numbers,
// and one colour per kind of data.
const bgColor = Color(0xFF050608);
const glassFill = Color(0x0BFFFFFF); // white 4.5 %
const glassBorder = Color(0x1AFFFFFF); // white 10 %
const tileColor = glassFill;
const dimText = Color(0x73FFFFFF); // white 45 %
const softText = Color(0xA6FFFFFF); // white 65 %
const mono = 'JetBrainsMono';

const cpuColor = Color(0xFF38BDF8); // sky
const memColor = Color(0xFF34D399); // emerald
const gpuColor = Color(0xFF818CF8); // indigo
const diskColor = Color(0xFFC084FC); // purple
const downColor = Color(0xFF22D3EE); // cyan
const netUpColor = Color(0xFFFB7185); // rose
const upColor = Color(0xFFFCD34D); // amber: "in between" (warming, connecting)
const warnColor = Color(0xFFF87171); // red
const okColor = Color(0xFF34D399); // emerald
const fuchsiaColor = Color(0xFFE879F9); // the storage bar's far end

/// The mockup's colour sets (SCREENS-AND-WIDGETS §5): the two background glows and the accent (Now Playing's bar).
/// Data keeps its own colours. The editor's editor.js has the same table.
class HudTheme {
  const HudTheme(this.label, this.glow1, this.glow2, this.accent);
  final String label;
  final Color glow1, glow2, accent;
}

const hudThemes = <String, HudTheme>{
  'aurora': HudTheme('Aurora', Color(0xFF6366F1), Color(0xFF10B981), Color(0xFF34D399)),
  'sunset': HudTheme('Sunset', Color(0xFFF59E0B), Color(0xFFF43F5E), Color(0xFFFB7185)),
  'ocean': HudTheme('Ocean', Color(0xFF06B6D4), Color(0xFF0EA5E9), Color(0xFF38BDF8)),
};

/// The theme the layout names (set in the editor or in the phone's settings).
HudTheme themeOf(LayoutStore layout) => hudThemes[layout.phoneOptions['theme']] ?? hudThemes['aurora']!;

/// Numbers: JetBrains Mono, tabular.
const monoStyle = TextStyle(fontFamily: mono, fontFeatures: [FontFeature.tabularFigures()], height: 1.2);

const tileRadius = BorderRadius.all(Radius.circular(16));

/// A glass card.
class Tile extends StatelessWidget {
  const Tile({super.key, required this.child, this.padding = const EdgeInsets.all(10)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: glassFill,
      borderRadius: tileRadius,
      border: Border.fromBorderSide(BorderSide(color: glassBorder)),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// A small rounded label or button: the mockup's pills (top bar, date, chips).
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.border,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected; // white with black text, like the mockup's active toggle
  final Color? border; // a coloured outline instead of the glass one (the selected computer)
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? Colors.white : glassFill,
        borderRadius: const BorderRadius.all(Radius.circular(999)),
        border: Border.fromBorderSide(BorderSide(color: selected ? Colors.white : border ?? glassBorder)),
      ),
      child: Padding(
        padding: padding,
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: selected ? Colors.black : Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            height: 1,
          ),
          child: IconTheme.merge(
            data: IconThemeData(color: selected ? Colors.black : softText, size: 15),
            child: child,
          ),
        ),
      ),
    );
    return onTap == null ? box : GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: box);
  }
}

/// A small coloured dot with a soft glow (status: on, connecting, problem).
class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 7});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: size)],
    ),
  );
}

/// A card's small upper-case title in its data colour ("CPU LOAD").
class CardTitle extends StatelessWidget {
  const CardTitle(this.text, this.color, {super.key, this.size = 11});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    text.toUpperCase(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w600, letterSpacing: size * 0.08),
  );
}

/// A small mono tag in a data colour ("3.85 GHz", "62°C").
class Tag extends StatelessWidget {
  const Tag(this.text, this.color, {super.key, this.size = 10});
  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.1),
      borderRadius: const BorderRadius.all(Radius.circular(6)),
      border: Border.all(color: color.withValues(alpha: 0.2)),
    ),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontFamily: mono, fontSize: size, color: color, height: 1.2),
    ),
  );
}

/// The mockup's small toggle: segments in a glass box, the chosen one filled with its colour and black text.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.items, required this.value, required this.onChanged, this.size = 11});
  final List<(T, String, Color)> items;
  final T value;
  final ValueChanged<T> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: const Color(0x0FFFFFFF),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: glassBorder),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (v, label, color) in items)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onChanged(v),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: v == value ? color : null, borderRadius: BorderRadius.circular(7)),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: size,
                  fontWeight: FontWeight.w600,
                  color: v == value ? Colors.black : const Color(0xA6FFFFFF),
                ),
              ),
            ),
          ),
      ],
    ),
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
        child: Text(
          l,
          textAlign: TextAlign.center,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: dimText, fontSize: 14),
        ),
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
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(color: color, fontSize: size),
  );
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
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
          ).createShader(Offset.zero & size),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.lines != lines || old.max != max;
}

/// A thin bar, filled to [value] of 1; with [to], a gradient from [color] to it.
class Bar extends StatelessWidget {
  const Bar(this.value, {super.key, this.color = cpuColor, this.to, this.height = 6});
  final double value;
  final Color color;
  final Color? to;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    child: CustomPaint(painter: _BarPainter(value.clamp(0, 1).toDouble(), color, to)),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.value, this.color, this.to);
  final double value;
  final Color color;
  final Color? to;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, r), Paint()..color = const Color(0x1AFFFFFF));
    if (value > 0) {
      final rect = Rect.fromLTWH(0, 0, size.width * value, size.height);
      final paint = Paint()..color = color;
      if (to != null) paint.shader = LinearGradient(colors: [color, to!]).createShader(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, r), paint);
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.value != value || old.color != color || old.to != to;
}

double num0(Object? v) => v is num ? v.toDouble() : 0;

String pct(Object? v) => v is num ? '${v.round()}%' : '—';

/// MB → "7.9" (GB, one decimal): for "10.4 / 16.0 GB".
String gb(Object? v) => v is num ? (v / 1024).toStringAsFixed(1) : '—';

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
