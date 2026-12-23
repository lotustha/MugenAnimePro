import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/crash_reporting.dart';

import '../../../data/storage_service_provider.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart'
    show kCommentsLockedNoticeMessage;
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/related_mix.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/offline/offline_mode_service.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart'
    show resumeTargetIn, watchedKeysOf, isEpisodeWatched;
import 'package:suraj_anime/app/views/views/rating_controls.dart'
    show applyOptimisticVote, ratingTargetId;

/// The three sections of the detail page, in the segmented control's order.
enum DetailTab { overview, episodes, reviews }

/// "Play S1 · Ep 1" / "Resume S2 · Ep 5" for the action row: what the Play
/// button will start. [season] is left out for a title without seasons
/// (Sub/Dub lists its episodes directly); plain "Play" until the episodes
/// are known.
String detailPlayLabel(
    {Episode? target, required bool resume, String? season}) {
  if (target == null || target.order == null) return 'Play';
  final s = (season ?? '').trim();
  return '${resume ? 'Resume' : 'Play'} '
      '${s.isEmpty ? '' : 'S$s · '}Ep ${target.order}';
}

/// The Episodes tab's rows: [all] in the catalogue's order, ascending or not,
/// fillers dropped when [showFiller] is off, and narrowed to episode numbers
/// containing [query] (the jump field), as the watch page's list filters.
List<Episode> detailVisibleEpisodes(
  List<Episode> all, {
  required String query,
  required bool ascending,
  required bool showFiller,
}) {
  final q = query.trim();
  final list = [
    for (final ep in all)
      if ((showFiller || !ep.isFiller) &&
          (q.isEmpty || '${ep.order ?? ''}'.contains(q)))
        ep,
  ];
  list.sort((a, b) => ascending
      ? (a.order ?? 0).compareTo(b.order ?? 0)
      : (b.order ?? 0).compareTo(a.order ?? 0));
  return list;
}

/// "Season 1 · Kazekage Rescue" for a season row: its number and, when the
/// catalogue gave it one, its name. A name that already says "Season ..."
/// is shown as it is.
String detailSeasonHeading(Season season, int index) {
  final number = (season.season ?? '').trim().isEmpty
      ? '${index + 1}'
      : season.season!.trim();
  final name = (season.title ?? '').trim();
  if (name.isEmpty) return 'Season $number';
  if (name.toLowerCase().startsWith('season')) return name;
  return 'Season $number · $name';
}

/// Said when a reply's thread could not be opened because nobody could say
/// whether its title is 18+: the tap is answered, and the way on is named.
const String kReplyThreadFailedTitle = 'Could not open that reply';
const String kReplyThreadFailedMessage =
    "Check your connection, then open the title's comments.";

/// A comment thread a page is asked to open over itself: what a tapped
/// reply notification is about.
class DetailCommentsIntent {
  const DetailCommentsIntent({
    required this.targetType,
    required this.targetId,
    required this.title,
    this.titlePath,
    this.page,
  });

  /// `anime` for the title's own thread, `episode` for one episode's.
  final String targetType;
  final String targetId;

  /// What the sheet is headed with.
  final String title;

  /// The detail path of the title the thread belongs to. Null means the
  /// title the page shows.
  final String? titlePath;

  /// The page that asked, so no other page on the same controller opens the
  /// thread in its place. Null means whichever page is on screen.
  final Object? page;

  /// This thread, as asked for by [page] for the title at [titlePath].
  DetailCommentsIntent askedBy(Object? page, {required String titlePath}) =>
      DetailCommentsIntent(
        targetType: targetType,
        targetId: targetId,
        title: title,
        titlePath: titlePath,
        page: page,
      );
}

/// Route arguments of a detail page that is opened to show a comment thread
/// as well: the title, and the thread. A page opened for the title alone is
/// handed the bare [SmallAnimeDetail], as always.
///
/// The thread is not opened by whoever pushes the page. The page's
/// controller opens it once the title's details have said it is not closed
/// to this viewer; an 18+ title with 18+ mode off just shows its locked
/// page.
class AnimeDetailArguments {
  const AnimeDetailArguments(this.anime, {this.openComments});

