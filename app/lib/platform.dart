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

/// The phone's battery: (percent 0–100 or -1, charging, temperature in °C or null).
Future<(int, bool, double?)> battery() async {
  final m = await _channel.invokeMapMethod<String, Object?>('battery');
  return ((m?['percent'] as int?) ?? -1, m?['charging'] == true, (m?['temp'] as num?)?.toDouble());
}

/// Screen off by hand (double tap on Home): no countdown; the light brings it back once the room has been dark.
/// False without the lock-the-screen permission.
Future<bool> sleepNow(double level) async => (await _channel.invokeMethod<bool>('sleepNow', level)) ?? false;

/// Too hot (data/battery_care.dart): turn the screen off and wake it when the battery is at or below [resumeC]. False
/// without the lock-the-screen permission.
Future<bool> heatOff(double resumeC) async => (await _channel.invokeMethod<bool>('heatOff', resumeC)) ?? false;

// Screen off in the dark (DarkOff.kt, data/dark_off.dart).

/// Light readings (lux) while HUD is on screen, given to [onLux]; true if the phone has a light sensor.
Future<bool> lightListen(bool on) async => (await _channel.invokeMethod<bool>('lightListen', on)) ?? false;

/// The one-time "lock the screen" permission (Android's device admin).
Future<bool> darkOffAllowed() async => (await _channel.invokeMethod<bool>('darkOffAllowed')) ?? false;
Future<void> darkOffAsk() => _channel.invokeMethod<void>('darkOffAsk');

/// Watch the light (the screen comes on again above [level] lux), then turn the screen off; false without the
/// permission.
Future<bool> screenOff(double level) async => (await _channel.invokeMethod<bool>('screenOff', level)) ?? false;

/// Calls from the Android side: light readings, the screen woken by the light, the charger plugged in or out.
void Function(double lux)? _lux;
void Function()? _woke;
void Function(bool plugged)? _power;

void _listen() => _channel.setMethodCallHandler((call) async {
  switch (call.method) {
    case 'lux':
      _lux?.call((call.arguments as num).toDouble());
    case 'lightWake':
      _woke?.call();
    case 'power':
      _power?.call(call.arguments == true);
  }
});

void onLux(void Function(double lux) f, {required void Function() woke}) {
  _lux = f;
  _woke = woke;
  _listen();
}

void onPower(void Function(bool plugged) f) {
  _power = f;
  _listen();
}

/// Open Android's install screen for a checked update in files/updates. "permission" when HUD must first be allowed
/// to install apps (Android opened that setting).
Future<String> installApk(String path) async => (await _channel.invokeMethod<String>('installApk', path)) ?? 'ok';
