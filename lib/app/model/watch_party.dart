import 'package:suraj_anime/app/utils/app_identity.dart';

/// A watch party — a live viewing session for an episode, up to [memberCap] people.
class WatchParty {
  final int id;
  final String hostUid;
  final String title;
  final String animeTitle;
  final String detailUrl;
  final String episodePath;
  final String posterUrl;
  final bool isPrivate;
  final String? inviteCode;

  /// Whether the watch party is still ongoing.
  ///
  /// A party is live by default and when absent from the response. Only
  /// `status: 'ended'` marks it as not live; anything else including other
  /// status values is treated as live.
  final bool live;
  final int memberCap;
  final int memberCount;
  final List<String> memberAvatars;
  final bool hostIsVip;

  /// Host's display name as shown in the room, denormalized by the backend
  /// for the party list (search by host). Empty when the backend predates it.
  final String hostName;

  const WatchParty({
    required this.id,
    required this.hostUid,
    required this.title,
    required this.animeTitle,
    required this.detailUrl,
    required this.episodePath,
    required this.posterUrl,
    this.isPrivate = false,
    this.inviteCode,
    this.live = true,
    this.memberCap = 25,
    this.memberCount = 0,
    this.memberAvatars = const [],
    this.hostIsVip = false,
    this.hostName = '',
  });

  factory WatchParty.fromJson(Map<String, dynamic> json) {
    return WatchParty(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      hostUid: '${json['hostUid'] ?? ''}',
      title: '${json['title'] ?? ''}',
      animeTitle: '${json['animeTitle'] ?? ''}',
      detailUrl: '${json['detailUrl'] ?? ''}',
      episodePath: '${json['episodePath'] ?? ''}',
      posterUrl: '${json['posterUrl'] ?? ''}',
      isPrivate: json['visibility'] == 'private',
      inviteCode: _nonEmpty(json['inviteCode']),
      live: json['status'] !=
          'ended', // true by default, false only when status is 'ended'
      memberCap: int.tryParse('${json['memberCap'] ?? 25}') ?? 25,
      memberCount: int.tryParse('${json['memberCount'] ?? 0}') ?? 0,
      memberAvatars: _parseStringList(json['memberAvatars']),
      hostIsVip: json['hostIsVip'] == true,
      hostName: viewerNameOf(json['hostName'], whenMissing: ''),
    );
  }
}

/// One member of a watch party.
class PartyMember {
  final String uid;
  final String displayName;
  final String? photoUrl;
  final bool isVip;
  final bool isHost;
  final int? playheadSeconds;
  final int lastSeenAgoSeconds;

  const PartyMember({
    required this.uid,
    required this.displayName,
    this.photoUrl,
    this.isVip = false,
    this.isHost = false,
    this.playheadSeconds,
    this.lastSeenAgoSeconds = 0,
  });

  factory PartyMember.fromJson(Map<String, dynamic> json) {
    return PartyMember(
      uid: '${json['uid'] ?? ''}',
      displayName: viewerNameOf(json['displayName'], whenMissing: ''),
      photoUrl: _nonEmpty(json['photoUrl']),
      isVip: json['isVip'] == true,
      isHost: json['isHost'] == true,
      playheadSeconds: int.tryParse('${json['playheadSeconds']}'),
      lastSeenAgoSeconds:
          int.tryParse('${json['lastSeenAgoSeconds'] ?? 0}') ?? 0,
    );
  }
}

/// One message in a watch party's chat.
class PartyMessage {
  final int id;
  final String uid;
  final String displayName;
  final String? photoUrl;
  final bool isVip;
  final String kind;
  final String body;
  final bool pending;

  const PartyMessage({
    required this.id,
    required this.uid,
    required this.displayName,
    this.photoUrl,
    this.isVip = false,
    this.kind = 'user',
    required this.body,
    this.pending = false,
  });