  final SmallAnimeDetail anime;
  final DetailCommentsIntent? openComments;
}

class AnimeDetailController extends GetxController {
  late Rx<SmallAnimeDetail> anime;
  final ApiServiceProvider apiServiceProvider = Get.find<ApiServiceProvider>();
  late ScrollController scrollController;
  RxList<Episode> episodeList = <Episode>[].obs;
  Rx<bool> isLoadingDetails = true.obs;
  RxList<Anime> favoriteList = <Anime>[].obs;
  RxList<Season> seasonList = <Season>[].obs;
  RxList<SmallAnimeDetail> recommendedList = <SmallAnimeDetail>[].obs;
  RxBool isFavorite = false.obs;
  late Rx<Anime> animeDetails;
  bool _openedWithoutArguments = false;
  RxList<SmallAnimeDetail> moreLikeThis = <SmallAnimeDetail>[].obs;
  RxBool moreLikeThisLoading = false.obs;
  Rx<Episode> nextReleaseEpisodeDate = Episode().obs;
  final LocalStorageService localStorageService =
      Get.find<LocalStorageService>();
  Rx<bool> isNotificationSubscribed = false.obs;

  // ── Page state ─────────────────────────────────────────────────────────────

  /// The segmented control's section.
  final selectedTab = DetailTab.overview.obs;

  /// The detail load failed: the page offers Retry in place of what it
  /// could not show.
  final loadFailed = false.obs;

  // ── Episodes (the Episodes tab and the Play label) ─────────────────────────

  final selectedSeason = Rxn<Season>();
  final episodesLoading = false.obs;
  final episodesFailed = false.obs;
  final episodeQuery = ''.obs;
  final episodesAscending = true.obs;
  final showFiller = true.obs;

  /// The paths of this title's episodes stored as watched.
  final watchedKeys = <String>{}.obs;

  /// Identifies the newest episode load; an older one that answers late is
  /// dropped (the viewer switched season meanwhile).
  int _episodeLoad = 0;

  // ── Rating and comments (header chip, Overview card, Reviews tab) ──────────

  final rating = const RatingSummary.empty().obs;

  /// Until the first answer: the header shows a placeholder chip, not
  /// "Not rated" that then turns into a score.
  final ratingLoading = true.obs;
  final ratingSubmitting = false.obs;
  final commentSummary = const CommentSummary().obs;
  final commentsLoading = true.obs;
  final comments = <AnimeComment>[].obs;
  final commentListLoading = false.obs;
  bool _commentListWanted = false;

  /// What ratings and comments of this title are keyed by: the detail path,
  /// not the title (sequels and dub/sub variants share a title string).
  String get targetId => ratingTargetId(anime.value.detailUrl);

  // ── 18+ lock ───────────────────────────────────────────────────────────────

  /// Whether the details have answered. Until they have, nobody knows if
  /// this title is 18+.
  bool _detailsAnswered = false;

  /// Whether the rating and the comment count have been asked for.
  bool _socialAsked = false;

  Worker? _adultModeWorker;

  /// The backend refused this title's comments for being 18+: the one way
  /// to learn it of a title whose details did not say so.
  final _commentsRefused = false.obs;

  /// Whether this title is 18+: its details said so, its path is already
  /// known to be, or the backend refused its comments for it. Follows all
  /// three when read in an Obx.
  bool get adult {
    AdultTitles.loaded?.revision.value;
    return _commentsRefused.value ||
        adultTitleKnown(
          isAdult: animeDetails.value.isAdult,
          path: anime.value.detailUrl,
        );
  }

  /// A comment call came back refused for the 18+ lock: the page closes,
  /// and nothing of the thread it may already hold is kept.
  void _onCommentsRefused() {
    _commentsRefused.value = true;
    // Asked again when the viewer unlocks (see the worker in onInit).
    _socialAsked = false;
    commentSummary.value = const CommentSummary();
    comments.clear();
    commentsLoading.value = false;
    commentListLoading.value = false;
  }

  // ── A thread asked for by a notification ───────────────────────────────────

  /// The thread this page was opened to show, until it has been decided.
  DetailCommentsIntent? _commentsIntent;

