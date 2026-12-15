import '../model/watch_party.dart';

/// Whether the party chat list -- a REVERSED `ListView.builder` (newest
/// message at index 0, painted at the bottom of the screen) -- is close
/// enough to its resting scroll position to count as "at the bottom" for
/// stick-to-bottom purposes.
///
/// [pixels] is the scroll position at the moment a new message arrives.
/// Reversed lists rest at 0, so "at the bottom" is a small window ABOVE
/// zero, not near `ScrollPosition.maxScrollExtent` -- a fling that settles a
/// few pixels short of 0 must still count as staying put, or the chip would
/// flash up on every message even for someone glued to the bottom.
bool isAtChatBottom(double pixels, {double threshold = 40}) =>
    pixels <= threshold;

/// Pure filter behind `PartyChatBody._visible`: which messages this viewer
/// should see, given their local "block for me" list.
///
/// A system row (`uid` empty) and the viewer's own messages always show --
/// blocking never hides your own history or party announcements, only
/// another member's chat rows.
List<PartyMessage> visiblePartyMessages(
  List<PartyMessage> all, {
  required Set<String> blockedUids,
  required String myUid,
}) =>
    all
        .where((m) =>
            m.uid.isEmpty || m.uid == myUid || !blockedUids.contains(m.uid))
        .toList();
