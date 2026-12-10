// Profile builds only (compiled out of release): every 5 s, log frame counts and build/raster times as
// `HUDSTAT …`, so a phone test can read them with `adb logcat` (PERFORMANCE §4).


import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

void startFrameStats() {
  if (!kProfileMode) return;
  final build = <int>[], raster = <int>[];
  var last = DateTime.now();
  SchedulerBinding.instance.addTimingsCallback((List<FrameTiming> timings) {
    for (final t in timings) {
      build.add(t.buildDuration.inMicroseconds);
      raster.add(t.rasterDuration.inMicroseconds);
    }
    final now = DateTime.now();
    if (now.difference(last).inSeconds < 5) return;
    String q(List<int> v, double p) {
      final s = [...v]..sort();
      return (s[((s.length - 1) * p).round()] / 1000).toStringAsFixed(1);
    }

    final slow = raster.where((r) => r > 16667).length + build.where((b) => b > 16667).length;
    debugPrint('HUDSTAT frames=${build.length} secs=${now.difference(last).inMilliseconds / 1000} '
        'build p50=${q(build, .5)} p90=${q(build, .9)} raster p50=${q(raster, .5)} p90=${q(raster, .9)} '
        'max=${q(raster, 1)} slow=$slow');
    build.clear();
    raster.clear();
    last = now;
  });
}