  /// The thread [onInit] took from the route arguments, so the page handing
  /// the same one over ([openCommentsWhenAllowed]) does not open it twice.
  DetailCommentsIntent? _intentFromRoute;

  /// The thread to open now. The page shows it and empties this.
  final commentsToOpen = Rxn<DetailCommentsIntent>();

  /// Whether this title's comments may be opened or asked for right now:
  /// with 18+ mode off, not before its details have said it is not 18+.
  bool get commentsMayOpen => _socialOpen;

  /// A page built on this controller asks for [intent]'s thread to be opened
  /// over it as soon as that is allowed. [of] is the title the thread
  /// belongs to, when the asker knows it (a reply notification).
  ///
  /// The binding keeps one controller while any detail page is open, so a
  /// page pushed over another one (the usual state while watching: home,
  /// detail, player) gets this controller as it is: [onInit] does not run
  /// again and never sees the new page's arguments. The page therefore
  /// hands its thread over itself. A reply tapped while a detail page is
  /// the page on screen has no new page at all, and is handed over by the
  /// notification itself, with no [page].
  ///
  ///  * the thread of the title on this controller: opens once the details
  ///    have answered and the title is not closed, at once when they have;
  ///  * the thread of another title: that title's details are asked first
  ///    (18+ mode off), and the thread opens only if it is not closed.
  ///
  /// Never opens a closed title's thread and never asks for the phone's lock.
  /// A tap for another title that opens nothing is still answered: a closed
  /// title with the locked notice, a title nobody could answer for with a
  /// notice saying so.
  void openCommentsWhenAllowed(
    DetailCommentsIntent intent, {
    SmallAnimeDetail? of,
    Object? page,
  }) {
    if (identical(intent, _intentFromRoute)) return;
    final path = of?.detailUrl ?? anime.value.detailUrl;
    final asked = intent.askedBy(page, titlePath: path);
    if (of != null &&
        adultTitleKey(path) != adultTitleKey(anime.value.detailUrl)) {
      unawaited(_openThreadOfOtherTitle(of, asked));
      return;
    }
    _commentsIntent = asked;
    _releaseCommentsIntent();
    if (_commentsIntent == null || isLoadingDetails.value) return;
    // Neither open nor about to be known: the details failed, so nothing
    // would decide it. The tap asks for them again, and the thread opens if
    // they come this time; if they do not, the page says so and the thread
    // waits for the page's own Retry (see [getAnimeDetails]).
    if (loadFailed.value) {
      retry();
    } else {
      _commentsIntent = null;
    }
  }

  /// The details of [title], a title other than the one on this controller;
  /// the fetch records an 18+ answer in the known set. Tests replace it.
  @visibleForTesting
  Future<Anime> fetchDetailsOf(SmallAnimeDetail title) async =>
      (await Get.find<Catalogue>().sourceFor(title).details(title.detailUrl))
          .anime;

  Future<void> _openThreadOfOtherTitle(
      SmallAnimeDetail title, DetailCommentsIntent intent) async {
    final path = title.detailUrl;
    if (adultTitleLocked(path: path)) return _sayThreadLocked(intent, path);
    if (!AdultMode.instance.isOn) {
      final Anime details;
      try {
        // Behind a spinner, and for a bounded time: the tap is seen to be
        // doing something, and its thread cannot open over whatever the
        // viewer has moved on to much later.
        details = await behindSpinner(
            fetchDetailsOf(title).timeout(kAdultGuardFetchTimeout));
      } catch (_) {
        // Not known whether it is 18+: nothing opens on a guess.
        AppNotice.show(
          title: kReplyThreadFailedTitle,
          message: kReplyThreadFailedMessage,
          icon: Icons.cloud_off_rounded,
        );
        return;
      }
      if (isClosed) return;
      if (adultTitleLocked(isAdult: details.isAdult, path: path)) {
        return _sayThreadLocked(intent, path);
      }
    }
    commentsToOpen.value = intent;
  }

