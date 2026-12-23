import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/party_passes.dart';

void main() {
  setUp(PartyPasses.clear);

  test('grant/has/revoke', () {
    expect(PartyPasses.has(7), isFalse);
    PartyPasses.grant(7);
    expect(PartyPasses.has(7), isTrue);
    expect(PartyPasses.has(8), isFalse);
    PartyPasses.revoke(7);
    expect(PartyPasses.has(7), isFalse);
  });

  test('clear forgets every pass', () {
    PartyPasses.grant(1);
    PartyPasses.grant(2);
    PartyPasses.clear();
    expect(PartyPasses.has(1), isFalse);
    expect(PartyPasses.has(2), isFalse);
  });
}
