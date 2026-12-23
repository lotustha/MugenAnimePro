import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/server_config.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/views/party_join_gate.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// Said, under the locked notice's headline, when a party is on a title
/// that is closed on this phone.
const String kPartyLockedMessage = 'Turn on 18+ mode to join this party.';

/// A party's title as the catalogue answered it: what the watch page needs
/// to open the room, and what says whether the title is 18+. Fetched once
/// on the way in and handed on, so joining asks the catalogue a single time.
class PartyTitle {
  const PartyTitle({
    required this.detailUrl,
    required this.anime,
    required this.seasons,
  });

  /// The party's `detailUrl` these details were fetched for.
  final String detailUrl;
  final Anime anime;
  final List<Season> seasons;
}

/// Test seams: the details fetch, the route and who is signed in.
@visibleForTesting
Future<PartyTitle?> Function(WatchParty party)? partyTitleFetchOverride;
@visibleForTesting
String? Function()? partyViewerUidOverride;
@visibleForTesting
void Function(String route, List<dynamic> arguments)?
    partyRoomNavigateOverride;

/// Fetches [party]'s title. Null when it did not come, or came in a shape
/// this cannot use (a server hiccup, an error payload): never throws.
///
/// [spinner] covers the fetch with a spinner over the app; a caller that
/// already shows its own progress (the join-by-code button) passes false.
Future<PartyTitle?> resolvePartyTitle(WatchParty party,
    {bool spinner = true}) {
  final work = _fetchPartyTitle(party);
  return spinner ? behindSpinner(work, holdBack: false) : work;
}

Future<PartyTitle?> _fetchPartyTitle(WatchParty party) async {
  try {
    final fetch = partyTitleFetchOverride;
    if (fetch != null) return await fetch(party);
    if (!Get.isRegistered<ApiServiceProvider>()) return null;
    final detail = await Get.find<ApiServiceProvider>()
        .getHiAnimeDetails(party.detailUrl);
    // Type-guarded, not just bounds-guarded: a differently-shaped answer is
    // "could not open", not a TypeError.
    if (detail is! List || detail.isEmpty || detail[0] is! Anime) return null;
    return PartyTitle(
      detailUrl: party.detailUrl,
      anime: detail[0] as Anime,
      seasons: detail.length > 1 && detail[1] is List
          ? (detail[1] as List).whereType<Season>().toList()
          : const <Season>[],
    );
  } catch (_) {
    return null;
  }
}

/// Opens a joined [party]: hosts on the watch page ([Routes.WATCH_ANIME]),
/// members on the party page ([Routes.PARTY_ROOM]) -- same argument list on
/// both, the room controller cannot tell them apart.
///
/// Shared by every entry point that lands on an already-joined party — the
/// home shelf's card tap, a successful join-by-code, and a just-created
/// party — so they cannot drift apart on the argument shape the watch page
/// (and its party room, wired in a later task) reads back.
///
/// The party only carries `detailUrl`/`episodePath`/`posterUrl`/`animeTitle`
/// (denormalized for the shelf card), not the full [Anime] + season list the
/// watch route's `args[1]` needs — so this fetches it first, exactly the way
/// [CommunityCommentsShelf._open] resolves a comment's episode reference into
/// a playable route. A spinner covers the fetch; failure surfaces an
/// [AppNotice] and leaves the caller on whatever screen it was on (nothing to
/// navigate to yet). A caller that fetched the details on its way here (the
/// join paths do, to refuse a locked title before the ad) passes them as
/// [title] and nothing is fetched again.
///
/// A title that is 18+ while 18+ mode is off does not open. The viewer has
/// joined by the time this runs, so a member is taken out of the room again;
/// a host is not (a host's leave ends the room for everybody).
///
/// **Argument shape carried by `Get.toNamed(<route>, ...)`:**
/// `[SmallAnimeDetail, Anime, String episodeTargetId, int partyId, WatchParty party]`
/// — the first three elements are exactly what every other entry point to
/// this route already sends (`WatchAnimeController.onInit` reads
/// `args[0]`/`args[1]`/`args[2]` today); elements 3 and 4 are new, appended
/// rather than replacing the existing shape, so nothing before this task
/// breaks. `args[2]` is the same `/episode/<slug>-<season>x<episode>` target
/// id `episodeRefFromTargetId` already parses (it is exactly what
/// `WatchParty.episodePath` stores). A later task reads `args[3]`/`args[4]`
/// (or falls back to `args.length > 3`) to mount the party room.
Future<void> openWatchParty(WatchParty party,
    {bool asHost = false, PartyTitle? title}) async {
  final smallAnime = SmallAnimeDetail(
    title: party.animeTitle,
    imageUrl: party.posterUrl,
    detailUrl: party.detailUrl,
    subCount: 0,
  );

  // Details handed in are used only if they are this party's title: the
  // host may have moved the room between the list and the join.
  // [resolvePartyTitle] never throws -- the "Enter party" button on the
  // create sheet calls this un-awaited, so a throw here would be an
  // unhandled async error instead of the notice below.
  final resolved = title != null && title.detailUrl == party.detailUrl
      ? title
      : await resolvePartyTitle(party);

  if (resolved == null || resolved.seasons.isEmpty) {
    _sayPartyCouldNotOpen();
    return;
  }
  final anime = resolved.anime;
  if (adultTitleLocked(isAdult: anime.isAdult, path: party.detailUrl)) {
    if (turnedAwayLeavesParty(isHost: asHost)) await _leaveQuietly(party);
    // A host is still in the room, so unlocking opens it after all. A
    // member has just been taken out and joins again from where they came.
    showAdultLockedNotice(
      message: kPartyLockedMessage,
      onUnlocked: asHost
          ? () => unawaited(
              openWatchParty(party, asHost: true, title: resolved))
          : null,
    );
    return;
  }
  anime.seasonList = resolved.seasons.map((s) => s as Season?).toList();

  final route = asHost ? Routes.WATCH_ANIME : Routes.PARTY_ROOM;
  final arguments = <dynamic>[
    smallAnime,
    anime,
    party.episodePath,
    party.id,
    party,
  ];
  final navigate = partyRoomNavigateOverride;
  if (navigate != null) return navigate(route, arguments);
  Get.toNamed(route, arguments: arguments);
}