  /// The thread of another title was asked for and that title is closed to
  /// this viewer: the locked notice, in place of a tap that does nothing.
  /// Nothing here asks for the phone's lock; "Unlock" on the notice does,
  /// and once the mode is on the thread opens after all, over whichever
  /// title page is on screen by then.
  void _sayThreadLocked(DetailCommentsIntent intent, String path) {
    showAdultLockedNotice(
      message: kCommentsLockedNoticeMessage,
      onUnlocked: () {
        if (isClosed) return;
        commentsToOpen.value = intent.askedBy(null, titlePath: path);
      },
    );
  }

  /// Decides the thread the page was opened for, once: it opens when the
  /// title is known not to be closed (18+ mode is on, or the details have
  /// answered and it is not 18+), and is dropped when the title is closed,
  /// which leaves the viewer on the locked page with its own "Unlock 18+".
  /// Until either is known it waits.
  void _releaseCommentsIntent() {
    final intent = _commentsIntent;
    if (intent == null) return;
    if (locked) {
      _commentsIntent = null;
      return;
    }
    if (!_socialOpen) return;
    _commentsIntent = null;
    commentsToOpen.value = intent;
  }

  /// Whether the page is closed to this viewer: an 18+ title while 18+ mode
  /// is off. Read in an Obx it follows the mode at once, so the page opens
  /// the moment the viewer unlocks and closes the moment they turn it off.
  bool get locked {
    final on = AdultMode.instance.enabled.value;
    return adult && !on;
  }

  /// Whether the rating and the comments of this title may be asked for.
  /// With 18+ mode on nothing is closed, so they are; with it off, only once
  /// the details have said the title is not 18+.
  bool get _socialOpen =>
      AdultMode.instance.isOn || (_detailsAnswered && !adult);

  /// Whether nothing is known about this title's rating and comments, and
  /// nothing will be until the viewer retries: the details failed with 18+
  /// mode off, so neither was ever asked for. The page then leaves them
  /// out, as it does what else it could not load. "Not rated" and "no
  /// comments yet" would be claims about a title nobody asked about.
  /// Follows the load and the mode when read in an Obx.
  bool get socialUnknown {
    final failed = loadFailed.value;
    final on = AdultMode.instance.enabled.value;
    return failed && !on && !_detailsAnswered;
  }

  /// Asks for the rating and the comment count, once, as soon as that is
  /// allowed; while it is not, the placeholders are taken down so nothing
  /// spins on a page that shows neither.
  void _loadSocialWhenOpen() {
    if (!_socialOpen) {
      ratingLoading.value = false;
      commentsLoading.value = false;
      commentListLoading.value = false;
      return;
    }
    if (_socialAsked) return;
    _socialAsked = true;
    ratingLoading.value = true;
    commentsLoading.value = true;
    loadRating();
    loadComments();
  }

  checkNotificationSubscription() {
    bool isSubscribed =
        localStorageService.isNotificationSubscribed(anime.value.title);
    isNotificationSubscribed.value = isSubscribed;
  }

  @override
  void onInit() {
    scrollController = ScrollController();
    // Android can restore this route after killing the process, and the home
    // feed can hand it something that is not an anime; either way `Get.arguments`
    // is not the SmallAnimeDetail this page needs, and casting it blind threw
    // `type 'Null' is not a subtype of type 'SmallAnimeDetail'` for 34 users a
    // day. Build one inert frame and let onReady navigate away, the same way
    // WatchAnimeController does.
    final route = Get.arguments;
    final args = route is AnimeDetailArguments ? route.anime : route;
    _commentsIntent =
        route is AnimeDetailArguments ? route.openComments : null;
    _intentFromRoute = _commentsIntent;
    _openedWithoutArguments = args is! SmallAnimeDetail;
    anime = (args is SmallAnimeDetail ? args : SmallAnimeDetail.empty()).obs;
    // Every field we do not know yet is empty, not a placeholder word. These
    // used to be the literal strings 'status', 'aired', 'quality', 'synopsis'
    // and so on, which the view rendered verbatim -- the loading page showed
    // rows reading "Status: status" until the real values snapped in. The
    // view's `if (anime.status != '')` guards now hide those rows instead, and
    // the skeleton stands in for them. Title and poster stay: they came from
    // the list item that was tapped, so they are real from the first frame.
    animeDetails = Anime(
            title: anime.value.title,
            japaneseTitle: '',
            imageUrl: anime.value.imageUrl,
            watchUrl: anime.value.imageUrl,
            ageRating: anime.value.ageRating ?? '',
            quality: '',
            subbedEpisodes: 0,
            dubbedEpisodes: 0,
            totalEpisodes: anime.value.subCount,
            type: '',
            duration: '',
            status: '',
            aired: '',
            premiered: '',
            malScore: 0,
            genres: [],
            studio: '',
            producers: [],
            synopsis: '',
            shareCount: 0,
            watch2getherUrl: '')
        .obs;
    if (!_openedWithoutArguments) {
      getAnimeDetails();
      isMyFavorite();
      checkNotificationSubscription();
      // With 18+ mode on nothing is closed: rating and comments load beside
      // the details as they always did. With it off they wait for the
      // details, which say whether this title may show them at all.
      if (AdultMode.instance.isOn) _loadSocialWhenOpen();
      // A thread asked for by a notification: at once with the mode on or
      // a title already known to be closed, else when the details answer.
      _releaseCommentsIntent();
      // Unlocked from this page (or from Settings on top of it): what was
      // held back loads now.
      _adultModeWorker = ever<bool>(AdultMode.instance.enabled, (on) {
        if (on) _loadSocialWhenOpen();
      });
    } else {
      isLoadingDetails.value = false;
    }
    super.onInit();
  }

