import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/data/watch_party_room_state.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/party_follow_target.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/party_follow_policy.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/comment_ban_sheet.dart';

/// How long to wait before the next poll.
///
/// 15s is the steady-state cadence when the room's FCM nudge topic
/// subscribed successfully — nudges cover the "something happened" case, so
/// the timer is just a backstop. 5s is used when the subscribe failed, since
/// there is then no nudge path at all and the timer is the only way new chat
/// or membership changes ever arrive.
Duration nextPollDelay({required bool fcmHealthy}) =>
    fcmHealthy ? const Duration(seconds: 15) : const Duration(seconds: 5);

/// Whether enough time has passed since the last poll to allow another one
/// right now. Exists to floor how often a burst of nudges (or a nudge
/// landing right after a timer tick) can trigger back-to-back polls.
bool shouldPollNow({required int nowMs, required int lastPollMs}) =>
    nowMs - lastPollMs >= 1000;

/// An episode the host switched to that the room has not told the server
/// about yet. Rides on the host's next poll (see
/// [WatchPartyController.notifyHostEpisode]).
class HostEpisode {
  final String episodePath;
  final String? animeTitle;
  final String? detailUrl;
  final String? posterUrl;

  const HostEpisode({
    required this.episodePath,
    this.animeTitle,
    this.detailUrl,
    this.posterUrl,
  });
}

/// Executes one follow decision against the watch page. Pure dispatch:
/// exactly one player call per [action] (none for `none`/`episodeOnly`), and
/// a throwing target propagates so the caller can log and retry next poll.
/// Kept top-level so it is testable without a live room controller.
Future<void> applyFollowAction(
  FollowAction action,
  PartyFollowTarget target,
  HostState host,
) async {
  switch (action.kind) {
    case FollowKind.switchEpisode:
      await target.openEpisodeByPath(
        action.episodePath!,
        animeTitle: host.animeTitle,
        detailUrl: host.detailUrl,
        posterUrl: host.posterUrl,
      );
    case FollowKind.seek:
      await target.seekTo(action.seconds!);
    case FollowKind.pause:
      await target.pause();
    case FollowKind.play:
      await target.play();
    case FollowKind.none:
    case FollowKind.episodeOnly:
      break;
  }
}

/// Said to a member whose host moved the room to a title that is closed on
/// this phone. They stay in the room, in Free watch.
const String kPartyFollowLockedMessage =
    'The host moved to an 18+ title. Turn on 18+ mode to follow.';

/// What a member is told when the host's episode did not open here: that
/// the title is 18+ and how to follow, when that is why ([error] is an
/// [AdultTitleLocked]); otherwise that it could not be opened.
String partyFollowFailureMessage(Object error) => error is AdultTitleLocked
    ? kPartyFollowLockedMessage
    : "Couldn't open the host's episode";

/// Drives one watch party room: polls for chat/membership/lifecycle
/// updates, sends chat optimistically, and exposes host moderation actions.
///
/// All state changes to [room] go through [PartyRoomState]'s own immutable
/// methods (`mergePoll`, `withPending`) — this controller never builds a
/// [PartyRoomState] by hand except to drop a failed pending message.
class WatchPartyController extends GetxController {
  /// Route-argument parsing covers the navigation entry (openWatchParty);
  /// the overrides cover mid-session attach, where the watch page starts a
  /// party for the episode already on screen and the route's arguments
  /// predate the party's existence.
  WatchPartyController({int? partyIdOverride, WatchParty? partyOverride})
      : _partyIdOverride = partyIdOverride,
        _partyOverride = partyOverride;

  final int? _partyIdOverride;
  final WatchParty? _partyOverride;

  final WatchPartyService _service = Get.find<WatchPartyService>();
  final NotificationService _notifications = Get.find<NotificationService>();

  late final int partyId;
  late final WatchParty party;
  late final String _topic;

  final Rx<PartyRoomState> room = Rx<PartyRoomState>(const PartyRoomState());
  final RxBool sending = false.obs;
  final RxBool reconnecting = false.obs;

  /// What the host is watching, as of the last poll that carried a `host`
  /// block. Null on backends that predate host state and until the first
  /// poll lands.
  final Rxn<HostState> hostState = Rxn<HostState>();

  /// Members only: whether this viewer follows the host's episode/time/pause
  /// state. Defaults on; the mode chip toggles it via [setFollowing].
  final RxBool following = true.obs;

  /// Set by the policy when the current embed cannot seek: the room follows
  /// the host's episode but not their time ("Following host · episode only").
  final RxBool episodeOnly = false.obs;

