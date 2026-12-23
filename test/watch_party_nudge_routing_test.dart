import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';

void main() {
  test('partyIdFromNudge parses a party data message', () {
    expect(partyIdFromNudge({'partyId': '41', 'kind': 'chat'}), 41);
  });
  test('partyIdFromNudge rejects non-party payloads', () {
    expect(partyIdFromNudge({'title': 'New episode!'}), isNull);
    expect(partyIdFromNudge({'partyId': 'x', 'kind': 'chat'}), isNull);
    expect(partyIdFromNudge({'partyId': '41'}), isNull);
  });
}