void _sayPartyCouldNotOpen() => AppNotice.show(
      title: 'Watch party',
      message: 'Could not open this party right now.',
      icon: Icons.error_outline_rounded,
    );

/// Takes this viewer out of [party] again. Best-effort: an idle member row
/// is reaped by the server anyway. Never called for a host.
Future<void> _leaveQuietly(WatchParty party) async {
  try {
    await Get.find<WatchPartyService>().leaveParty(party.id);
  } catch (_) {}
}

/// Whether the watch-party feature is switched on for this install — the
/// same cached-config read the home shelf's controller uses, exposed for
/// entry points (the watch page's "Start a watch party" row) that live
/// outside any party controller.
bool watchPartyFeatureEnabled() {
  final raw = GetStorage().read('serverConfig');
  if (raw == null) return false;
  return ServerConfig.fromJson(Map<String, dynamic>.from(raw))
      .watchPartyEnabled;
}

/// Whether the signed-in user hosts [party] — [partyHostedBy] against the
/// current Firebase uid, the same check `WatchPartyController.isHost` makes.
///
/// The server's `list` includes the caller's own live party (and keeps it
/// live while anyone in it is still seen), so a host whose app was killed
/// mid-party sees their own room in the strip / View-all and can re-enter
/// through the same taps a member uses. Hosting never needs a pass (spec
/// 2.3) and the host belongs on the full watch page (spec 6.1), so every
/// join path checks this before gating or routing.
bool isPartyHost(WatchParty party) {
  final uid = partyViewerUidOverride;
  return partyHostedBy(
      party, uid != null ? uid() : FirebaseAuth.instance.currentUser?.uid);
}

/// How [admitToParty] ended.
enum PartyAdmission {
  /// The viewer may enter.
  admitted,

  /// The party is on an 18+ title and 18+ mode is off.
  locked,

  /// The party's title could not be fetched, so there is nothing to open.
  unavailable,

  /// The viewer turned the join ad down.
  declined,
}

/// What entering a party needs from the outside world, so the order of the
/// steps can be tested without a network, an ad or a route.
abstract class PartyJoinPort {
  bool isHost(WatchParty party);

  /// The party title's details, or null when they could not be fetched.
  Future<PartyTitle?> resolve(WatchParty party);

  /// Whether the title at [detailUrl] is closed to this viewer, going by
  /// [title] when its details are in hand, else by what is already known.
  bool locked(String detailUrl, PartyTitle? title);

  /// The join ad ([passPartyJoinGate]).
  Future<bool> passGate(WatchParty party);

  Future<WatchParty> join(WatchParty party);

  /// Takes a member out again. Never throws.
  Future<void> leave(WatchParty party);

  Future<void> open(WatchParty joined,
      {required bool asHost, PartyTitle? title});

  /// Says the party's title is closed, with Unlock on the notice;
  /// [onUnlocked] runs once 18+ mode is on, to carry the refused tap out.
  void sayLocked({VoidCallback? onUnlocked});
  void sayCouldNotOpen();
  void sayJoinFailed(Object error);
}

class _LivePartyJoin implements PartyJoinPort {
  const _LivePartyJoin({this.spinner = true});

  /// Whether the title fetch is covered by a spinner over the app.
  final bool spinner;

  @override
  bool isHost(WatchParty party) => isPartyHost(party);