  Timer? _pollTimer;
  bool _polling = false;
  bool _pollAgainAfterCurrent = false;
  bool _fcmHealthy = true;
  int _lastPollMs = 0;
  int? _lastSentMs;
  int _consecutiveFailures = 0;
  DateTime? _userPausedAt;

  /// Injection point for the viewer's current position in the episode, in
  /// whole seconds. Left unset (null) has no effect on behavior — `poll()`
  /// already treats a null playhead as "omit the field". The room-mount
  /// screen wires this from the watch page's own playhead once it exists.
  int? Function()? playheadSecondsProvider;

  /// Host only: whether the host's player is paused right now. Sent on every
  /// host poll so followers can mirror it.
  bool? Function()? pausedProvider;

  /// Host only: the site-relative path of the host's episode -- the last one
  /// that actually played on their page, which is not the row on screen while
  /// that one is loading or has no video (the watch page decides).
  /// Sent on every host poll; [pendingHostEpisode] takes precedence for the
  /// one poll right after a switch, since it also carries the anime fields.
  String? Function()? episodePathProvider;

  /// The watch page, once it has wired itself in. Null means there is
  /// nothing to drive (the room is mounted without a player).
  PartyFollowTarget? followTarget;

  /// Set by [notifyHostEpisode]; cleared once the poll that carried it
  /// returns. A VIP-gate 403 on that poll also clears it, so the host is
  /// told once rather than on every subsequent poll.
  HostEpisode? pendingHostEpisode;

  /// Host only: the episode path the server's VIP gate last refused. While
  /// the on-screen path is still this one, host polls omit it (see
  /// [hostPollEpisodePath]) so the heartbeat and host-state write still
  /// land, and the notice is not repeated. Cleared when the on-screen path
  /// changes or [notifyHostEpisode] queues a new switch.
  String? _refusedEpisodePath;

  /// True when the signed-in user is this party's host — gates the
  /// kick/ban/end actions in the view.
  bool get isHost =>
      partyHostedBy(party, FirebaseAuth.instance.currentUser?.uid);

  /// Whether closing this controller leaves the party server-side. True
  /// except for a host whose watch page was closed by the app and not by
  /// them (the title is locked on this phone): a host's leave ends the room
  /// for everybody in it.
  bool leaveOnClose = true;

  @override
  void onInit() {
    super.onInit();
    // Party chat is covered by a comment ban: learn it before the first send.
    if (Get.isRegistered<CommentService>()) {
      Get.find<CommentService>().refreshBanStatus();
    }
    final args = Get.arguments;

    int? argPartyId;
    WatchParty? argParty;
    if (args is List) {
      // The watch-anime route's real argument shape (see
      // watch_party_navigation.dart and WatchAnimeController.onInit, which
      // both index into the same list): [SmallAnimeDetail, Anime,
      // episodeTargetId, partyId, party]. Bounds-checked and never assumed
      // present -- every non-party entry to /watch-anime sends only 2 or 3
      // elements.
      argPartyId = args.length > 3 && args[3] is int ? args[3] as int : null;
      argParty = args.length > 4 && args[4] is WatchParty
          ? args[4] as WatchParty
          : null;
    } else if (args is Map<String, dynamic>) {
      final rawParty = args['party'];
      argParty = rawParty is WatchParty ? rawParty : null;
      argPartyId = int.tryParse('${args['partyId'] ?? ''}');
    }

    partyId = _partyIdOverride ?? argPartyId ?? argParty?.id ?? 0;

    // Tolerate the party being absent from the arguments — there is no
    // single-party fetch on WatchPartyService to fall back to, and the room
    // view only needs partyId to drive its polling; a placeholder keeps
    // `party` non-null for isHost/UI reads instead of forcing every caller
    // to null-check it.
    party = _partyOverride ??
        argParty ??
        WatchParty(
          id: partyId,
          hostUid: '',
          title: '',
          animeTitle: '',
          detailUrl: '',
          episodePath: '',
          posterUrl: '',
        );

    _topic = 'party_$partyId';
    _notifications.onPartyNudge = (id, kind) {
      if (id != partyId) return;
      onNudge();
    };

    _start();
  }

  Future<void> _start() async {
    try {
      await _notifications.subscribeToTopic(_topic);
      if (isClosed) return;
      _fcmHealthy = true;
    } catch (_) {
      // NotificationService.subscribeToTopic already swallows its own
      // failures, but this stays defensive in case that ever changes.
      if (isClosed) return;
      _fcmHealthy = false;
    }
    _armTimer();
    unawaited(_poll());
  }

