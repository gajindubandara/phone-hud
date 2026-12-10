import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hud/connection/link.dart';

void main() {
  test('versionNewer compares major.minor.patch as numbers', () {
    expect(versionNewer('1.0.0', '0.9.9'), isTrue);
    expect(versionNewer('0.10.0', '0.9.0'), isTrue);
    expect(versionNewer('1.0.0', '1.0.0'), isFalse);
    expect(versionNewer('1.0', '1.0.0'), isFalse);
    expect(versionNewer('1.0.0+3', '1.0.0'), isFalse); // the build number doesn't count
    expect(versionNewer('0.9.0', '1.0.0'), isFalse);
  });

  test('Link.appVersion matches pubspec.yaml', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, Link.appVersion);
  });
}
