import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/global_settings_provider.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/data/offline/anikoto_download.dart';
import 'package:suraj_anime/app/data/offline/download_embed.dart';
import 'package:suraj_anime/app/data/cast/cast_service.dart';
import 'package:suraj_anime/app/data/offline/download_gate.dart';
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/offline/fireplayer_client.dart';
import 'package:suraj_anime/app/data/offline/hls_playlists.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/up_next_offer.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/audio_track_picker.dart'
    show preferredAudioLanguage;
import 'package:suraj_anime/app/modules/watch-anime/playback/native_playback_controller.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_host_ui.dart'
    show formatEpisodeLine;
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_resolver.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/playback_surface.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/download_picker_sheet.dart';
import 'package:suraj_anime/app/modules/watch-anime/views/report_problem_sheet.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/model/video_source.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/watch_party_room_state.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/bindings/watch_party_binding.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/party_follow_target.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_controller.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/close_own_route.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';
import 'package:suraj_anime/app/utils/embed_rules.dart';
import 'package:suraj_anime/app/utils/episode_start.dart';
import 'package:suraj_anime/app/utils/orientation_policy.dart';
import 'package:suraj_anime/app/utils/party_passes.dart';
import 'package:suraj_anime/app/utils/player_failure.dart';
import 'package:suraj_anime/app/utils/player_failure_icon.dart';
import 'package:suraj_anime/app/utils/playback_report.dart';
import 'package:suraj_anime/app/utils/watch_party_rules.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';
import 'package:suraj_anime/app/utils/secure_screen.dart';
import 'package:suraj_anime/app/utils/server_choice.dart';
import 'package:suraj_anime/app/utils/wakelock_policy.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/app/utils/scroll_safety.dart';
import 'package:suraj_anime/app/utils/webview_calls.dart';

/// Where playback goes when the current episode ends: either the next episode
/// of the season already loaded, or the next season — whose episode list still
/// has to be fetched before anything can play.
class UpNext {
  final Episode? episode;
  final Season? season;

  const UpNext.inThisSeason(Episode this.episode) : season = null;
  const UpNext.nextSeason(Season this.season) : episode = null;
}

/// Resolves what follows [current], including across a season boundary.
///
/// [navList] must be the same filler-filtered list the prev/next buttons use,
/// so auto-advance skips exactly what they skip. Returns null when there is
/// nothing left to play.
///
/// Free of controller state so the rollover rules are testable: "last episode
/// of a season" and "last episode of the last season" are painful to reach by
/// hand on a device.
UpNext? resolveUpNext({
  required List<Episode> navList,
  required Episode? current,
  required List<Season> seasons,
  required Season? currentSeason,
}) {
  if (current == null) return null;
  final idx = navList.indexWhere((e) => e.id == current.id);
  if (idx < 0) return null;
  if (idx < navList.length - 1) return UpNext.inThisSeason(navList[idx + 1]);

  // The season's last episode — roll into the next one, if the list has one.
  if (currentSeason == null) return null;
  // Matched on link as well as number: a franchise can list two rows sharing a
  // season number, and the link is what identifies the row we loaded from.
  final si = seasons.indexWhere(
      (s) => s.season == currentSeason.season && s.link == currentSeason.link);
  if (si < 0 || si >= seasons.length - 1) return null;
  return UpNext.nextSeason(seasons[si + 1]);
}

/// Whether [next] may start by itself `wait` from now: [upNextAutoAdvances]
/// asked about a real [UpNext].
///
/// A next SEASON is the jump whose episodes still have to be fetched, and so
/// the one held to the longer margin. Free of controller state, like
/// [resolveUpNext], so what the page feeds the ad policy can be tested.
bool upNextMayAutoPlay(
  UpNext next, {
  required bool adsEnabled,
  required Duration adFreeLeft,
  required Duration wait,
  required bool inParty,
  required bool isPartyHost,
  required bool isVip,
}) =>
    upNextAutoAdvances(
      adsEnabled: adsEnabled,
      adFreeLeft: adFreeLeft,
      wait: wait,
      seasonJump: next.episode == null,
      inParty: inParty,
      isPartyHost: isPartyHost,
      isVip: isVip,
    );

/// Something a caller asks the watch page to do once its deep-linked episode
/// is on screen, passed as `args[3]` after `[SmallAnimeDetail, Anime,
/// episodePath]`. A watch party's `args[3]` is its int id, so the two never
/// collide.
enum WatchOpenIntent {
  /// Start the episode's download (the detail page's download icon): the
  /// same tap as the download tile under the player, gates and all.
  download,
}

/// The intent in [args], or null. Only honoured with an episode path to
/// act on.
WatchOpenIntent? watchOpenIntentOf(Object? args) {
  if (args is! List || args.length < 4) return null;
  if (args[2] is! String || (args[2] as String).isEmpty) return null;
  final intent = args[3];
  return intent is WatchOpenIntent ? intent : null;
}

/// What to do about fullscreen before the player webview is replaced.
///
/// The webview is keyed on the episode's link, so switching episodes builds a
/// NEW InAppWebView and disposes the old one. If the old one was in the page's
/// HTML5 fullscreen, its fullscreen video layer (a custom view Android attaches
/// above the whole activity) is orphaned: the finished episode's last frame
/// stays on screen, the new webview plays audibly underneath it, and leaving
/// that layer by hand exposes a dead white surface. Reproduced 2026-09-08 on
/// an S25 Ultra -- "auto-next works in portrait but not landscape", because
/// portrait never enters HTML5 fullscreen.
///
/// So: leave the page's fullscreen first, every time. And hand the layout to
/// the app's own fullscreen so the viewer mid-binge stays sideways and
/// immersive instead of being snapped upright between episodes.
({bool leaveHtml5, bool enterApp}) fullscreenHandoffForSwitch({
  required bool html5Fullscreen,
  required bool appFullscreen,
}) {
  if (!html5Fullscreen) return (leaveHtml5: false, enterApp: false);
  return (leaveHtml5: true, enterApp: !appFullscreen);
}

/// Identifies a watched episode.
///
/// The episode's path, never its order or its id. The backend fills
/// `Episode.id` with the order number, so "12" names the twelfth episode of
/// every season of every title in the catalogue — which is exactly how watched
/// state used to be keyed. Finishing season 1 therefore ticked off season 2's
/// first twelve episodes, resumed the viewer at season 2 episode 12, and handed
/// out ad-gated episodes nobody had unlocked.
///
/// Ratings and comments were moved off the order number for this same
/// collision; this is the last reader that had not caught up.
///
/// The path WITHOUT the site it came from ([SiteRelativePath]). The Hindi
/// catalogue sends `episodeLink` as the link it scraped, site included, and
/// the key used to be that whole string. The source has moved more than once
/// (animesky.top, animesky.app, animesalt.cx), and on the day it moved nothing
/// stored on the phone matched any more: the ticks and the dimming went, the
/// grid closed its padlocks again, the season forgot where it had been left,
/// and the next play stored a second row for an episode already in the list.
///
/// Only for COMPARING. Rows are still written with the link exactly as it
/// arrived; both sides are reduced to the key here, at read time, so a row
/// saved under any old site (or by the offline player, from a download made
/// back then) matches as it is, with nothing to migrate.
///
/// A Sub/Dub `episodeLink` is an id, not a link, and comes through untouched.
/// A link that is nothing but a site has no key rather than an empty one: an
/// empty key would be shared by every such row.
String? watchedKeyOf(Episode episode) {
  final key = episode.episodeLink?.trim().toSiteRelativePath();
  return (key == null || key.isEmpty || key == '/') ? null : key;
}

/// The keys of everything stored as watched for one title.
///
/// Entries written before the path was stored have no key and simply do not
/// match. Reading them as unwatched loses a tick; reading them by order number
/// would go on marking whole seasons watched, which is the bug.
Set<String> watchedKeysOf(Iterable<Episode> stored) =>
    stored.map(watchedKeyOf).whereType<String>().toSet();

bool isEpisodeWatched(Episode episode, Set<String> watchedKeys) {
  final key = watchedKeyOf(episode);
  return key != null && watchedKeys.contains(key);
}

/// Where a season resumes: the highest-numbered episode OF THAT SEASON which
/// has actually been watched, or null when none has.
///
/// Null is a real answer and the caller must honour it — a season nobody has
/// started opens at its first episode, not at its last.
Episode? resumeTargetIn(List<Episode> list, Set<String> watchedKeys) {
  Episode? best;
  for (final ep in list) {
    if (!isEpisodeWatched(ep, watchedKeys)) continue;
    if (best == null || (ep.order ?? 0) > (best.order ?? 0)) best = ep;
  }
  return best;
}

/// Whether two stored records describe the same episode.
///
/// By [watchedKeyOf], so the same episode under two sites is one record: the
/// stored list replaces the old row instead of growing a second one.
///
/// Falls back to the id only when NEITHER side has a path, so a legacy row can
/// still be replaced without letting season 2 episode 5 delete season 1
/// episode 5 — which is how stored history was being corrupted.
bool sameStoredEpisode(Episode a, Episode b) {
  final ka = watchedKeyOf(a);
  final kb = watchedKeyOf(b);
  if (ka != null || kb != null) return ka != null && ka == kb;
  return a.id == b.id;
}

/// Height of one episode row.
///
/// Lives here rather than in the view because both need it: the list is a
/// fixed-extent sliver and scrolling to an episode is arithmetic on this
/// number, so the two must not drift.
const double kEpisodeRowHeight = 68.0;

/// How long the back and fullscreen buttons stay up before fading.
///
/// Long enough to find and press without hurrying, short enough that they are
/// gone before they start reading as part of the picture.
const Duration _kChromeLinger = Duration(seconds: 3);

/// The first server in [ordered] that is worth trying.
///
/// [ordered] is the full candidate list in the order to try them (raw, then
/// sub, then dub — see `_nextUntriedServer`). [deadServerIds] holds the
/// `serverId`s already proven unreachable for this episode.
///
/// Pure so the retire-and-advance rules are testable without a webview, a
/// backend or GetX: the case that matters is the one that is miserable to reach
/// by hand — every server in the list failing in turn — and it has to terminate
/// rather than cycle.
Server? nextPlayableServer(List<Server> ordered, Set<String> deadServerIds) {
  for (final server in ordered) {
    if (server.serverId.isEmpty) continue;
    if (deadServerIds.contains(server.serverId)) continue;
    return server;
  }
  return null;
}

/// [info] without the servers already proven dead, or with no embed at all.
/// The multi-audio server stands in for the viewer's language
/// ([serverForLanguage]); when it fails, the server named in that language
/// is next, not whichever is first in the list (Hindi).
EpisodeInfo serversLeft(EpisodeInfo info, Set<String> deadServerIds) {
  List<Server> left(List<Server> all) => [
        for (final s in all)
          if (s.serverId.isNotEmpty && !deadServerIds.contains(s.serverId)) s,
      ];
  return EpisodeInfo(
    status: info.status,
    subServers: left(info.subServers),
    dubServers: left(info.dubServers),
    rawServers: left(info.rawServers),
  );
}

