// The app's private folder (Android `filesDir`), from MainActivity.kt. Caches live here (SECURITY §10).

import 'package:flutter/services.dart';

const _channel = MethodChannel('hud/platform');
String? _dir;

Future<String> appDir() async => _dir ??= (await _channel.invokeMethod<String>('filesDir'))!;
