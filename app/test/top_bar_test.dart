// The top bar fits the Huawei's portrait width (360 dp) and landscape with everything shown: weather, all four
// Home views, the computer, the battery, the Update pill and settings. Fonts are the app's real ones.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hud/connection/link.dart';
import 'package:hud/connection/secrets.dart';
import 'package:hud/data/app_update.dart';
import 'package:hud/data/home_mode.dart';
import 'package:hud/data/phone_status.dart';
import 'package:hud/data/topics.dart';
import 'package:hud/data/weather.dart';
import 'package:hud/layout/layout_store.dart';
import 'package:hud/layout/widget_registry.dart';
import 'package:hud/prefs.dart';
import 'package:hud/ui/top_bar.dart';
import 'package:hud/widgets/common.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(File(f).readAsBytes().then((b) => ByteData.view(b.buffer)));
  }
  await l.load();
}

void main() {
  late Directory dir;
  late Link link;
  late Weather weather;
  late LayoutStore layout;
  late Topics topics;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    dir = Directory.systemTemp.createTempSync('hud_topbar');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('hud/platform'),
      (call) async => call.method == 'filesDir' ? dir.path : null,
    );
    await _font('Inter', ['assets/fonts/Inter-Regular.ttf', 'assets/fonts/Inter-Medium.ttf', 'assets/fonts/Inter-SemiBold.ttf']);
    final flutter = Platform.environment['FLUTTER_ROOT'] ?? 'C:/src/flutter';
    await _font('MaterialIcons', ['$flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf']);
    const loc = {'name': 'Springfield', 'lat': 1.0, 'lon': 2.0, 'units': 'metric'};
    File('${dir.path}/weather.json').writeAsStringSync(jsonEncode({
      'key': '1.0,2.0,metric',
      'fetched': DateTime.now().millisecondsSinceEpoch,
      'data': {'current': {'weather_code': 1, 'is_day': 1, 'temperature_2m': 24.4}},
    }));
    weather = Weather();
    await weather.load();
    weather.setLocation(loc);
    weather.pause();
    layout = LayoutStore();
    topics = Topics();
    final prefs = await Prefs.load();
    link = Link(prefs, layout, topics, {
      'm1': const PairedMachine(id: 'm1', name: 'Gaming Desktop', key: 'k', fingerprint: 'f'),
    });
    homeMode.attach(topics, null);
    topics.apply('media', {'active': true, 'playing': true});
    topics.apply('game', {'active': true, 'name': 'Game'});
    topics.apply('discord', {'state': 'voice'});
    appUpdate.latest = const Release('9.9.9', '', 'HUD-9.9.9.apk', 1, '');
  });

  for (final (name, width, pct, charging) in [
    ('portrait', 360.0, 87, true),
    ('portrait-low', 360.0, 12, false),
    ('landscape', 720.0, 87, true),
    ('landscape-low', 720.0, 12, false),
  ]) {
    testWidgets('top bar fits in $name', (tester) async {
      phoneStatus.percent = pct;
      phoneStatus.charging = charging;
      tester.view.physicalSize = Size(width * 2, 200);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(Hud(
        link: link,
        topics: topics,
        layout: layout,
        weather: weather,
        registry: WidgetRegistry({}),
        child: MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Inter'),
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Padding(
              padding: const EdgeInsets.all(3),
              child: Column(children: [
                const SizedBox(height: 30, child: TopBar(hasClock: true)),
                const SizedBox(height: 8),
                const SizedBox(height: 30, child: TopBar(hasClock: false, title: 'Processes')),
              ]),
            ),
          ),
        ),
      ));
      final error = tester.takeException();
      if (Platform.environment['HUD_SHOT'] case final _?) {
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/topbar-$name.png'));
      }
      expect(error, isNull);
    });
  }
}