  factory PartyMessage.fromJson(Map<String, dynamic> json) {
    return PartyMessage(
      id: int.tryParse('${json['id'] ?? 0}') ?? 0,
      uid: '${json['uid'] ?? ''}',
      displayName: viewerNameOf(json['displayName'], whenMissing: ''),
      photoUrl: _nonEmpty(json['photoUrl']),
      isVip: json['isVip'] == true,
      kind: '${json['kind'] ?? 'user'}',
      body: '${json['body'] ?? ''}',
      pending: json['pending'] == true,
    );
  }

  PartyMessage copyWith({
    int? id,
    String? uid,
    String? displayName,
    String? photoUrl,
    bool? isVip,
    String? kind,
    String? body,
    bool? pending,
  }) =>
      PartyMessage(
        id: id ?? this.id,
        uid: uid ?? this.uid,
        displayName: displayName ?? this.displayName,
        photoUrl: photoUrl ?? this.photoUrl,
        isVip: isVip ?? this.isVip,
        kind: kind ?? this.kind,
        body: body ?? this.body,
        pending: pending ?? this.pending,
      );
}

/// The response from a party poll: current status, member list, and chat.
/// What the host is watching right now, as reported on their last poll.
class HostState {
  final String episodePath;
  final String animeTitle;
  final String detailUrl;
  final String posterUrl;
  final int? playheadSeconds;
  final bool paused;

  /// Seconds since the host reported this; null when they never have.
  final int? ageSeconds;

  const HostState({
    required this.episodePath,
    this.animeTitle = '',
    this.detailUrl = '',
    this.posterUrl = '',
    this.playheadSeconds,
    this.paused = false,
    this.ageSeconds,
  });

  factory HostState.fromJson(Map<String, dynamic> json) => HostState(
        episodePath: '${json['episodePath'] ?? ''}',
        animeTitle: '${json['animeTitle'] ?? ''}',
        detailUrl: '${json['detailUrl'] ?? ''}',
        posterUrl: '${json['posterUrl'] ?? ''}',
        playheadSeconds: json['playheadSeconds'] == null
            ? null
            : int.tryParse('${json['playheadSeconds']}'),
        paused: json['paused'] == true ||
            json['paused'] == 1 ||
            json['paused'] == '1',
        ageSeconds: json['ageSeconds'] == null
            ? null
            : int.tryParse('${json['ageSeconds']}'),
      );
}

class PartyPollResponse {
  final String status;
  final bool youWereRemoved;
  final List<PartyMember> members;
  final List<PartyMessage> messages;

  /// The host's episode/time/pause state; null on backends that predate it.
  final HostState? host;

  const PartyPollResponse({
    this.status = 'live',
    this.youWereRemoved = false,
    this.members = const [],
    this.messages = const [],
    this.host,
  });

  factory PartyPollResponse.fromJson(Map<String, dynamic> json) {
    return PartyPollResponse(
      status: '${json['status'] ?? 'live'}',
      youWereRemoved: json['youWereRemoved'] == true,
      members: _parsePartyMembers(json['members']),
      messages: _parsePartyMessages(json['messages']),
      host: json['host'] is Map
          ? HostState.fromJson(Map<String, dynamic>.from(json['host']))
          : null,
    );
  }
}

/// `null` for absent, null, or blank — so a server sending `""` and one sending
/// nothing land on the same value rather than on an empty string.
String? _nonEmpty(Object? raw) {
  if (raw == null) return null;
  final value = '$raw'.trim();
  return value.isEmpty || value == 'null' ? null : value;
}

/// Parse a list of strings, returning an empty list if input is not a list.
List<String> _parseStringList(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => '$e')
      .where((s) => s.isNotEmpty && s != 'null')
      .toList();
}

/// Parse a list of PartyMember objects from JSON.
List<PartyMember> _parsePartyMembers(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => PartyMember.fromJson(
          e is Map<String, dynamic> ? e : <String, dynamic>{}))
      .toList();
}

/// Parse a list of PartyMessage objects from JSON.
List<PartyMessage> _parsePartyMessages(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => PartyMessage.fromJson(
          e is Map<String, dynamic> ? e : <String, dynamic>{}))
      .toList();
}
