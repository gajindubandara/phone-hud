// Widget type → Flutter widget.

import 'package:material_ui/material_ui.dart';

import 'clock.dart';
import 'common.dart';
import 'music.dart';
import 'process_list.dart';
import 'resources.dart';
import 'switcher.dart';
import 'weather_tile.dart';

Widget buildHudWidget(String type, Cell cell) => switch (type) {
      'clock' => ClockWidget(cell),
      'machine-switcher' => SwitcherWidget(cell),
      'weather' => WeatherWidget(cell),
      'music' => MusicWidget(cell),
      'process-list' => ProcessListWidget(cell),
      'cpu' => CpuWidget(cell),
      'memory' => MemoryWidget(cell),
      'gpu' => GpuWidget(cell),
      'temperatures' => TemperaturesWidget(cell),
      'disks' => DisksWidget(cell),
      'network' => NetworkWidget(cell),
      'battery' => BatteryWidget(cell),
      // A widget from a newer editor: say so instead of failing the screen.
      _ => Tile(child: NoData(label: 'Update HUD to show "$type"')),
    };