  @override
  void onReady() {
    super.onReady();
    if (_openedWithoutArguments) {
      Get.offAllNamed(Routes.HOME_SCREEN);
      AppNotice.show(
        title: 'Could not reopen that title',
        message: 'Pick the anime again to carry on.',
        icon: Icons.refresh_rounded,
      );
    }
  }

  updateFavoriteAnimeDetails(SmallAnimeDetail anime) {
    localStorageService.updateFavoriteAnimeDetails(anime: anime);
  }

  /// Loads the full detail for [anime].
  ///
  /// Wrapped because it was not: when the API answered with anything other than
  /// the expected three-element list this threw, `isLoadingDetails` stayed true,
  /// and the page sat on its skeleton forever while Crashlytics logged a fatal.
  ///
  /// Clearing the flag falls back to what the tapped list item already gave us
  /// -- title and poster are real from the first frame, and the view hides the
  /// rows it has no value for. There is no retry on this page, so the notice
  /// says how to get one.
  getAnimeDetails() async {
    isLoadingDetails.value = true;
    loadFailed.value = false;
    try {
      await _loadAnimeDetails();
    } catch (error, stack) {
      isLoadingDetails.value = false;
      loadFailed.value = true;
      // Still unknown whether this title is 18+: its rating and comments
      // stay unasked, and their placeholders come down. A thread asked for
      // by a notification is not opened on a guess either, and is not
      // forgotten: it stays for Retry ([retry]), whose answer opens it, or
      // drops it if the title turns out closed.
      _loadSocialWhenOpen();
      // Reported, because catching it hid it. The notice below blames the
      // connection, and the time it was wrong nobody could tell: a favourite
      // with an absolute detailUrl fetched the source site's html, the parser
      // threw, and all that surfaced was "Could not load this title". The
      // parser's message now says the payload was HTML and names the url --
      // worth nothing unless it reaches the dashboard.
      recordNonFatal(error, stack,
          what: 'AnimeDetailController.getAnimeDetails');
      AppNotice.show(
        title: 'Could not load this title',
        message: 'Check your connection, then open it again.',
        icon: Icons.cloud_off_rounded,
      );
    }
  }

  /// The detail payload as `[Anime, List<Season>, List<SmallAnimeDetail>]`;
  /// tests replace it.
  @visibleForTesting
  Future<List<dynamic>> fetchDetails() async => (await Get.find<Catalogue>()
          .sourceFor(anime.value)
          .details(anime.value.detailUrl))
      .toLegacyList();

