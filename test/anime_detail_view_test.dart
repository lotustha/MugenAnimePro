import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse, NotificationResponseType;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/api_service_provider.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart'
    show
        commentPushDetailArguments,
        handCommentPushToOpenDetailPage,
        kDetailPageRoute,
        notificationTapBackground;
import 'package:suraj_anime/app/data/offline/download_service.dart';
import 'package:suraj_anime/app/data/rating_service.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/download_item.dart';
import 'package:suraj_anime/app/model/episode.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_episodes.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_header.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_overview.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/kiro/detail_reviews.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/watch-anime/controllers/watch_anime_controller.dart'
    show WatchOpenIntent, watchOpenIntentOf;
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart'
    show adultLockedNoticeOverride;
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

import 'support/fake_device_lock.dart';
import 'support/storage_probe.dart';

// The detail page of the Kiro redesign ("Kiro — Naruto Shippuden
// (Compact)"): header card, action row, the three sections, and that none
// of it overflows on the phones and the text sizes it has to fit.

class _FakeApi extends GetxService implements ApiServiceProvider {
  @override
  Future<Episode?> nextReleaseDate(String? title) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage extends GetxService implements LocalStorageService {
  bool favourite = false;
  bool subscribed = false;
  Season? savedSeason;
  List<Episode> watched = [];

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) => favourite;
  @override
  void toggleFavorite(SmallAnimeDetail anime) => favourite = !favourite;
  @override
  bool isNotificationSubscribed(String animeTitle) => subscribed;
  @override
  void addNotificationSubscriptionList(String title) => subscribed = true;
  @override
  void removeNotificationSubscriptionList(String title) => subscribed = false;
  @override
  Season? getSelectedSeason(SmallAnimeDetail a) => savedSeason;
  @override
  void setSelectedSeason(SmallAnimeDetail a, Season value) =>
      savedSeason = value;
  @override
  List<Episode> getThisAnimeWatchedEpisodeList(SmallAnimeDetail a) => watched;
  @override
  void updateFavoriteAnimeDetails({required SmallAnimeDetail anime}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRatings extends GetxService implements RatingService {
  RatingSummary summary =
      const RatingSummary(average: 4.3, count: 2306, myScore: null);
  final rated = <int>[];
  int summaries = 0;

  @override
  Future<RatingSummary> summaryFor(
      {required String targetType, required String targetId}) async {
    summaries++;
    await _ratingsGate?.future;
    return summary;
  }

  @override
  Future<RatingSummary?> rate({
    required String targetType,
    required String targetId,
    required int score,
  }) async {
    rated.add(score);
    return RatingSummary(average: 4.3, count: 2307, myScore: score);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _comment = AnimeComment.fromJson({
  'id': 1,
  'uid': 'u1',
  'displayName': 'Kalpana Singh',
  'body': 'best anime',
  'createdAt': '2026-12-14 10:00:00',
  'targetType': 'anime',
  'targetId': '/series/naruto',
})!;

class _FakeComments extends GetxService implements CommentService {
  /// Every call that asks the server about this title's comments.
  int asked = 0;

  @override
  bool get isSignedIn => true;

  /// The backend refuses this title's comments for the 18+ lock.
  bool refuses = false;

  /// The title each call said the comments belong to.
  final paths = <String?>[];

  @override
  Future<CommentSummary> summary({
    required String targetType,
    required String targetId,
    String? titlePath,
  }) async {
    asked++;
    paths.add(titlePath);
    if (refuses) return const CommentSummary(locked: true);
    return CommentSummary(total: 264, latest: _comment);
  }

  @override
  Future<List<AnimeComment>> list({
    required String targetType,
    required String targetId,
    int page = 1,
    CommentSort sort = CommentSort.latest,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    asked++;
    paths.add(titlePath);
    if (refuses) {
      onLocked?.call();
      return const [];
    }
    return [_comment, _comment];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDownloads extends GetxService implements DownloadService {
  @override
  final items = <DownloadItem>[].obs;

  @override
  DownloadItem? itemFor(String episodeLink) {
    final key = downloadKeyFromEpisodeLink(episodeLink);
    return items.firstWhereOrNull((i) => i.key == key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _item = SmallAnimeDetail(
  title: 'Naruto Shippuden',
  imageUrl: '',
  detailUrl: '/series/naruto',
  subCount: 0,
  source: 'hindi',
);

Anime _details(
        {String title = 'Naruto Shippuden',
        int synopsisWords = 40,
        bool isAdult = false}) =>
    Anime(
      title: title,
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: '/watch/naruto',
      ageRating: 'PG-13',
      quality: 'HD',
      subbedEpisodes: 0,
      dubbedEpisodes: 0,
      totalEpisodes: 393,
      type: 'tv',
      duration: '23m',
      status: 'Finished',
      aired: 'Feb 15, 2007',
      premiered: 'Winter 2007',
      malScore: 8,
      genres: const ['Action', 'Adventure', 'Fantasy', 'Shounen'],
      studio: 'Pierrot',
      producers: const ['TV Tokyo', 'Aniplex'],
      synopsis: List.filled(synopsisWords, 'word').join(' '),
      shareCount: 0,
      watch2getherUrl: '',
      isAdult: isAdult,
    );

final _seasons = [
  Season(season: '1', title: 'Kazekage Rescue', link: 'naruto-s1'),
  Season(season: '2', title: 'Season 2', link: 'naruto-s2'),
];

List<Episode> _episodesOf(String season, int n) => [
      for (var i = 1; i <= n; i++)
        Episode(
          id: i,
          order: i,
          title: i == 1 ? 'Homecoming' : 'Episode $i',
          episodeLink: '/episode/naruto-shippuden-${season}x$i/',
          isFiller: i == 3,
        ),
    ];

/// Set to hold the rating (or the details) back until a test completes it.
Completer<void>? _ratingsGate;
Completer<void>? _detailsGate;

class _Controller extends AnimeDetailController {
  _Controller({this.details, this.fail = false});
  final Anime? details;
  bool fail;
  int detailCalls = 0;
  final paths = <String>[];

  /// The other titles whose details were asked for, and what they answer:
  /// 18+ or not, or nothing at all.
  final othersAsked = <String>[];
  bool otherIsAdult = false;
  bool otherFails = false;

  /// Set to hold another title's details back until a test completes it.
  Completer<void>? otherGate;

  @override
  Future<Anime> fetchDetailsOf(SmallAnimeDetail title) async {
    othersAsked.add(title.detailUrl);
    await otherGate?.future;
    if (otherFails) throw StateError('offline');
    return _details(isAdult: otherIsAdult);
  }

  @override
  Future<List<dynamic>> fetchDetails() async {
    detailCalls++;
    await _detailsGate?.future;
    if (fail) throw StateError('offline');
    return [
      details ?? _details(),
      _seasons,
      [
        for (var i = 0; i < 6; i++)
          SmallAnimeDetail(
            title: 'Rec $i',
            imageUrl: '',
            detailUrl: '/series/rec-$i',
            subCount: 12,
            dubCount: i.isEven ? 12 : 0,
            source: i < 3 ? 'anikoto' : 'hindi',
            type: 'tv',
          ),
      ],
    ];
  }

  @override
  Future<List<Episode>> fetchEpisodes(String path) async {
    paths.add(path);
    return _episodesOf(path.contains('naruto-s2') ? '2' : '1', 12);
  }
}

late _FakeStorage _storage;
late _FakeRatings _ratings;
late _FakeComments _comments;
late _FakeDownloads _downloads;
final _navigations = <List<dynamic>>[];
var _downloadsOpened = 0;
var _commentsOpened = 0;

/// The threads the page opened on its own (asked for by a notification).
final _threads = <DetailCommentsIntent>[];

/// The "this title is 18+" notices raised, each with what its Unlock runs
/// once the mode is on.
final _lockedNotices = <(String, VoidCallback?)>[];

/// [pushed] opens the page the way the app does, with `Get.to` over a home
/// page, so it is routed under the name every detail page has; otherwise it
/// is the app's first page.
Future<_Controller> _pump(
  WidgetTester t, {
  Size size = const Size(393, 852),
  double textScale = 1,
  Anime? details,
  bool fail = false,
  bool commentsRefused = false,
  DetailCommentsIntent? openComments,
  bool pushed = false,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  Get.put<ApiServiceProvider>(_FakeApi());
  _storage = _FakeStorage();
  Get.put<LocalStorageService>(_storage);
  _ratings = _FakeRatings();
  Get.put<RatingService>(_ratings);
  _comments = _FakeComments()..refuses = commentsRefused;
  Get.put<CommentService>(_comments);
  _downloads = _FakeDownloads();
  Get.put<DownloadService>(_downloads);
  Get.routing.args = openComments == null
      ? _item
      : AnimeDetailArguments(_item, openComments: openComments);
  final c = _Controller(details: details, fail: fail);
  Get.put<AnimeDetailController>(c);
  await t.pumpWidget(GetMaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: pushed
        ? const Scaffold(body: Text('home page'))
        : const AnimeDetailView(),
  ));
  if (pushed) {
    unawaited(Get.to<void>(() => const AnimeDetailView(), arguments: _item));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
  }
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
  return c;
}

Future<void> _tab(WidgetTester t, DetailTab tab) async {
  await t.tap(find.byKey(KiroDetailTabs.keyOf(tab)));
  await t.pump();
  await t.pump(const Duration(milliseconds: 200));
}

/// No layout error so far; the error's whole report when there is one.
void _expectClean(WidgetTester t, [String where = '']) {
  final e = t.takeException();
  expect(e, isNull,
      reason: '$where ${e is FlutterError ? e.toStringDeep() : e}');
}

Finder _textIn(Finder of, String text) =>
    find.descendant(of: of, matching: find.text(text));

void main() {
  setUp(() {
    _navigations.clear();
    _downloadsOpened = 0;
    _commentsOpened = 0;
    detailWatchNavigateOverride = (args) async => _navigations.add(args);
    detailOpenDownloadsOverride = () => _downloadsOpened++;
    detailOpenCommentsOverride = () => _commentsOpened++;
    _threads.clear();
    detailShowThreadOverride = _threads.add;
    _lockedNotices.clear();
    adultLockedNoticeOverride =
        (message, then) => _lockedNotices.add((message, then));
  });

  tearDown(() {
    detailWatchNavigateOverride = null;
    detailOpenDownloadsOverride = null;
    detailOpenCommentsOverride = null;
    detailShowThreadOverride = null;
    detailOpenRelatedOverride = null;
    detailOpenAdultSettingsOverride = null;
    adultLockedNoticeOverride = null;
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    DeviceLock.debugInstance = null;
    _ratingsGate = null;
    _detailsGate = null;
    Get.routing.args = null;
    Get.reset();
  });

  group('adult-content banner', () {
    late Map<String, Object?> flags;
    late AdultMode mode;
    var settingsOpened = 0;

    setUp(() {
      flags = {};
      mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
      AdultMode.debugInstance = mode;
      settingsOpened = 0;
      detailOpenAdultSettingsOverride = () => settingsOpened++;
    });

    final banner = find.byKey(AnimeDetailView.adultBannerKey);

    test('isAdult is read from the details, false when missing or malformed',
        () {
      Anime parse(Object? raw) => Anime.fromJson({
            'title': 't',
            if (raw != #missing) 'isAdult': raw,
          });
      expect(parse(true).isAdult, isTrue);
      expect(parse(1).isAdult, isTrue);
      expect(parse('true').isAdult, isTrue);
      expect(parse(#missing).isAdult, isFalse);
      expect(parse(false).isAdult, isFalse);
      expect(parse(null).isAdult, isFalse);
      expect(parse('yes please').isAdult, isFalse);
      expect(parse(const {'a': 1}).isAdult, isFalse);
      expect(Anime.fromJson(parse(true).toJson()).isAdult, isTrue);
    });

    testWidgets('hidden for a title that is not adult', (t) async {
      await _pump(t);
      expect(banner, findsNothing);
      expect(find.text(kAdultBannerTitle), findsNothing);
    });

    testWidgets('shown under the header, above the tabs, for an adult title',
        (t) async {
      mode.setEnabled(true);
      await _pump(t, details: _details(isAdult: true));
      _expectClean(t);
      expect(banner, findsOneWidget);
      expect(find.text(kAdultBannerTitle), findsOneWidget);
      final rect = t.getRect(banner);
      expect(rect.height, greaterThanOrEqualTo(44));
      expect(rect.bottom,
          lessThanOrEqualTo(t.getRect(find.byType(KiroDetailTabs)).top));
      expect(
          rect.top,
          greaterThanOrEqualTo(
              t.getRect(find.byType(KiroDetailSummary)).bottom));
    });

    testWidgets('the subline follows 18+ mode, live', (t) async {
      await _pump(t, details: _details(isAdult: true));
      expect(find.text(kAdultBannerOffLine), findsOneWidget);
      expect(find.text(kAdultBannerOnLine), findsNothing);

      mode.setEnabled(true);
      await t.pump();
      expect(find.text(kAdultBannerOnLine), findsOneWidget);
      expect(find.text(kAdultBannerOffLine), findsNothing);
    });

    testWidgets('a tap opens Settings at the 18+ switch', (t) async {
      await _pump(t, details: _details(isAdult: true));
      await t.tap(banner);
      await t.pump();
      expect(settingsOpened, 1);
    });

    testWidgets('large text: the banner does not overflow', (t) async {
      await _pump(t, details: _details(isAdult: true), textScale: 2);
      _expectClean(t);
      expect(banner, findsOneWidget);
    });

    test('with 18+ mode off the subline says the title is locked', () {
      expect(kAdultBannerOffLine, contains('locked while 18+ mode is off'));
    });
  });

  group('an 18+ title while 18+ mode is off', () {
    late Map<String, Object?> flags;
    late AdultMode mode;
    late FakeDeviceLock lock;

    setUpAll(() async {
      // Turning the mode on drops cached lists from the default box.
      useTempStorageDir('gs_detail_locked');
      await GetStorage.init();
    });

    setUp(() {
      flags = {};
      mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
      AdultMode.debugInstance = mode;
      AdultTitles.debugInstance = AdultTitles.memory(mode: mode);
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
    });

    final panel = find.byKey(AnimeDetailView.lockedPanelKey);
    final unlock = find.byKey(AdultLockedPanel.unlockKey);
    final banner = find.byKey(AnimeDetailView.adultBannerKey);

    void expectClosed() {
      expect(panel, findsOneWidget);
      expect(find.byKey(KiroDetailActions.playKey), findsNothing);
      expect(find.byKey(KiroDetailActions.downloadKey), findsNothing);
      expect(find.byType(KiroDetailTabs), findsNothing);
      expect(find.byType(KiroRateCard), findsNothing);
      expect(find.byKey(const ValueKey('detail-comment-preview')), findsNothing);
      expect(find.byType(KiroRatingChip), findsNothing);
      expect(find.text('Not rated'), findsNothing);
      expect(find.text('Homecoming'), findsNothing);
    }

    void expectOpen() {
      expect(panel, findsNothing);
      expect(find.byKey(KiroDetailActions.playKey), findsOneWidget);
      expect(find.byKey(KiroDetailActions.downloadKey), findsOneWidget);
      expect(find.byType(KiroDetailTabs), findsOneWidget);
      expect(find.byType(KiroRateCard), findsOneWidget);
    }

    testWidgets(
        'one locked panel stands in for Play, downloads, episodes, '
        'ratings and comments', (t) async {
      await _pump(t, details: _details(isAdult: true));
      _expectClean(t);
      expectClosed();
      expect(_textIn(panel, kAdultLockedTitle), findsOneWidget);
      expect(_textIn(panel, kAdultLockedBody), findsOneWidget);
      expect(_textIn(unlock, kAdultUnlockLabel), findsOneWidget);
      expect(t.getSize(unlock).height, greaterThanOrEqualTo(44));
      // What the title is stays readable, and it can still be saved.
      expect(find.byType(KiroDetailSummary), findsOneWidget);
      expect(find.byKey(KiroDetailActions.listKey), findsOneWidget);
      expect(find.text(kAdultBannerOffLine), findsOneWidget);
      expect(t.getRect(banner).bottom, lessThanOrEqualTo(t.getRect(panel).top));
      // Nothing was asked of the comments or the ratings.
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
      expect(find.text('4.3'), findsNothing);
      expect(_navigations, isEmpty);
    });

    testWidgets('the panel reads as a heading and an Unlock button',
        (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, details: _details(isAdult: true));
      expect(find.bySemanticsLabel('Unlock 18+ mode'), findsOneWidget);
      expect(
          t.getSemantics(find.text(kAdultLockedTitle)),
          matchesSemantics(label: kAdultLockedTitle, isHeader: true));
      handle.dispose();
    });

    testWidgets('a title the app already knows is 18+ is locked the same',
        (t) async {
      AdultTitles.instance.mark('/series/naruto', adult: true);
      await _pump(t);
      expectClosed();
      expect(banner, findsOneWidget);
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
    });

    testWidgets('with 18+ mode on the page is the usual one', (t) async {
      mode.setEnabled(true);
      await _pump(t, details: _details(isAdult: true));
      _expectClean(t);
      expectOpen();
      expect(find.text(kAdultBannerOnLine), findsOneWidget);
      expect(_comments.asked, greaterThan(0));
      expect(_ratings.summaries, 1);
    });

    testWidgets('turning 18+ mode off on an open page locks it', (t) async {
      mode.setEnabled(true);
      await _pump(t, details: _details(isAdult: true));
      expectOpen();
      mode.turnOff();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      _expectClean(t);
      expectClosed();
    });

    testWidgets(
        'Unlock 18+ asks the phone; once it confirms the page opens and '
        'the ratings and comments load', (t) async {
      await _pump(t, details: _details(isAdult: true));
      expectClosed();
      await t.tap(unlock);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(lock.prompts, 1);
      expect(mode.isOn, isTrue);
      _expectClean(t);
      expectOpen();
      expect(_ratings.summaries, 1);
      expect(_comments.asked, greaterThan(0));
      expect(find.text('4.3'), findsOneWidget);
      // AppNotice's timer.
      await t.pumpAndSettle(const Duration(seconds: 7));
    });

    testWidgets('the phone not confirming leaves the page locked', (t) async {
      lock.answer = DeviceLockResult.cancelled;
      await _pump(t, details: _details(isAdult: true));
      await t.tap(unlock);
      await t.pump();
      await t.pump();
      expect(lock.prompts, 1);
      expect(mode.isOn, isFalse);
      expectClosed();
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
    });

    testWidgets('while the phone is asking, a second tap asks nothing more',
        (t) async {
      lock.hold = Completer<void>();
      await _pump(t, details: _details(isAdult: true));
      await t.tap(unlock);
      await t.pump();
      await t.tap(unlock, warnIfMissed: false);
      await t.pump();
      expect(lock.prompts, 1);
      lock.answer = DeviceLockResult.cancelled;
      lock.hold!.complete();
      await t.pump();
      await t.pump();
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('360 wide at $scale: the locked page does not overflow',
          (t) async {
        await _pump(t,
            size: const Size(360, 800),
            textScale: scale,
            details: _details(isAdult: true));
        _expectClean(t, 'locked at $scale');
        // Large text pushes the panel under the fold; it is still there.
        await t.scrollUntilVisible(panel, 200);
        await t.ensureVisible(unlock);
        await t.pump();
        _expectClean(t, 'locked at $scale, scrolled');
        expect(t.getSize(unlock).height, greaterThanOrEqualTo(44));
      });
    }

    testWidgets(
        'the comments and ratings wait for the details: nothing is asked '
        'about a title before it is known not to be 18+', (t) async {
      _detailsGate = Completer<void>();
      await _pump(t);
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
      _detailsGate!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(_ratings.summaries, 1);
      expect(_comments.asked, greaterThan(0));
      expectOpen();
    });

    testWidgets(
        'the details answering 18+ after the wait: still nothing asked',
        (t) async {
      _detailsGate = Completer<void>();
      await _pump(t, details: _details(isAdult: true));
      expect(panel, findsNothing, reason: 'not known to be 18+ yet');
      _detailsGate!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expectClosed();
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
    });

    testWidgets('with 18+ mode on they load alongside the details',
        (t) async {
      mode.setEnabled(true);
      _detailsGate = Completer<void>();
      await _pump(t);
      expect(_ratings.summaries, 1);
      expect(_comments.asked, greaterThan(0));
      _detailsGate!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(_ratings.summaries, 1, reason: 'asked once, not again');
    });

    testWidgets(
        'the backend refusing the comments of a title whose details did not '
        'say 18+ locks the page, and nothing of them is shown', (t) async {
      await _pump(t, commentsRefused: true);
      _expectClean(t);
      expect(_comments.asked, greaterThan(0));
      expect(_comments.paths.toSet(), {'/series/naruto'},
          reason: 'the comments are asked for with their title');
      expectClosed();
      expect(find.text('264'), findsNothing);
      expect(banner, findsOneWidget);
    });

    testWidgets('unlocking that page asks for the comments again', (t) async {
      await _pump(t, commentsRefused: true);
      final before = _comments.asked;
      _comments.refuses = false;
      await t.tap(unlock);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(mode.isOn, isTrue);
      expectOpen();
      expect(_comments.asked, greaterThan(before));
      // AppNotice's timer.
      await t.pumpAndSettle(const Duration(seconds: 7));
    });

    group('opened by a reply notification', () {
      const intent = DetailCommentsIntent(
          targetType: 'episode',
          targetId: '/episode/naruto-shippuden-1x1/',
          title: 'Naruto Shippuden');

      testWidgets(
          'the thread waits for the details, then opens over the page '
          'of a title that is not 18+', (t) async {
        _detailsGate = Completer<void>();
        await _pump(t, openComments: intent);
        expect(_threads, isEmpty, reason: 'not known to be open yet');
        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, [intent]);
        expectOpen();
        expect(lock.prompts, 0);
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, hasLength(1), reason: 'opened once');
      });

      testWidgets(
          'an 18+ title: no thread, no prompt, just the locked page with '
          'its own Unlock', (t) async {
        await _pump(t, details: _details(isAdult: true), openComments: intent);
        expect(_threads, isEmpty);
        expect(lock.prompts, 0);
        expectClosed();
        expect(unlock, findsOneWidget);
        // Unlocking later opens the page, not the thread that was dropped.
        await t.tap(unlock);
        await t.pump();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expectOpen();
        expect(_threads, isEmpty);
        await t.pumpAndSettle(const Duration(seconds: 7));
      });

      testWidgets('a title already known to be 18+ is dropped at once',
          (t) async {
        AdultTitles.instance.mark('/series/naruto', adult: true);
        _detailsGate = Completer<void>();
        await _pump(t, openComments: intent);
        expect(_threads, isEmpty);
        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, isEmpty);
        expect(lock.prompts, 0);
        expectClosed();
      });

      testWidgets('with 18+ mode on the thread opens right away', (t) async {
        mode.setEnabled(true);
        _detailsGate = Completer<void>();
        await _pump(t, details: _details(isAdult: true), openComments: intent);
        expect(_threads, [intent]);
        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, hasLength(1));
      });

      testWidgets('details that never came: no thread', (t) async {
        await _pump(t, fail: true, openComments: intent);
        expect(_threads, isEmpty);
        expect(lock.prompts, 0);
        // AppNotice's timer.
        await t.pump(const Duration(seconds: 5));
      });

      testWidgets(
          'details that did not come the first time: Retry brings the '
          'thread the tap was for, once', (t) async {
        final c = await _pump(t, fail: true, openComments: intent);
        await t.pump(const Duration(seconds: 7));
        expect(_threads, isEmpty);

        c.fail = false;
        _detailsGate = Completer<void>();
        await t.tap(find.text('Retry'));
        await t.pump();
        expect(c.detailCalls, 2);
        expect(_threads, isEmpty, reason: 'nobody knows yet if it is 18+');

        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, [intent]);
        expectOpen();
        expect(lock.prompts, 0);
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, hasLength(1), reason: 'opened once');
      });

      testWidgets(
          'details that did not come the first time, of a title that turns '
          'out 18+: Retry shows the locked page and no thread', (t) async {
        final c = await _pump(t,
            fail: true, details: _details(isAdult: true), openComments: intent);
        await t.pump(const Duration(seconds: 7));

        c.fail = false;
        await t.tap(find.text('Retry'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expectClosed();
        expect(_threads, isEmpty);
        expect(lock.prompts, 0);

        // Unlocking later does not bring the old tap back.
        mode.setEnabled(true);
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expectOpen();
        expect(_threads, isEmpty);
      });

      testWidgets('an ordinary open of the page opens no thread', (t) async {
        await _pump(t);
        expect(_threads, isEmpty);
      });

      testWidgets(
          'released while another page covers this one, the thread opens '
          'when the page is back on top', (t) async {
        _detailsGate = Completer<void>();
        await _pump(t, openComments: intent);
        unawaited(Get.to<void>(() => const Scaffold(body: Text('cover'))));
        await t.pumpAndSettle();
        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, isEmpty, reason: 'not over a page it is not on');

        Get.key.currentState!.pop();
        await t.pumpAndSettle();
        expect(_threads, [intent]);
        await t.pump(const Duration(milliseconds: 300));
        expect(_threads, hasLength(1));
      });

      // The binding keeps one controller while a detail page is open: a
      // page pushed by a notification over the watch page (home, detail,
      // player) is built on the controller that is already there, whose
      // onInit never sees the new page's arguments.
      group('on a controller that another detail page already uses', () {
        final other = SmallAnimeDetail(
            title: 'Bleach',
            imageUrl: '',
            detailUrl: '/series/bleach',
            subCount: 0,
            source: 'hindi');

        Future<void> push(WidgetTester t, SmallAnimeDetail title) async {
          unawaited(Get.to<void>(() => const AnimeDetailView(),
              arguments: AnimeDetailArguments(title, openComments: intent)));
          await t.pump();
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
        }

        testWidgets('a reply on the same title: its thread opens, once',
            (t) async {
          final c = await _pump(t);
          expect(_threads, isEmpty);
          await push(t, _item);

          expect(_threads, hasLength(1));
          expect(_threads.single.targetType, intent.targetType);
          expect(_threads.single.targetId, intent.targetId);
          expect(_threads.single.titlePath, '/series/naruto');
          expect(c.othersAsked, isEmpty, reason: 'already known not 18+');
          expect(c.detailCalls, 1);
          expect(lock.prompts, 0);
        });

        testWidgets('the same title, locked: no thread and no prompt',
            (t) async {
          await _pump(t, details: _details(isAdult: true));
          await push(t, _item);
          expect(_threads, isEmpty);
          expect(lock.prompts, 0);
        });

        testWidgets(
            'a reply on another title: that title is asked about first, '
            'and its thread opens under its own path', (t) async {
          final c = await _pump(t);
          await push(t, other);

          expect(c.othersAsked, ['/series/bleach']);
          expect(_threads, hasLength(1));
          expect(_threads.single.targetId, intent.targetId);
          expect(_threads.single.titlePath, '/series/bleach');
          expect(lock.prompts, 0);
        });

        testWidgets(
            'another title that is 18+: no thread and no prompt, the '
            'viewer is told it is locked', (t) async {
          final c = await _pump(t);
          c.otherIsAdult = true;
          await push(t, other);
          expect(c.othersAsked, ['/series/bleach']);
          expect(_threads, isEmpty);
          expect(lock.prompts, 0);
          expect(_lockedNotices.single.$1, kCommentsLockedNoticeMessage);
        });

        testWidgets('another title already known to be 18+ is not even asked',
            (t) async {
          final c = await _pump(t);
          AdultTitles.instance.mark('/series/bleach', adult: true);
          await push(t, other);
          expect(c.othersAsked, isEmpty);
          expect(_threads, isEmpty);
          expect(_lockedNotices, hasLength(1));
        });

        testWidgets(
            'another title whose details do not come: no thread, and the '
            'viewer is told the reply could not be opened', (t) async {
          final c = await _pump(t);
          c.otherFails = true;
          await push(t, other);
          expect(c.othersAsked, hasLength(1));
          expect(_threads, isEmpty);
          expect(find.text(kReplyThreadFailedTitle), findsOneWidget);
          expect(_lockedNotices, isEmpty);
          // AppNotice's timer.
          await t.pump(const Duration(seconds: 5));
        });

        testWidgets('with 18+ mode on another title opens at once, unasked',
            (t) async {
          mode.setEnabled(true);
          final c = await _pump(t);
          c.otherIsAdult = true;
          await push(t, other);
          expect(c.othersAsked, isEmpty);
          expect(_threads.single.titlePath, '/series/bleach');
        });
      });

      // A second copy of the route that is on top is never pushed, so a
      // reply tapped on a title's page has no new page to open its thread:
      // the notification hands it to the page that is there.
      group('tapped while a title\'s page is the page on screen', () {
        const episode = '/episode/naruto-shippuden-1x4/';
        final other = SmallAnimeDetail(
            title: 'Bleach',
            imageUrl: '',
            detailUrl: '/series/bleach',
            subCount: 0,
            source: 'hindi');

        Map<String, dynamic> reply(SmallAnimeDetail title) => {
              'type': 'comment_reply',
              'title': title.title,
              'detailUrl': title.detailUrl,
              'targetType': 'episode',
              'targetId': episode,
            };

        /// The tap, as the tray hands it to the app.
        Future<void> tap(WidgetTester t, SmallAnimeDetail title) async {
          notificationTapBackground(NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: jsonEncode(reply(title)),
          ));
          await t.pump();
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
        }

        /// The same reply, handed over as if a detail page were on top.
        bool hand(SmallAnimeDetail title, {String route = kDetailPageRoute}) =>
            handCommentPushToOpenDetailPage(
                commentPushDetailArguments(title, reply(title),
                    openSheet: true),
                currentRoute: route);

        testWidgets('a detail page is routed under the name looked for',
            (t) async {
          await _pump(t, pushed: true);
          expect(Get.currentRoute, kDetailPageRoute);
        });

        testWidgets(
            'a reply on the title that is open: its thread opens over the '
            'page that is there, and no second page is pushed', (t) async {
          final c = await _pump(t, pushed: true);
          await tap(t, _item);

          expect(_threads, hasLength(1));
          expect(_threads.single.targetType, 'episode');
          expect(_threads.single.targetId, episode);
          expect(_threads.single.titlePath, '/series/naruto');
          expect(find.byType(AnimeDetailView), findsOneWidget);
          expect(c.othersAsked, isEmpty);
          expect(c.detailCalls, 1);
          expect(lock.prompts, 0);
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, hasLength(1), reason: 'opened once');
        });

        testWidgets('the title that is open, locked: no thread, no prompt',
            (t) async {
          await _pump(t, pushed: true, details: _details(isAdult: true));
          await tap(t, _item);
          expect(_threads, isEmpty);
          expect(lock.prompts, 0);
          expectClosed();
        });

        testWidgets(
            'tapped before the open title\'s details have answered: the '
            'thread opens when they say it is not 18+', (t) async {
          _detailsGate = Completer<void>();
          await _pump(t, pushed: true);
          await tap(t, _item);
          expect(_threads, isEmpty);
          _detailsGate!.complete();
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, hasLength(1));
        });

        testWidgets(
            'the open title\'s details had failed: the tap asks for them '
            'again, and the thread opens when they come', (t) async {
          final c = await _pump(t, pushed: true, fail: true);
          await t.pump(const Duration(seconds: 7));
          c.fail = false;
          await tap(t, _item);
          expect(c.detailCalls, 2);
          expect(_threads, hasLength(1));
          expect(_threads.single.targetId, episode);
        });

        testWidgets(
            'the open title\'s details fail again: nothing opens, the page '
            'says it could not load, and Retry is the way back to the '
            'thread', (t) async {
          final c = await _pump(t, pushed: true, fail: true);
          await t.pump(const Duration(seconds: 7));
          await tap(t, _item);
          expect(c.detailCalls, 2);
          expect(_threads, isEmpty);
          expect(find.text("Couldn't load this title"), findsOneWidget);
          await t.pump(const Duration(seconds: 7));

          c.fail = false;
          await t.tap(find.text('Retry'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(c.detailCalls, 3);
          expect(_threads, hasLength(1));
          expect(_threads.single.targetId, episode);
        });

        testWidgets(
            'tapped while a sheet is open over the page: the thread opens '
            'at once, not when the sheet is closed', (t) async {
          await _pump(t, pushed: true);
          unawaited(showModalBottomSheet<void>(
            context: t.element(find.byType(AnimeDetailView)),
            builder: (_) =>
                const SizedBox(height: 200, child: Text('a sheet of the page')),
          ));
          await t.pumpAndSettle();
          expect(find.text('a sheet of the page'), findsOneWidget);

          await tap(t, _item);
          expect(_threads, hasLength(1),
              reason: 'the page is still the one on screen under its sheet');
          expect(find.text('a sheet of the page'), findsOneWidget);

          Get.key.currentState!.pop();
          await t.pumpAndSettle();
          expect(find.text('a sheet of the page'), findsNothing);
          expect(_threads, hasLength(1));
        });

        testWidgets(
            'a sheet on another page that covers this one does not count: '
            'the thread waits for the page to be back on top', (t) async {
          await _pump(t, pushed: true);
          unawaited(Get.to<void>(() => const Scaffold(body: Text('player'))));
          await t.pumpAndSettle();
          unawaited(showModalBottomSheet<void>(
            context: t.element(find.text('player')),
            builder: (_) =>
                const SizedBox(height: 200, child: Text("the player's sheet")),
          ));
          await t.pumpAndSettle();

          expect(hand(_item), isTrue);
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, isEmpty, reason: 'not over a page it is not on');

          Get.key.currentState!.pop();
          await t.pumpAndSettle();
          expect(_threads, isEmpty);
          Get.key.currentState!.pop();
          await t.pumpAndSettle();
          expect(find.text('player'), findsNothing);
          expect(_threads, hasLength(1));
        });

        testWidgets(
            'a reply on another title: that title is asked about first, '
            'and its thread opens under its own path', (t) async {
          final c = await _pump(t, pushed: true);
          await tap(t, other);

          expect(c.othersAsked, ['/series/bleach']);
          expect(_threads, hasLength(1));
          expect(_threads.single.targetId, episode);
          expect(_threads.single.titlePath, '/series/bleach');
          expect(find.byType(AnimeDetailView), findsOneWidget);
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(lock.prompts, 0);
        });

        testWidgets(
            'another title that is 18+: the viewer is told it is locked, '
            'and Unlock on the notice opens the thread once the mode is on',
            (t) async {
          final c = await _pump(t, pushed: true);
          c.otherIsAdult = true;
          await tap(t, other);

          expect(c.othersAsked, ['/series/bleach']);
          expect(_threads, isEmpty);
          expect(lock.prompts, 0, reason: 'the tap asks the phone nothing');
          expect(_lockedNotices.single.$1, kCommentsLockedNoticeMessage);

          // The viewer takes Unlock and the phone confirms.
          mode.setEnabled(true);
          _lockedNotices.single.$2!();
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, hasLength(1));
          expect(_threads.single.targetId, episode);
          expect(_threads.single.titlePath, '/series/bleach');
        });

        testWidgets(
            'another title already known to be 18+ is not asked about: the '
            'locked notice at once', (t) async {
          final c = await _pump(t, pushed: true);
          AdultTitles.instance.mark('/series/bleach', adult: true);
          await tap(t, other);
          expect(c.othersAsked, isEmpty);
          expect(_threads, isEmpty);
          expect(_lockedNotices, hasLength(1));
          expect(lock.prompts, 0);
        });

        testWidgets(
            'another title whose details do not come: the viewer is told '
            'the reply could not be opened', (t) async {
          final c = await _pump(t, pushed: true);
          c.otherFails = true;
          await tap(t, other);
          expect(c.othersAsked, hasLength(1));
          expect(_threads, isEmpty);
          expect(find.text(kReplyThreadFailedTitle), findsOneWidget);
          expect(find.text(kReplyThreadFailedMessage), findsOneWidget);
          expect(_lockedNotices, isEmpty);
          // AppNotice's timer.
          await t.pump(const Duration(seconds: 5));
        });

        testWidgets(
            'another title whose details take too long: a spinner for five '
            'seconds, then the same notice, and a late answer opens nothing',
            (t) async {
          final c = await _pump(t, pushed: true);
          c.otherGate = Completer<void>();
          await tap(t, other);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(_threads, isEmpty);

          await t.pump(const Duration(seconds: 5));
          await t.pump(const Duration(milliseconds: 600));
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.text(kReplyThreadFailedTitle), findsOneWidget);

          c.otherGate!.complete();
          await t.pump();
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, isEmpty);
          // AppNotice's timer.
          await t.pump(const Duration(seconds: 5));
        });

        testWidgets('with 18+ mode on another title opens at once, unasked',
            (t) async {
          mode.setEnabled(true);
          final c = await _pump(t, pushed: true);
          c.otherIsAdult = true;
          await tap(t, other);
          expect(c.othersAsked, isEmpty);
          expect(_threads.single.titlePath, '/series/bleach');
        });

        testWidgets('only a reply is handed over, and only to a detail page',
            (t) async {
          await _pump(t, pushed: true);
          expect(handCommentPushToOpenDetailPage(_item), isFalse,
              reason: 'a like or an activity push carries no thread');
          expect(hand(_item, route: '/watch-anime'), isFalse);
          expect(
              handCommentPushToOpenDetailPage(
                  commentPushDetailArguments(_item, reply(_item),
                      openSheet: true),
                  currentRoute: kDetailPageRoute,
                  controller: () => null),
              isFalse,
              reason: 'no page is there to take it');
          await t.pump(const Duration(milliseconds: 300));
          expect(_threads, isEmpty);
        });
      });
    });

    group('comments asked for before the details have answered', () {
      final openComments = find.byKey(const ValueKey('detail-open-comments'));

      Future<void> detailsAnswer(WidgetTester t) async {
        _detailsGate!.complete();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
      }

      testWidgets(
          'Reviews shows its list as loading, asks for nothing, and fills '
          'in once the details say the title is open', (t) async {
        _detailsGate = Completer<void>();
        await _pump(t);
        await _tab(t, DetailTab.reviews);
        expect(find.byType(KiroCommentSkeleton), findsNWidgets(3),
            reason: 'not an empty "no comments yet"');
        expect(find.byType(KiroCommentCard), findsNothing);
        expect(_comments.asked, 0);

        await detailsAnswer(t);
        expect(find.byType(KiroCommentSkeleton), findsNothing);
        expect(find.byType(KiroCommentCard), findsNWidgets(2));
        _expectClean(t);
      });

      testWidgets(
          'the title turning out 18+ takes the placeholders down with '
          'nothing asked', (t) async {
        _detailsGate = Completer<void>();
        final c = await _pump(t, details: _details(isAdult: true));
        await _tab(t, DetailTab.reviews);
        expect(find.byType(KiroCommentSkeleton), findsNWidgets(3));
        await detailsAnswer(t);
        expectClosed();
        expect(c.commentListLoading.value, isFalse);
        expect(_comments.asked, 0);
      });

      testWidgets('the details failing takes them down too', (t) async {
        _detailsGate = Completer<void>();
        final c = await _pump(t, fail: true);
        await _tab(t, DetailTab.reviews);
        expect(find.byType(KiroCommentSkeleton), findsNWidgets(3));
        await detailsAnswer(t);
        expect(c.commentListLoading.value, isFalse);
        expect(find.byType(KiroCommentSkeleton), findsNothing);
        expect(_comments.asked, 0);
        await t.pump(const Duration(seconds: 5));
      });

      testWidgets(
          'a tap on the comments button opens nothing on a guess; the '
          'thread opens by itself when the details say the title is open',
          (t) async {
        _detailsGate = Completer<void>();
        await _pump(t);
        await _tab(t, DetailTab.reviews);
        await t.tap(openComments);
        await t.pump();
        expect(_commentsOpened, 0);
        expect(_threads, isEmpty);
        expect(_comments.asked, 0);

        await detailsAnswer(t);
        expect(_threads, hasLength(1));
        expect(_threads.single.targetType, 'anime');
        expect(_threads.single.titlePath, '/series/naruto');
        expect(_commentsOpened, 0, reason: 'opened once, by the page');
        expect(lock.prompts, 0);
      });

      testWidgets('the comment row on Overview is held back the same way',
          (t) async {
        _detailsGate = Completer<void>();
        await _pump(t);
        final card = t.widget<KiroRateCard>(find.byType(KiroRateCard));
        card.onOpenComments();
        await t.pump();
        expect(_commentsOpened, 0);
        expect(_threads, isEmpty);
        expect(_comments.asked, 0);
        await detailsAnswer(t);
        expect(_threads, hasLength(1));
      });

      testWidgets('and never opens when the title turns out 18+', (t) async {
        _detailsGate = Completer<void>();
        await _pump(t, details: _details(isAdult: true));
        await _tab(t, DetailTab.reviews);
        await t.tap(openComments);
        await t.pump();
        await detailsAnswer(t);
        expectClosed();
        expect(_threads, isEmpty);
        expect(_commentsOpened, 0);
        expect(_comments.asked, 0);
        expect(lock.prompts, 0);
      });

      testWidgets(
          'details that failed: Reviews offers Retry, not a comments button '
          'for a thread nobody asked about; a retry that works opens no '
          'thread behind the viewer', (t) async {
        final c = await _pump(t, fail: true);
        await t.pump(const Duration(seconds: 7));
        await _tab(t, DetailTab.reviews);
        expect(openComments, findsNothing);
        expect(_comments.asked, 0);

        c.fail = false;
        await t.tap(find.text('Retry'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(c.detailCalls, 2);
        expect(_threads, isEmpty);
        await t.tap(openComments);
        await t.pump();
        expect(_commentsOpened, 1);
        await t.pumpAndSettle(const Duration(seconds: 7));
      });

      testWidgets('once the details have answered a tap opens as before',
          (t) async {
        await _pump(t);
        await _tab(t, DetailTab.reviews);
        await t.tap(openComments);
        await t.pump();
        expect(_commentsOpened, 1);
        expect(_threads, isEmpty);
      });

      testWidgets('with 18+ mode on nothing is held back', (t) async {
        mode.setEnabled(true);
        _detailsGate = Completer<void>();
        await _pump(t);
        await _tab(t, DetailTab.reviews);
        expect(_comments.asked, greaterThan(0));
        await t.tap(openComments);
        await t.pump();
        expect(_commentsOpened, 1);
        await detailsAnswer(t);
      });
    });

    testWidgets('details that never came: nothing is asked with the mode off',
        (t) async {
      await _pump(t, fail: true);
      expect(_comments.asked, 0);
      expect(_ratings.summaries, 0);
      // AppNotice's timer.
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets(
        'details that never came: the page does not claim the title has no '
        'rating and no comments, on any tab', (t) async {
      final c = await _pump(t, fail: true);
      await t.pump(const Duration(seconds: 7));
      _expectClean(t);
      expect(find.text("Couldn't load this title"), findsOneWidget);
      expect(find.byType(KiroRatingChip), findsNothing);
      expect(find.text('Not rated'), findsNothing);
      expect(find.byType(KiroRateCard), findsNothing);
      expect(find.textContaining('No comments yet'), findsNothing);
      expect(
          t.widget<KiroDetailTabs>(find.byType(KiroDetailTabs)).reviewsLabel,
          'Reviews',
          reason: 'no "(0)" for a count that was never asked for');

      await _tab(t, DetailTab.reviews);
      _expectClean(t);
      expect(find.byType(KiroReviewSummary), findsNothing);
      expect(find.text('Not rated yet'), findsNothing);
      expect(find.text('Write the first comment'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);

      // Retry from there loads the title and the real values with it.
      c.fail = false;
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(KiroReviewSummary), findsOneWidget);
      expect(find.byType(KiroRatingChip), findsOneWidget);
      expect(
          t.widget<KiroDetailTabs>(find.byType(KiroDetailTabs)).reviewsLabel,
          'Reviews (264)');
      expect(_ratings.summaries, 1);
    });

    testWidgets(
        'Retry on that page: while the details are asked again it claims '
        'nothing either, and the real values follow the answer', (t) async {
      final c = await _pump(t, fail: true);
      await t.pump(const Duration(seconds: 7));
      String reviewsLabel() =>
          t.widget<KiroDetailTabs>(find.byType(KiroDetailTabs)).reviewsLabel;

      // The details take their time on the second try.
      c.fail = false;
      _detailsGate = Completer<void>();
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      _expectClean(t);
      expect(c.detailCalls, 2);
      expect(find.text("Couldn't load this title"), findsNothing);
      expect(_ratings.summaries, 0, reason: 'still held for the details');
      expect(_comments.asked, 0);
      expect(c.ratingLoading.value, isTrue);
      expect(c.commentsLoading.value, isTrue);
      expect(find.text('Not rated'), findsNothing);
      expect(find.textContaining('No comments yet'), findsNothing);
      expect(reviewsLabel(), 'Reviews',
          reason: 'no "(0)" for a count that is still to be asked for');

      // Reviews is what it is on a first open while the details load.
      await _tab(t, DetailTab.reviews);
      _expectClean(t);
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(KiroCommentSkeleton), findsNWidgets(3));

      _detailsGate!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      _expectClean(t);
      expect(_ratings.summaries, 1);
      expect(c.ratingLoading.value, isFalse);
      expect(c.commentsLoading.value, isFalse);
      expect(reviewsLabel(), 'Reviews (264)');
      expect(find.byType(KiroCommentCard), findsNWidgets(2));
    });

    testWidgets(
        'Retry failing again takes the placeholders down, and the page '
        'leaves rating and comments out as before', (t) async {
      final c = await _pump(t, fail: true);
      await t.pump(const Duration(seconds: 7));
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(c.detailCalls, 2);
      expect(c.ratingLoading.value, isFalse);
      expect(c.commentsLoading.value, isFalse);
      expect(find.text("Couldn't load this title"), findsOneWidget);
      expect(find.byType(KiroRatingChip), findsNothing);
      expect(find.byType(KiroRateCard), findsNothing);
      expect(_ratings.summaries, 0);
      expect(_comments.asked, 0);
      await t.pump(const Duration(seconds: 7));
    });

    testWidgets(
        'Retry on a title that turns out 18+ shows the locked page with '
        'nothing left spinning', (t) async {
      final c = await _pump(t, fail: true, details: _details(isAdult: true));
      await t.pump(const Duration(seconds: 7));
      c.fail = false;
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expectClosed();
      expect(c.ratingLoading.value, isFalse);
      expect(c.commentsLoading.value, isFalse);
      expect(_ratings.summaries, 0);
      expect(_comments.asked, 0);
    });

    testWidgets(
        'with 18+ mode on a failed page still shows the rating and the '
        'comments it loaded beside the details', (t) async {
      mode.setEnabled(true);
      await _pump(t, fail: true);
      await t.pump(const Duration(seconds: 7));
      expect(find.byType(KiroRatingChip), findsOneWidget);
      expect(find.byType(KiroRateCard), findsOneWidget);
      expect(
          t.widget<KiroDetailTabs>(find.byType(KiroDetailTabs)).reviewsLabel,
          'Reviews (264)');
      await _tab(t, DetailTab.reviews);
      expect(find.byType(KiroReviewSummary), findsOneWidget);
    });
  });

  group('pure helpers', () {
    test('play label: Play / Resume, season when there are seasons', () {
      final ep = Episode(order: 5, episodeLink: '/e/5');
      expect(detailPlayLabel(target: null, resume: false), 'Play');
      expect(detailPlayLabel(target: ep, resume: false, season: '1'),
          'Play S1 · Ep 5');
      expect(detailPlayLabel(target: ep, resume: true, season: '2'),
          'Resume S2 · Ep 5');
      expect(detailPlayLabel(target: ep, resume: false), 'Play Ep 5');
    });

    test('visible episodes: jump, sort, filler', () {
      final all = _episodesOf('1', 12);
      List<int?> orders(List<Episode> l) => [for (final e in l) e.order];
      expect(
          orders(detailVisibleEpisodes(all,
                  query: '', ascending: true, showFiller: true))
              .take(3),
          [1, 2, 3]);
      expect(
          orders(detailVisibleEpisodes(all,
                  query: '', ascending: false, showFiller: true))
              .first,
          12);
      expect(
          orders(detailVisibleEpisodes(all,
              query: '', ascending: true, showFiller: false)),
          isNot(contains(3)));
      expect(
          orders(detailVisibleEpisodes(all,
              query: '1', ascending: true, showFiller: true)),
          [1, 10, 11, 12]);
    });

    test('season heading', () {
      expect(detailSeasonHeading(_seasons[0], 0), 'Season 1 · Kazekage Rescue');
      expect(detailSeasonHeading(_seasons[1], 1), 'Season 2');
      expect(detailSeasonHeading(Season(), 2), 'Season 3');
    });

    test('header meta: seasons and eps; the type for a single season', () {
      expect(detailHeaderMeta(_details(), seasonCount: 22),
          '22 Seasons · 393 eps');
      expect(detailHeaderMeta(_details(), seasonCount: 1), 'TV · 393 eps');
    });

    test('episode title and line', () {
      final eps = _episodesOf('1', 3);
      expect(
          detailEpisodeTitle(eps[0], showTitle: 'Naruto'), 'Ep 1 · Homecoming');
      expect(detailEpisodeTitle(eps[1], showTitle: 'Naruto'), 'Ep 2');
      expect(
          detailEpisodeLine(eps[2],
              duration: '23m', languages: 'Hindi', watched: true),
          '23m · Hindi · Filler · Watched');
    });

    test('the watch page reads a download intent only with an episode', () {
      expect(watchOpenIntentOf(['a', 'b', '/e/1', WatchOpenIntent.download]),
          WatchOpenIntent.download);
      expect(watchOpenIntentOf(['a', 'b', '/e/1', 42]), isNull);
      expect(
          watchOpenIntentOf(['a', 'b', '', WatchOpenIntent.download]), isNull);
      expect(watchOpenIntentOf(['a', 'b']), isNull);
      expect(watchOpenIntentOf(null), isNull);
    });
  });

  group('header', () {
    testWidgets('sticky top bar: 61 tall, back, search and the bell',
        (t) async {
      final c = await _pump(t);
      final bar = t.getRect(find.byType(KiroDetailTopBar));
      expect(bar.top, 0);
      expect(bar.height, KiroDetailTopBar.height);
      final semantics = t.ensureSemantics();
      expect(find.bySemanticsLabel('Go back'), findsOneWidget);
      expect(find.bySemanticsLabel('Search anime and manga'), findsOneWidget);
      expect(find.bySemanticsLabel('Episode notifications'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Episode notifications'));
      await t.pump();
      expect(c.isNotificationSubscribed.value, isTrue);
      expect(find.byIcon(Icons.notifications_active), findsOneWidget);
      semantics.dispose();
    });

    testWidgets(
        'split card: 5/12 poster at 3:4 with HINDI, meta, title, '
        'genres and the rating chip', (t) async {
      await _pump(t);
      final poster = t.getRect(find.byKey(KiroDetailSummary.posterKey));
      // 393 less two 16 margins, the 12-column grid with 12 gaps.
      const inner = 393 - 32.0;
      const col = (inner - 11 * 12) / 12;
      expect(poster.left, 16);
      expect(poster.width, closeTo(5 * col + 4 * 12, 0.01));
      expect(poster.height, closeTo(poster.width * 4 / 3, 0.01));
      expect(_textIn(find.byKey(KiroDetailSummary.posterKey), 'HINDI'),
          findsOneWidget);

      expect(find.text('2 Seasons · 393 eps'), findsOneWidget);
      final title = t.widget<Text>(find.descendant(
          of: find.byType(KiroDetailSummary),
          matching: find.text('Naruto Shippuden')));
      expect(title.style, KiroText.headlineLg);
      expect(t.getRect(find.text('Naruto Shippuden')).left,
          closeTo(poster.right + 12, 0.01));
      // The genres are buttons side by side under the title.
      final action = t.getRect(find.byKey(const ValueKey('genreChipAction')));
      final adventure =
          t.getRect(find.byKey(const ValueKey('genreChipAdventure')));
      final column = 393 - 16 - (poster.right + 12);
      expect(action.width, lessThan(column / 2));
      expect(action.left, closeTo(poster.right + 12, 0.01));
      // Beside it, or wrapped onto the next row 6 below.
      expect(
          adventure.top == action.top
              ? adventure.left - action.right
              : adventure.top - action.bottom,
          closeTo(6, 0.01));
      final chip = find.byType(KiroRatingChip);
      expect(_textIn(chip, '4.3'), findsOneWidget);
      expect(_textIn(chip, '(2,306)'), findsOneWidget);
      // The chip sits at the bottom of the column: level with the poster
      // when the text fits beside it, below the genres when they wrap more.
      expect(t.getRect(chip).bottom,
          greaterThanOrEqualTo(poster.bottom - 0.01));
      expect(t.getRect(chip).top, greaterThan(action.bottom));
    });

    testWidgets(
        'while the details load: Play spins, the synopsis is a '
        'skeleton', (t) async {
      t.view.physicalSize = const Size(393, 852);
      final c = await _pump(t);
      c.isLoadingDetails.value = true;
      await t.pump();
      expect(find.byKey(const ValueKey('detail-synopsis-skeleton')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(KiroDetailActions.playKey),
              matching: find.byType(CircularProgressIndicator)),
          findsOneWidget);
      await t.tap(find.byKey(KiroDetailActions.playKey));
      expect(_navigations, isEmpty);
    });

    testWidgets(
        'while loading: bars for the meta, genres and rating, no seed '
        'values; then the real ones fade in', (t) async {
      _ratingsGate = Completer<void>();
      _detailsGate = Completer<void>();
      await _pump(t);
      expect(find.byKey(const ValueKey('detail-genres-skeleton')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('detail-rating-skeleton')),
          findsOneWidget);
      expect(find.text('Not rated'), findsNothing);
      expect(find.textContaining(' eps'), findsNothing,
          reason: "the list item's count is not the show's");
      expect(find.byKey(const ValueKey('detail-synopsis-skeleton')),
          findsOneWidget);

      _detailsGate!.complete();
      _ratingsGate!.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      // Mid-fade: both layers, the new one coming in.
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('detail-genres-skeleton')),
          findsNothing);
      expect(find.byKey(const ValueKey('detail-rating-skeleton')),
          findsNothing);
      expect(find.text('4.3'), findsOneWidget);
      _expectClean(t);
    });

    testWidgets('a failed load: an error card, and Retry loads again',
        (t) async {
      final c = await _pump(t, fail: true);
      expect(find.text("Couldn't load this title"), findsOneWidget);
      c.fail = false;
      await t.tap(find.text('Retry'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(c.detailCalls, 2);
      expect(find.text("Couldn't load this title"), findsNothing);
      // AppNotice's timer.
      await t.pump(const Duration(seconds: 5));
    });
  });

  group('action row', () {
    testWidgets('Play S1 · Ep 1 starts that episode', (t) async {
      await _pump(t);
      expect(_textIn(find.byKey(KiroDetailActions.playKey), 'Play S1 · Ep 1'),
          findsOneWidget);
      final play = t.getRect(find.byKey(KiroDetailActions.playKey));
      expect(play.height, greaterThanOrEqualTo(44));
      await t.tap(find.byKey(KiroDetailActions.playKey));
      await t.pump();
      expect(_navigations.single[2], '/episode/naruto-shippuden-1x1/');
      expect(_navigations.single.length, 3);
    });

    testWidgets('Resume at the season\'s last watched episode', (t) async {
      final c = await _pump(t);
      _storage.watched = [
        Episode(order: 5, episodeLink: '/episode/naruto-shippuden-1x5/'),
      ];
      c.refreshWatched();
      await t.pump();
      expect(find.text('Resume S1 · Ep 5'), findsOneWidget);
    });

    testWidgets('Resume still finds an episode watched before the source moved',
        (t) async {
      // Stored with the site it came from then; the list no longer names it.
      final c = await _pump(t);
      _storage.watched = [
        Episode(
            order: 5,
            episodeLink: 'https://animesky.app/episode/naruto-shippuden-1x5/'),
      ];
      c.refreshWatched();
      await t.pump();
      expect(find.text('Resume S1 · Ep 5'), findsOneWidget);
      expect(c.isWatched(c.episodeList[4]), isTrue);
      expect(c.isWatched(c.episodeList[5]), isFalse);
    });

    testWidgets('List toggles Saved; download opens the Episodes tab',
        (t) async {
      final c = await _pump(t);
      await t.tap(find.byKey(KiroDetailActions.listKey));
      await t.pump();
      expect(_textIn(find.byKey(KiroDetailActions.listKey), 'Saved'),
          findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
      await t.tap(find.byKey(KiroDetailActions.downloadKey));
      await t.pump();
      expect(c.selectedTab.value, DetailTab.episodes);
      expect(t.getSize(find.byKey(KiroDetailActions.downloadKey)),
          const Size(44, 44));
      await t.pump(const Duration(seconds: 5));
    });
  });

  group('sections', () {
    testWidgets(
        'the selected tab is the inverse-surface pill; each tab '
        'shows its own section', (t) async {
      await _pump(t);
      expect(find.text('Synopsis'), findsOneWidget);
      expect(find.text('Reviews (264)'), findsOneWidget);
      for (final tab in DetailTab.values) {
        expect(t.getSize(find.byKey(KiroDetailTabs.keyOf(tab))).height,
            greaterThanOrEqualTo(44));
      }

      await _tab(t, DetailTab.episodes);
      expect(find.text('Synopsis'), findsNothing);
      expect(find.text('Season 1 · Kazekage Rescue'), findsOneWidget);
      expect(find.text('12 EPS'), findsOneWidget);
      final pill = find.descendant(
          of: find.byKey(KiroDetailTabs.keyOf(DetailTab.episodes)),
          matching: find.byType(AnimatedContainer));
      final deco =
          t.widget<AnimatedContainer>(pill).decoration as BoxDecoration;
      expect(deco.color, KiroTokens.inverseSurface);

      await _tab(t, DetailTab.reviews);
      expect(find.text('4.3 / 5'), findsOneWidget);
      expect(find.text('Based on 2,306 ratings'), findsOneWidget);
      expect(find.text('264 COMMENTS'), findsOneWidget);
      expect(find.text('best anime'), findsNWidgets(2));

      await _tab(t, DetailTab.overview);
      expect(find.text('Synopsis'), findsOneWidget);
    });

    testWidgets(
        'Overview: rate card stars rate; preview opens comments; '
        'More like this is a 3-column grid with See all', (t) async {
      final c = await _pump(t);
      expect(find.text('Rate this series'), findsOneWidget);
      expect(find.text('Kalpana Singh'), findsOneWidget);
      await t.tap(find.byKey(KiroRateCard.starKey(4)));
      await t.pump();
      expect(_ratings.rated, [4]);
      expect(c.rating.value.myScore, 4);
      expect(find.byIcon(Icons.star), findsWidgets);

      await t
          .ensureVisible(find.byKey(const ValueKey('detail-comment-preview')));
      await t.tap(find.byKey(const ValueKey('detail-comment-preview')));
      expect(_commentsOpened, 1);

      await t.scrollUntilVisible(find.text('More like this'), 200);
      expect(find.byType(KiroPosterTile), findsNWidgets(3));
      final tiles = find.byType(KiroPosterTile);
      expect(t.getRect(tiles.at(0)).top, t.getRect(tiles.at(2)).top);
      expect(find.text('DUB'), findsNWidgets(2));
      await t.tap(find.byKey(const ValueKey('seeAll:More like this')));
      await t.pump();
      expect(
          find.byType(KiroPosterTile, skipOffstage: false), findsNWidgets(6));
    });

    testWidgets('Episodes: rows play, the next one is lit, download icons',
        (t) async {
      final c = await _pump(t);
      await _tab(t, DetailTab.episodes);
      final rows = find.byType(KiroEpisodeRow);
      expect(rows, findsWidgets);
      final first = t.widget<KiroEpisodeRow>(rows.first);
      expect(first.title, 'Ep 1 · Homecoming');
      expect(first.line, '23m · Hindi');
      expect(first.current, isTrue);
      expect(t.widget<KiroEpisodeRow>(rows.at(1)).current, isFalse);

      await t.tap(find.text('Ep 2'));
      await t.pump();
      expect(_navigations.last[2], '/episode/naruto-shippuden-1x2/');
      expect(_navigations.last.length, 3);

      // Not on the device: the watch page opens that episode and downloads.
      await t.tap(find.byKey(KiroEpisodeRow.downloadKeyOf('Ep 2')));
      await t.pump();
      expect(_navigations.last[2], '/episode/naruto-shippuden-1x2/');
      expect(_navigations.last[3], WatchOpenIntent.download);
      final hit = t.getSize(find.byKey(KiroEpisodeRow.downloadKeyOf('Ep 2')));
      expect(hit.width, greaterThanOrEqualTo(44));
      expect(hit.height, greaterThanOrEqualTo(44));

      // Downloaded: the icon says so and opens Downloads.
      _downloads.items.add(DownloadItem(
        key: downloadKeyFromEpisodeLink('/episode/naruto-shippuden-1x2/'),
        animeTitle: 'Naruto Shippuden',
        animeDetailUrl: '/series/naruto',
        posterUrl: '',
        episodeTitle: 'Episode 2',
        episodeLink: '/episode/naruto-shippuden-1x2/',
        season: 1,
        episodeNumber: 2,
        resolution: '720p',
        audioName: '',
        audioLang: '',
        totalBytes: 0,
        videoSegmentCount: 0,
        audioSegmentCount: 0,
        status: DownloadStatus.done,
        createdAt: DateTime(2026),
      ));
      await t.pump();
      expect(find.byIcon(Icons.download_done), findsOneWidget);
      final before = _navigations.length;
      await t.tap(find.byKey(KiroEpisodeRow.downloadKeyOf('Ep 2')));
      expect(_downloadsOpened, 1);
      expect(_navigations.length, before);
      expect(c.episodeList.length, 12);
    });

    testWidgets('Episodes: jump, sort, fillers and the season picker',
        (t) async {
      final c = await _pump(t);
      await _tab(t, DetailTab.episodes);
      await t.enterText(find.byKey(KiroEpisodeTools.fieldKey), '11');
      await t.pump();
      expect(find.byType(KiroEpisodeRow), findsOneWidget);
      await t.enterText(find.byKey(KiroEpisodeTools.fieldKey), '');
      await t.pump();

      await t.tap(find.byKey(KiroEpisodeTools.sortKey));
      await t.pump();
      expect(t.widget<KiroEpisodeRow>(find.byType(KiroEpisodeRow).first).title,
          'Ep 12');

      await t.tap(find.byKey(KiroEpisodeTools.fillerKey));
      await t.pump();
      expect(c.visibleEpisodes.map((e) => e.order), isNot(contains(3)));

      await t.tap(find.byKey(KiroSeasonHeader.pickKey));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Season 2').last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(c.paths.last, contains('naruto-s2'));
      expect(_storage.savedSeason, same(_seasons[1]));
      expect(find.text('Season 2'), findsOneWidget);
      await t.tap(find.byKey(KiroDetailActions.playKey));
      await t.pump();
      expect(_navigations.last[2], '/episode/naruto-shippuden-2x1/');
    });

    testWidgets('Reviews: Open comments opens the thread', (t) async {
      await _pump(t);
      await _tab(t, DetailTab.reviews);
      await t.tap(find.byKey(const ValueKey('detail-open-comments')));
      expect(_commentsOpened, 1);
    });
  });

  group('fits', () {
    const sizes = {
      '360x800': Size(360, 800),
      '393x852': Size(393, 852),
      'landscape 915x412': Size(915, 412),
    };
    for (final MapEntry(key: name, value: size) in sizes.entries) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('$name at $scale: no overflow in any section', (t) async {
          final reported = <FlutterErrorDetails>[];
          final previous = FlutterError.onError;
          FlutterError.onError = reported.add;
          addTearDown(() => FlutterError.onError = previous);
          final c = await _pump(t,
              size: size,
              textScale: scale,
              details: _details(
                  title: 'That Time I Got Reincarnated as a Slime: The '
                      'Scarlet Bond of Tempest',
                  synopsisWords: 200));
          _expectClean(t);
          for (final tab in DetailTab.values) {
            c.selectTab(tab);
            await t.pump();
            final sc = c.scrollController;
            sc.jumpTo(sc.position.maxScrollExtent);
            await t.pump();
            _expectClean(t, '$tab');
            sc.jumpTo(0);
            await t.pump();
          }
          FlutterError.onError = previous;
          expect(reported.map((d) => d.toString()).toList(), isEmpty);
          // Landscape keeps the mock's 448 column, centred.
          final poster = t.getRect(find.byKey(KiroDetailSummary.posterKey));
          expect(
              poster.left, size.width > 448 ? (size.width - 448) / 2 + 16 : 16);
        });
      }
    }
  });

  testWidgets('semantics: the design\'s labels', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t);
    for (final label in [
      'Download episodes for offline viewing',
      'Rate 1 star',
      'Rate 5 stars',
      'Add Naruto Shippuden to My List',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(t.getSemantics(find.byKey(KiroDetailTabs.keyOf(DetailTab.overview))),
        isSemantics(isSelected: true, isButton: true));
    handle.dispose();
  });

  testWidgets(
      'More like this swaps the page for the tapped title: the page going '
      'away does not bring the controller it dropped back to life',
      (t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Get.put<ApiServiceProvider>(_FakeApi());
    Get.put<LocalStorageService>(_storage = _FakeStorage());
    Get.put<RatingService>(_ratings = _FakeRatings());
    Get.put<CommentService>(_comments = _FakeComments());
    Get.put<DownloadService>(_downloads = _FakeDownloads());
    // Registered the way the page's binding does it: deleted, the
    // registration stays and the next find builds a new controller.
    var built = 0;
    Get.lazyPut<AnimeDetailController>(() {
      built++;
      return _Controller();
    }, fenix: true);
    await t.pumpWidget(
        const GetMaterialApp(home: Scaffold(body: Text('home page'))));
    unawaited(Get.to<void>(() => const AnimeDetailView(), arguments: _item));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(built, 1);

    await t.scrollUntilVisible(find.text('Rec 0'), 200);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await t.pumpAndSettle();
    await t.tap(find.text('Rec 0'));
    // The old page has left and its state is gone; the new page is not due
    // for another half second.
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byType(AnimeDetailView), findsNothing);
    expect(find.text('home page'), findsOneWidget);
    expect(built, 1,
        reason: 'a controller built now belongs to no page, reads the home '
            'route\'s arguments and throws the viewer back to home');
    expect(find.text('Could not reopen that title'), findsNothing);
    expect(t.takeException(), isNull);

    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(built, 2);
    expect(find.byType(AnimeDetailView), findsOneWidget);
    expect(Get.find<AnimeDetailController>().anime.value.detailUrl,
        '/series/rec-0');
    expect(t.takeException(), isNull);
  });

  testWidgets('More like this opens the tapped title', (t) async {
    final opened = <SmallAnimeDetail>[];
    detailOpenRelatedOverride = opened.add;
    await _pump(t);
    await t.scrollUntilVisible(find.text('Rec 0'), 200);
    // Clear of the edge, not just scrolled to it.
    await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await t.pumpAndSettle();
    await t.tap(find.text('Rec 0'));
    expect(opened.single.title, 'Rec 0');
    expect(trendingBadge(opened.single), 'DUB');
  });
}
