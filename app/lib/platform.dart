// The few things done in MainActivity.kt: the app's private folder (caches live there, SECURITY §10) and the
// window's brightness for night dim.

import 'package:flutter/services.dart';

const _channel = MethodChannel('hud/platform');
String? _dir;

Future<String> appDir() async => _dir ??= (await _channel.invokeMethod<String>('filesDir'))!;

/// 0.0–1.0, or null for the system's own brightness.
Future<void> setBrightness(double? level) => _channel.invokeMethod<void>('setBrightness', level ?? -1.0);