  Future<void> _loadAnimeDetails() async {
    // By the item's own catalogue, not the mode on screen: a Hindi favourite
    // opened from My List while browsing Sub still loads from hindianime.
    var response = await fetchDetails();
    animeDetails.value = response[0];
    _detailsAnswered = true;
    _loadSocialWhenOpen();
    _releaseCommentsIntent();
    anime.value = SmallAnimeDetail(
        title: animeDetails.value.title,
        imageUrl: animeDetails.value.imageUrl,
        detailUrl: anime.value.detailUrl,
        source: anime.value.sourceId.key,
        subCount: animeDetails.value.subbedEpisodes,
        dubCount: animeDetails.value.dubbedEpisodes,
        type: animeDetails.value.type,
        ageRating: animeDetails.value.ageRating,
        episodeCount: animeDetails.value.totalEpisodes);
    updateFavoriteAnimeDetails(anime.value);
    // Genres only ever arrive here — favourites persist SmallAnimeDetail, which
    // has none. Recording them as titles are opened is what lets the
    // recommendation profile know what a favourite actually is.
    if (Get.isRegistered<RecommendationService>()) {
      Get.find<RecommendationService>()
          .noteGenres(anime.value.detailUrl, animeDetails.value.genres);
    }
    List<Season> list = response[1];

    seasonList.value = list
        .where((s) => !animeDetails.value.watchUrl.contains(s.link.toString()))
        .toList();
    recommendedList.value = response[2];
    // The other catalogue's side arrives after the page is up.
    unawaited(_mixInOtherCatalogue(
        List<SmallAnimeDetail>.from(response[2] as List)));
    nextEpisodeReleaseDate();
    isLoadingDetails.value = false;
    _initEpisodes();
  }

  /// Fetches the other catalogue's version of this show and its
  /// recommendations and alternates them into "More like this". Tests replace
  /// [fetchOtherRelated].
  @visibleForTesting
  Future<List<SmallAnimeDetail>> fetchOtherRelated() {
    if (!Get.isRegistered<Catalogue>()) return Future.value(const []);
    final other = anime.value.sourceId == CatalogueId.hindi
        ? CatalogueId.anikoto
        : CatalogueId.hindi;
    return otherCatalogueRelated(
        Get.find<Catalogue>().sourceById(other), animeDetails.value.title);
  }

  Future<void> _mixInOtherCatalogue(List<SmallAnimeDetail> own) async {
    final url = anime.value.detailUrl;
    final other = await fetchOtherRelated();
    // Gone, or already showing another title: drop the late answer.
    if (isClosed || anime.value.detailUrl != url || other.isEmpty) return;
    recommendedList.value =
        mixRelated(own, other, selfDetailUrl: url);
  }

  /// Retry from the page's error card. Offline, it says so instead.
  void retry() {
    if (OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet(
          'Connect to the internet to load this title.');
      return;
    }
    // The rating and the comments follow the details (see onInit); a retry
    // asks for them again.
    _socialAsked = false;
    // With 18+ mode off they are asked for only once the details answer.
    // Their placeholders go back up for that round trip: the failed page
    // left them out, and with the failure cleared the page would otherwise
    // read "Not rated" and "no comments yet" of a title nobody has asked
    // about. Whatever the details say takes them down again
    // ([_loadSocialWhenOpen]).
    if (!AdultMode.instance.isOn) {
      ratingLoading.value = true;
      commentsLoading.value = true;
    }
    getAnimeDetails();
    if (AdultMode.instance.isOn) _loadSocialWhenOpen();
    // The Reviews tab was opened on the failed page: its list waits again.
    if (_commentListWanted) loadCommentList();
  }

  // ── Episodes ──────────────────────────────────────────────────────────────

  /// Whether this title has something to play once its details are in: the
  /// same rule the Play button always had.
  bool get playable =>
      animeDetails.value.watchUrl != '' &&
      (seasonList.isNotEmpty || animeDetails.value.totalEpisodes > 0);

  /// The season the watch page would open: the one this viewer last picked
  /// (stored per title), else the first.
  void _initEpisodes() {
    if (seasonList.isEmpty) {
      selectedSeason.value = null;
    } else {
      Season? saved;
      try {
        saved = localStorageService.getSelectedSeason(anime.value);
      } catch (_) {
        saved = null;
      }
      selectedSeason.value = seasonList.firstWhereOrNull((s) =>
              saved != null &&
              s.season == saved.season &&
              s.link == saved.link) ??
          seasonList.first;
    }
    loadEpisodes();
  }

