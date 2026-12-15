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
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

// Progress only: the spinner while a party's episode loads.
const _accent = KiroTokens.primary;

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
/// a playable route. A dialog covers the fetch; failure surfaces an
/// [AppNotice] and leaves the caller on whatever screen it was on (nothing to
/// navigate to yet).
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
Future<void> openWatchParty(WatchParty party, {bool asHost = false}) async {
  if (!Get.isRegistered<ApiServiceProvider>()) return;

  final smallAnime = SmallAnimeDetail(
    title: party.animeTitle,
    imageUrl: party.posterUrl,
    detailUrl: party.detailUrl,
    subCount: 0,
  );

  Get.dialog(
    const Center(child: CircularProgressIndicator(color: _accent)),
    barrierDismissible: false,
  );

  List<dynamic>? detail;
  try {
    detail = await Get.find<ApiServiceProvider>()
        .getHiAnimeDetails(party.detailUrl) as List<dynamic>;
  } catch (_) {
    detail = null;
  }
  if (Get.isDialogOpen ?? false) Get.back();

  // Type-guarded, not just bounds-guarded: `getHiAnimeDetails` returning a
  // shape this call doesn't expect (server hiccup, a differently-shaped
  // error payload) must fall through to the "could not open" notice below,
  // not throw a TypeError -- the "Enter party" button on the create sheet
  // calls this un-awaited, so an escaping throw here would surface as an
  // unhandled async error instead of the AppNotice.
  final anime = detail != null && detail.isNotEmpty && detail[0] is Anime
      ? detail[0] as Anime
      : null;
  final seasons = detail != null && detail.length > 1 && detail[1] is List
      ? (detail[1] as List).whereType<Season>().toList()
      : const <Season>[];

  if (anime == null || seasons.isEmpty) {
    AppNotice.show(
      title: 'Watch party',
      message: 'Could not open this party right now.',
      icon: Icons.error_outline_rounded,
    );
    return;
  }
  anime.seasonList = seasons.map((s) => s as Season?).toList();

  Get.toNamed(
    asHost ? Routes.WATCH_ANIME : Routes.PARTY_ROOM,
    arguments: [
      smallAnime,
      anime,
      party.episodePath,
      party.id,
      party,
    ],
  );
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
bool isPartyHost(WatchParty party) =>
    partyHostedBy(party, FirebaseAuth.instance.currentUser?.uid);

/// Joins a public [party] and opens its room — the one tap path shared by
/// the home strip's circles and the View-all page's rows, so a join failure
/// reads the same everywhere. The join-ad gate runs first for members: a
/// declined or dismissed gate is a silent no-op (the gate already showed its
/// own notice where one is due). The party's own host skips the gate and
/// lands back on the watch page. Never throws: errors surface as an
/// [AppNotice] and the caller stays where it was.
Future<void> joinAndOpenParty(WatchParty party) async {
  final host = isPartyHost(party);
  if (!host && !await passPartyJoinGate(party)) return;
  try {
    final joined = await Get.find<WatchPartyService>().joinParty(party.id);
    await openWatchParty(joined, asHost: host);
  } catch (e) {
    AppNotice.show(
      title: 'Watch party',
      message: e is WatchPartyException
          ? friendlyPartyErrorMessage(e.message)
          : 'Could not join that party.',
      icon: Icons.groups_rounded,
    );
  }
}
