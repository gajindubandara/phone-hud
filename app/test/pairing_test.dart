import 'package:flutter_test/flutter_test.dart';
import 'package:hud/connection/secrets.dart';

void main() {
  test('check code matches the agent format', () {
    // tls.Identity.check_code: first 8 hex characters, upper case, in two groups.
    expect(checkCode('c68c0322aa${'0' * 54}'), 'C68C 0322');
  });

  test('paired machines survive a round trip and bad entries are dropped', () {
    const m = PairedMachine(id: 'abc', name: 'Laptop', key: 'k', fingerprint: 'f');
    final back = PairedMachine.fromJson(m.toJson())!;
    expect([back.id, back.name, back.key, back.fingerprint], ['abc', 'Laptop', 'k', 'f']);
    expect(PairedMachine.fromJson({'id': 'x'}), isNull);
    expect(PairedMachine.fromJson('nope'), isNull);
  });
}
