import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/utils/party_chat_view_rules.dart';

PartyMessage _msg(int id, {String uid = 'u1', String kind = 'user'}) =>
    PartyMessage(id: id, uid: uid, displayName: uid, body: 'hi $id', kind: kind);

void main() {
  test('isAtChatBottom is true at rest and within the settle threshold', () {
    expect(isAtChatBottom(0), isTrue);
    expect(isAtChatBottom(39), isTrue);
    expect(isAtChatBottom(40), isTrue);
  });

  test('isAtChatBottom is false once scrolled meaningfully away', () {
    expect(isAtChatBottom(41), isFalse);
    expect(isAtChatBottom(500), isFalse);
  });

  test('threshold is configurable', () {
    expect(isAtChatBottom(10, threshold: 5), isFalse);
    expect(isAtChatBottom(4, threshold: 5), isTrue);
  });

  group('visiblePartyMessages', () {
    test('drops rows from a blocked uid', () {
      final all = [_msg(1, uid: 'a'), _msg(2, uid: 'blocked'), _msg(3, uid: 'a')];
      final visible =
          visiblePartyMessages(all, blockedUids: {'blocked'}, myUid: 'a');
      expect(visible.map((m) => m.id), [1, 3]);
    });

    test('never hides the viewer\'s own messages even if self-blocked', () {
      final all = [_msg(1, uid: 'me')];
      final visible =
          visiblePartyMessages(all, blockedUids: {'me'}, myUid: 'me');
      expect(visible, hasLength(1));
    });

    test('never hides system rows (empty uid)', () {
      final all = [_msg(1, uid: '', kind: 'system')];
      final visible =
          visiblePartyMessages(all, blockedUids: {''}, myUid: 'me');
      expect(visible, hasLength(1));
    });

    test('an empty block list shows everything', () {
      final all = [_msg(1, uid: 'a'), _msg(2, uid: 'b')];
      final visible = visiblePartyMessages(all, blockedUids: {}, myUid: 'a');
      expect(visible, hasLength(2));
    });

    test('reflects a block added after the fact -- no caching in the filter',
        () {
      final all = [_msg(1, uid: 'harasser')];
      expect(
          visiblePartyMessages(all, blockedUids: {}, myUid: 'me'), hasLength(1));
      expect(
          visiblePartyMessages(all, blockedUids: {'harasser'}, myUid: 'me'),
          isEmpty,
          reason:
              'blocking mid-party must take effect on the very next filter call, not just after a remount');
    });
  });
}