  /// Switches the Episodes tab to [season], and remembers it as the watch
  /// page does, so Play starts in the season on screen.
  void selectSeason(Season season) {
    if (identical(season, selectedSeason.value)) return;
    selectedSeason.value = season;
    try {
      localStorageService.setSelectedSeason(anime.value, season);
    } catch (_) {}
    episodeQuery.value = '';
    loadEpisodes();
  }

  /// The catalogue path the selected season's (or the title's) episodes are
  /// listed under -- the watch page's paths, so both lists match.
  String get _episodesPath {
    final season = selectedSeason.value;
    if (season != null) {
      return '/season?post-season=${season.season}&post-data=${season.link}';
    }
    return animeDetails.value.watchUrl.isNotEmpty
        ? animeDetails.value.watchUrl
        : anime.value.detailUrl;
  }

  /// Reaches the catalogue; tests replace it.
  @visibleForTesting
  Future<List<Episode>> fetchEpisodes(String path) =>
      Get.find<Catalogue>().sourceFor(anime.value).episodes(path);

  Future<void> loadEpisodes() async {
    final token = ++_episodeLoad;
    episodesLoading.value = true;
    episodesFailed.value = false;
    episodeList.clear();
    try {
      final list = await fetchEpisodes(_episodesPath);
      if (token != _episodeLoad || isClosed) return;
      refreshWatched();
      episodeList.assignAll(list);
    } catch (error, stack) {
      if (token != _episodeLoad || isClosed) return;
      episodesFailed.value = true;
      recordNonFatal(error, stack, what: 'AnimeDetailController.loadEpisodes');
    } finally {
      if (token == _episodeLoad && !isClosed) episodesLoading.value = false;
    }
  }

  /// Re-reads what is stored as watched: called on the way back from the
  /// watch page, which is where episodes get watched.
  void refreshWatched() {
    try {
      watchedKeys.assignAll(watchedKeysOf(
          localStorageService.getThisAnimeWatchedEpisodeList(anime.value)));
    } catch (_) {}
  }

  bool isWatched(Episode ep) => isEpisodeWatched(ep, watchedKeys);

  /// The episode Play starts: where the watch page resumes (the season's
  /// highest watched episode), else the season's first.
  Episode? get playTarget {
    if (episodeList.isEmpty) return null;
    return resumeTargetIn(episodeList, watchedKeys) ??
        episodeList.reduce((a, b) => (a.order ?? 0) <= (b.order ?? 0) ? a : b);
  }

  String get playLabel {
    final target = playTarget;
    return detailPlayLabel(
      target: target,
      resume: target != null && isWatched(target),
      season: seasonList.isEmpty ? null : selectedSeason.value?.season,
    );
  }

  List<Episode> get visibleEpisodes => detailVisibleEpisodes(
        episodeList,
        query: episodeQuery.value,
        ascending: episodesAscending.value,
        showFiller: showFiller.value,
      );

  bool get hasFillers => episodeList.any((e) => e.isFiller);

  // ── Tabs ──────────────────────────────────────────────────────────────────

  void selectTab(DetailTab tab) {
    selectedTab.value = tab;
    if (tab == DetailTab.reviews && !_commentListWanted) {
      _commentListWanted = true;
      loadCommentList();
    }
  }

  // ── Rating ────────────────────────────────────────────────────────────────

  Future<void> loadRating() async {
    final id = targetId;
    if (id.isEmpty || !_socialOpen || !Get.isRegistered<RatingService>()) {
      ratingLoading.value = false;
      return;
    }
    try {
      final summary = await Get.find<RatingService>()
          .summaryFor(targetType: 'anime', targetId: id);
      if (isClosed || id != targetId) return;
      rating.value = summary;
    } finally {
      if (!isClosed && id == targetId) ratingLoading.value = false;
    }
  }

  bool get _signedIn =>
      Get.isRegistered<CommentService>() &&
      Get.find<CommentService>().isSignedIn;

