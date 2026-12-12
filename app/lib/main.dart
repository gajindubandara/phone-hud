// HUD phone app: a desk panel for your computers.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'prefs.dart';

import 'connection/link.dart';
import 'connection/secrets.dart';
import 'data/app_update.dart';
import 'data/battery_care.dart';
import 'data/dark_off.dart';
import 'data/home_mode.dart';
import 'data/phone_status.dart';
import 'data/topics.dart';
import 'data/weather.dart';
import 'frame_stats.dart';
import 'layout/layout_store.dart';
import 'layout/widget_registry.dart';
import 'platform.dart';
import 'ui/hud_page.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final layout = LayoutStore();
  final weather = Weather();
  final (prefs, registry, _, _, paired) =
      await (Prefs.load(), WidgetRegistry.load(), layout.load(), weather.load(), Secrets.load()).wait;
  final topics = Topics();
  final link = Link(prefs, layout, topics, paired);
  homeMode.attach(topics, link);
  darkOff.attach(layout);
  batteryCare.attach(layout, phoneStatus);
  await batteryCare.load();
  appUpdate.attach(prefs);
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
  Timer? _dimTimer;
  double? _dim; // the night brightness in force, or null

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullScreen();
    widget.layout.addListener(_layoutChanged);
    batteryCare.addListener(_checkDim);
    widget.link.addListener(_applyRotation);
    _layoutChanged();
    _life = AppLifecycleListener(onShow: _resume, onHide: _pause);
    _resume();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dimTimer?.cancel();
    _life.dispose();
    widget.layout.removeListener(_layoutChanged);
    batteryCare.removeListener(_checkDim);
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
    phoneStatus.resume();
    darkOff.resume();
    batteryCare.resumed();
    _checkDim();
    _dimTimer?.cancel();
    _dimTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkDim());
  }

  void _pause() {
    widget.link.pause();
    widget.weather.pause();
    phoneStatus.pause();
    darkOff.pause();
    _dimTimer?.cancel();
  }

  void _layoutChanged() {
    widget.weather.setLocation(widget.layout.weather);
    _applyRotation();
    _checkDim();
  }

  /// Night dim (layout `shared.phone.nightDim`): HUD's own window brightness between `from` and `to`.
  void _checkDim() {
    final d = widget.layout.phoneOptions['nightDim'];
    double? want;
    if (d is Map && d['enabled'] == true) {
      int mins(Object? t) {
        final p = '$t'.split(':');
        return p.length == 2 ? (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0) : 0;
      }

      final now = DateTime.now();
      final m = now.hour * 60 + now.minute, from = mins(d['from']), to = mins(d['to']);
      final night = from <= to ? (m >= from && m < to) : (m >= from || m < to); // e.g. 23:00–07:00 wraps
      if (night) want = ((d['brightness'] as num?) ?? 10) / 100;
    }
    // Too warm: no brighter than 15 % whatever the night setting says.
    if (batteryCare.dim) want = want == null ? 0.15 : (want < 0.15 ? want : 0.15);
    if (want == _dim) return;
    _dim = want;
    setBrightness(want);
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
          colorSchemeSeed: memColor,
          fontFamily: 'Inter',
          scaffoldBackgroundColor: bgColor,
          splashFactory: NoSplash.splashFactory,
          // Dialogs, snack bars and buttons in the mockup's look: dark glass, white primary buttons.
          dialogTheme: const DialogThemeData(
            backgroundColor: Color(0xFF0E1014),
            shape: RoundedRectangleBorder(borderRadius: tileRadius, side: BorderSide(color: glassBorder)),
          ),
          snackBarTheme: const SnackBarThemeData(
            backgroundColor: Color(0xFF15181D),
            contentTextStyle: TextStyle(color: Colors.white, fontFamily: 'Inter'),
            behavior: SnackBarBehavior.floating,
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black),
          ),
          textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: softText)),
          appBarTheme: const AppBarTheme(backgroundColor: bgColor, surfaceTintColor: Colors.transparent),
          dividerColor: glassBorder,
        ),
        home: const HudPage(),
      ),
    );
  }
}
