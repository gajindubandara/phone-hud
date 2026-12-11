import 'package:flutter_test/flutter_test.dart';
import 'package:hud/data/app_update.dart';

Map<String, Object?> doc({String v = '0.10.0', String name = 'HUD-0.10.0.apk', Object size = 1000, String? sha}) => {
  'version': v,
  'notes': 'New things',
  'files': {
    'android': {'name': name, 'size': size, 'sha256': sha ?? 'a' * 64},
  },
};

void main() {
  test('a good release description is read', () {
    final r = Release.parse(doc())!;
    expect(r.version, '0.10.0');
    expect(r.url, 'https://github.com/gajindubandara/phone-hud/releases/download/v0.10.0/HUD-0.10.0.apk');
  });

  test('bad names, sizes, hashes and versions are refused', () {
    expect(Release.parse(doc(name: '../evil.apk')), isNull);
    expect(Release.parse(doc(name: 'HUD-0.10.0.exe')), isNull);
    expect(Release.parse(doc(size: 0)), isNull);
    expect(Release.parse(doc(size: '1000')), isNull);
    expect(Release.parse(doc(size: 500 * 1024 * 1024)), isNull);
    expect(Release.parse(doc(sha: 'XYZ')), isNull);
    expect(Release.parse(doc(v: '1.0')), isNull);
    expect(Release.parse('not a map'), isNull);
  });
}
