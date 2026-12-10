// Clock: the phone's own time, so it works with no computer. Repaints once a second (or minute), only itself.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../layout/size_class.dart';
import 'common.dart';

class ClockWidget extends StatefulWidget {
  const ClockWidget(this.cell, {super.key});
  final Cell cell;

  @override
  State<ClockWidget> createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<ClockWidget> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  bool get _seconds => widget.cell.settings['seconds'] != false;

  @override
  void initState() {
    super.initState();
    _tick();
  }

  // Wakes at the next whole second (or minute), so the digits change on time without a busy timer.
  void _tick() {
    _now = DateTime.now();
    final next = _seconds
        ? 1000 - _now.millisecond
        : (60 - _now.second) * 1000 - _now.millisecond;
    _timer = Timer(Duration(milliseconds: next + 5), () {
      if (mounted) setState(_tick);
    });
  }

  @override
  void didUpdateWidget(ClockWidget old) {
    super.didUpdateWidget(old);
    _timer?.cancel();
    _tick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cell;
    final h24 = c.settings['hour24'] != false;
    final color = parseColor(c.text('color', '#FFFFFF'));
    final digital = c.settings['font'] == 'digital';
    var hour = _now.hour;
    var suffix = '';
    if (!h24) {
      suffix = hour < 12 ? ' AM' : ' PM';
      hour = hour % 12 == 0 ? 12 : hour % 12;
    }
    String two(int n) => n.toString().padLeft(2, '0');
    final time = '${h24 ? two(hour) : hour}:${two(_now.minute)}${_seconds ? ':${two(_now.second)}' : ''}';
    final style = TextStyle(
      color: color,
      fontWeight: digital ? FontWeight.w300 : FontWeight.w500,
      fontFamily: digital ? 'monospace' : null,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1,
    );
    final showDate = c.settings['showDate'] != false && c.size >= SizeClass.m;
    return Tile(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: Fit('$time${suffix.isEmpty ? '' : suffix}', style: style.copyWith(fontSize: 200), align: Alignment.center),
          ),
          if (showDate)
            Expanded(
              child: Fit(formatDate(_now, c.text('dateFormat', 'EEE d MMMM')),
                  style: TextStyle(color: color.withValues(alpha: 0.7), fontSize: 60), align: Alignment.center),
            ),
        ],
      ),
    );
  }
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'
];

/// The registry's date patterns: EEEE / EEE weekday, d / dd day, MMMM / MMM / MM month, yyyy year.
String formatDate(DateTime d, String pattern) {
  String two(int n) => n.toString().padLeft(2, '0');
  return pattern.replaceAllMapped(RegExp('EEEE|EEE|yyyy|MMMM|MMM|MM|dd|d'), (m) => switch (m[0]) {
        'EEEE' => _days[d.weekday - 1],
        'EEE' => _days[d.weekday - 1].substring(0, 3),
        'yyyy' => '${d.year}',
        'MMMM' => _months[d.month - 1],
        'MMM' => _months[d.month - 1].substring(0, 3),
        'MM' => two(d.month),
        'dd' => two(d.day),
        _ => '${d.day}',
      });
}

Color parseColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return v == null ? Colors.white : Color(0xFF000000 | v);
}