  @override
  Future<PartyTitle?> resolve(WatchParty party) =>
      resolvePartyTitle(party, spinner: spinner);

  @override
  bool locked(String detailUrl, PartyTitle? title) => adultTitleLocked(
      isAdult: title?.anime.isAdult ?? false, path: detailUrl);

  @override
  Future<bool> passGate(WatchParty party) => passPartyJoinGate(party);

  @override
  Future<WatchParty> join(WatchParty party) =>
      Get.find<WatchPartyService>().joinParty(party.id);

  @override
  Future<void> leave(WatchParty party) => _leaveQuietly(party);

  @override
  Future<void> open(WatchParty joined,
          {required bool asHost, PartyTitle? title}) =>
      openWatchParty(joined, asHost: asHost, title: title);

  @override
  void sayLocked({VoidCallback? onUnlocked}) => showAdultLockedNotice(
      message: kPartyLockedMessage, onUnlocked: onUnlocked);

  @override
  void sayCouldNotOpen() => _sayPartyCouldNotOpen();

  @override
  void sayJoinFailed(Object error) => AppNotice.show(
        title: 'Watch party',
        message: error is WatchPartyException
            ? friendlyPartyErrorMessage(error.message)
            : 'Could not join that party.',
        icon: Icons.groups_rounded,
      );
}

/// Decides whether this viewer may enter [party], before the join ad is
/// ever offered:
///
///  1. a title already known to be 18+, with 18+ mode off: refused, nothing
///     fetched;
///  2. the title's details are fetched (they are needed to open the room
///     anyway, and are handed back so nothing is fetched twice). No answer:
///     there is nothing to open, said as that;
///  3. the details say 18+ with the mode off: refused;
///  4. only then the join ad, for members. The party's own host skips it.
///
/// [joined] is true when the server already counts this viewer in (a join
/// by code resolves the code by joining). Every way out but `admitted` then
/// takes a member out again; never a host, whose leave ends the room for
/// everybody in it.
///
/// [onUnlocked] is what the refusal notice's Unlock runs once 18+ mode is
/// on: the caller's way of doing the refused tap again.
Future<(PartyAdmission, PartyTitle?)> admitToParty(
  WatchParty party,
  PartyJoinPort port, {
  required bool joined,
  VoidCallback? onUnlocked,
}) async {
  final host = port.isHost(party);
  Future<void> undo() async {
    if (joined && turnedAwayLeavesParty(isHost: host)) await port.leave(party);
  }

  if (port.locked(party.detailUrl, null)) {
    await undo();
    port.sayLocked(onUnlocked: onUnlocked);
    return (PartyAdmission.locked, null);
  }
  final title = await port.resolve(party);
  if (title == null) {
    await undo();
    port.sayCouldNotOpen();
    return (PartyAdmission.unavailable, null);
  }
  if (port.locked(party.detailUrl, title)) {
    await undo();
    port.sayLocked(onUnlocked: onUnlocked);
    return (PartyAdmission.locked, null);
  }
  if (!host && !await port.passGate(party)) {
    await undo();
    return (PartyAdmission.declined, null);
  }
  return (PartyAdmission.admitted, title);
}

/// [admitToParty] for a party just joined by its invite code, with the real
/// network, ad and notices. The caller shows its own progress. A refused
/// member is out of the room again by the time the notice shows, so
/// [onUnlocked] is the caller submitting the code once more.
Future<(PartyAdmission, PartyTitle?)> admitJoinedByCode(WatchParty party,
        {VoidCallback? onUnlocked}) =>
    admitToParty(party, const _LivePartyJoin(spinner: false),
        joined: true, onUnlocked: onUnlocked);

/// Joins a public [party] and opens its room — the one tap path shared by
/// the home strip's circles and the View-all page's rows, so a join failure
/// reads the same everywhere. A party on a locked 18+ title is refused
/// first, then the join-ad gate runs for members: a declined or dismissed
/// gate is a silent no-op (the gate already showed its own notice where one
/// is due). The party's own host skips the gate and lands back on the watch
/// page. Never throws: errors surface as an [AppNotice] and the caller
/// stays where it was. Unlocking from the refusal notice runs the tap
/// again, as it does everywhere else a title is refused.
Future<void> joinAndOpenParty(WatchParty party, {PartyJoinPort? port}) async {
  final p = port ?? const _LivePartyJoin();
  final (admission, title) = await admitToParty(
    party,
    p,
    joined: false,
    onUnlocked: () => unawaited(joinAndOpenParty(party, port: port)),
  );
  if (admission != PartyAdmission.admitted) return;
  try {
    final joined = await p.join(party);
    await p.open(joined, asHost: p.isHost(party), title: title);
  } catch (e) {
    p.sayJoinFailed(e);
  }
}
