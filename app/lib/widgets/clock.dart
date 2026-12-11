// Clock: the phone's own time, so it works with no computer. Repaints once a second (or minute), only itself.
// On Home, in Now Playing (data/home_mode.dart) it shrinks to make room for the player under it.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/home_mode.dart';
import '../layout/size_class.dart';
import 'common.dart';
import 'gaming.dart';
import 'now_playing.dart';
import 'voice.dart';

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
    final next = _seconds ? 1000 - _now.millisecond : (60 - _now.second) * 1000 - _now.millisecond;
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
    return ListenableBuilder(
      listenable: homeMode,
      builder: (context, _) {
        // Now Playing or Gaming (by itself when music or a game starts, or the top bar's toggle): a smaller clock
        // over a big player or the computer's resources; big clocks only.
        final view = homeMode.showing;
        if (view == HomeView.clock || c.size < SizeClass.l) return _clock(c, false);
        return LayoutBuilder(
          builder: (context, box) {
            final landscape = box.maxWidth > box.maxHeight * 1.4;
            return Column(
              children: [
                Expanded(child: _clock(c, true)),
                const SizedBox(height: 10),
                SizedBox(
                  height: box.maxHeight * (view == HomeView.music ? (landscape ? 0.5 : 0.48) : (landscape ? 0.58 : 0.6)),
                  child: switch (view) {
                    HomeView.game => const GamingCard(),
                    HomeView.voice => const VoiceCard(),
                    _ => const NowPlayingCard(),
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  // The mockup's clock: a date badge, big extra-bold hours and minutes, AM/PM and small mono seconds beside them.
  // No card behind it, and no glow (a blurred shadow on text this size would be redrawn every second).
  Widget _clock(Cell c, bool music) => LayoutBuilder(builder: (context, box) => _clockIn(c, music, box));

  // The size comes from the height there is (the line box is about the digits' height), and shrinks only when the
  // time would be wider than the space.
  Widget _clockIn(Cell c, bool music, BoxConstraints box) {
    final h24 = c.settings['hour24'] != false;
    final color = parseColor(c.text('color', '#FFFFFF'));
    final digital = c.settings['font'] == 'digital';
    String two(int n) => n.toString().padLeft(2, '0');
    final hour = h24 ? two(_now.hour) : '${_now.hour % 12 == 0 ? 12 : _now.hour % 12}';
    final colonDim = _seconds && _now.second.isOdd;
    final showDate = c.settings['showDate'] != false && c.size >= SizeClass.m;
    final dateGap = music ? 6.0 : 14.0;
    final room = box.maxHeight - 8 - (showDate ? 24 + dateGap : 0);
    final f = (room.isFinite && room > 20 ? room / 0.8 : 200).toDouble();
    final big = TextStyle(
      color: color,
      fontSize: f,
      fontWeight: digital ? FontWeight.w600 : FontWeight.w800,
      fontFamily: digital ? mono : null,
      letterSpacing: digital ? 0 : -0.02 * f, // tighter made "34" and "44" touch
      fontFeatures: const [FontFeature.tabularFigures()],
      // The line box hugs the digits (Inter's line has room for accents and descenders the time never has), so
      // the box that is scaled to fit the screen is mostly digit.
      height: 0.78,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final side = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!h24)
          Text(
            _now.hour < 12 ? 'AM' : 'PM',
            style: TextStyle(
              color: color.withValues(alpha: 0.75),
              fontSize: 0.2 * f,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.03 * f,
              height: 1,
            ),
          ),
        if (!h24 && _seconds) SizedBox(height: 0.06 * f),
        if (_seconds)
          Text(
            ':${two(_now.second)}',
            style: TextStyle(
              color: color.withValues(alpha: 0.45),
              fontSize: 0.14 * f,
              fontFamily: mono,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
              height: 1,
            ),
          ),
      ],
    );
    final time = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            // The digits are set tight, but the colon gets air on both sides (the tight spacing would otherwise
            // also pull it against the hour and the minutes), and Inter's raised colon ('case') so it sits in the
            // middle of the digits.
            children: [
              TextSpan(text: hour.substring(0, hour.length - 1)),
              TextSpan(
                text: hour.substring(hour.length - 1),
                style: TextStyle(letterSpacing: digital ? 0.02 * f : 0.035 * f),
              ),
              TextSpan(
                text: ':',
                style: TextStyle(
                  color: color.withValues(alpha: colonDim ? 0.4 : 0.95),
                  letterSpacing: digital ? 0.02 * f : 0.035 * f,
                  fontFeatures: const [FontFeature.tabularFigures(), FontFeature('case')],
                ),
              ),
              TextSpan(text: two(_now.minute)),
            ],
          ),
          style: big,
        ),
        if (!h24 || _seconds) ...[SizedBox(width: 0.08 * f), side],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (showDate) ...[
            Pill(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Text(
                formatDate(_now, c.text('dateFormat', 'EEEE, MMM d')).toUpperCase(),
                style: const TextStyle(
                  color: Color(0x8CFFFFFF),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 2.6,
                ),
              ),
            ),
            SizedBox(height: dateGap),
          ],
          Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, child: time),
          ),
        ],
      ),
    );
  }
}

const _days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The registry's date patterns: EEEE / EEE weekday, d / dd day, MMMM / MMM / MM month, yyyy year.
String formatDate(DateTime d, String pattern) {
  String two(int n) => n.toString().padLeft(2, '0');
  return pattern.replaceAllMapped(
    RegExp('EEEE|EEE|yyyy|MMMM|MMM|MM|dd|d'),
    (m) => switch (m[0]) {
      'EEEE' => _days[d.weekday - 1],
      'EEE' => _days[d.weekday - 1].substring(0, 3),
      'yyyy' => '${d.year}',
      'MMMM' => _months[d.month - 1],
      'MMM' => _months[d.month - 1].substring(0, 3),
      'MM' => two(d.month),
      'dd' => two(d.day),
      _ => '${d.day}',
    },
  );
}

Color parseColor(String hex) {
  final v = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
  return v == null ? Colors.white : Color(0xFF000000 | v);
}
