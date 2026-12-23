import 'package:suraj_anime/app/model/watch_party.dart';

const int kPartyPresenceWindowSeconds = 30;

/// Immutable state container for a watch party's room: messages, members, and lifecycle.
class PartyRoomState {
  final List<PartyMessage> messages;
  final List<PartyMember> members;
  final bool ended;
  final bool removed;

  const PartyRoomState({
    this.messages = const [],
    this.members = const [],
    this.ended = false,
    this.removed = false,
  });

  /// The id of the last message (non-pending only), or 0 if there are none.
  int get lastMessageId {
    final nonPending = messages.where((m) => !m.pending).toList();
    if (nonPending.isEmpty) return 0;
    return nonPending.last.id;
  }

  /// Members currently online, filtered by presence window (lastSeenAgoSeconds <= 30).
  List<PartyMember> get onlineMembers {
    return members
        .where((m) => m.lastSeenAgoSeconds <= kPartyPresenceWindowSeconds)
        .toList();
  }

  /// Add a pending message (typically a local message before server ack).
  PartyRoomState withPending(PartyMessage m) {
    return PartyRoomState(
      messages: [...messages, m],
      members: members,
      ended: ended,
      removed: removed,
    );
  }

  /// Drops the pending message with id [id] (a failed send, typically).
  /// Non-pending rows and other pending messages are left untouched.
  PartyRoomState withoutPending(int id) {
    return PartyRoomState(
      messages: messages.where((m) => !(m.pending && m.id == id)).toList(),
      members: members,
      ended: ended,
      removed: removed,
    );
  }

  /// Merge a server poll response into the current state.
  ///
  /// Rules:
  /// - Appends new server messages in id order after existing acked ones.
  /// - Drops duplicate ids.
  /// - Replaces pending messages when a server row matches (uid, body).
  /// - Latches ended/removed to true and keeps them true.
  PartyRoomState mergePoll(PartyPollResponse r) {
    // Get existing acked messages (non-pending).
    final acked = messages.where((m) => !m.pending).toList();
    final ackedIds = acked.map((m) => m.id).toSet();

    // Get pending messages to potentially ack.
    final pendings = messages.where((m) => m.pending).toList();

    // Process incoming server messages.
    final toAdd = <PartyMessage>[];
    final ackedPendingIndices = <int>{};
    final matchedPendingIndices = <int>{};

    for (final incoming in r.messages) {
      // Skip duplicate ids (already acked).
      if (ackedIds.contains(incoming.id)) {
        continue;
      }

      // Try to find and ack a pending message with matching (uid, body).
      int matchIndex = -1;
      for (int i = 0; i < pendings.length; i++) {
        // Skip if this pending was already matched and consumed.
        if (!matchedPendingIndices.contains(i) &&
            pendings[i].uid == incoming.uid &&
            pendings[i].body == incoming.body) {
          matchIndex = i;
          break;
        }
      }

      if (matchIndex >= 0) {
        // Mark this pending as acked and consumed (remove from reuse).
        ackedPendingIndices.add(matchIndex);
        matchedPendingIndices.add(matchIndex);
      }

      // Add the incoming message to the list.
      toAdd.add(incoming);
    }

    // Build final message list: all non-pending sorted by id, then unacked pendings.
    final allNonPending = [...acked, ...toAdd];
    allNonPending.sort((a, b) => a.id.compareTo(b.id));

    final keepPendings = pendings
        .asMap()
        .entries
        .where((e) => !ackedPendingIndices.contains(e.key))
        .map((e) => e.value)
        .toList();

    final resultMessages = [...allNonPending, ...keepPendings];

    // Latch ended and removed to true (they never revert).
    final newEnded = ended || r.status == 'ended';
    final newRemoved = removed || r.youWereRemoved;

    return PartyRoomState(
      messages: resultMessages,
      members: r.members,
      ended: newEnded,
      removed: newRemoved,
    );
  }
}
