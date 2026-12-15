import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/party_blocked_users.dart';

void main() {
  test('partyBlockedUidsFrom parses a stored list of uids', () {
    expect(partyBlockedUidsFrom(['a', 'b', 'a']), {'a', 'b'});
  });

  test('partyBlockedUidsFrom degrades to empty for absent/wrong-shaped storage', () {
    expect(partyBlockedUidsFrom(null), isEmpty);
    expect(partyBlockedUidsFrom('not a list'), isEmpty);
    expect(partyBlockedUidsFrom(42), isEmpty);
  });

  test('partyBlockedUidsFrom drops blank entries', () {
    expect(partyBlockedUidsFrom(['a', '', 'b']), {'a', 'b'});
  });
}