class WatchAnimeController extends GetxController
    with PlaybackSurfaceDriver, NativePlaybackDriver, WidgetsBindingObserver
    implements PartyFollowTarget, CastHost {
  // Not final: a member following a VIP host who moves the party to another
  // TITLE gets both reassigned in place by _reloadTitleForFollow, the same
  // way openWatchParty resolves them before navigating here.
  late Anime mainAnime;
  late SmallAnimeDetail shortAnimeDetail;

  final ApiServiceProvider _api = Get.find<ApiServiceProvider>();
  final LocalStorageService _storage = Get.find<LocalStorageService>();
  final AdsService _ads = Get.find<AdsService>();
  final GlobalSettingsProvider _global = Get.find<GlobalSettingsProvider>();

  // Always true in noon_hindi (Hindi backend with seasons).
  bool get isHindi => true;

  /// Referer/Origin the player should present. Preference order:
  /// 1. The API's per-episode `referer` (origin of the site this episode was
  ///    scraped from — required: zephyrix embeds 403 on any other referer).
  /// 2. Derived from the episodeLink's own host (covers cached pre-`referer`
  ///    API responses — same rule, computed client-side).
  /// 3. The global server-config referer as the last resort.
  String get hindiReferer =>
      currentPlayEpisodeInfo.value.referer ??
      _refererFromEpisodeLink() ??
      _source.referer;

  Catalogue get _catalogue => Get.find<Catalogue>();

  /// The catalogue this title came from. Everything that fetches for the
  /// page -- details, episodes, servers -- goes through it, so a Hindi title
  /// and an anikoto title are the same page over different APIs.
  CatalogueSource get _source => _catalogue.sourceFor(shortAnimeDetail);

  /// `No Hindi audio for this episode right now`, for an episode of a Hindi
  /// title none of whose servers is Hindi; null otherwise, and always null on
  /// the Sub/Dub catalogue ([noHindiAudioLineFor]). The line under the page's
  /// server chips and in the native player's server sheet.
  String? get noHindiAudioNote => noHindiAudioLineFor(
        currentPlayEpisodeInfo.value,
        hindiCatalogue: _source.id == CatalogueId.hindi,
      );

  /// Both catalogues download: Hindi from fireplayer servers, Sub/Dub from
  /// the API's direct stream ([currentServerDownloadable] says per server).
  bool get downloadsSupported => _source.supportsDownloads;

  String? _refererFromEpisodeLink() {
    final link = currentPlayingEpisode.value?.episodeLink;
    if (link == null || link.isEmpty) return null;
    final uri = Uri.tryParse(link);
    if (uri == null || uri.host.isEmpty) return null;
    return '${uri.scheme.isEmpty ? 'https' : uri.scheme}://${uri.host}/';
  }

  // ── State ──────────────────────────────────────────────────────────────────
  final loadingVideo = true.obs;

  /// The *embed's* own HTML5 fullscreen, reported by the webview.
  ///
  /// When this is true the webview attaches its video above the Flutter
  /// surface, so anything drawn here is invisible -- which is why the chrome
  /// and the up-next card are suppressed on it.
  final isFullscreen = false.obs;

  /// Fullscreen the app is driving itself, by growing the player to fill the
  /// window.
  ///
  /// Deliberately NOT the same flag as [isFullscreen]. The abyss-family embeds
  /// run inside a cross-origin wrapper iframe and never report their own
  /// fullscreen, so for them there is nothing to react to -- the button has to
  /// do it in Flutter instead. And because this fullscreen is Flutter's own,
  /// the chrome stays drawn on top of it: hiding it would take the only way
  /// back out with it.
  final isAppFullscreen = false.obs;

  /// Whether the back and fullscreen buttons are currently drawn.
  ///
  /// They sit ON the video, so leaving them up permanently means two chips of
  /// furniture parked over the picture for the whole episode. Every video
  /// player fades its controls for the same reason; these now do too.
  final chromeVisible = true.obs;

  /// List vs. compact number grid in the episode pane.
  ///
  /// A list is unreadable at 1000+ episodes; a grid of numbers is how you find
  /// episode 137 without scrolling for a minute.
  ///
  /// Remembered across sessions: which of the two you want is a property of how
  /// you read an episode list, not of this visit, and re-picking it on every
  /// launch would be the app forgetting something it was told.
  final isGridMode = false.obs;

  static const _kGridModeKey = 'watchEpisodeGridMode';
  static const _kAutoSkipKey = 'watchAutoSkip';

  /// Whole seconds into the current episode, as last reported by the player.
  ///
  /// Whole seconds rather than the raw double the player sends: `timeupdate`
  /// fires about four times a second, and publishing every one of those would
  /// wake a listener four times a second on a phone that is already decoding
  /// video. Whoever reads this still should not rebuild on it directly — see
  /// EpisodeCommentTicker, which listens and redraws only when the comment it
  /// is showing actually changes.
  ///
  /// Stays 0 for a wrapped embed, which keeps its `<video>` inside a
  /// cross-origin iframe and reports nothing. Deliberately not persisted: a
  /// position carried across an episode change would anchor the comment card to
  /// the wrong scene.
  ///
  /// Named with the Rx suffix because [PartyFollowTarget] claims the plain
  /// name for its `int?` getter, and an RxInt field cannot implement it.
  final playheadSecondsRx = 0.obs;

  /// Whether the embed's `<video>` is paused, from the `onPlaybackState`
  /// bridge. Stays false for wrapped embeds (the probe never reaches their
  /// video), which is fine: [canSeek] is false there too, so the follow
  /// policy never reads this stale value.
  final isPaused = false.obs;

  /// While set (2s after an engine-issued [pause]), a pause event from the
  /// bridge is the follow engine's own doing, not the member reaching for
  /// the pause button -- so it must not earn the user-pause grace that would
  /// keep the player paused against the host.
  DateTime? _enginePauseUntil;

  /// The `pause` the bridge just reported: the player's state either way,
  /// but only a MEMBER's own deliberate pause is reported to the room
  /// controller, where it buys [kUserPauseGrace] against the host's
  /// "playing" state.
  void onPlaybackStateChanged(bool paused) {
    isPaused.value = paused;
    // A paused player stops reporting (the web one) or reports the same
    // position (the native one): this is the last chance to save it.
    if (paused) _global.saveProgressBar();
    if (!paused) {
      // Playing again with the up-next card counting: a replay from the web
      // player's fullscreen, where the card does not cover the controls. The
      // next episode must not replace what they chose to watch again.
      _upNext.playbackResumed();
      return;
    }
    final p = party.value;
    if (p == null || p.isHost) return;
    final engineWindow = _enginePauseUntil;
    if (engineWindow != null && DateTime.now().isBefore(engineWindow)) return;
    p.noteUserPaused();
  }

  /// Marks where the episode rows begin inside the page's scroll view.
  ///
  /// The block above them — server chips, engagement card, nav, season chips,
  /// episode header — has no fixed height (the chips alone are zero to three
  /// rows), so scrolling to an episode has to measure that block rather than
  /// assume it.
  final episodeListAnchor = GlobalKey();

  /// Handle on the player box, so its bottom edge can be measured.
  ///
  /// Measured rather than recomputed from the top bar plus a 16:9 ratio,
  /// because the comments sheet is mounted in the root overlay — outside this
  /// page's SafeArea, which has already zeroed `padding.top` for everything
  /// inside it. Arithmetic here would be off by a status bar and land the sheet
  /// short of the video it is meant to stop against.
  final playerKey = GlobalKey();

  /// Episode path to open on arrival, consumed once.
  ///
  /// Cleared as soon as it is used so that changing season afterwards, or the
  /// auto-advance at the end of an episode, behaves normally instead of
  /// snapping back to where the deep link pointed.
  String? _deepLinkEpisode;

  /// The deep-linked episode's download starts once it is playing (see
  /// [WatchOpenIntent.download]); consumed with the deep link.
  bool _downloadOnOpen = false;
  EpisodeRef? get _deepLinkRef => _deepLinkEpisode == null
      ? null
      : episodeRefFromTargetId(_deepLinkEpisode!);
  final isLoadingEpisodes = true.obs;

  final currentPlayingEpisode = Rxn<Episode>();
  final nextPlayingEpisode = Rxn<Episode>();
  final previousPlayingEpisode = Rxn<Episode>();
  final currentPlayingEpisodeVideoSource = Rxn<VideoSource>();
  final currentPlayEpisodeInfo = EpisodeInfo(status: false).obs;
  final currentSelectedServer =
      Server(id: '', serverId: '', label: '', type: '').obs;

  final episodeList = <Episode>[].obs;
  final filteredEpisodes = <Episode>[].obs;
  final showFiller = true.obs;

  /// Auto-press the player's Skip Intro / Skip Outro. Off until the viewer
  /// turns it on, then remembered. See lib/app/utils/auto_skip.dart.
  final autoSkip = false.obs;
  final nextReleaseEpisodeDate = Rxn<Episode>();

  // ── Season ─────────────────────────────────────────────────────────────────
  final List<Season> seasonList = [];
  final selectedSeason = Rxn<Season>();
  final seasonLoading = true.obs;

  final streamLinks = <String>[].obs;
  final streamSubtitle = <String>[].obs;

  final scrollController = ScrollController();

  /// The episode pane's own scroller, used sideways where the pane is a
  /// separate column rather than part of the page.
  ///
  /// Separate from [scrollController] so revealing the playing episode can
  /// never move the page -- see [scrollToCurrentEpisode].
  final episodePaneScrollController = ScrollController();

  /// Which episode row was first in the list layout that just left the tree,
  /// for the one that takes its place.
  ///
  /// Turning a tablet swaps the upright page's list for the rail's, and they
  /// are two scroll views on the two controllers above, so each used to open
  /// at the top. The note has to live here: this controller is the one thing
  /// on the page that outlives both layouts. See [EpisodeListHandoff], and
  /// `EpisodeListHandoffState` for who writes and reads it.
  late final listHandoff = EpisodeListHandoff(
    rowHeight: kEpisodeRowHeight,
    // Rows only. The grid has several episodes to a row, and while a season
    // loads the list is a spinner over whatever the last one left behind.
    rowCount: () => isGridMode.value || isLoadingEpisodes.value
        ? 0
        : filteredEpisodes.length,
    // Matched the way scrollToCurrentEpisodeInPane matches it.
    playingRow: () {
      final ep = currentPlayingEpisode.value;
      return ep == null
          ? -1
          : filteredEpisodes.indexWhere((e) => e.id == ep.id);
    },
  );
  final searchController = TextEditingController();
  InAppWebViewController? webViewController;

  // ── Player renderer recovery ───────────────────────────────────────────────
  //
  // Android runs a WebView's renderer in a *separate* process and kills it
  // first under memory pressure — routine on 4 GB budget devices while a video
  // is decoding. WebViewClient.onRenderProcessGone then asks the app whether it
  // handled the death, and **a `false` there makes the framework terminate the
  // whole app process**: the user is dumped straight to the launcher mid
  // episode, with no crash dialog and nothing in Play vitals.
  //
  // flutter_inappwebview only answers `true` when an `onRenderProcessGone`
  // handler is registered (it infers `useOnRenderProcessGone`); with no handler
  // it falls through to `super`, which returns `false`. So registering
  // [notePlayerRenderProcessGone] is what keeps the app alive — the reload
  // below is just what turns survival into a usable player again.

  /// Bumped to force a brand-new [InAppWebView]. A renderer-dead webview can
  /// never recover in place; the widget has to be discarded and rebuilt.
  final playerGeneration = 0.obs;

  /// True once auto-recovery is exhausted and the user must retry by hand.
  final playerCrashed = false.obs;

  /// Why [playerCrashed] is set: what the panel says and what its button does.
  ///
  /// The panel used to say "the player ran out of memory" and offer to reload
  /// for every reason it could appear -- including an episode with no servers
  /// at all, where the only thing there was to reload was the PREVIOUS
  /// episode's embed.
  final playerFailure = Rxn<PlayerFailure>();

  void _failPlayer(PlayerFailure failure) {
    loadingVideo.value = false;
    playerFailure.value = failure;
    playerCrashed.value = true;
  }

  void _clearPlayerFailure() {
    playerFailure.value = null;
    playerCrashed.value = false;
  }

  int _autoReloads = 0;

  /// Cap on silent reloads per episode. Without it, a source that reliably
  /// OOMs the renderer would spin in a reload loop instead of telling the user.
  static const _maxAutoReloads = 2;

  /// Called when Android has killed this webview's renderer process.
  void notePlayerRenderProcessGone() {
    webViewController = null;
    if (_autoReloads < _maxAutoReloads) {
      _autoReloads++;
      reloadPlayer();
    } else {
      _failPlayer(PlayerFailure.rendererCrashed);
    }
  }

  /// Embed URLs that could not be loaded at all for the current episode.
  ///
  /// Keyed by the server's own `serverId` rather than the decorated player URL,
  /// so it survives the `?autoPlay=1&oa=1&asi=0` the view appends.
  final Set<String> _deadServerIds = <String>{};

  /// The player webview could not reach [url] at all.
  ///
  /// On 2026-08-22 the source site's first embed host stopped resolving, and
  /// because it was published as "Server 1" it was what every viewer without a
  /// saved server choice got. The webview rendered Chrome's own
  /// ERR_NAME_NOT_RESOLVED page inside the player frame; the app had no error
  /// callback registered, so it believed the episode was playing and offered
  /// nothing. Users saw a broken page with no way forward but to find the
  /// server menu themselves.
  ///
  /// Only host-level failures come through here — see
  /// [WatchAnimeView] for which error types qualify. A viewer whose own
  /// connection dropped must not burn through every server in the list.
  void notePlayerLoadFailed(String url) {
    // No webview is mounted while the spinner is up, so this is the last word
    // of one that has just been torn down -- on an episode switch, the
    // previous episode's. Acting on it would retire one of ITS servers and
    // start the next one under the new episode's name.
    if (loadingVideo.value) return;
    final current = currentSelectedServer.value;
    if (current.serverId.isEmpty) return;
    // Ignore failures from ad frames and other stray subresources: only the
    // embed we are actually trying to show should retire a server.
    if (!_isCurrentPlayerUrl(url)) return;
    if (!_deadServerIds.add(current.serverId)) return; // already retired

    final next = _nextUntriedServer();
    if (next == null) {
      _failPlayer(PlayerFailure.allServersFailed);
      AppNotice.show(
        title: 'Episode unavailable',
        message: playerFailureCopy(PlayerFailure.allServersFailed).message,
        // Hosts that would not load, not the viewer's wifi: a dropped
        // connection never gets this far (see above).
        icon: playerFailureIcon(PlayerFailure.allServersFailed),
      );
      return;
    }

    // Deliberately NOT persisted through setSelectedServer: this is the app
    // coping with a dead host, not the viewer expressing a preference. Saving
    // it would overwrite a deliberate language choice the moment one server
    // hiccuped.
    currentSelectedServer.value = next;
    loadingVideo.value = true;
    getEpisodeLink(next).then((_) => loadingVideo.value = false);
  }

  /// Whether [url] is the embed this player is currently trying to show.
  ///
  /// Compared by host, not by string: the view decorates the link with query
  /// parameters, guarded hosts are loaded inside a wrapper document, and the
  /// provider redirects between its own domains.
  bool _isCurrentPlayerUrl(String url) {
    final serverHost = Uri.tryParse(currentSelectedServer.value.serverId)?.host;
    final failedHost = Uri.tryParse(url)?.host;
    if (serverHost == null || failedHost == null) return false;
    if (serverHost.isEmpty || failedHost.isEmpty) return false;
    return serverHost == failedHost;
  }

  /// The next server not yet known to be dead: on a Hindi title the one for
  /// the viewer's language first, then raw, sub and dub in order.
  Server? _nextUntriedServer() {
    final info = currentPlayEpisodeInfo.value;
    return serverForLanguage(
          serversLeft(info, _deadServerIds),
          preferredAudioLanguage,
          hindiCatalogue: _source.id == CatalogueId.hindi,
          preferDirect: viewerWantsNative || castingHere,
        ) ??
        nextPlayableServer(
      [...info.rawServers, ...info.subServers, ...info.dubServers],
      _deadServerIds,
    );
  }

  /// Drops the current webview and builds a fresh one.
  ///
  /// A server native could still play (a fireplayer embed whose earlier
  /// lookup did not get through, with the viewer still wanting native) is
  /// resolved again on the way, so the reload can land on the native player
  /// instead of the web view that just died. Every other server only gets
  /// the fresh web view, as before.
  void reloadPlayer() {
    _clearPlayerFailure();
    webViewController = null;
    playerGeneration.value++;
    final server = currentSelectedServer.value;
    if (!canRetryNative(server.serverId, _freshServer(server).id)) return;
    loadingVideo.value = true;
    getEpisodeLink(server).then((_) => loadingVideo.value = false);
  }

  /// The failure panel's button for everything but a renderer crash: ask for
  /// this episode's servers again and start it over.
  ///
  /// Through the unlock gate, not round it. An episode that failed for want
  /// of a server never reached the gate (see [runEpisodeStart]), so a retry
  /// that skipped it would be a way past the ad. It costs nobody a second
  /// video: one earned video opens a 45-minute window, and inside it the gate
  /// does not ask.
  ///
  /// What it does NOT do is arrive at the episode again ([_startEpisode]'s
  /// `retry`): the row is already lit, the room already knows, and the
  /// position saved for it is kept.
  Future<void> retryEpisode() async {
    final episode = currentPlayingEpisode.value;
    if (episode == null || _startingEpisode) return;
    _startingEpisode = true;
    try {
      await _startEpisode(episode, retry: true);
    } finally {
      _startingEpisode = false;
    }
  }

  /// True when this page was built without the arguments it needs.
  ///
  /// Android can restore a route stack after killing the process, and GetX
  /// rebuilds the controller (fenix) with `Get.arguments == null`. The blind
  /// `Get.arguments as List` that used to be here crashed on the cast, and when
  /// it didn't, [shortAnimeDetail] stayed unset and onReady died on a
  /// LateInitializationError -- two separate Crashlytics issues, one cause.
  bool _openedWithoutArguments = false;

  // ── 18+ lock ───────────────────────────────────────────────────────────────

  /// This page's own route, so the page can close itself and nothing else.
  /// The view hands it over when it builds ([attachRoute]); until then it
  /// is the top route as the page was first built, if that is this page.
  Route<dynamic>? _ownRoute;

  /// Called by the page's view from its build with the route it sits in.
  void attachRoute(Route<dynamic>? route) {
    if (route != null) _ownRoute = route;
  }

  /// Whether the title on this page is closed to this viewer: an 18+ title
  /// (by its details or by its path) while 18+ mode is off.
  bool get _adultLocked => adultTitleLocked(
        isAdult: mainAnime.isAdult,
        path: shortAnimeDetail.detailUrl,
      );

  /// Turns a locked title away at the door: the page closes, and the viewer
  /// is told why with the way to unlock. Every opener refuses a locked title
  /// before it gets here; this is for the one that did not.
  ///
  /// In a party a member is taken out of the room. A host is not: a host's
  /// leave ends the room for everybody in it, so the room is left running
  /// and only this page goes.
  ///
  /// [notice] false closes the page without the notice: the viewer has just
  /// turned 18+ mode off themselves and is being told that.
  void _turnAwayLockedTitle({bool notice = true}) {
    if (_turnedAway) return;
    _turnedAway = true;
    final p = party.value;
    if (p != null) {
      if (turnedAwayLeavesParty(isHost: p.isHost)) {
        unawaited(p.leave());
      } else {
        p.leaveOnClose = false;
      }
    }
    // Only this page's own route is ever closed: with none to close (never
    // the case behind a real view) the page stays, empty, under the notice.
    closeRoute(_ownRoute);
    if (notice) showAdultLockedNotice();
  }

  /// Set once this page has been closed for the lock, so it is closed and
  /// explained once however many things report the lock after that.
  bool _turnedAway = false;

  Worker? _adultModeWorker;
  Worker? _adultTitlesWorker;

  /// 18+ mode was turned off while this page is open on an 18+ title (from
  /// Settings, on a page pushed over this one): what is playing stops at
  /// once, and this page is taken out from under whatever covers it. The
  /// episode must not go on sounding underneath.
  void _onAdultModeOff() => _stopIfLocked(notice: false);

  /// The title became known as 18+ while this page is open on it: the
  /// backend's list landed after the page opened, or a comment call was
  /// refused for it. It stops like above, and the viewer is told why, with
  /// the way to unlock.
  void _onAdultLearned() => _stopIfLocked(notice: true);

  void _stopIfLocked({required bool notice}) {
    if (isClosed || _turnedAway || _openedWithoutArguments || !_adultLocked) {
      return;
    }
    final web = webViewController;
    unawaited(quietWebViewCall(() => web?.pause()));
    final native = nativePlayer.value;
    if (native != null && !native.paused) unawaited(native.pause());
    _turnAwayLockedTitle(notice: notice);
  }

  // ── Watch party ────────────────────────────────────────────────────────────
  //
  // Set only when this page was opened from a watch-party entry point --
  // openWatchParty (watch_party_navigation.dart) appends [partyId, party] as
  // args[3]/args[4] on top of the ordinary [SmallAnimeDetail, Anime,
  // episodeTargetId] shape every other caller of this route sends. Null for
  // every ordinary entry.
  //
  // Reactive (Rxn, not a plain field) so the panel/overlay mounted in
  // WatchAnimeView unmount themselves the instant the room ends or the host
  // removes this viewer -- see _onPartyRoomChanged.
  final Rxn<WatchPartyController> party = Rxn<WatchPartyController>();
  bool _partyEndedHandled = false;

  /// Whether the credits-style chat overlay rides on the player. Toggled by
  /// the mode chip row's credits icon; persisted per install so the choice
  /// survives relaunch (spec 6.2). The overlay itself mounts where
  /// PartyChatOverlay does, keyed off this flag.
  final creditsOverlayOn =
      (GetStorage().read('partyCreditsOverlay') as bool? ?? true).obs;

  void setCreditsOverlay(bool on) {
    creditsOverlayOn.value = on;
    GetStorage().write('partyCreditsOverlay', on);
  }

  // GetX workers are not auto-disposed by Get.delete on the controller they
  // were registered against -- unlike this route's other subscriptions,
  // leaving it wired would leak the Rx listener (and the room state it
  // closes over) for the rest of the app's life. Disposed in onClose.
  Worker? _partyRoomWorker;

  /// The watch position is written on a timer while it plays (see
  /// [GlobalSettingsProvider.saveProgressBarSoon]); a process that is about
  /// to be put in the background may never get to run that timer.
  ///
  /// Here rather than on GlobalSettingsProvider because only an open watch
  /// page has a position to save, and not on the view's observer, which
  /// belongs to the server hint and is not always mounted.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _global.saveProgressBar();
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    // Screenshot/recording block for the player, held until onClose.
    SecureScreen.acquire();
    final top = topRouteOf(Get.key.currentState);
    final name = top?.settings.name;
    _ownRoute =
        name == Routes.WATCH_ANIME || name == Routes.PARTY_ROOM ? top : null;
    final adultMode = AdultMode.loaded;
    if (adultMode != null) {
      _adultModeWorker = ever<bool>(adultMode.enabled, (on) {
        if (!on) _onAdultModeOff();
      });
    }
    final adultTitles = AdultTitles.loaded;
    if (adultTitles != null) {
      _adultTitlesWorker =
          ever<int>(adultTitles.revision, (_) => _onAdultLearned());
    }
    final args = Get.arguments;
    if (args is List &&
        args.length >= 2 &&
        args[0] is SmallAnimeDetail &&
        args[1] is Anime) {
      shortAnimeDetail = args[0] as SmallAnimeDetail;
      mainAnime = args[1] as Anime;
      // Optional third argument: the episode path someone arrived here to
      // watch, from a comment on the home feed. Absent for every ordinary
      // entry, in which case the page resumes where the viewer left off as
      // before.
      _deepLinkEpisode =
          args.length > 2 && args[2] is String ? args[2] as String : null;
      _downloadOnOpen = watchOpenIntentOf(args) == WatchOpenIntent.download;
    } else {
      // Assign placeholders so the one frame that builds before onReady can
      // lay out. onReady sends the viewer home.
      _openedWithoutArguments = true;
      shortAnimeDetail = SmallAnimeDetail.empty();
      mainAnime = Anime.empty();
      _deepLinkEpisode = null;
      isLoadingEpisodes.value = false;
      seasonLoading.value = false;
      loadingVideo.value = false;
    }

    // args[3]/args[4]: bounds-checked, never assumed present. Every entry to
    // this route that is NOT a watch party sends only 2 or 3 elements, and
    // must keep working exactly as before.
    if (args is List && args.length > 3 && args[3] is int) {
      WatchPartyBinding().dependencies();
      _wireParty(Get.find<WatchPartyController>());
    }

    // Free to rotate for as long as this page is open. Turning the phone is
    // the fullscreen gesture here -- see allowWatchRotation.
    allowWatchRotation();
    WakelockPlus.enable();
    _castAdopt = CastService.to.connected && CastService.to.media.value != null;
    CastService.to.attachHost(this);
    // The Cast SDK starts with the first watch page, never at launch.
    unawaited(CastService.to.discover(true));
  }

  /// Hooks a live room controller into this page: playhead feed, room-state
  /// worker, and the reactive `party` slot the view mounts the chat on.
  void _wireParty(WatchPartyController p) {
    // A host's playhead is the room's clock, so it is only reported for the
    // episode the room is on -- see partyPollPlayhead.
    p.playheadSecondsProvider = () => partyPollPlayhead(
          isHost: p.isHost,
          onScreenPath: currentEpisodePath,
          publishedPath: _publishedEpisodePath,
          playhead: playheadSecondsRx.value,
        );
    // The follow engine's grip on this player: members are driven through
    // the PartyFollowTarget surface below; hosts report their pause state
    // and the last episode that actually played here on every poll.
    p.followTarget = this;
    p.pausedProvider = () => isPaused.value;
    p.episodePathProvider = () => _publishedEpisodePath;
    _partyEndedHandled = false;
    party.value = p;
    _partyRoomWorker?.dispose();
    _partyRoomWorker = ever<PartyRoomState>(p.room, _onPartyRoomChanged);
  }

  /// Starts a party for the episode already on screen, in place: no
  /// re-navigation, playback untouched — the chat panel mounts into this
  /// page the moment the room controller exists. Entry point for the watch
  /// page's own "Start a watch party" row.
  void attachParty(WatchParty newParty) {
    if (party.value != null) return;
    // The room was just created for the episode on screen, so that is where
    // it is -- whether or not this player has it running. Without this a
    // party started on a failed episode would be "moved" back, on the first
    // host poll, to whichever episode last played on this page.
    _publishedEpisodePath = currentEpisodePath;
    WatchPartyBinding().dependencies();
    // A fresh instance with explicit identity: the fenix lazyPut would build
    // one from this route's ORIGINAL arguments, which predate the party.
    if (Get.isRegistered<WatchPartyController>()) {
      Get.delete<WatchPartyController>(force: true);
    }
    _wireParty(Get.put(WatchPartyController(
      partyIdOverride: newParty.id,
      partyOverride: newParty,
    )));
  }

  /// The room latched ended/removed -- surface it once, then drop back to
  /// normal watch mode. Playback itself is untouched: only `party.value`
  /// changes, which is what the view keys the panel/overlay's presence on.
  void _onPartyRoomChanged(PartyRoomState state) {
    if (_partyEndedHandled || !(state.ended || state.removed)) return;
    _partyEndedHandled = true;
    _showPartyEndedDialog(removed: state.removed);
  }

  Future<void> _showPartyEndedDialog({required bool removed}) async {
    // The pass was for THIS run of THIS party: whoever joins again — even the
    // same room restarted — pays the join ad again.
    final endedParty = party.value;
    if (endedParty != null) PartyPasses.revoke(endedParty.partyId);
    final ctx = Get.overlayContext;
    if (ctx != null) {
      await showDialog<void>(
        context: ctx,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: Text(
            removed ? 'Removed from the party' : 'The party has ended',
            style: const TextStyle(color: AppColors.text, fontSize: 17),
          ),
          content: Text(
            removed
                ? 'The host removed you from this watch party.'
                : 'The host ended this watch party.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK', style: TextStyle(color: AppColors.text)),
            ),
          ],
        ),
      );
    }
    if (Get.isRegistered<WatchPartyController>()) {
      Get.delete<WatchPartyController>();
    }
    party.value = null;
  }

  // ── PartyFollowTarget ──────────────────────────────────────────────────────
  //
  // The slice of this page the party follow engine drives (members) and
  // reads (hosts). See party_follow_target.dart for the contract.

  /// True while the follow engine itself is switching the episode, so the
  /// party gate in [getEpisodeInfo] knows this is the host's move being
  /// executed, not the member reaching for another episode.
  bool _followSwitching = false;

  /// Set by the party gate when a VIP host picked a new episode; consumed
  /// once that episode has something to play ([_publishEpisodeToParty]), at
  /// which point the room is told (and announces the move to everyone).
  bool _pendingHostSwitch = false;

  /// The episode a host's polls say the room is on: the last one that
  /// actually had something to play here. Not [currentEpisodePath], which is
  /// whatever row is lit.
  ///
  /// They were the same thing until an episode could turn out to have no
  /// video: the host landed on the failure panel and the room was moved there
  /// with them -- announced in the chat, every follower pulled out of the
  /// episode they were watching and into one nobody can play. Advanced only
  /// by [_playEpisode]; a host sitting on an unavailable episode keeps
  /// reporting the one before it, and the room stays put.
  String? _publishedEpisodePath;

  /// The episode on screen is playable: from here on it is the one the room
  /// is told about. A VIP host's switch goes out on an immediate poll, which
  /// is also what announces "moved to Ep N" in the chat; anything else (the
  /// page's first episode, a retry that finally found a server) rides on the
  /// next ordinary host poll.
  void _publishEpisodeToParty() {
    final path = currentEpisodePath;
    if (path == null) return;
    _publishedEpisodePath = path;
    if (!_pendingHostSwitch) return;
    _pendingHostSwitch = false;
    party.value?.notifyHostEpisode(
      episodePath: path,
      animeTitle: shortAnimeDetail.title,
      detailUrl: shortAnimeDetail.detailUrl,
      posterUrl: shortAnimeDetail.imageUrl,
    );
  }

  @override
  String? get currentEpisodePath {
    final path =
        (currentPlayingEpisode.value?.episodeLink ?? '').toSiteRelativePath();
    return path.isEmpty ? null : path;
  }

  /// What play/pause/seek and the follow engine's reads go through. Web by
  /// default; null means nothing can be driven (calls are no-ops).
  @override
  late PlaybackSurface? activeSurface = _webSurface;

  late final WebPlaybackSurface _webSurface = WebPlaybackSurface(
    webView: () => webViewController,
    playhead: () => playheadSecondsRx.value,
    isPaused: () => isPaused.value,
    isSeekable: _webCanSeek,
  );

  @override
  PlaybackSurface get webSurface => _webSurface;

  // ── Native or web player ───────────────────────────────────────────────────

  /// This episode's answer to the overflow menu's "Switch to web/native
  /// player"; null follows the Settings preference. Never written back to
  /// the preference, and cleared when the episode changes.
  PlayerPreference? _episodePlayerOverride;

  /// Bumped per [getEpisodeLink], so a slow resolution for a server the
  /// viewer has since left never takes the screen.
  int _planRequest = 0;

  PlayerPreference get _playerPreference =>
      _global.kGlobalAppSettings.value.general.player;

  @override
  bool get viewerWantsNative =>
      (_episodePlayerOverride ?? _playerPreference) == PlayerPreference.native;

  @override
  void leaveWebForNative() {
    webViewController = null;
    // The page's own (HTML5) fullscreen goes with its web view. The viewer
    // stays sideways and immersive through the app's fullscreen instead, as
    // on an episode switch (fullscreenHandoffForSwitch).
    if (isFullscreen.value) {
      isAppFullscreen.value = true;
      setFullscreen(false);
    }
    _keepAppFullscreenAfterSwap();
  }

  @override
  void showPlaybackNotice(String message) {
    AppNotice.show(
      title: 'Player',
      message: message,
      icon: Icons.smart_display_rounded,
    );
  }

  @override
  Future<List<SubtitleTrack>> fireplayerSubtitlesOf(String embedUrl) =>
      fetchFireplayerSubtitles(embedUrl, referer: hindiReferer);

  /// The quality the viewer picked in the built-in player for the episode
  /// on screen; null is Auto. Every video starts on Auto -- a new episode
  /// clears this -- but a pick made in this episode carries over a server
  /// switch, a player switch and a resume.
  String? _episodeQualityPick;

  @override
  NativePlaybackController createNativePlayer(NativePlan plan,
      {required int startAt, required void Function() onFailed}) {
    final info = currentPlayEpisodeInfo.value;
    final box = GetStorage();
    final prefs = NativePlayerPrefs.load(box)
      ..quality = _episodeQualityPick ?? kQualityAuto;
    return NativePlaybackController(
      plan: plan,
      // The same three entry points the web player's JS bridge calls, so
      // history, resume, up-next and party logic do not know the difference.
      host: NativePlaybackHost(
        updateWatchProgress: updateWatchProgress,
        onPlaybackStateChanged: onPlaybackStateChanged,
        onEpisodeFinished: onEpisodeFinished,
        autoSkip: () => autoSkip.value,
        noteAutoSkipped: noteAutoSkipped,
        onFailed: onFailed,
      ),
      intro: info.intro,
      outro: info.outro,
      startAt: startAt,
      prefs: prefs,
      onPrefsChanged: (p) {
        _episodeQualityPick = p.quality == kQualityAuto ? null : p.quality;
        p.save(box);
      },
    );
  }

  /// Whether the overflow menu can offer "Switch to native player": the web
  /// player is on screen and this server has a stream native could try.
  bool get canSwitchToNative {
    if (nativePlayer.value != null) return false;
    final server = _freshServer(currentSelectedServer.value);
    if (server.serverId.isEmpty) return false;
    return server.sources.any((s) => s.type == 'hls' && s.file.isNotEmpty) ||
        fireplayerVideoId(server.serverId) != null;
  }

  /// The built-in player's "Web player" button: the web player for the rest
  /// of this episode, started at the built-in player's second -- and in
  /// fullscreen if that is where the viewer was.
  void switchToWebPlayer() {
    _episodePlayerOverride = PlayerPreference.web;
    _planRequest++;
    final native = nativePlayer.value;
    // The web player loads at 0:00: carry the viewer's place over, and start
    // it there (handOverToWeb) rather than wait for the page to start itself.
    final at = native?.playheadSeconds ?? playheadSecondsRx.value;
    // Also ends any background retry for native: they asked for web.
    releaseNativePlayer();
    if (native != null) handOverToWeb(at);
    _clearPlayerFailure();
    _keepAppFullscreenAfterSwap();
  }

  /// After the player on screen is swapped (built-in <-> web) with the app
  /// fullscreen, puts the sideways, immersive layout back once the swap's
  /// frame is drawn: a web view going away out of HTML5 fullscreen restores
  /// the orientation and system bars its fullscreen saved
  /// (InAppWebViewChromeClient.onHideCustomView).
  void _keepAppFullscreenAfterSwap() {
    if (!isAppFullscreen.value) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (isClosed || !isAppFullscreen.value) return;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      allowFullscreenRotation();
    });
  }

  /// Overflow menu: try the native player for the rest of this episode, at
  /// the current position. Falls back with the usual notice if it cannot.
  ///
  /// A stream host out of reach is asked again while the web player plays:
  /// the viewer asked for the built-in player, so the web player's progress
  /// does not end those retries, and the viewer is told if they all fail
  /// (see [NativePlaybackDriver.showPlan]'s `viewerAsked`).
  Future<void> switchToNativePlayer() async {
    _episodePlayerOverride = PlayerPreference.native;
    nativeFailedServerIds.clear();
    loadingVideo.value = true;
    await getEpisodeLink(currentSelectedServer.value, viewerAskedNative: true);
    loadingVideo.value = false;
    noticeViewerAskedNative();
  }

  /// [server] as it came in this episode's fresh server list -- the one whose
  /// stream URLs are current. A stored selection can carry stale signed URLs,
  /// so it is only ever matched back, never played from.
  Server _freshServer(Server server) {
    final info = currentPlayEpisodeInfo.value;
    final offered = [
      ...info.subServers,
      ...info.dubServers,
      ...info.rawServers
    ];
    return offered.firstWhereOrNull((s) => s.id == server.id) ??
        offered.firstWhereOrNull(
            (s) => s.type == server.type && s.label == server.label) ??
        server;
  }

  bool _webCanSeek() {
    final src = currentPlayingEpisodeVideoSource.value;
    final link = src?.link ?? '';
    if (src == null || link.isEmpty) return false;
    // Wrapped embeds keep their <video> inside a cross-origin iframe: the
    // bridge JS cannot reach it, so the policy follows the host's
    // episode only. Same judgement the view makes when loading the embed.
    return !(src.type == 'iframe' && needsIframeWrapper(link));
  }

  @override
  Future<void> pause() async {
    // Engine-issued: the pause event this triggers must not read as the
    // member pausing on purpose (see onPlaybackStateChanged).
    _enginePauseUntil = DateTime.now().add(const Duration(seconds: 2));
    await super.pause();
  }

  @override
  Future<void> openEpisodeByPath(
    String path, {
    String? animeTitle,
    String? detailUrl,
    String? posterUrl,
  }) async {
    _followSwitching = true;
    try {
      // The easy case: the episode is in the season already on screen.
      final here = _findEpisodeByPath(episodeList, path);
      if (here != null) {
        await getEpisodeInfo(episode: here);
        return;
      }
      // Another season of this title.
      final ref = episodeRefFromTargetId(path);
      if (ref != null) {
        final season =
            seasonList.where((s) => s.season == ref.season).firstOrNull;
        if (season != null) {
          await _openEpisodeInSeason(season, path);
          return;
        }
      }
      // A different title (or a season this page has never loaded):
      // re-resolve the way openWatchParty does, in place -- no navigation,
      // the room stays mounted. Throwing here is deliberate: the room
      // controller turns a failed switch into "Couldn't open the host's
      // episode" and drops the member to Free watch.
      if (detailUrl == null || detailUrl.isEmpty) {
        throw StateError(
            'episode $path is not in this title and the host sent no detailUrl');
      }
      await _reloadTitleForFollow(
        detailUrl: detailUrl,
        animeTitle: animeTitle,
        posterUrl: posterUrl,
        episodePath: path,
      );
    } finally {
      _followSwitching = false;
    }
  }

  /// Exact path match first; the contains() fallback mirrors [_autoPlay]'s
  /// deep-link tolerance for hosts on a slightly different path shape.
  Episode? _findEpisodeByPath(List<Episode> list, String path) {
    for (final e in list) {
      if ((e.episodeLink ?? '').toSiteRelativePath() == path) return e;
    }
    for (final e in list) {
      if ((e.episodeLink ?? '').contains(path)) return e;
    }
    return null;
  }

  /// Loads [season]'s episodes (no auto-play -- the follow engine picks the
  /// episode itself) and starts the one at [path]. The season choice is NOT
  /// persisted: following the host somewhere is not the viewer choosing a
  /// season, and their own resume state should survive the party.
  Future<void> _openEpisodeInSeason(Season season, String path) async {
    selectedSeason.value = season;
    await _loadEpisodesFromSeason(season, autoPlay: false);
    final target = _findEpisodeByPath(episodeList, path);
    if (target == null) {
      throw StateError('episode $path not found in season ${season.season}');
    }
    await getEpisodeInfo(episode: target);
  }

  /// Re-points this page at another title without leaving it: fetch the
  /// detail the way openWatchParty does, swap the identity everything keys
  /// off (watched state, storage, the global continue-watching tile), then
  /// open the host's episode.
  Future<void> _reloadTitleForFollow({
    required String detailUrl,
    String? animeTitle,
    String? posterUrl,
    required String episodePath,
  }) async {
    final detail =
        (await _catalogue.sourceForDetailUrl(detailUrl).details(detailUrl))
            .toLegacyList();
    final anime =
        detail.isNotEmpty && detail[0] is Anime ? detail[0] as Anime : null;
    final seasons = detail.length > 1 && detail[1] is List
        ? (detail[1] as List).whereType<Season>().toList()
        : const <Season>[];
    // Seasons may legitimately be empty (anikoto lists episodes directly);
    // _initSeasons loads those.
    if (anime == null) {
      throw StateError('could not resolve $detailUrl for the host episode');
    }
    // Before this page is re-pointed at it: a title closed to this viewer
    // must not become the page's title, its seasons or the
    // continue-watching tile. The room controller tells the member why and
    // drops them to Free watch on the title they were on.
    if (adultTitleLocked(isAdult: anime.isAdult, path: detailUrl)) {
      throw AdultTitleLocked(detailUrl);
    }
    anime.seasonList = seasons.map((s) => s as Season?).toList();
    mainAnime = anime;
    shortAnimeDetail = SmallAnimeDetail(
      title:
          (animeTitle == null || animeTitle.isEmpty) ? anime.title : animeTitle,
      imageUrl:
          (posterUrl == null || posterUrl.isEmpty) ? anime.imageUrl : posterUrl,
      detailUrl: detailUrl,
      subCount: 0,
    );
    seasonList
      ..clear()
      ..addAll(seasons);
    final ref = episodeRefFromTargetId(episodePath);
    final season = ref == null
        ? seasons.first
        : (seasons.where((s) => s.season == ref.season).firstOrNull ??
            seasons.first);
    await _openEpisodeInSeason(season, episodePath);
    // Only once the host's episode is actually on screen: written earlier,
    // a failed switch (path not in the season, episode fetch dead) left the
    // continue-watching tile pointing at the host's title while the old
    // episode kept playing.
    _global.loadShortAnimeDetail(shortAnimeDetail);
    _global.loadMainAnime(mainAnime);
  }

  @override
  void onReady() {
    super.onReady();
    if (_openedWithoutArguments) {
      // Nothing to play and no way to recover it -- the anime this route
      // pointed at died with the process. Back to the home screen.
      Get.offAllNamed(Routes.HOME_SCREEN);
      AppNotice.show(
        title: 'Could not reopen that episode',
        message: 'Pick the anime again to carry on watching.',
        icon: Icons.refresh_rounded,
      );
      return;
    }
    // Before anything of this title is published: it must not become the
    // continue-watching tile, and its seasons must not load, if it is closed
    // to this viewer.
    if (_adultLocked) {
      _turnAwayLockedTitle();
      return;
    }
    // Populate the home-screen "Continue Watching" tile. Done in onReady (not
    // onInit) so the observable writes don't fire while the previous route's
    // ContinueWatching Obx is still in its build phase.
    _global.loadShortAnimeDetail(shortAnimeDetail);
    _global.loadMainAnime(mainAnime);
    _initSeasons();
    _loadNextRelease();
    revealChrome();
    _restoreGridMode();
    _restoreAutoSkip();
  }

  // ── Season init ────────────────────────────────────────────────────────────

  void _initSeasons() {
    final seasons = mainAnime.seasonList?.whereType<Season>().toList() ?? [];
    seasonList.addAll(seasons);

    if (seasons.isEmpty) {
      // No season rows: the catalogue lists this title's episodes directly
      // (anikoto). Same load path, keyed by the series id.
      seasonLoading.value = false;
      _loadEpisodesDirect();
      return;
    }

    // A deep link names its own season, and it outranks whatever season this
    // viewer last had open -- they asked for a specific episode.
    final ref = _deepLinkRef;
    if (ref != null) {
      for (final s in seasons) {
        if (s.season == ref.season) {
          selectedSeason.value = s;
          seasonLoading.value = false;
          _loadEpisodesFromSeason(s);
          return;
        }
      }
    }

    final savedSeason = _storage.getSelectedSeason(shortAnimeDetail);
    Season picked = seasons.first;
    if (savedSeason != null) {
      for (final s in seasons) {
        if (s.season == savedSeason.season && s.link == savedSeason.link) {
          picked = s;
          break;
        }
      }
    }
    selectedSeason.value = picked;
    seasonLoading.value = false;
    _loadEpisodesFromSeason(picked);
  }

  void onSeasonSelected(Season season) {
    // The card's target came from the list this replaces. A count left
    // running would start that episode ten seconds into browsing another
    // season, with the list and the season chip pointing somewhere else.
    _upNext.waitForTap();
    selectedSeason.value = season;
    _storage.setSelectedSeason(shortAnimeDetail, season);
    _loadEpisodesFromSeason(season, autoPlay: false);
  }

  /// Episodes straight off the series (no seasons), as anikoto lists them.
  Future<void> _loadEpisodesDirect({bool autoPlay = true}) async {
    isLoadingEpisodes.value = true;
    filteredEpisodes.clear();
    episodeList.clear();
    final id = mainAnime.watchUrl.isNotEmpty
        ? mainAnime.watchUrl
        : shortAnimeDetail.detailUrl;
    List<Episode> list = const [];
    try {
      list = await _source.episodes(id);
    } catch (_) {
      list = const [];
    }
    _applyWatchedState(list);
    episodeList.assignAll(list);
    applyFilters();
    isLoadingEpisodes.value = false;
    if (_nobodyToStartFor) return;
    if (list.isNotEmpty && autoPlay) _autoPlay(list);
  }

  /// Whether an episode list that has just answered has no page left to
  /// start an episode on: the page has gone, or was closed for the 18+
  /// lock, while the list was on its way. Nothing starts by itself on a
  /// page nobody is on. A start there would cost the viewer an ad, or tell
  /// them "locked" a second time, for an episode that cannot play.
  bool get _nobodyToStartFor => isClosed || _turnedAway;

  Future<void> _loadEpisodesFromSeason(Season season,
      {bool autoPlay = true}) async {
    isLoadingEpisodes.value = true;
    filteredEpisodes.clear();
    episodeList.clear();
    final path =
        '/season?post-season=${season.season}&post-data=${season.link}';
    final List<Episode> list = await _source.episodes(path);
    _applyWatchedState(list);
    episodeList.assignAll(list);
    applyFilters();
    isLoadingEpisodes.value = false;
    if (_nobodyToStartFor) return;
    if (list.isNotEmpty && autoPlay) _autoPlay(list);
  }

  Set<String> _watchedKeys() =>
      watchedKeysOf(_storage.getThisAnimeWatchedEpisodeList(shortAnimeDetail));

  void _applyWatchedState(List<Episode> list) {
    final watched = _watchedKeys();
    for (final ep in list) {
      ep.isWatched = isEpisodeWatched(ep, watched);
    }
  }

  void _autoPlay(List<Episode> list) {
    // Deep link wins, and only once. Matched on the path rather than the order
    // number because order repeats across seasons.
    final target = _deepLinkEpisode;
    if (target != null) {
      _deepLinkEpisode = null;
      final wanted = list.where((e) => e.episodeLink == target).firstOrNull ??
          list.where((e) => (e.episodeLink ?? '').contains(target)).firstOrNull;
      if (wanted != null) {
        final download = _downloadOnOpen;
        _downloadOnOpen = false;
        getEpisodeInfo(episode: wanted).then((_) {
          // Only once that episode is actually up: an unlock turned down
          // leaves nothing to download.
          final showing = currentPlayingEpisode.value;
          if (download &&
              !isClosed &&
              showing != null &&
              sameStoredEpisode(showing, wanted)) {
            onDownloadBarTap();
          }
        });
        return;
      }
      // Fall through when the episode has since moved: better to open the show
      // at the usual place than to sit on a blank player.
    }

    // Scoped to THIS season's episodes. The search used to run against every
    // order number watched anywhere in the title, so opening season 2 after
    // finishing season 1 resumed at season 2 episode 12.
    final lastWatched = resumeTargetIn(list, _watchedKeys());
    if (lastWatched != null) {
      getEpisodeInfo(episode: lastWatched);
      return;
    }
    // Nothing watched here: start the season at its beginning.
    getEpisodeInfo(episode: list.first);
  }

  // ── Auto-advance ───────────────────────────────────────────────────────────

  /// The up-next card's state and its countdown. See [UpNextOffer].
  late final UpNextOffer<UpNext> _upNext = UpNextOffer<UpNext>(
    // automatic: nobody tapped, so this start may not raise the unlock
    // dialog whatever has changed since the policy was asked.
    onPlay: (next) => _playUpNext(next, automatic: true),
    mayAutoPlay: _upNextMayAutoPlay,
    // Not while the app is in the background, another page covers this one,
    // or a dialog or sheet is open over the player: the count stands still
    // and carries on when the viewer is back.
    onHold: () => upNextOnHold(
      lifecycle: WidgetsBinding.instance.lifecycleState,
      route: Get.currentRoute,
      playerRouteOnTop: _playerRoute?.isCurrent ?? true,
    ),
    onChanged: syncInPageUpNext,
  );

  /// The route the player is drawn on, from the view (`UpNextSlot`). Asked
  /// each second of a countdown whether it is still the top route; GetX only
  /// tracks pages, and a sheet or a dialog over the player is neither.
  ModalRoute<dynamic>? _playerRoute;

  void attachPlayerRoute(ModalRoute<dynamic>? route) {
    if (route != null) _playerRoute = route;
  }

  /// What follows the episode that just ended, while the card is up.
  Rxn<UpNext> get upNextPrompt => _upNext.next;

  /// Seconds before [upNextPrompt] plays by itself, 10 down to 1; null while
  /// the card waits for a tap.
  RxnInt get upNextSecondsLeft => _upNext.secondsLeft;

  /// The player reported that the video ended.
  ///
  /// Note this can only fire on servers whose `<video>` element we can reach:
  /// "wrapped" embeds keep it inside a cross-origin iframe, so there is no
  /// ended event to hear and no auto-advance on those hosts.
  void onEpisodeFinished() {
    // The webview outlives this controller by the rest of the frame it is
    // closed in; an "ended" from that gap belongs to nobody.
    if (isClosed) return;
    // The last reports of an episode are the ones a timer would still hold.
    _global.saveProgressBar();
    final next = resolveUpNext(
      navList: _navList(),
      current: currentPlayingEpisode.value,
      seasons: seasonList,
      currentSeason: selectedSeason.value,
    );
    if (next == null) return;

    // Everyone gets the card. It counts down and plays by itself only when
    // that shows no unlock prompt and no ad ([_upNextMayAutoPlay]); otherwise
    // it waits for a tap. Advancing by ourselves into the prompt would put a
    // rewarded ad in front of someone who never asked for it, and whoever put
    // the phone down would come back to a dialog instead of a playing
    // episode. Rewarded ads stay user-initiated.
    _upNext.show(next);
  }

  /// Whether [next] may start by itself `wait` from now: the ad policy and
  /// the party rules, in [upNextAutoAdvances].
  bool _upNextMayAutoPlay(UpNext next, Duration wait) {
    final p = party.value;
    return upNextMayAutoPlay(
      next,
      adsEnabled: _ads.adsEnabled,
      adFreeLeft: _ads.adFreeRemainingNow,
      wait: wait,
      inParty: p != null,
      isPartyHost: p?.isHost ?? false,
      isVip: _global.isVip,
    );
  }

  /// Tracks the webview's own fullscreen state and keeps the in-page button in
  /// step with it, since entering or leaving fullscreen changes which of the two
  /// prompts can actually be seen.
  void setFullscreen(bool value) {
    isFullscreen.value = value;
    syncInPageUpNext();
  }

  /// Reads back the remembered list/grid choice, and keeps writing it.
  ///
  /// The listener is registered after the restore so the restore itself does not
  /// write the value straight back out.
  void _restoreGridMode() {
    final box = GetStorage();
    isGridMode.value = box.read(_kGridModeKey) == true;
    ever<bool>(isGridMode, (v) => box.write(_kGridModeKey, v));
  }

  /// Reads back the auto-skip choice and keeps writing it -- and pushes each
  /// change into the page, so flipping the chip mid-episode takes effect at
  /// the next intro rather than the next episode.
  void _restoreAutoSkip() {
    final box = GetStorage();
    autoSkip.value = box.read(_kAutoSkipKey) == true;
    ever<bool>(autoSkip, (v) {
      box.write(_kAutoSkipKey, v);
      // Fire-and-forget into a webview that may already be disposed: the
      // listener outlives the page it was pushing settings into.
      quietWebViewCall(() => webViewController?.evaluateJavascript(
          source: 'window.__noonAutoSkip = $v;'));
    });
  }

  void toggleAutoSkip() => autoSkip.value = !autoSkip.value;

  /// The probe pressed a skip button; say so briefly, since in fullscreen the
  /// jump is otherwise indistinguishable from a glitch.
  void noteAutoSkipped(String label) {
    AppNotice.show(
      title: 'Auto skip',
      message: label,
      icon: Icons.fast_forward_rounded,
      duration: const Duration(seconds: 2),
    );
  }

  /// Draws the chrome and starts its countdown again.
  ///
  /// Called on arrival, on every episode change, and when the viewer taps the
  /// top of the video -- the strip the buttons occupy, so bringing them back
  /// never means guessing where to press.
  void revealChrome() {
    chromeVisible.value = true;
    _chromeTimer?.cancel();
    _chromeTimer = Timer(_kChromeLinger, () => chromeVisible.value = false);
  }

  Timer? _chromeTimer;

  /// The native player's tap: hides the chrome (and its controls) if they
  /// are up, brings them back otherwise.
  void toggleChrome() {
    if (chromeVisible.value) {
      _chromeTimer?.cancel();
      chromeVisible.value = false;
    } else {
      revealChrome();
    }
  }

  /// Fills the window with the player, and turns the screen to match.
  ///
  /// The button exists because [setFullscreen] cannot be relied on: it is fed
  /// by the webview's onEnterFullscreen, and the wrapped abyss-family embeds
  /// are cross-origin, so their fullscreen never reaches us. Those viewers
  /// previously had no way to fill the screen except turning the phone, which
  /// is undiscoverable and does nothing at all with rotation locked.
  ///
  /// Entering asks for landscape outright. Leaving frees rotation rather than
  /// forcing upright, so someone still holding the phone sideways lands in the
  /// sideways layout instead of being snapped out of it.
  Future<void> toggleAppFullscreen() async {
    final entering = !isAppFullscreen.value;
    isAppFullscreen.value = entering;
    // The button the viewer just pressed changes meaning, so show them it did.
    revealChrome();

    await SystemChrome.setEnabledSystemUIMode(
      entering ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
    await (entering ? allowFullscreenRotation() : allowWatchRotation());
  }

  /// Leaves app-driven fullscreen if it is on. True if it did anything.
  ///
  /// The back gesture's first press belongs to fullscreen, not to the page.
  bool exitAppFullscreenIfOpen() {
    if (!isAppFullscreen.value) return false;
    toggleAppFullscreen();
    return true;
  }

  /// Draws — or clears — the up-next buttons *inside the page*: Play (with the
  /// count, while there is one) and Not now. See [upNextInPageScript].
  ///
  /// Needed because fullscreen here is the WebView's own HTML5 fullscreen: the
  /// video view is attached above the Flutter surface, so [upNextPrompt]'s
  /// Flutter card cannot be seen over it. A button appended to
  /// `document.fullscreenElement` lives in the same layer as the video, so it
  /// is visible and tappable while fullscreen.
  ///
  /// Only injected while fullscreen — windowed playback already has the Flutter
  /// card, and showing both would offer the same action twice.
  Future<void> syncInPageUpNext() async {
    final wvc = webViewController;
    if (wvc == null) return;

    final next = upNextPrompt.value;
    if (next == null || !isFullscreen.value) {
      await quietWebViewCall(
          () => wvc.evaluateJavascript(source: kUpNextInPageRemoveScript));
      return;
    }

    await quietWebViewCall(() => wvc.evaluateJavascript(
        source: upNextInPageScript(
            upNextButtonLabel(_upNextLabel(next), upNextSecondsLeft.value))));
  }

  /// "Episode 13" / "Season 2" for whichever kind of jump is next.
  String _upNextLabel(UpNext next) {
    final episode = next.episode;
    if (episode != null) {
      return episode.order != null
          ? 'Episode ${episode.order}'
          : 'Next episode';
    }
    final season = next.season;
    final name = season?.title?.trim();
    if (name != null && name.isNotEmpty) return name;
    return 'Season ${season?.season ?? ''}'.trim();
  }

  /// What follows the episode on screen (next in the filler-filtered list,
  /// or the next season), or null at the very end. Reads reactive state, so
  /// an `Obx` that reads it follows episode, season and filler changes.
  UpNext? get nextUp => resolveUpNext(
        navList: _navList(),
        current: currentPlayingEpisode.value,
        seasons: seasonList,
        currentSeason: selectedSeason.value,
      );

  /// The player's `Next ep` button and countdown: the same path as the
  /// up-next card, so the unlock rules apply. Nothing when nothing follows.
  Future<void> playNextEpisode() async {
    final next = nextUp;
    if (next == null) return;
    await playUpNext(next);
  }

  /// The built-in player's `Prev ep` button.
  void playPreviousEpisode() {
    final previous = previousPlayingEpisode.value;
    if (previous == null) return;
    getEpisodeInfo(episode: previous);
  }

  /// Plays [target], defaulting to whatever the up-next card is offering.
  ///
  /// Closes the card and ends its countdown either way, so a tap on Play (or
  /// on the player's own Next button) cannot be followed by a second start.
  Future<void> playUpNext([UpNext? target]) =>
      _playUpNext(target, automatic: false);

  /// [automatic] is the countdown reaching 0, the one start nobody tapped
  /// for. It is carried down to the unlock gate, which then never prompts
  /// ([episodeGateFor]).
  Future<void> _playUpNext(UpNext? target, {required bool automatic}) async {
    final offered = _upNext.take();
    final next = target ?? offered;
    syncInPageUpNext();
    if (next == null) return;

    // The unlock gate is Flutter UI, and fullscreen here belongs to the WebView:
    // its video view sits above the Flutter surface, so a dialog raised while
    // fullscreen is invisible AND the viewer is locked in landscape with no way
    // to reach it. The app would just sit there awaiting an answer to a question
    // nobody can see. So leave fullscreen FIRST, and only when a prompt is
    // actually coming — a VIP advancing mid-binge stays fullscreen.
    if (isFullscreen.value && _willPromptBeforePlaying(next)) {
      await _leaveFullscreenForFlutterUi();
    }

    final episode = next.episode;
    if (episode != null) {
      getEpisodeInfo(episode: episode, automatic: automatic);
      return;
    }
    final season = next.season;
    if (season != null) {
      await _playSeasonFromStart(season, automatic: automatic);
    }
  }

  /// Whether advancing to [next] will raise the unlock dialog.
  ///
  /// The same rule the gate in [_startEpisode] applies ([_unlockPromptDue]):
  /// ad-free accounts are never prompted, nor is anyone inside an ad-free
  /// window. Watched state no longer comes into it -- a re-watch outside a
  /// window is prompted like any other episode.
  ///
  /// A season rollover cannot ask the gate yet: the new season's episode list
  /// has not been fetched, and the window is read again once it has. It
  /// counts as "will prompt" unless the countdown's own policy clears the
  /// jump right now ([upNextPromptExpected]): the window outlasts the fetch
  /// by the season margin, and no party dialog stands in the way. So a viewer
  /// well inside a window is not dropped out of fullscreen for a dialog that
  /// is not coming. Should the fetch outlast the margin after all,
  /// [_playSeasonFromStart] leaves fullscreen before the dialog it then knows
  /// about.
  bool _willPromptBeforePlaying(UpNext next) {
    final episode = next.episode;
    return upNextPromptExpected(
      adsEnabled: _ads.adsEnabled,
      seasonJump: episode == null,
      episodePromptDue: episode != null && _unlockPromptDue(episode),
      seasonJumpCleared:
          episode == null && _upNextMayAutoPlay(next, Duration.zero),
    );
  }

  /// Whether starting [episode] right now raises the unlock dialog.
  ///
  /// The party join pass stands in for this episode's ad while the party is
  /// mounted and this IS the party's episode (the host's current report,
  /// falling back to the party row): a member already paid the join ad, and
  /// an unlock dialog in the middle of a synced session would stall them
  /// behind the room. Any other episode pays the normal gate.
  bool _unlockPromptDue(Episode episode) {
    final partyCtrl = party.value;
    final partyEpisode = partyCtrl?.hostState.value?.episodePath ??
        partyCtrl?.party.episodePath ??
        '';
    return unlockPromptDue(
      adsEnabled: _ads.adsEnabled,
      adFreeNow: _ads.adFreeNow,
      partyPassCovers: partyPassCoversEpisode(
        partyMounted: partyCtrl != null,
        hasPass: partyCtrl != null && PartyPasses.has(partyCtrl.partyId),
        episodePath: (episode.episodeLink ?? '').toSiteRelativePath(),
        partyEpisodePath: partyEpisode,
      ),
    );
  }

  /// Leaves the page's fullscreen before the webview is replaced, keeping the
  /// viewer sideways through the app's own fullscreen. See
  /// [fullscreenHandoffForSwitch].
  Future<void> _handOffFullscreenForSwitch() async {
    final plan = fullscreenHandoffForSwitch(
      html5Fullscreen: isFullscreen.value,
      appFullscreen: isAppFullscreen.value,
    );
    if (plan.enterApp) {
      // Orientation and immersive mode already match (HTML5 fullscreen set
      // them); taking the flag first is what tells onExitFullscreen to leave
      // them alone.
      isAppFullscreen.value = true;
    }
    if (plan.leaveHtml5) await _leaveFullscreenForFlutterUi();
  }

  /// Takes the page out of HTML5 fullscreen so Flutter UI can be seen again.
  ///
  /// Asks the document to exit rather than faking it app-side: only the page can
  /// dismiss its own fullscreen layer, and the webview's onExitFullscreen
  /// ([onEmbedFullscreenExit]) is what gives the page its rotation and the
  /// system bars back.
  Future<void> _leaveFullscreenForFlutterUi() async {
    if (!isFullscreen.value) return;

    await quietWebViewCall(
        () => webViewController?.evaluateJavascript(source: '''
      (function(){
        var d = document;
        var exit = d.exitFullscreen || d.webkitExitFullscreen
                || d.mozCancelFullScreen || d.msExitFullscreen;
        if (exit) { try { exit.call(d); } catch (e) {} }
        // iOS/older Android hand fullscreen to the <video> element itself, which
        // the document-level call above does not touch.
        var v = d.querySelector('video');
        if (v && v.webkitExitFullscreen) { try { v.webkitExitFullscreen(); } catch (e) {} }
      })();
    '''));

    // Wait for the webview to confirm through onExitFullscreen instead of
    // assuming it happened, or the dialog races the transition and opens behind
    // a fullscreen layer that is still up.
    final deadline = DateTime.now().add(const Duration(milliseconds: 1200));
    while (isFullscreen.value &&
        !isClosed &&
        DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    // The page closed while this waited: its close rested the app, and
    // nothing here is this page's to ask for any more.
    if (isClosed) return;

    if (isFullscreen.value) {
      // The embed refused to leave. Nothing more can be done about its video
      // layer, but freeing the rotation and restoring app state at least gets
      // the viewer out of a locked landscape with an invisible dialog --
      // unless the app's own fullscreen has taken the layout over, in which
      // case sideways and immersive are exactly what it wants.
      onEmbedFullscreenExit();
    }
  }

  /// The embed left its own (HTML5) fullscreen: the webview's
  /// onExitFullscreen, and the fallback in [_leaveFullscreenForFlutterUi] for
  /// an embed that never confirmed it had left.
  ///
  /// Back to free rotation, not to the app's upright resting orientation.
  /// This page is still open, and turning the phone is how its video is made
  /// big (see allowWatchRotation). Resting here held a phone upright from the
  /// first fullscreen exit until the page was reopened.
  ///
  /// Nothing once the page has closed: its close rested the app, and asking
  /// for free rotation after it left home, lists and detail free to turn on a
  /// phone. Both callers can arrive late, the webview as it is torn down and
  /// the fallback at the end of its wait.
  void onEmbedFullscreenExit() {
    if (isClosed) return;
    setFullscreen(false);
    // Auto-advance hands the layout to app fullscreen before leaving the
    // page's (fullscreenHandoffForSwitch); that layout is sideways and
    // immersive on purpose, so do not undo it here.
    if (isAppFullscreen.value) return;
    _applyOwnScreen();
  }

  /// Asks the platform for the screen this page needs as it is right now:
  /// sideways and immersive while the player fills the window, free to turn
  /// with the system bars showing otherwise.
  ///
  /// Orientation and the bars are one setting each for the whole app. So
  /// whenever something else has set them with this page still open (the
  /// embed's fullscreen, a player page opened over it), this has to follow.
  void _applyOwnScreen() {
    final filled = isAppFullscreen.value || isFullscreen.value;
    SystemChrome.setEnabledSystemUIMode(
      filled ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
    );
    if (filled) {
      allowFullscreenRotation();
    } else {
      allowWatchRotation();
    }
  }

  /// `Not now`: the card closes, its countdown with it, and nothing plays.
  void dismissUpNext() {
    _upNext.take();
    syncInPageUpNext();
  }

  /// Rolls over to [season] and starts it from its first episode.
  ///
  /// Deliberately not `_loadEpisodesFromSeason(autoPlay: true)`: that resumes
  /// the season's last *watched* episode, which is right when the user picks a
  /// season by hand and wrong here — finishing season 1 should open season 2 at
  /// the beginning, not wherever they once left it.
  ///
  /// The episode list is fetched over a connection with no timeout, so by the
  /// time it is here the page may be gone and an ad-free window may have run
  /// out, whatever was true when the jump was decided.
  Future<void> _playSeasonFromStart(Season season,
      {bool automatic = false}) async {
    selectedSeason.value = season;
    _storage.setSelectedSeason(shortAnimeDetail, season);
    await _loadEpisodesFromSeason(season, autoPlay: false);
    if (isClosed) return;
    final list = _navList();
    if (list.isEmpty) return;
    final first = list.first;
    // A tapped jump that was let through still fullscreen, and now needs the
    // unlock dialog after all: the dialog cannot be seen over the web
    // player's fullscreen layer. (An automatic one never gets a dialog; the
    // gate puts the card back up instead.)
    if (!automatic && isFullscreen.value && _unlockPromptDue(first)) {
      await _leaveFullscreenForFlutterUi();
    }
    getEpisodeInfo(episode: first, automatic: automatic);
  }

  // ── Episode unlock + play ─────────────────────────────────────────────────

  /// "Episode 12 · Title" for the unlock prompt, skipping whichever part the
  /// backend didn't send.
  String _episodeLabel(Episode episode) {
    final number = episode.order != null ? 'Episode ${episode.order}' : null;
    final name = episode.title?.trim();
    return [
      if (number != null) number,
      if (name != null && name.isNotEmpty && name != number) name,
    ].join(' · ');
  }

  /// Offers the user the two ways past the lock — watch a rewarded ad, or go
  /// VIP — and returns true once the episode may be unlocked.
  ///
  /// Loops so "Retry" after a failed ad load re-enters the same flow without
  /// bouncing the user back to the episode list.
  Future<bool> _unlockLockedEpisode(Episode episode) async {
    var choice = await _ads.showUnlockChoice(
      posterUrl: shortAnimeDetail.imageUrl,
      animeTitle: shortAnimeDetail.title,
      episodeLabel: _episodeLabel(episode),
    );

    while (true) {
      switch (choice) {
        case UnlockChoice.dismissed:
          AppNotice.show(
            title: 'Episode locked',
            message:
                'Watch a short video for 45 minutes of ad-free anime, or go VIP.',
          );
          return false;

        case UnlockChoice.goVip:
          await Get.toNamed(Routes.VIP_PAGE);
          // A verified purchase re-pulls /user, which flips globalShowAds and
          // therefore adsEnabled. If they bought, play the episode right away
          // rather than making them tap it again.
          if (!_ads.adsEnabled) return true;
          // Came back without buying: no scolding notice, they didn't decline.
          return false;

        case UnlockChoice.promoEarned:
          // A promo stood in for a blocked or unfilled ad: it pays the same.
          _ads.grantAdFreeWindow();
          return true;

        case UnlockChoice.watchAd:
        case UnlockChoice.retry:
          final outcome = await _runRewardedAd();
          if (outcome == RewardedAdOutcome.earned) {
            // The reward is the window, not this episode.
            _ads.grantAdFreeWindow();
            return true;
          }
          if (outcome != RewardedAdOutcome.unavailable) return false;

          // No ad could be fetched — ad blocker, private DNS, or no fill.
          // Offer a retry or VIP instead of unlocking for free.
          choice = await _ads.showAdUnavailable(
            posterUrl: shortAnimeDetail.imageUrl,
            animeTitle: shortAnimeDetail.title,
            episodeLabel: _episodeLabel(episode),
          );
      }
    }
  }

  /// Runs the rewarded ad behind the shared loading dialog and reports why it
  /// ended. Emits the user-facing notice for the two "no reward" outcomes.
  Future<RewardedAdOutcome> _runRewardedAd() async {
    final outcome = await runRewardedAdWithLoading(
      show: () => _ads.showRewardedAd(optIn: false),
      loadingText: 'Loading ad to unlock episode...',
    );

    switch (outcome) {
      case RewardedAdOutcome.cancelled:
        AppNotice.show(
          title: 'No reward earned',
          message:
              'You cancelled before the video finished, so no ad-free time was added. Watch the full video for 45 minutes.',
        );
      case RewardedAdOutcome.skipped:
        AppNotice.show(
          title: 'No reward earned',
          message:
              'The video was closed early, so no ad-free time was added. Watch it all the way through for 45 minutes.',
        );
      case RewardedAdOutcome.earned:
      case RewardedAdOutcome.unavailable:
        break;
    }
    return outcome;
  }

  /// True while an episode is being started, ads and all.
  ///
  /// The unlock gate is a long await -- an opt-in dialog, then a rewarded video
  /// -- and until it finishes the episode is still recorded as unwatched. A
  /// second tap arriving in that window therefore ran the whole thing again,
  /// and once the first tap finally marked the episode watched, the second fell
  /// through to the "already watched" branch and showed an INTERSTITIAL. One
  /// tap's worth of intent, two full-screen ads.
  bool _startingEpisode = false;

  /// [automatic]: started by the up-next countdown, not by a tap. Such a
  /// start never raises the unlock dialog (see [_startEpisode]).
  Future<void> getEpisodeInfo(
      {required Episode episode, bool automatic = false}) async {
    if (_startingEpisode) return;

    // Tapping the episode that is already playing must not cost an ad. It is
    // the single easiest tap to make by accident -- it is the highlighted row --
    // and there is nothing to unlock or to load. sameStoredEpisode, not a raw
    // id comparison: Episode.id is the order number, which repeats across
    // seasons AND titles, and the party follow engine routes every host
    // switch through here -- an id match made a host's move from S1E5 to S2E5
    // (or to another title's episode with the same number) silently no-op,
    // with the policy re-issuing the dead switch on every 5s poll.
    final playing = currentPlayingEpisode.value;
    if (playing != null &&
        sameStoredEpisode(episode, playing) &&
        !loadingVideo.value &&
        currentPlayingEpisodeVideoSource.value != null) {
      return;
    }

    // The row that failed, tapped again: the same thing as the panel's "Try
    // again". Only an episode with no source gets this far with the failure
    // up -- the guard above has already swallowed every other re-tap.
    final retry = playing != null &&
        sameStoredEpisode(episode, playing) &&
        playerCrashed.value;

    // The viewer is starting something themselves (or the party is moving
    // them): the up-next countdown must not go off across it. The card stays
    // until that episode is on screen, as it always has.
    _upNext.waitForTap();

    _startingEpisode = true;
    try {
      if (!await _passPartyEpisodeGate(episode)) {
        return;
      }
      await _startEpisode(episode, automatic: automatic, retry: retry);
    } finally {
      _startingEpisode = false;
      // Never leave a host switch pending across taps: it is either consumed
      // inside _startEpisode (episode playing, room notified) or void -- an
      // episode with nothing to play moves nobody.
      _pendingHostSwitch = false;
    }
  }

  /// What a tap on ANOTHER episode means while a party is mounted here
  /// (spec 2.1/2.2). Hosts: VIP may move the room -- the switch is announced
  /// once the episode actually has a video to play; non-VIP hosts are offered
  /// the VIP page and the tap is swallowed. Members still Following: switching
  /// away means leaving the host -- confirm, then drop to Free watch. The
  /// follow engine's own switches ([_followSwitching]) pass untouched, as
  /// does everything outside a party. Returns false to swallow the tap.
  ///
  /// showDialog over Get.dialog for the same reason as
  /// [_showPartyEndedDialog]: Get's own dialog plumbing and Get.back have
  /// misbehaved in this app (see memory: snackbar/back trap).
  Future<bool> _passPartyEpisodeGate(Episode episode) async {
    final p = party.value;
    if (p == null) return true;
    // sameStoredEpisode, not an id comparison: Episode.id is the order
    // number, which repeats across seasons (see watchedKeyOf), and a re-tap
    // of the playing episode must never read as a switch. The other
    // exemptions (partyEpisodeGateExempt): the page's FIRST episode -- the
    // party is wired in onInit, before onReady's autoplay, so gating it
    // locked a re-entering free host out of their own room and threw a
    // "stop following?" confirm at a joining member's deep link -- and the
    // party's own episode, which is never a switch whoever opens it.
    final current = currentPlayingEpisode.value;
    final hostPath = p.hostState.value?.episodePath ?? '';
    if (partyEpisodeGateExempt(
      followSwitching: _followSwitching,
      hasCurrentEpisode: current != null,
      sameAsCurrent: current != null && sameStoredEpisode(episode, current),
      tappedPath: (episode.episodeLink ?? '').toSiteRelativePath(),
      partyEpisodePath: hostPath.isNotEmpty ? hostPath : p.party.episodePath,
    )) {
      return true;
    }
    final ctx = Get.overlayContext;
    if (p.isHost) {
      if (hostMaySwitchEpisode(isHost: true, isVip: _global.isVip)) {
        _pendingHostSwitch = true;
        return true;
      }
      if (ctx == null) return false;
      final go = await showDialog<bool>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'Go VIP to change episodes while hosting',
            style: TextStyle(color: AppColors.text, fontSize: 17),
          ),
          content: const Text(
            'While a watch party is running, only VIP hosts can move the '
            'room to another episode.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now',
                  style: TextStyle(color: AppColors.textMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child:
                  const Text('Go VIP', style: TextStyle(color: AppColors.text)),
            ),
          ],
        ),
      );
      if (go == true) await Get.toNamed(Routes.VIP_PAGE);
      return false;
    }
    if (p.following.value) {
      if (ctx == null) return false;
      final stop = await showDialog<bool>(
        context: ctx,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'Stop following the host?',
            style: TextStyle(color: AppColors.text, fontSize: 17),
          ),
          content: const Text(
            "You'll keep the chat, but your episode and time won't follow "
            'the host anymore.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep following',
                  style: TextStyle(color: AppColors.textMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Stop following',
                  style: TextStyle(color: AppColors.text)),
            ),
          ],
        ),
      );
      if (stop != true) return false;
      p.setFollowing(false);
    }
    return true;
  }

  /// [automatic] is the up-next countdown reaching 0 (see [getEpisodeInfo]).
  /// [retry] is the failure panel's "Try again", or a re-tap of the row that
  /// failed: the same start, minus what belongs to arriving at an episode --
  /// see [retryEpisode].
  Future<void> _startEpisode(Episode episode,
      {bool automatic = false, bool retry = false}) async {
    // A page already closed for the 18+ lock starts nothing more and says
    // nothing more: the viewer was told once, as it closed.
    if (_turnedAway) return;
    // Every start comes through here, "Try again" included: an 18+ title
    // with 18+ mode off starts nothing, and no server is asked for.
    if (_adultLocked) {
      showAdultLockedNotice(onUnlocked: () {
        // The notice outlives the page: unlocked after the page has gone,
        // there is nothing left to start the episode on.
        if (isClosed || _turnedAway) return;
        getEpisodeInfo(episode: episode);
      });
      return;
    }
    // Per episode, not per order number: this decides whether the unlock gate
    // is skipped, so matching by number handed out every season's episode 5 the
    // moment one of them was unlocked.
    final alreadyWatched = isEpisodeWatched(episode, _watchedKeys());

    // One gate, and watching something is no longer what opens it.
    //
    // A rewarded video used to unlock the tapped episode forever, so "already
    // watched" doubled as "already paid for" and re-opening one showed an
    // interstitial instead. Now a video buys 45 ad-free minutes across
    // everything (see [AdFreeWindow]), so entitlement is the window and
    // watched-state goes back to meaning only what it says -- history and
    // resume. Which also means the old interstitial-on-rewatch branch is gone:
    // inside a window there are no ads at all, and outside one the gate asks
    // for a video rather than showing an incidental ad.
    //
    // AdMob User Choice policy: for ad-enabled users the opt-in prompt comes
    // BEFORE any ad is loaded. Pro (VIP) users never reach it -- adsEnabled is
    // false for them. The party join pass skips it too: see [_unlockPromptDue],
    // which the up-next card shares so it can tell in advance.
    //
    // And it is never raised by a start nobody tapped for. The countdown only
    // runs when no prompt is forecast, but the forecast can go stale (a
    // season's episode list fetched slowly, the app frozen in the background
    // across the end of a window). Here the answer is final: the card goes
    // back up to wait for a tap, and the tap gets the dialog.
    final gate = episodeGateFor(
      promptDue: _unlockPromptDue(episode),
      automatic: automatic,
    );
    if (gate == EpisodeGate.waitForTap) {
      // Nothing is asked of the backend either: the tap that answers the card
      // comes back through here as a prompt, and that is when the servers are
      // fetched.
      loadingVideo.value = false;
      _upNext.showTapOnly(UpNext.inThisSeason(episode));
      return;
    }
    final needsUnlock = gate == EpisodeGate.prompt;

    // A viewer who owes a video has the servers fetched BEFORE the prompt (see
    // runEpisodeStart), which puts a network round trip between the tap and
    // the dialog. Show that the tap landed: a veil over the video that is
    // still playing -- it has to keep playing, they may yet turn the unlock
    // down -- or the ordinary spinner when there is no video up to protect.
    if (needsUnlock) {
      if (_videoOnScreen) {
        checkingEpisode.value = true;
      } else {
        loadingVideo.value = true;
      }
    }

    final outcome = await runEpisodeStart(
      needsUnlock: needsUnlock,
      fetchServers: () => _fetchServers(episode),
      unlock: () => _unlockLockedEpisode(episode),
      showEpisode: () => retry ? _resetPlayerForRetry() : _showEpisode(episode),
      pageOpen: () => !isClosed,
      stillShowing: () {
        final showing = currentPlayingEpisode.value;
        return showing != null && sameStoredEpisode(showing, episode);
      },
      play: (info) =>
          _playEpisode(episode, info, alreadyWatched: alreadyWatched),
      fail: _failEpisode,
    );

    // Turned the unlock down: whatever was on screen stays there. Clears the
    // spinner of a first load (or of the branch above); a no-op over a video
    // that never stopped.
    if (outcome == EpisodeStartOutcome.declined) loadingVideo.value = false;

    // A retry that found a server picks the episode up where it stopped. The
    // native player was started there (getEpisodeLink hands it the playhead);
    // the web one loads at 0:00, so it is seeked once it can be -- the same
    // handover a native-to-web fallback uses. Nothing to do for an episode
    // that never played: resumeWebAt ignores the first seconds.
    if (retry &&
        outcome == EpisodeStartOutcome.playing &&
        nativePlayer.value == null) {
      resumeWebAt(playheadSecondsRx.value);
    }
  }

  /// Whether a video is what the player area is showing right now -- by the
  /// same rule WatchPlayer draws from, so it is asked of whichever player has
  /// the screen: the native one counts, with or without a webview behind it.
  bool get _videoOnScreen =>
      playerAreaFor(
        loading: loadingVideo.value,
        failed: playerCrashed.value,
        nativeOnScreen: nativePlayer.value != null,
        link: currentPlayingEpisodeVideoSource.value?.link,
      ) ==
      PlayerArea.video;

  /// True from a free viewer's tap on an episode until its servers are known,
  /// while the previous episode is still playing underneath.
  ///
  /// Not [loadingVideo]: that replaces the player with a spinner, which would
  /// stop the episode they are watching before they have agreed to anything.
  final checkingEpisode = false.obs;

  /// How long a start waits for the catalogue's servers before treating the
  /// episode as unreachable.
  ///
  /// The request itself has no total timeout (Dio's are per phase, and the
  /// transport retries a failed connect), and since the servers are fetched
  /// BEFORE the unlock prompt a hung one would leave a free viewer under the
  /// veil with every episode tap dropped. 25s is about twice the slowest
  /// honest answer measured (10s, backend under heavy load, 2026-12-13);
  /// past it the panel says "check your connection" and offers Try again
  /// (nothing answered, so [EpisodeInfo.serverAnswered] stays false).
  static const _serverFetchBudget = Duration(seconds: 25);

  /// The catalogue's servers for [episode]; never throws.
  ///
  /// Asked exactly once per start -- before the unlock gate for a viewer who
  /// owes a video, after the switch for one who does not.
  Future<EpisodeInfo> _fetchServers(Episode episode) async {
    try {
      return await _source
          .servers(episode)
          .timeout(_serverFetchBudget, onTimeout: EpisodeInfo.unavailable);
    } catch (e, st) {
      // The Hindi source already answers "unavailable" instead of throwing;
      // anikoto only guards its network calls. A parse error here used to
      // escape with the spinner up for good.
      recordNonFatal(e, st,
          what: 'Fetching servers for ${shortAnimeDetail.title}');
      return EpisodeInfo.unavailable();
    } finally {
      checkingEpisode.value = false;
    }
  }

  /// Moves the page to [episode]: the previous player goes -- native or web
  /// -- and the row lights up. Its servers may or may not be known yet, which
  /// is why a watch-party room is NOT told here: see
  /// [_publishEpisodeToParty].
  Future<void> _showEpisode(Episode episode) async {
    // Before currentPlayingEpisode changes and the keyed webview is rebuilt:
    // see fullscreenHandoffForSwitch.
    await _handOffFullscreenForSwitch();

    loadingVideo.value = true;
    // Fresh episode, fresh recovery budget.
    _autoReloads = 0;
    _deadServerIds.clear();
    // The outgoing episode's native player stops now, not when the next one
    // is ready; and whatever player choice was made for it ends with it.
    _planRequest++;
    releaseNativePlayer();
    _episodePlayerOverride = null;
    _episodeQualityPick = null;
    nativeFailedServerIds.clear();
    _clearPlayerFailure();
    // The previous episode's embed goes with the previous episode.
    //
    // It used to stay in place until the new one's servers overwrote it --
    // and when no servers came, it stayed for good, under the new episode's
    // name. Everything that rebuilds the player (the crash panel's reload,
    // which can also hand it to the native player; a server chip) then
    // started the OLD episode, and a re-tap of the new one was swallowed as
    // "already playing". Nothing to see while it is null: loadingVideo has
    // the spinner up.
    currentPlayingEpisodeVideoSource.value = null;
    // Whatever card was up belongs to the episode that just ended, and so
    // does its countdown.
    _upNext.take();
    currentPlayingEpisode.value = episode;
    _global.loadAnimeEpisode(episode);
    _global.globalProgressBar.value = 0.0;
    _global.saveProgressBar();
    playheadSecondsRx.value = 0;
    cancelWebResume();
    // Fresh embed: nothing has fired pause yet, and a stale true from the
    // last episode would make the policy order a play against a player that
    // is still loading.
    isPaused.value = false;
    streamLinks.clear();
    streamSubtitle.clear();
    revealChrome();

    // Pressing play puts you at the top, on the player, and leaves you there.
    //
    // This used to be followed by a 300ms-delayed scrollToCurrentEpisode, which
    // scrolled straight back DOWN to the row that had just been tapped -- so
    // the video slid off screen the instant it started. Revealing the playing
    // episode is the episode pane's job now, against its own controller, where
    // it cannot move the page.
    scrollToTop();
    // ...and the rail reveals the row that is now playing. A different scroll
    // view against a different controller, so it cannot drag the page back
    // down past the player. No-op in the upright layout, where the pane's
    // controller has no clients.
    scrollToCurrentEpisodeInPane();

    _updatePrevNext();
  }

  /// [retryEpisode]'s stand-in for [_showEpisode]: the episode is already the
  /// one on screen, so only the player's own state starts over. Nothing that
  /// belongs to the episode is touched -- in particular not the saved
  /// progress or the playhead, which a retry after a mid-episode stall must
  /// keep (the native player starts from it), nor the player the viewer chose
  /// for this episode.
  void _resetPlayerForRetry() {
    _autoReloads = 0;
    _deadServerIds.clear();
    _planRequest++;
    releaseNativePlayer();
    // A retry is a fresh attempt at every server, natively too.
    nativeFailedServerIds.clear();
    _clearPlayerFailure();
    loadingVideo.value = true;
  }

  /// The episode on screen has nothing to play -- no signal, our API failing,
  /// the host is out, or the video is not there. Say which, and leave nothing
  /// of the previous episode behind that could be played in its place, on
  /// either player.
  void _failEpisode(EpisodeInfo info) {
    final failure = failureForEpisodeInfo(info);
    // Whatever the native surface is holding, and any stream lookup still on
    // its way to it. [_showEpisode] has already done this for a new episode;
    // a retry comes through [_resetPlayerForRetry], and nothing here should
    // depend on which.
    _planRequest++;
    releaseNativePlayer();
    cancelWebResume();
    currentPlayingEpisodeVideoSource.value = null;
    webViewController = null;
    // The chip row, the download tile and the native player's server sheet
    // are the previous episode's too. An info with status false is what hides
    // them; the reason flags ride along.
    currentSelectedServer.value = _noServer;
    currentPlayEpisodeInfo.value = EpisodeInfo(
      status: false,
      episodeNumber: info.episodeNumber,
      referer: info.referer,
      hostsDown: info.hostsDown,
      videoMissing: info.videoMissing,
      serverAnswered: info.serverAnswered,
    );
    _failPlayer(failure);
    AppNotice.show(
      title: 'Episode unavailable',
      message: playerFailureCopy(failure).message,
      // "No wifi" is the wrong picture for a video that was never uploaded,
      // and for an API that answered: only a request nobody answered gets it.
      icon: playerFailureIcon(failure),
    );
  }

  /// The gate has passed and [info] has a server: record the episode as
  /// watched, pick the server and hand it to the player.
  Future<void> _playEpisode(
    Episode episode,
    EpisodeInfo info, {
    required bool alreadyWatched,
  }) async {
    // Only here. Written before the servers were known, an episode with no
    // video was ticked off as watched -- and became where the season resumes.
    if (!alreadyWatched) {
      episode.isWatched = true;
      filteredEpisodes.refresh();
      _storage.setWatchedEpisode(
          smallAnimeDetail: shortAnimeDetail, episode: episode);
    }

    _storage.updateMyWatchedHistoryList(shortAnimeDetail);

    // Pick the server BEFORE publishing the list, and publish both together.
    //
    // These used to run the other way round: `currentPlayEpisodeInfo` was
    // assigned first and the selection a couple of dozen lines later, which
    // left a window where the chip row was on screen with nothing selected --
    // and anything slow or throwing in between (reading a stored preference
    // parses JSON, and did so with no error handling) stranded the page in
    // exactly that state. Selecting first makes the window impossible rather
    // than unlikely.
    //
    // The label sort that used to live here is gone too. Each source hands
    // back the order it means -- anikoto puts the CDN-selected variants ahead
    // of the bare embed that never starts playing -- and re-sorting by label
    // threw that away; it only happened to agree because "HD-1" sorts before
    // "Vidstream-2".
    Server? read() {
      try {
        return _storage.getSelectedServer(shortAnimeDetail);
      } catch (e, st) {
        // A stored preference we cannot read is not a reason to leave the
        // viewer with a player and no source. Fall back and say so.
        recordNonFatal(e, st,
            what: 'Reading the saved server for ${shortAnimeDetail.title}');
        return null;
      }
    }

    // `final`, so it promotes inside the closure below.
    final saved = read();

    // A Hindi title keeps a second pick: the server tapped on an episode
    // that had no Hindi to offer, used only on another such episode. Never
    // read for a Sub/Dub title, where a pick is a pick.
    final hindiTitle = _source.id == CatalogueId.hindi;
    Server? stopgap;
    // False for a pick an earlier build wrote, which kept one for both.
    var savedIsFiled = true;
    if (hindiTitle) {
      try {
        savedIsFiled = _storage.selectedServerIsFiled(shortAnimeDetail);
        stopgap = _storage.getStopgapServer(shortAnimeDetail);
      } catch (e, st) {
        recordNonFatal(e, st,
            what: 'Reading the saved no-Hindi server for '
                '${shortAnimeDetail.title}');
      }
    }

    // The viewer's choice for as long as it is offered, else the server in
    // their preferred language, else the first sub server. See
    // [chooseServer].
    final server = chooseServer(
          info,
          saved,
          stopgap: stopgap,
          savedIsFiled: savedIsFiled,
          hindiCatalogue: hindiTitle,
          preferredLanguage: preferredAudioLanguage,
          preferDirect: viewerWantsNative || castingHere,
        ) ??
        _noServer;

    currentSelectedServer.value = server;
    currentPlayEpisodeInfo.value = info;
    await getEpisodeLink(server);
    // Only now is the switch real for a watch-party room: unlock gate passed,
    // servers known, a source handed to the player.
    if (!isClosed) _publishEpisodeToParty();
    loadingVideo.value = false;
  }

  /// Stands in for "this episode offers nothing playable"; the empty
  /// `serverId` is what the callers already test for.
  static final _noServer = Server(id: '', serverId: '', label: '', type: '');

  /// Puts [server] on screen: always publishes its embed as the video source
  /// (the web player's input, unchanged), then resolves native vs web from
  /// the FRESH server and the viewer's preference.
  ///
  /// [viewerAskedNative]: called for the viewer's own "Switch to built-in
  /// player" ([switchToNativePlayer]).
  Future<void> getEpisodeLink(Server server,
      {bool viewerAskedNative = false}) async {
    final request = ++_planRequest;
    releaseNativePlayer();
    // noon_hindi: server.serverId IS the embed URL — no second-hop API call.
    currentPlayingEpisodeVideoSource.value = VideoSource(
      link: server.serverId,
      server: server.id,
      type: 'iframe',
    );
    if (server.serverId.isEmpty) return;

    final fresh = _freshServer(server);
    // Casting needs the direct stream whatever the phone's player setting.
    final pref = castingHere
        ? PlayerPreference.native
        : nativeFailedServerIds.contains(fresh.id)
            ? PlayerPreference.web
            : _episodePlayerOverride ?? _playerPreference;
    PlaybackPlan plan;
    try {
      plan =
          await resolvePlayback(fresh, pref,
              fireplayerLink: fireplayerLookup,
              fireplayerSubtitles: fireplayerSubtitlesOf);
    } catch (e, st) {
      debugPrint('Resolving the player for ${fresh.label} failed: $e');
      recordNonFatal(e, st,
          what: 'Resolving native vs web player for ${fresh.serverId}');
      plan = WebPlan(fresh.serverId);
    }
    // The viewer moved on (another server, another episode) while this
    // resolved: the newer request owns the screen.
    if (request != _planRequest || isClosed) return;
    if (castingHere) {
      // The TV plays it; the phone's players stay off.
      await _castPlan(plan, fresh,
          stillCurrent: () => request == _planRequest && !isClosed);
      return;
    }
    if (plan is NativePlan) {
      // The webview is leaving the tree; nothing may script it any more, and
      // its HTML5 fullscreen (which hides the Flutter chrome) goes with it.
      leaveWebForNative();
    }
    // Same source of truth as everything else that knows where the viewer
    // is: 0 for a fresh episode, the current second when switching server
    // or player mid-episode.
    //
    // A web plan whose lookup never reached the host (no network just then)
    // keeps asking in the background until the web player plays; the extras
    // are what that retry plays with, and how it knows this request is still
    // the one on screen.
    showPlan(
      plan,
      startAt: playheadSecondsRx.value,
      serverId: fresh.id,
      subtitles: fresh.subtitles,
      stillCurrent: () => request == _planRequest && !isClosed,
      viewerAsked: viewerAskedNative,
    );
  }

  void onServerSelected(Server server) {
    // While an episode is being started the chips on screen (and the native
    // player's server sheet) still belong to the one before it. Taking a tap
    // on one now would hand the player the previous episode's embed under the
    // new episode's name.
    if (_startingEpisode) return;
    // Picking a server restarts THIS episode; the next one must not start
    // over it ten seconds later.
    _upNext.waitForTap();
    currentSelectedServer.value = server;
    // Filed by where it was made. A tap on a Hindi title's episode with no
    // Hindi to offer ("Server 2 English (Dub)" on a megaplay-only episode) is
    // what the viewer wants where there is none; saved as their pick for the
    // title it opened the Hindi episodes that followed in English.
    if (isStopgapPick(
      currentPlayEpisodeInfo.value,
      hindiCatalogue: _source.id == CatalogueId.hindi,
    )) {
      _storage.setStopgapServer(shortAnimeDetail, server);
    } else {
      _storage.setSelectedServer(shortAnimeDetail, server);
    }
    // Switching server is also the user's manual escape from a bad source.
    _autoReloads = 0;
    _deadServerIds.clear();
    _clearPlayerFailure();
    loadingVideo.value = true;
    getEpisodeLink(server).then((_) => loadingVideo.value = false);
  }

  /// The audio the playing server gives, for the Sub/Dub switch.
  SubDubAudio? get currentAudio =>
      audioOf(currentPlayEpisodeInfo.value, currentSelectedServer.value);

  /// The Sub/Dub switch: moves to a server of the other group, keeping the
  /// server name when that group has it. Remembered for the title, as a
  /// server pick is, so the next episodes stay in that language.
  void selectAudio(SubDubAudio want) {
    if (_startingEpisode || currentAudio == want) return;
    final next = serverForAudio(currentPlayEpisodeInfo.value, want,
        current: currentSelectedServer.value, dead: _deadServerIds);
    if (next == null) {
      AppNotice.show(
        title: '${want.label} audio isn\u2019t available',
        message: 'No ${want.tag} server is working for this episode.',
        icon: Icons.volume_off_rounded,
      );
      return;
    }
    onServerSelected(next);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Episodes in playback order, minus whatever the filler toggle is hiding.
  List<Episode> _navList() => showFiller.value
      ? episodeList.toList()
      : episodeList.where((e) => !e.isFiller).toList();

  void _updatePrevNext() {
    final navList = _navList();

    final idx =
        navList.indexWhere((e) => e.id == currentPlayingEpisode.value?.id);
    previousPlayingEpisode.value = idx > 0 ? navList[idx - 1] : null;
    nextPlayingEpisode.value =
        idx >= 0 && idx < navList.length - 1 ? navList[idx + 1] : null;
  }

  void setWatched(Episode ep) {
    ep.isWatched = true;
    filteredEpisodes.refresh();
    _storage.setWatchedEpisode(smallAnimeDetail: shortAnimeDetail, episode: ep);
  }

  void removeWatched(Episode ep) {
    ep.isWatched = false;
    filteredEpisodes.refresh();
    _storage.removeWatchedEpisode(
        smallAnimeDetail: shortAnimeDetail, episode: ep);
  }

  void updateWatchProgress(double progress, {double? positionSeconds}) {
    if (progress.isNaN || progress.isInfinite) return;
    _global.globalProgressBar.value = progress.clamp(0.0, 1.0);
    // Not a write per report: see saveProgressBarSoon. Pause, the end of the
    // episode, the app leaving the foreground and onClose save at once.
    _global.saveProgressBarSoon();
    if (positionSeconds == null ||
        positionSeconds.isNaN ||
        positionSeconds.isInfinite) {
      return;
    }
    // Assigned only when the whole second changes: an Rx assignment notifies
    // even when the value is identical, which would put this back to four
    // notifications a second.
    final whole = positionSeconds.round();
    if (whole != playheadSecondsRx.value) playheadSecondsRx.value = whole;
  }

  void applyFilters({String? search}) {
    final s = search ?? searchController.text;
    List<Episode> base = episodeList.reversed.toList();
    if (!showFiller.value) {
      base = base.where((ep) => !ep.isFiller).toList();
    }
    if (s.isNotEmpty) {
      base = base.where((ep) => ep.order.toString().contains(s)).toList();
    }
    filteredEpisodes.assignAll(base);
  }

  void toggleFiller() {
    // What comes next depends on whether fillers are skipped: the card's
    // target was worked out for the list as it was.
    _upNext.waitForTap();
    showFiller.value = !showFiller.value;
    applyFilters();
    _updatePrevNext();
  }

  void scrollToTop() {
    if (scrollController.hasClients) {
      scrollController.animateTo(0,
          duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
    }
  }

  /// Brings the playing episode into view **inside the episode pane**.
  ///
  /// Pane-local on purpose. The previous version drove the page scroller, and
  /// getEpisodeInfo called it 300ms after scrollToTop -- so starting an episode
  /// scrolled to the player and then straight back down past it. Against the
  /// pane's own controller there is no page to move.
  ///
  /// The pane's list is the whole of its scroll view, so the row offset is just
  /// index x row height; no viewport measurement, and none of the infinite
  /// offsets that measurement used to produce.
  void scrollToCurrentEpisodeInPane({bool animate = true}) {
    final ep = currentPlayingEpisode.value;
    final position = episodePaneScrollController.hasClients
        ? episodePaneScrollController.position
        : null;
    if (ep == null || position == null) return;

    final idx = filteredEpisodes.indexWhere((e) => e.id == ep.id);
    if (idx == -1) return;

    // Every measurement in one place, and null for anything that is not a
    // usable number -- a NaN offset here is a fatal in the render tree that no
    // widget can catch. See paneScrollTarget.
    final target = paneScrollTarget(
      index: idx,
      rowHeight: kEpisodeRowHeight,
      viewport: position.viewportDimension,
      maxExtent: position.maxScrollExtent,
      pixels: position.pixels,
    );
    if (target == null) return;

    if (!animate) {
      episodePaneScrollController.jumpTo(target);
      return;
    }
    episodePaneScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
  }

  Future<void> _loadNextRelease() async {
    final ep = await _api.nextReleaseDate(mainAnime.japaneseTitle);
    if (ep != null) nextReleaseEpisodeDate.value = ep;
  }

  // ── Report a problem ───────────────────────────────────────────────────────

  /// Opens the report sheet for the episode on screen (ported from NooN).
  ///
  /// Reachable from the action card and from the "Still not playing?" hint.
  /// The card matters most: an episode with no servers hides the server
  /// pills, and that is exactly the episode worth hearing about.
  void openReportProblem() {
    final episode = currentPlayingEpisode.value;
    final link = episode?.episodeLink ?? '';
    if (episode == null || link.trim().isEmpty) {
      AppNotice.show(
          title: 'Report a problem',
          message: 'Pick an episode first.',
          icon: Icons.flag_outlined);
      return;
    }
    final title = shortAnimeDetail.title.trim().isNotEmpty
        ? shortAnimeDetail.title
        : mainAnime.title;
    final label = [
      title,
      if (episode.order != null) 'Episode ${episode.order}',
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    Get.bottomSheet(
      ReportProblemSheet(
        episodeLabel: label,
        onSend: (problem, note) =>
            _sendPlaybackReport(link, title, problem, note),
      ),
      isScrollControlled: true,
    );
  }

  /// Both catalogues go to the Hindi API's /playback/report. For a Sub/Dub
  /// title [episodeLink] is the anikoto episode id and the detail url its
  /// series id (see anikoto_source.dart); the server's embed url is in
  /// `serverId` either way, and the backend keeps only its host.
  Future<bool> _sendPlaybackReport(String episodeLink, String title,
      PlaybackProblem problem, String note) async {
    String? version;
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {
      // A report without a version is still a report.
    }
    final server = currentSelectedServer.value;
    final payload = playbackReportPayload(
      uid: FirebaseAuth.instance.currentUser?.uid ?? '',
      problem: problem,
      episodeLink: episodeLink,
      detailUrl: shortAnimeDetail.detailUrl,
      animeTitle: title,
      serverId: server.serverId,
      serverLabel: server.label,
      note: note,
      appVersion: version,
    );
    if (payload == null) return false;
    return _api.reportPlaybackProblem(payload);
  }

  // ── Offline download ────────────────────────────────────────────────────────

  final DownloadService downloads = Get.find<DownloadService>();

  /// True while getVideo + master fetch run for the picker sheet; the
  /// download button shows a spinner instead of double-firing.
  final preparingDownload = false.obs;

  DownloadItem? get currentEpisodeDownload {
    final link = currentPlayingEpisode.value?.episodeLink;
    if (link == null || link.isEmpty) return null;
    return downloads.itemFor(link);
  }

  /// Hindi: only fireplayer embeds expose the getVideo endpoint the
  /// downloader needs (abyss servers play in an iframe and cannot be
  /// downloaded). Sub/Dub: a server with the API's direct stream.
  bool get currentServerDownloadable =>
      serverDownloadable(currentSelectedServer.value,
          anikoto: _source.id == CatalogueId.anikoto);

  /// Opens the Downloads page over this one with the embed quieted.
  ///
  /// The webview kept playing — audibly — underneath the pushed page, because
  /// nothing ever paused it. WebView.onPause (what `pause()` maps to on
  /// Android) suspends media and JS; resumed when the route pops back.
  ///
  /// The screen is taken back then too. Downloads can open the offline
  /// player, and that page closes as the last player page would: the app's
  /// upright resting orientation, wakelock off. A download finishing while
  /// Downloads is on top gives the wakelock up as well. Nothing asked again
  /// for this page, so its stream could not be turned and the screen could
  /// sleep on it.
  Future<void> _openDownloadsOverPlayer() async {
    final wvc = webViewController;
    await quietWebViewCall(() => wvc?.pause());
    final native = nativePlayer.value;
    final nativeWasPlaying = native != null && !native.paused;
    if (nativeWasPlaying) await native.pause();
    await Get.toNamed(Routes.DOWNLOADS);
    unawaited(_takeScreenBack());
    if (nativeWasPlaying && nativePlayer.value == native) await native.play();
    // Same instance check: the webview can be rebuilt while we were away.
    if (webViewController == wvc) await quietWebViewCall(() => wvc?.resume());
  }

  /// Gives this page its screen and the wakelock again once a page pushed
  /// over it has closed.
  ///
  /// An offline player opened from Downloads rests the app when its route is
  /// disposed, which is after its closing transition. Two quick backs get
  /// here before that, and it would undo this a moment later, so it is
  /// waited for: playingKey is set for exactly as long as one is open. The
  /// wait is bounded in case one is open for another reason.
  ///
  /// Not for a page that closed underneath: its onClose rested the app, and
  /// the rest of the app stays upright.
  Future<void> _takeScreenBack() async {
    for (var i = 0; i < 20 && downloads.playingKey != null && !isClosed; i++) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    if (isClosed) return;
    _applyOwnScreen();
    WakelockPlus.enable();
  }

  /// The tap target for the watch-page download bar:
  /// - in-flight or finished → open the Downloads page,
  /// - paused/failed → resume without re-gating (the ad was already watched
  ///   when the download was first started),
  /// - nothing yet → start the gated flow.
  void onDownloadBarTap() {
    final item = currentEpisodeDownload;
    if (item != null) {
      switch (item.status) {
        case DownloadStatus.done:
        case DownloadStatus.queued:
        case DownloadStatus.fetching:
        case DownloadStatus.downloading:
          _openDownloadsOverPlayer();
          return;
        case DownloadStatus.paused:
        case DownloadStatus.failed:
          downloads.resume(item.key);
          return;
      }
    }
    onDownloadPressed();
  }

  Future<void> onDownloadPressed() async {
    if (preparingDownload.value) return;
    // While an episode is being started the row that is lit and the server
    // that is selected can belong to two different episodes -- the same
    // window onServerSelected is shut for. A download begun in it would save
    // the previous episode's video under this one's name.
    if (_startingEpisode) return;
    final episode = currentPlayingEpisode.value;
    if (episode == null) {
      AppNotice.show(
          title: 'Downloads',
          message: 'Pick an episode first.',
          icon: Icons.download_rounded);
      return;
    }
    final server = currentSelectedServer.value;
    final embedUrl = server.serverId;
    final anikoto = _source.id == CatalogueId.anikoto;
    if (!serverDownloadable(server, anikoto: anikoto)) {
      AppNotice.show(
          title: 'Downloads',
          message: "This server can't be downloaded — try another server.",
          icon: Icons.download_rounded);
      return;
    }
    final existing = currentEpisodeDownload;
    if (existing != null) {
      switch (existing.status) {
        case DownloadStatus.done:
          AppNotice.show(
              title: 'Downloads',
              message: 'Already downloaded — find it on the Downloads page.',
              icon: Icons.download_done_rounded);
          return;
        case DownloadStatus.queued:
        case DownloadStatus.fetching:
        case DownloadStatus.downloading:
          _openDownloadsOverPlayer();
          return;
        case DownloadStatus.paused:
        case DownloadStatus.failed:
          // Fall through to the normal flow; enqueue resumes from disk.
          break;
      }
    }

    // The host is asked for the file BEFORE the viewer is asked for an ad.
    // The other way round, a server that was listed but had dropped the file
    // cost a free viewer a whole video to find out. Nobody waits longer for
    // it: the same request used to run after the ad, behind the same spinner
    // on the tile.
    preparingDownload.value = true;
    // Whether the viewer is still on [episode] once the probe answers. The
    // probe does not block the page: an answer for an episode they walked
    // away from -- a notice, an unlock prompt -- would land on top of
    // whatever they are doing now.
    bool stillHere() {
      final showing = currentPlayingEpisode.value;
      return !isClosed &&
          showing != null &&
          sameStoredEpisode(showing, episode);
    }

    final ({HlsMaster master, double durationSeconds}) probe;
    try {
      probe = anikoto
          ? await downloads.probeAnikoto(server)
          : await downloads.probe(embedUrl);
    } on UnsupportedPlaylist {
      if (stillHere()) {
        AppNotice.show(
            title: 'Downloads',
            message: "This episode can't be downloaded from this server.",
            icon: Icons.download_rounded);
      }
      return;
    } catch (_) {
      if (stillHere()) {
        AppNotice.show(
            title: 'Downloads',
            message: 'Could not reach the video server. Try again in a moment.',
            icon: Icons.download_rounded);
      }
      return;
    } finally {
      preparingDownload.value = false;
    }

    if (!stillHere()) return;

    if (!await _gateDownloadWithAdOrVip()) return;

    Get.bottomSheet(
      DownloadPickerSheet(
        master: probe.master,
        durationSeconds: probe.durationSeconds,
        // A Sub/Dub stream has one audio track, the server's group.
        fixedAudio: anikoto ? anikotoAudioName(server.type) : null,
        note: anikoto ? anikotoDownloadNote(server) : null,
        onConfirm: (variant, audio) =>
            _startDownload(episode, server, variant, audio, anikoto: anikoto),
      ),
      isScrollControlled: true,
    );
  }

  Future<void> _startDownload(
      Episode episode, Server server, HlsVariant variant, HlsAudio? audio,
      {required bool anikoto}) async {
    final link = episode.episodeLink ?? '';
    final se = seasonEpisodeFromPath(link);
    final manifest = anikoto
        ? DownloadManifest.anikoto(
            server: server, episodeId: link, resolution: variantLabel(variant))
        : DownloadManifest(
            embedUrl: server.serverId,
            referer: hindiReferer,
            resolution: variant.name ?? '',
            audioLang: audio?.lang ?? '',
            audioName: audio?.name ?? '',
          );
    final item = DownloadItem(
      key: downloadKeyFromEpisodeLink(link),
      animeTitle: shortAnimeDetail.title,
      animeDetailUrl: shortAnimeDetail.detailUrl,
      posterUrl: shortAnimeDetail.imageUrl,
      episodeTitle: episode.title ?? '',
      episodeLink: link,
      season: se?.season,
      episodeNumber: se?.episode ?? episode.order,
      resolution: anikoto
          ? variantLabel(variant)
          : variant.name ?? variant.resolution ?? '',
      audioName: anikoto ? manifest.audioName : audio?.name ?? '',
      audioLang: audio?.lang ?? '',
      totalBytes: 0,
      videoSegmentCount: 0,
      audioSegmentCount: 0,
      status: DownloadStatus.queued,
      createdAt: DateTime.now(),
      isAdult: adultTitleKnown(
          isAdult: mainAnime.isAdult, path: shortAnimeDetail.detailUrl),
    );
    await downloads.enqueue(item: item, manifest: manifest);
    AppNotice.show(
        title: 'Downloading',
        message: 'Added to Downloads. Keep the app open while it finishes.',
        icon: Icons.download_rounded);
  }

  /// The download gate, shared with the offline player's episode drawer —
  /// rules live in download_gate.dart so entry points cannot drift.
  Future<bool> _gateDownloadWithAdOrVip() => gateDownloadWithAdOrVip(ads: _ads);

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _adultModeWorker?.dispose();
    _adultTitlesWorker?.dispose();
    // Whatever the timer was still holding: the position must be on disk
    // when the page is gone.
    _global.saveProgressBar();
    // Not wired through this route's own GetPage binding (WatchPartyBinding
    // is invoked by hand in onInit, only when a party is present), so GetX's
    // normal route-based disposal never reaches it -- it has to be deleted
    // here, or leaving the page mid-party would leak a live poll timer.
    _partyRoomWorker?.dispose();
    final leavingParty = party.value;
    if (leavingParty != null) {
      // Leaving the page mid-party is leaving the party (the controller
      // delete below fires the server-side leave): the join pass goes with
      // it, so re-joining costs another ad.
      PartyPasses.revoke(leavingParty.partyId);
      if (Get.isRegistered<WatchPartyController>()) {
        Get.delete<WatchPartyController>();
      }
    }
    searchController.dispose();
    scrollController.dispose();
    episodePaneScrollController.dispose();
    _chromeTimer?.cancel();
    _upNext.dispose();
    _planRequest++;
    releaseNativePlayer();
    // Leaving the page while the player was filling the window would otherwise
    // strand the whole app in immersive mode, with no status bar anywhere.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    // Restore the app's resting policy. This used to re-enable every
    // orientation unconditionally, which is how leaving the player left the
    // whole app -- home included -- free to rotate into layouts never designed
    // for it.
    applyRestingOrientation();
    if (shouldReleaseWakelockOnPlayerClose(
        downloadActive: downloads.isDownloadActive)) {
      WakelockPlus.disable();
    }
    SecureScreen.release();
    CastService.to.detachHost(this);
    unawaited(CastService.to.discover(false));
    super.onClose();
  }

  // ── Google Cast ───────────────────────────────────────────────────────────
  //
  // While a cast session is live, the watch page plays to the TV instead of
  // the phone: every episode, server or Sub/Dub change still goes through
  // getEpisodeLink, which hands the resolved stream to [_castPlan] in place of
  // the phone's player. Next episode, auto-advance and the up-next card are
  // the page's own.

  CastService get _cast => CastService.to;

  /// Whether the TV, not this phone, plays the episode on screen.
  bool get castingHere => _cast.connected && identical(_cast.host, this);

  /// Episodes already paid for with the one ad per cast (by link): switching
  /// server, quality or audio on the same episode costs nothing more.

  /// Servers of this episode the TV was already sent to without success, so
  /// the fallback to the next castable server cannot go round in circles.
  final Set<String> _castTried = {};
  String _castTriedFor = '';

  /// The intro/outro auto-skip on the TV fires once per range.
  final Set<int> _castSkipped = {};

  @override
  void castSessionStarted() {
    if (isClosed) return;
    // The phone's own player stops: from here the TV plays.
    releaseNativePlayer();
    final server = currentSelectedServer.value;
    if (currentPlayingEpisode.value == null || server.serverId.isEmpty) return;
    loadingVideo.value = true;
    getEpisodeLink(server).then((_) => loadingVideo.value = false);
  }

  /// This page opened while the TV was already playing: its first stream
  /// may be the one on the TV (see [_castPlan]).
  bool _castAdopt = false;

  /// Whether a TV was picked from this page and has not answered yet: the
  /// player area shows the connecting card (see `PlayerSurface`).
  bool get castStarting => _cast.starting && identical(_cast.host, this);

  @override
  Future<bool> castBeforeConnect() async {
    // A device was picked: the phone stops playing at once, so the episode
    // is not running on while the TV connects (the TV takes over from
    // where the phone stopped).
    final native = nativePlayer.value;
    final nativeWasPlaying = native != null && !native.paused;
    final webWasPlaying = native == null && !isPaused.value;
    if (nativeWasPlaying) {
      await native.pause();
    } else if (webWasPlaying) {
      await pause();
    }
    Future<void> carryOn() async {
      if (isClosed) return;
      if (nativeWasPlaying && nativePlayer.value == native) {
        await native.play();
      } else if (webWasPlaying && nativePlayer.value == null) {
        await play();
      }
    }

    final key = currentPlayingEpisode.value?.episodeLink ?? '';
    if (key.isEmpty || _cast.adPaid(key)) return true;
    if (!await gateCastWithAdOrVip(ads: _ads)) {
      // Not casting after all: the phone carries on as it was.
      await carryOn();
      return false;
    }
    if (isClosed) return false;
    _cast.markAdPaid(key);
    return true;
  }

  @override
  void castSessionEnded(Duration at) {
    // A cast stopped because 18+ mode went off on an 18+ title is not
    // carried on here: this page is closing for the same reason.
    if (isClosed || _adultLocked) return;
    _castSkipped.clear();
    // Carry on, on the phone, from where the TV was.
    if (at > Duration.zero) playheadSecondsRx.value = at.inSeconds;
    final server = currentSelectedServer.value;
    if (currentPlayingEpisode.value == null || server.serverId.isEmpty) return;
    loadingVideo.value = true;
    getEpisodeLink(server).then((_) => loadingVideo.value = false);
  }

  @override
  void castEpisodeFinished() {
    if (isClosed) return;
    _global.saveProgressBar();
    final next = nextUp;
    if (next == null) return;
    if (_cast.autoPlayNext.value) {
      // The viewer asked for it on the remote: straight on to the next
      // episode on the TV (its cast ad, if any, is asked here).
      unawaited(playUpNext(next));
    } else {
      onEpisodeFinished();
      _upNext.waitForTap();
    }
  }

  @override
  void castProgress(Duration position, Duration duration) {
    if (isClosed || duration <= Duration.zero) return;
    updateWatchProgress(position.inMilliseconds / duration.inMilliseconds,
        positionSeconds: position.inMilliseconds / 1000.0);
    if (!autoSkip.value) return;
    final info = currentPlayEpisodeInfo.value;
    final skip = skipAt(position, info.intro, info.outro);
    if (skip != null && _castSkipped.add(skip.to)) {
      unawaited(_cast.seekTo(Duration(seconds: skip.to)));
      noteAutoSkipped(skip.kind == SkipKind.intro ? 'Intro' : 'Outro');
    }
  }

  @override
  void castLoadFailed(String message) {
    if (isClosed) return;
    _castFallback(currentSelectedServer.value, message);
  }

  /// [server] could not be cast: moves to the next castable server of the
  /// episode not yet tried, or says so.
  void _castFallback(Server server, String message) {
    _castTried.add(server.id);
    final info = currentPlayEpisodeInfo.value;
    final next = [
      ...info.subServers,
      ...info.dubServers,
      ...info.rawServers,
    ].firstWhereOrNull((s) => serverCastable(s) && !_castTried.contains(s.id));
    if (next != null) {
      AppNotice.show(
        title: 'Trying another server',
        message:
            '${server.label} could not be cast. Switching to ${next.label}.',
        icon: Icons.cast_rounded,
      );
      onServerSelected(next);
      return;
    }
    loadingVideo.value = false;
    AppNotice.show(
      title: "Can't cast this episode",
      message: message,
      icon: Icons.cast_rounded,
    );
  }

  /// Sends [plan] (the resolved stream of [server]) to the TV, after the one
  /// ad per cast episode.
  Future<void> _castPlan(PlaybackPlan plan, Server server,
      {required bool Function() stillCurrent}) async {
    final episode = currentPlayingEpisode.value;
    final key = episode?.episodeLink ?? '';
    if (key != _castTriedFor) {
      _castTriedFor = key;
      _castTried.clear();
      _castSkipped.clear();
    }
    if (plan is! NativePlan) {
      _castFallback(
          server, "This episode's servers can only play on the phone.");
      return;
    }
    // Back on the page of the episode the TV is already playing (from Home,
    // or the remote's "Open episode"): take it over as it is.
    // Only the page's first stream: a server or Sub/Dub change after that
    // is the same episode and must reach the TV.
    final adopt = _castAdopt;
    _castAdopt = false;
    if (adopt && _cast.isOnTv(key)) {
      loadingVideo.value = false;
      return;
    }
    // One ad per episode, remembered for a while across restarts.
    if (!_cast.adPaid(key)) {
      if (!await _cast.duringAd(() => gateCastWithAdOrVip(ads: _ads))) {
        return;
      }
      if (!stillCurrent()) return;
      _cast.markAdPaid(key);
      // The TV dropped during the ad and is being reconnected: the new
      // session puts the episode on it.
      if (!_cast.connected) return;
    }
    final next = nextUp?.episode;
    final last = _cast.lastCast.value;
    var startAt = Duration(seconds: playheadSecondsRx.value);
    // Resuming after a restart: the TV's own spot, if it is further on.
    if (last != null &&
        last.episodeKey == key &&
        last.freshAt(DateTime.now()) &&
        last.position > startAt) {
      startAt = last.position;
    }
    final box = GetStorage();
    final prefs = NativePlayerPrefs.load(box);
    final info = currentPlayEpisodeInfo.value;
    try {
      await _cast.load(
        CastMedia(
          plan: plan.forCast,
          title: mainAnime.title,
          series: mainAnime.title,
          episodeLabel: formatEpisodeLine(episode) ?? '',
          poster: shortAnimeDetail.imageUrl,
          episodeKey: key,
          intro: info.intro,
          outro: info.outro,
          nextPath: (next?.episodeLink ?? '').toSiteRelativePath(),
          nextLabel: next?.order == null ? '' : 'E${next!.order}',
          titlePath: shortAnimeDetail.detailUrl,
          isAdult: mainAnime.isAdult,
        ),
        startAt: startAt,
        subtitlePref: prefs.subtitle,
        rate: prefs.speed,
      );
    } on CastLoadError catch (e) {
      if (!stillCurrent()) return;
      if (e.message.contains('Wi-Fi')) {
        AppNotice.show(
            title: "Can't cast", message: e.message, icon: Icons.wifi_off);
        return;
      }
      _castFallback(server, e.message);
    }
  }
}
