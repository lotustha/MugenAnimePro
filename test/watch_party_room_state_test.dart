import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/watch_party_room_state.dart';
import 'package:suraj_anime/app/model/watch_party.dart';

PartyMessage msg(int id, {String uid = 'u1', String body = 'hi'}) =>
    PartyMessage.fromJson(
        {'id': id, 'uid': uid, 'displayName': 'A', 'body': body});

void main() {
  test('appends new messages after existing ones, dropping duplicate ids', () {
    final s = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(1), msgJson(2)]
    }));
    final s2 = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(2), msgJson(3)]
    }));
    expect(s2.messages.map((m) => m.id), [1, 2, 3]);
    expect(s2.lastMessageId, 3);
  });

  test('acks a pending message when the server row arrives', () {
    final pending =
        msg(-1, uid: 'me', body: 'mine').copyWith(pending: true);
    final s = const PartyRoomState().withPending(pending);
    expect(s.messages.single.pending, isTrue);
    final s2 = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [
        {'id': 5, 'uid': 'me', 'displayName': 'Me', 'body': 'mine'}
      ]
    }));
    expect(s2.messages.single.id, 5);
    expect(s2.messages.single.pending, isFalse);
  });

  test('onlineMembers filters by the 30s presence window', () {
    final s = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'members': [
        {'uid': 'a', 'displayName': 'A', 'lastSeenAgoSeconds': 3},
        {'uid': 'b', 'displayName': 'B', 'lastSeenAgoSeconds': 95},
      ]
    }));
    expect(s.members, hasLength(2));
    expect(s.onlineMembers.map((m) => m.uid), ['a']);
  });

  test('ended and removed latch true and stay true', () {
    final s = const PartyRoomState()
        .mergePoll(PartyPollResponse.fromJson({'status': 'ended'}));
    expect(s.ended, isTrue);
    final s2 = s.mergePoll(PartyPollResponse.fromJson({'status': 'live'}));
    expect(s2.ended, isTrue, reason: 'an ended party never revives locally');
    final r = const PartyRoomState()
        .mergePoll(PartyPollResponse.fromJson({'youWereRemoved': true}));
    expect(r.removed, isTrue);
  });

  test('lastMessageId ignores pending messages', () {
    final pending = msg(-1, uid: 'me', body: 'mine').copyWith(pending: true);
    final s = const PartyRoomState()
        .mergePoll(PartyPollResponse.fromJson({
          'messages': [msgJson(1), msgJson(2)]
        }))
        .withPending(pending);
    // pending is at the end but has id=-1; lastMessageId should be 2
    expect(s.messages.length, 3);
    expect(s.messages.last.pending, isTrue);
    expect(s.lastMessageId, 2);
  });

  test('two same-body pendings ack against two server rows', () {
    // Two pending messages with same (uid, body)
    final pending1 = msg(-1, uid: 'me', body: 'dup').copyWith(pending: true);
    final pending2 = msg(-2, uid: 'me', body: 'dup').copyWith(pending: true);
    var s = const PartyRoomState().withPending(pending1).withPending(pending2);
    expect(s.messages, hasLength(2));

    // Two server rows with matching (uid, body)
    s = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [
        {'id': 10, 'uid': 'me', 'displayName': 'Me', 'body': 'dup'},
        {'id': 11, 'uid': 'me', 'displayName': 'Me', 'body': 'dup'},
      ]
    }));
    // Both pendings should be acked (consumed once each)
    expect(s.messages, hasLength(2));
    expect(s.messages.map((m) => m.id), [10, 11]);
    expect(s.messages.every((m) => !m.pending), isTrue);
  });

  test('withoutPending drops only the matching pending id', () {
    final acked = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(1), msgJson(2)]
    }));
    final pendingA = msg(-1, uid: 'me', body: 'a').copyWith(pending: true);
    final pendingB = msg(-2, uid: 'me', body: 'b').copyWith(pending: true);
    final s = acked.withPending(pendingA).withPending(pendingB);
    expect(s.messages, hasLength(4));

    final s2 = s.withoutPending(-1);
    expect(s2.messages.map((m) => m.id), [1, 2, -2]);
    expect(s2.messages.where((m) => m.pending).single.id, -2);
  });

  test('late low-id row lands in ascending id order', () {
    // Start with messages 1, 3
    final s = const PartyRoomState().mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(1), msgJson(3)]
    }));
    expect(s.messages.map((m) => m.id), [1, 3]);

    // Receive message 2 (lower than 3 but new)
    final s2 = s.mergePoll(PartyPollResponse.fromJson({
      'messages': [msgJson(2)]
    }));
    // Message 2 should land between 1 and 3 in id order
    expect(s2.messages.map((m) => m.id), [1, 2, 3]);
  });
}

Map<String, dynamic> msgJson(int id) =>
    {'id': id, 'uid': 'u1', 'displayName': 'A', 'body': 'hi'};
