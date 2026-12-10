// HUD phone app: a desk panel for your computers.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'prefs.dart';

import 'connection/link.dart';
import 'data/topics.dart';
import 'data/weather.dart';
import 'frame_stats.dart';
import 'layout/layout_store.dart';
import 'layout/widget_registry.dart';
import 'ui/hud_page.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final layout = LayoutStore();
  final weather = Weather();
  final (prefs, registry, _, _) =
      await (Prefs.load(), WidgetRegistry.load(), layout.load(), weather.load()).wait;
  final topics = Topics();
  final link = Link(prefs, layout, topics);
  startFrameStats();
  runApp(HudApp(link: link, topics: topics, layout: layout, weather: weather, registry: registry));
}

class HudApp extends StatefulWidget {
  const HudApp({super.key, required this.link, required this.topics, required this.layout, required this.weather,
      required this.registry});

  final Link link;
  final Topics topics;
  final LayoutStore layout;
  final Weather weather;
  final WidgetRegistry registry;

  @override
  State<HudApp> createState() => _HudAppState();
}

class _HudAppState extends State<HudApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _life;
  String? _rotation;
  bool _keyboard = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullScreen();
    widget.layout.addListener(_layoutChanged);
    widget.link.addListener(_applyRotation);
    _layoutChanged();
    _life = AppLifecycleListener(onShow: _resume, onHide: _pause);
    _resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _life.dispose();
    widget.layout.removeListener(_layoutChanged);
    widget.link.removeListener(_applyRotation);
    super.dispose();
  }

  void _fullScreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    // The screen stays on while HUD is in front: FLAG_KEEP_SCREEN_ON in MainActivity.kt.
  }

  // The keyboard (process search) brings Android's bars back; hide them again once it closes.
  @override
  void didChangeMetrics() {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final open = view.viewInsets.bottom > 0;
    if (_keyboard && !open) _fullScreen();
    _keyboard = open;
  }

  // Nothing runs while HUD is not on screen (PERFORMANCE §1.2: no background work with the screen off).
  void _resume() {
    _fullScreen();
    widget.link.resume();
    widget.weather.resume();
  }

  void _pause() {
    widget.link.pause();
    widget.weather.pause();
  }

  void _layoutChanged() {
    widget.weather.setLocation(widget.layout.weather);
    _applyRotation();
  }

  void _applyRotation() {
    final mine = widget.link.rotation;
    final r = mine == 'layout' ? (widget.layout.phoneOptions['rotation'] as String? ?? 'auto') : mine;
    if (r == _rotation) return;
    _rotation = r;
    SystemChrome.setPreferredOrientations(switch (r) {
      'portrait' => [DeviceOrientation.portraitUp],
      'landscape' => [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
      _ => [],
    });
  }

  @override
  Widget build(BuildContext context) {
    return Hud(
      link: widget.link,
      topics: widget.topics,
      layout: widget.layout,
      weather: widget.weather,
      registry: widget.registry,
      child: MaterialApp(
        title: 'HUD',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          colorSchemeSeed: cpuColor,
          scaffoldBackgroundColor: Colors.black,
          splashFactory: NoSplash.splashFactory,
        ),
        home: const HudPage(),
      ),
    );
  }
}
