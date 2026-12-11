// A newer phone app on GitHub (SECURITY §8): checked at start and once a day, shown as a small "Update" pill in the
// top bar and in Settings. "Update" downloads the APK named in the release's latest.json, checks its size and
// SHA-256, and opens Android's own install screen (one tap on Install). Android installs it only if it is signed with
// the same key as the installed app, so a changed file can't replace HUD. "Later" hides it until a newer version.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

import '../connection/link.dart';
import '../platform.dart';
import '../prefs.dart';

const _repo = 'gajindubandara/phone-hud';
const _latest = 'https://github.com/$_repo/releases/latest/download/latest.json';
final _version = RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}$');
final _apkName = RegExp(r'^HUD-\d{1,4}\.\d{1,4}\.\d{1,4}\.apk$');
final _sha = RegExp(r'^[0-9a-f]{64}$');
const _maxApk = 100 * 1024 * 1024;

/// What latest.json says about the phone app.
class Release {
  const Release(this.version, this.notes, this.apk, this.size, this.sha256);
  final String version, notes, apk, sha256;
  final int size;

  /// The release's description, or null if it isn't one.
  static Release? parse(Object? doc) {
    if (doc is! Map) return null;
    final v = doc['version'], files = doc['files'];
    final a = files is Map ? files['android'] : null;
    if (v is! String || !_version.hasMatch(v) || a is! Map) return null;
    final name = a['name'], size = a['size'], sha = a['sha256'];
    if (name is! String || !_apkName.hasMatch(name) || size is! int || size <= 0 || size > _maxApk) return null;
    if (sha is! String || !_sha.hasMatch(sha)) return null;
    final notes = doc['notes'];
    return Release(v, notes is String ? (notes.length > 600 ? notes.substring(0, 600) : notes) : '', name, size, sha);
  }

  String get url => 'https://github.com/$_repo/releases/download/v$version/$apk';
}

enum UpdateStatus { idle, checking, downloading, installing, error }

class AppUpdate extends ChangeNotifier {
  Prefs? _prefs;
  Release? latest;
  UpdateStatus status = UpdateStatus.idle;
  String error = '';
  double progress = 0; // while downloading, 0–1
  Timer? _daily;

  void attach(Prefs prefs) {
    _prefs = prefs;
    Timer(const Duration(seconds: 20), check); // after start-up has settled
    _daily = Timer.periodic(const Duration(hours: 24), (_) => check());
  }

  /// A newer version than this app.
  bool get available => latest != null && versionNewer(latest!.version, Link.appVersion);

  /// Shown in the top bar: available and not put off with "Later".
  bool get offered => available && _prefs?.getString('skipUpdate') != latest!.version;

  Future<void> later() async {
    if (latest != null) await _prefs?.setString('skipUpdate', latest!.version);
    notifyListeners();
  }

  void _set(UpdateStatus s, [String e = '']) {
    status = s;
    error = e;
    notifyListeners();
  }

  Future<void> check() async {
    if (status == UpdateStatus.checking || status == UpdateStatus.downloading) return;
    _set(UpdateStatus.checking);
    try {
      final r = await http.get(Uri.parse(_latest)).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200 || r.bodyBytes.length > 64 * 1024) throw const HttpException('no release found');
      final rel = Release.parse(jsonDecode(utf8.decode(r.bodyBytes)));
      if (rel == null) throw const FormatException('the release description is not right');
      latest = rel;
      _set(UpdateStatus.idle);
    } catch (e) {
      _set(UpdateStatus.error, e is FormatException ? e.message : e is HttpException ? e.message : 'could not reach GitHub');
    }
  }

  /// Download the APK, check it, and hand it to Android's installer.
  Future<void> install() async {
    final rel = latest;
    if (rel == null || !available || status == UpdateStatus.downloading) return;
    _set(UpdateStatus.downloading);
    progress = 0;
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(rel.url))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw HttpException('download failed (${res.statusCode})');
      final dir = Directory('${await appDir()}/updates');
      await dir.create(recursive: true);
      for (final old in dir.listSync()) {
        old.deleteSync();
      }
      final file = File('${dir.path}/${rel.apk}');
      final sink = file.openWrite();
      final hash = _DigestSink();
      final hasher = sha256.startChunkedConversion(hash);
      var got = 0;
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        got += chunk.length;
        if (got > rel.size) throw const HttpException('the download is bigger than it should be');
        hasher.add(chunk);
        sink.add(chunk);
        progress = got / rel.size;
        notifyListeners();
      }
      await sink.close();
      hasher.close();
      if (got != rel.size || hash.value.toString() != rel.sha256) {
        await file.delete();
        throw const HttpException("the download doesn't match the release");
      }
      _set(UpdateStatus.installing);
      final r = await installApk(file.path);
      // "permission": Android opened "Install unknown apps" for HUD; the user allows it and taps Update again.
      _set(UpdateStatus.idle, r == 'permission' ? 'Allow HUD to install apps, then tap Update again.' : '');
    } catch (e) {
      _set(UpdateStatus.error, e is HttpException ? e.message : 'download failed');
    } finally {
      client.close();
    }
  }

  @override
  void dispose() {
    _daily?.cancel();
    super.dispose();
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}

final appUpdate = AppUpdate();