  /// A star tapped: shown at once, taken back if it did not save -- the
  /// rules RatingControls has always had.
  Future<void> rate(int score) async {
    if (!_signedIn) {
      AppNotice.show(
        title: 'Sign in to rate',
        message:
            'Ratings are saved to your account. Sign in from Settings to rate this anime.',
        icon: Icons.star_outline_rounded,
      );
      return;
    }
    if (OfflineModeService.noNetwork) {
      OfflineModeService.needsInternet('Connect to the internet to rate.');
      return;
    }
    if (ratingSubmitting.value || !Get.isRegistered<RatingService>()) return;
    final previous = rating.value;
    final id = targetId;
    rating.value = applyOptimisticVote(previous, score);
    ratingSubmitting.value = true;
    final saved = await Get.find<RatingService>()
        .rate(targetType: 'anime', targetId: id, score: score);
    if (isClosed) return;
    ratingSubmitting.value = false;
    rating.value = saved ?? previous;
    if (saved == null) {
      AppNotice.show(
        title: "Rating didn't save",
        message: 'Check your connection and tap a star again.',
        icon: Icons.wifi_off_rounded,
      );
    }
  }

  // ── Comments ──────────────────────────────────────────────────────────────

  Future<void> loadComments() async {
    final id = targetId;
    if (id.isEmpty || !_socialOpen || !Get.isRegistered<CommentService>()) {
      commentsLoading.value = false;
      commentListLoading.value = false;
      return;
    }
    final summary = await Get.find<CommentService>().summary(
        targetType: 'anime', targetId: id, titlePath: anime.value.detailUrl);
    if (isClosed || id != targetId) return;
    if (summary.locked) return _onCommentsRefused();
    commentSummary.value = summary;
    commentsLoading.value = false;
    if (_commentListWanted) loadCommentList();
  }

  /// The first page of comments, newest first, for the Reviews tab. Loaded
  /// the first time the tab is opened, not with the page.
  ///
  /// Asked for while the comments are still held back for the details (18+
  /// mode off), it loads nothing yet but shows the list as loading, so the
  /// tab is not an empty "no comments" for those round trips; the list
  /// follows the comment count once the details have said the title is
  /// open, and the placeholder comes down if they say it is not, or fail.
  Future<void> loadCommentList() async {
    final id = targetId;
    if (id.isEmpty || !Get.isRegistered<CommentService>()) {
      commentListLoading.value = false;
      return;
    }
    if (!_socialOpen) {
      commentListLoading.value =
          !_detailsAnswered && isLoadingDetails.value && !loadFailed.value;
      return;
    }
    commentListLoading.value = true;
    var refused = false;
    final list = await Get.find<CommentService>().list(
      targetType: 'anime',
      targetId: id,
      titlePath: anime.value.detailUrl,
      onLocked: () => refused = true,
    );
    if (isClosed || id != targetId) return;
    if (refused) return _onCommentsRefused();
    comments.assignAll(list);
    commentListLoading.value = false;
  }

  nextEpisodeReleaseDate() async {
    Episode? episode = await apiServiceProvider
        .nextReleaseDate(animeDetails.value.japaneseTitle);
    if (episode != null) {
      nextReleaseEpisodeDate.value = episode;
    }
  }

  isMyFavorite() {
    isFavorite.value = localStorageService.isAnimeInMyList(anime.value);
  }

  toggleFavorite() {
    localStorageService.toggleFavorite(anime.value);

    if (isFavorite.value) {
      AppNotice.show(
        title: "Favorite Removed",
        message: "${anime.value.title} removed from favorite.",
      );
    } else {
      AppNotice.show(
        title: "Favorite Added",
        message: "${anime.value.title} added to favorite.",
      );
    }
    isMyFavorite();
    checkNotificationSubscription();
  }

  @override
  void onClose() {
    _adultModeWorker?.dispose();
    // Dispose the scroll controller when the controller is removed
    scrollController.dispose();
    super.onClose();
  }

  void toggleNotification() {
    bool isSubscribed =
        localStorageService.isNotificationSubscribed(anime.value.title);

    if (isSubscribed) {
      localStorageService.removeNotificationSubscriptionList(anime.value.title);
      isNotificationSubscribed.value = false;
    } else {
      localStorageService.addNotificationSubscriptionList(anime.value.title);
      isNotificationSubscribed.value = true;
    }
    checkNotificationSubscription();
  }
}