  /// (Re)starts the periodic poll at the cadence for this viewer's role:
  /// hosts and followers exchange time every 5 s, everyone else keeps the
  /// room's 15 s/nudge backstop. Called from [_start] (which is where a
  /// mid-session host attach lands too, via onInit) and whenever
  /// [following] flips.
  void _armTimer() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      partyPollDelay(
        fcmHealthy: _fcmHealthy,
        syncing: isHost || following.value,
      ),
      (_) => _poll(),
    );
  }

  Future<void> _poll() async {
    if (_polling) return;
    if (room.value.ended || room.value.removed) {
      _pollTimer?.cancel();
      return;
    }
    _polling = true;
    _lastPollMs = DateTime.now().millisecondsSinceEpoch;
    // Host fields ride only on the host's poll; a member sending them would
    // be ignored server-side anyway, and omitting them keeps old backends'
    // query strings identical to before.
    final host = isHost;
    final pending = host ? pendingHostEpisode : null;
    String? sentPath;
    if (host) {
      final current = episodePathProvider?.call();
      if (_refusedEpisodePath != null && current != _refusedEpisodePath) {
        _refusedEpisodePath = null;
      }
      sentPath = hostPollEpisodePath(
        pending: pending?.episodePath,
        current: current,
        refused: _refusedEpisodePath,
      );
    }
    try {
      final response = await _service.poll(
        partyId,
        afterId: room.value.lastMessageId,
        playheadSeconds: playheadSecondsProvider?.call(),
        paused: host ? pausedProvider?.call() : null,
        episodePath: sentPath,
        animeTitle: pending?.animeTitle,
        detailUrl: pending?.detailUrl,
        posterUrl: pending?.posterUrl,
      );
      if (isClosed) return;
      // Only clear the switch this poll actually carried -- the host may
      // have moved on again while the request was in flight.
      if (pending != null && identical(pending, pendingHostEpisode)) {
        pendingHostEpisode = null;
      }
      room.value = room.value.mergePoll(response);
      _consecutiveFailures = 0;
      if (reconnecting.value) reconnecting.value = false;
      if (room.value.ended || room.value.removed) {
        _pollTimer?.cancel();
        return;
      }
      final hostNow = response.host;
      if (hostNow != null) {
        // The host moved the room: a member in Free watch (by choice, or
        // dropped there by a failed switch) goes back to Following so the
        // policy below opens the new episode (spec 2.2 / 5.5).
        if (shouldResumeFollowing(
          previousHostPath: hostState.value?.episodePath,
          hostPath: hostNow.episodePath,
          following: following.value,
          isHost: host,
        )) {
          following.value = true;
          episodeOnly.value = false;
          _armTimer();
        }
        hostState.value = hostNow;
        // Deliberately NOT awaited: an episode switch loads a detail page and
        // a player (seconds), and holding `_polling` for that long would stall
        // chat and presence for everyone in the room -- the next 5s tick would
        // find `_polling` still true and skip. Re-entry is guarded inside
        // _applyFollow instead.
        unawaited(_applyFollow(hostNow));
      }
    } on WatchPartyException catch (e) {
      if (isClosed) return;
      if (host && e.message.contains('Go VIP')) {
        // The server refused the episode switch (non-VIP host). The poll
        // itself reached the server, so this is not a connectivity failure
        // -- it resets the reconnect counter like a success would. The
        // server 403s any host poll whose path differs from the row, not
        // just the queued switch (a stale client, auto-advance), so the
        // refused path is remembered: later polls omit it until it changes
        // and the notice shows once per refused path.
        _consecutiveFailures = 0;
        if (reconnecting.value) reconnecting.value = false;
        if (pending != null && identical(pending, pendingHostEpisode)) {
          pendingHostEpisode = null;
        }
        final firstRefusal = sentPath != _refusedEpisodePath;
        _refusedEpisodePath = sentPath;
        if (firstRefusal) {
          AppNotice.show(
            title: 'Watch party',
            message: friendlyPartyErrorMessage(e.message),
            icon: Icons.workspace_premium_rounded,
          );
        }
        return;
      }
      _consecutiveFailures++;
      if (_consecutiveFailures >= 3) reconnecting.value = true;
    } catch (_) {
      if (isClosed) return;
      _consecutiveFailures++;
      if (_consecutiveFailures >= 3) reconnecting.value = true;
    } finally {
      _polling = false;
      if (_pollAgainAfterCurrent && !isClosed) {
        _pollAgainAfterCurrent = false;
        unawaited(_poll());
      }
    }
  }

  /// Runs the follow policy against the watch page for one host report.
  /// Hosts never follow anyone; a room without a player has nothing to
  /// drive. A seek/pause/play that throws (embed swapped mid-call) is logged
  /// and simply retried on the next poll; a failed episode switch tells the
  /// member and drops them to Free watch until the host's next switch
  /// (spec 5.5).
  /// A switch already loading. While it is set, later polls skip the
  /// policy: their view of "my episode" is the OLD one, so they would order
  /// the same switch again (and a seek against a player that is being
  /// replaced).
  Future<void>? _followInFlight;

  Future<void> _applyFollow(HostState host) async {
    final t = followTarget;
    if (shouldSkipFollowDispatch(
      hasTarget: t != null,
      isHost: isHost,
      switchInFlight: _followInFlight != null,
    )) {
      return;
    }
    final action = decideFollow(
      host: host,
      myEpisodePath: t!.currentEpisodePath ?? '',
      myPlayhead: t.playheadSeconds,
      myPaused: t.paused,
      canSeek: t.canSeek,
      following: following.value,
      userPausedAt: _userPausedAt,
      now: DateTime.now(),
    );
    episodeOnly.value = action.kind == FollowKind.episodeOnly;
    try {
      final running = applyFollowAction(action, t, host);
      if (action.kind == FollowKind.switchEpisode) {
        _followInFlight = running;
      }
      await running;
    } catch (e) {
      Get.log('[watch-party] follow action ${action.kind} failed: $e');
      if (isClosed || !followFailureEndsFollowing(action.kind)) return;
      setFollowing(false);
      if (e is AdultTitleLocked) {
        // The room and the chat are kept, on the episode this member was
        // on; unlocking from the notice goes back to following.
        AppNotice.show(
          title: 'Watch party',
          message: partyFollowFailureMessage(e),
          icon: Icons.lock_outline_rounded,
          actionLabel: kAdultLockedNoticeAction,
          onAction: () => unawaited(unlockAdultThen(() {
            if (!isClosed) setFollowing(true);
          })),
        );
        return;
      }
      AppNotice.show(
        title: 'Watch party',
        message: partyFollowFailureMessage(e),
        icon: Icons.tv_off_rounded,
      );
    } finally {
      _followInFlight = null;
    }
  }

  /// Host only: the episode on screen changed. The new path (and the anime
  /// it belongs to) goes out on a poll right away -- this is a user action,
  /// so it bypasses the nudge floor. If a poll is already in flight, one
  /// more runs as soon as it returns so the switch never waits a full tick.
  void notifyHostEpisode({
    required String episodePath,
    String? animeTitle,
    String? detailUrl,
    String? posterUrl,
  }) {
    if (!isHost) return;
    _refusedEpisodePath = null;
    pendingHostEpisode = HostEpisode(
      episodePath: episodePath,
      animeTitle: animeTitle,
      detailUrl: detailUrl,
      posterUrl: posterUrl,
    );
    if (_polling) {
      _pollAgainAfterCurrent = true;
      return;
    }
    unawaited(_poll());
  }

  /// Members only: toggles follow mode. Turning it on re-syncs immediately
  /// (an out-of-cycle poll) and moves to the 5 s cadence; turning it off
  /// just drops back to the room's default cadence -- the player is left
  /// wherever the member has it.
  void setFollowing(bool on) {
    if (following.value == on) return;
    following.value = on;
    if (!on) episodeOnly.value = false;
    _armTimer();
    if (on) unawaited(_poll());
  }

  /// A follower paused on purpose: the policy keeps that pause for
  /// [kUserPauseGrace] before the host's "playing" state wins again.
  void noteUserPaused() => _userPausedAt = DateTime.now();

  /// Called when an FCM nudge (or anything else) wants an out-of-cycle poll.
  /// Still floored by [shouldPollNow] so a burst of nudges can't spam polls.
  void onNudge() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!shouldPollNow(nowMs: now, lastPollMs: _lastPollMs)) return;
    _poll();
  }

  /// Sends a chat message optimistically. Silently ignored while the
  /// cooldown is active — the view disables the send button for that, so
  /// reaching this path mid-cooldown means a race, not a user action to
  /// report on.
  Future<void> send(String body) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return;
    if (showBanIfBanned()) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    if (!canSendMessage(nowMs: now, lastSentMs: _lastSentMs)) return;

    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    // Negative sentinel so a pending row can never collide with a real
    // server id (all positive) while it's still on screen.
    final pendingId = -DateTime.now().millisecondsSinceEpoch;
    final pending = PartyMessage(
      id: pendingId,
      uid: uid,
      displayName: _displayName,
      photoUrl: _photoUrl,
      body: trimmed,
      pending: true,
    );
    room.value = room.value.withPending(pending);

    sending.value = true;
    try {
      await _service.sendMessage(partyId, trimmed);
      // Only a successful send charges the cooldown -- a failed send already
      // removes its pending row below, so making the user also wait out a
      // cooldown for a message that never left the device would just be
      // punitive.
      _lastSentMs = now;
      // The ack itself arrives through the next poll's mergePoll, which
      // matches this pending row by (uid, body) and replaces it.
    } catch (e) {
      if (isClosed) return;
      room.value = room.value.withoutPending(pendingId);
      if (_handleBan(e)) return;
      AppNotice.show(
        title: 'Watch party',
        message: e is WatchPartyException
            ? e.message
            : 'Could not send your message.',
        icon: Icons.chat_bubble_outline_rounded,
      );
    } finally {
      if (!isClosed) sending.value = false;
    }
  }

  Future<void> kick(PartyMember m) async {
    try {
      await _service.kick(partyId, m.uid);
    } catch (e) {
      if (isClosed) return;
      AppNotice.show(
        title: 'Watch party',
        message: e is WatchPartyException
            ? e.message
            : 'Could not remove that viewer.',
        icon: Icons.person_remove_rounded,
      );
    }
  }

  Future<void> ban(PartyMember m) async {
    try {
      await _service.ban(partyId, m.uid);
    } catch (e) {
      if (isClosed) return;
      AppNotice.show(
        title: 'Watch party',
        message:
            e is WatchPartyException ? e.message : 'Could not ban that viewer.',
        icon: Icons.block_rounded,
      );
    }
  }

  /// The viewer's comment ban, which also covers party chat and reports.
  CommentBan? get activeCommentBan => Get.isRegistered<CommentService>()
      ? Get.find<CommentService>().activeBan
      : null;

  /// Opens the ban sheet and returns true when the viewer is banned.
  bool showBanIfBanned() {
    final ban = activeCommentBan;
    if (ban == null) return false;
    CommentBanSheet.show(ban: ban);
    return true;
  }

  /// A refusal carrying a ban: record it and show the sheet. True if it did.
  bool _handleBan(Object e) {
    final ban = e is WatchPartyException ? e.ban : null;
    if (ban == null) return false;
    if (Get.isRegistered<CommentService>()) {
      Get.find<CommentService>().ban.value = ban;
    }
    CommentBanSheet.show(ban: ban);
    return true;
  }

  /// True when the report was sent.
  Future<bool> reportMessage(PartyMessage m) async {
    if (showBanIfBanned()) return false;
    try {
      await _service.report(partyId, messageId: m.id);
      return true;
    } catch (e) {
      if (isClosed) return false;
      if (_handleBan(e)) return false;
      AppNotice.show(
        title: 'Watch party',
        message: e is WatchPartyException
            ? e.message
            : 'Could not report that message.',
        icon: Icons.flag_outlined,
      );
      return false;
    }
  }

  /// Reports a member directly, rather than one of their messages -- used by
  /// [PartyMemberSheet] when it was opened from the presence strip instead
  /// of a chat row, so there is no specific message id to attach the report
  /// to.
  Future<bool> reportMember(PartyMember m) async {
    if (showBanIfBanned()) return false;
    try {
      await _service.report(partyId, uid: m.uid);
      return true;
    } catch (e) {
      if (isClosed) return false;
      if (_handleBan(e)) return false;
      AppNotice.show(
        title: 'Watch party',
        message: e is WatchPartyException
            ? e.message
            : 'Could not report that member.',
        icon: Icons.flag_outlined,
      );
      return false;
    }
  }

  /// Leaves the party server-side. Swallows failures: this is called both as
  /// a fire-and-forget from [onClose] (nobody left to show a notice to) and,
  /// potentially, right before the view navigates away either way.
  Future<void> leave() async {
    try {
      await _service.leaveParty(partyId);
    } catch (_) {
      // Best-effort — the server will drop a stale member on its own
      // presence timeout even if this call never lands.
    }
  }

  @override
  void onClose() {
    if (leaveOnClose) unawaited(leave());
    unawaited(_notifications.unsubscribeFromTopic(_topic));
    _notifications.onPartyNudge = null;
    _pollTimer?.cancel();
    super.onClose();
  }

  String get _displayName {
    return ownViewerName(FirebaseAuth.instance.currentUser?.displayName);
  }

  String? get _photoUrl {
    final value = FirebaseAuth.instance.currentUser?.photoURL?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }
}
