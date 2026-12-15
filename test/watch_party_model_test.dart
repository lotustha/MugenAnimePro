import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/watch_party.dart';

void main() {
  test('WatchParty.fromJson parses a full row and tolerates absences', () {
    final p = WatchParty.fromJson({
      'id': 7,
      'hostUid': 'u1',
      'title': 'Naruto night',
      'animeTitle': 'Naruto',
      'detailUrl': '/anime/naruto',
      'episodePath': '/watch/naruto-12',
      'posterUrl': 'https://x/p.jpg',
      'visibility': 'private',
      'inviteCode': 'ABC234',
      'status': 'live',
      'memberCap': 25,
      'memberCount': 3,
      'memberAvatars': ['https://x/a.jpg'],
      'hostIsVip': true,
      'hostName': 'Nisuuu',
    });
    expect(p.id, 7);
    expect(p.hostName, 'Nisuuu');
    expect(p.isPrivate, isTrue);
    expect(p.inviteCode, 'ABC234');
    expect(p.live, isTrue);
    expect(p.memberAvatars, hasLength(1));

    final bare = WatchParty.fromJson({'id': 1});
    expect(bare.isPrivate, isFalse); // default public
    expect(bare.live, isTrue); // default live
    expect(bare.memberCap, 25);
    expect(bare.memberAvatars, isEmpty);
    expect(bare.hostName, ''); // list rows from older backends

    final ended = WatchParty.fromJson({'id': 2, 'status': 'ended'});
    expect(ended.live, isFalse); // status 'ended' marks as not live
  });

  test('PartyMessage kind defaults to user; copyWith flips pending', () {
    final m = PartyMessage.fromJson(
        {'id': 3, 'uid': 'u', 'displayName': 'A', 'body': 'hi'});
    expect(m.kind, 'user');
    expect(m.pending, isFalse);
    expect(m.copyWith(pending: true).pending, isTrue);
  });

  test('PartyPollResponse parses status, removal flag, and lists', () {
    final r = PartyPollResponse.fromJson({
      'status': 'live',
      'youWereRemoved': false,
      'members': [
        {
          'uid': 'u1',
          'displayName': 'A',
          'isHost': true,
          'playheadSeconds': 760,
          'lastSeenAgoSeconds': 4
        }
      ],
      'messages': [
        {'id': 9, 'uid': 'u1', 'displayName': 'A', 'body': 'yo'}
      ],
    });
    expect(r.status, 'live');
    expect(r.members.single.isHost, isTrue);
    expect(r.messages.single.id, 9);
    final empty = PartyPollResponse.fromJson({});
    expect(empty.status, 'live');
    expect(empty.members, isEmpty);
  });

  test('PartyPollResponse parses the host block and tolerates its absence', () {
    final r = PartyPollResponse.fromJson({
      'status': 'live',
      'members': [],
      'messages': [],
      'host': {
        'episodePath': '/episode/naruto-shippuden-1x2/',
        'animeTitle': 'Naruto Shippuden',
        'detailUrl': '/series/naruto-shippuden/',
        'posterUrl': 'https://x/p.jpg',
        'playheadSeconds': 812,
        'paused': true,
        'ageSeconds': 3,
      },
    });
    expect(r.host?.episodePath, '/episode/naruto-shippuden-1x2/');
    expect(r.host?.animeTitle, 'Naruto Shippuden');
    expect(r.host?.detailUrl, '/series/naruto-shippuden/');
    expect(r.host?.posterUrl, 'https://x/p.jpg');
    expect(r.host?.playheadSeconds, 812);
    expect(r.host?.paused, isTrue);
    expect(r.host?.ageSeconds, 3);
    final old = PartyPollResponse.fromJson({'status': 'live'});
    expect(old.host, isNull);
    final nulls = PartyPollResponse.fromJson({
      'host': {'episodePath': '/e', 'playheadSeconds': null, 'ageSeconds': null}
    });
    expect(nulls.host?.playheadSeconds, isNull);
    expect(nulls.host?.ageSeconds, isNull);
    expect(nulls.host?.paused, isFalse);
    expect(nulls.host?.animeTitle, '');
  });
}
