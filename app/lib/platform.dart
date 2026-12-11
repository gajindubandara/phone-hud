// The few things done in MainActivity.kt: the app's private folder (caches live there, SECURITY §10), the window's
// brightness for night dim, the phone's battery, the sealed key store (Android Keystore), the Wi-Fi multicast lock and the device name.

import 'package:flutter/services.dart';

const _channel = MethodChannel('hud/platform');
String? _dir;

Future<String> appDir() async => _dir ??= (await _channel.invokeMethod<String>('filesDir'))!;

/// 0.0–1.0, or null for the system's own brightness.
Future<void> setBrightness(double? level) => _channel.invokeMethod<void>('setBrightness', level ?? -1.0);

/// The sealed text (paired computers and keys), or null if there is none or it can't be opened.
Future<String?> secretLoad() => _channel.invokeMethod<String>('secretLoad');

Future<void> secretSave(String text) => _channel.invokeMethod<void>('secretSave', text);

/// Hold Android's multicast lock (needed to receive discovery broadcasts) while HUD is on screen.
Future<void> setMulticast(bool on) => _channel.invokeMethod<void>('multicast', on);

/// The name the computer lists this phone under ("HUAWEI Y6 Prime 2018").
Future<String> deviceName() async => (await _channel.invokeMethod<String>('deviceName')) ?? 'Phone';

/// The phone's battery: (percent 0–100 or -1, charging).
Future<(int, bool)> battery() async {
  final m = await _channel.invokeMapMethod<String, Object?>('battery');
  return ((m?['percent'] as int?) ?? -1, m?['charging'] == true);
}
