import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show NotificationResponse, NotificationResponseType;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_local.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart'
    show kReplyThreadFailedMessage, kReplyThreadFailedTitle;
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart'
    show adultLockedNoticeOverride;
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';

import '../support/storage_probe.dart';
import 'fake_manga_api.dart';

// A tapped reply notification on a manga thread: the push only says "open
// the thread" in the route's arguments. The page opens it once the title
// has loaded and is not closed to this viewer; an 18+ title with 18+ mode
// off is just its page, and the phone's lock is never asked for. Tapped
// while a manga's page is already on screen, the thread opens over it.

Map<String, dynamic> _json({bool adult = false, String title = 'Frieren'}) => {
      'title': title,
      'thumbnail': '',
      'status': 'Ongoing',
      'genres': const [],
      'chapters': [
        {'id': 'c1', 'number': '1'},
      ],
      if (adult) 'isAdult': true,
    };

/// A signed-out viewer with an empty thread; nothing touches the network.
class _Comments extends GetxService implements CommentService {
  final listed = <String>[];

  @override
  bool get isSignedIn => false;

  @override
  String? get currentUid => null;

  @override
  final Rxn<CommentBan> ban = Rxn<CommentBan>();

  @override
  CommentBan? get activeBan => ban.value;

  @override
  int get composerMaxLength => 500;

  @override
  Future<CommentBan?> refreshBanStatus() async => null;

  @override
  void clearEndedBan() {}

  @override
  Future<List<AnimeComment>> list({
    required String targetType,
    required String targetId,
    int page = 1,
    CommentSort sort = CommentSort.latest,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    listed.add('$targetType:$targetId');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late MangaAdultGate gate;
  late FakeMangaApi api;
  late _Comments comments;
  var prompts = 0;

  /// The "this title is 18+" notices raised, each with what its Unlock
  /// runs once the mode is on.
  late List<(String, VoidCallback?)> notices;

  setUpAll(() async {
    useTempStorageDir('gs_manga_reply');
    await GetStorage.init();
    await GetStorage.init(MangaLocal.boxName);
  });

  setUp(() async {
    Get.reset();
    await GetStorage(MangaLocal.boxName).erase();
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    prompts = 0;
    gate = MangaAdultGate.memory(ask: () async => true)
      ..mode = mode
      ..unlock = () async {
        prompts++;
        return DeviceLockResult.success;
      };
    MangaAdultGate.debugInstance = gate;
    notices = [];
    adultLockedNoticeOverride = (message, then) => notices.add((message, then));
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    MangaAdultGate.debugInstance = null;
    adultLockedNoticeOverride = null;
    Get.reset();
  });

  group('the route arguments', () {
    test('a reply asks for the thread beside the slug', () {
      final args = mangaPushDetailArguments('frieren', openSheet: true);
      expect(mangaDetailSlugFrom(args), 'frieren');
      expect(mangaDetailOpensComments(args), isTrue);
    });

    test('a like, or a new chapter, is the bare slug as before', () {
      final args = mangaPushDetailArguments('frieren', openSheet: false);
      expect(args, 'frieren');
      expect(mangaDetailOpensComments(args), isFalse);
    });

    test('anything else asks for nothing', () {
      expect(mangaDetailOpensComments(null), isFalse);
      expect(mangaDetailOpensComments({'slug': 'frieren'}), isFalse);
      expect(
          mangaDetailOpensComments(
              {'slug': 'frieren', kMangaOpenCommentsArg: 'true'}),
          isFalse);
    });
  });

  /// The app with a manga detail route; [adult] is what the title's detail
  /// answers, held back until [FakeMangaApi.detailGate] completes. With
  /// [fails] the load can be tried again; with [unavailable] the server
  /// will not serve the title at all.
  Future<MangaDetailController> pumpApp(
    WidgetTester tester, {
    bool adult = false,
    bool fails = false,
    bool unavailable = false,
    bool held = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = FakeMangaApi()
      ..detailGate = held ? Completer<void>() : null
      ..detailFor = (slug) {
        if (fails) throw const MangaApiException(502, 'down');
        if (unavailable) {
          throw const MangaApiException(404, 'gone', unavailable: true);
        }
        return MangaDetail.fromJson(_json(adult: adult));
      };
    Get.put<MangaApi>(api);
    comments = _Comments();
    Get.put<CommentService>(comments);
    final c = MangaDetailController(
      routeSlug: 'frieren',
      local: MangaLocal(box: GetStorage(MangaLocal.boxName)),
      signedIn: () => false,
      setTopic: (_, __) async {},
      genreRecs: (_) async => const [],
    );
    Get.put(c, tag: 'frieren');
    await tester.pumpWidget(GetMaterialApp(
      initialRoute: '/',
      getPages: [
        GetPage(name: '/', page: () => const Scaffold(body: Text('home'))),
        GetPage(name: Routes.MANGA_DETAIL, page: () => const MangaDetailView()),
        GetPage(
            name: Routes.LOGIN,
            page: () => const Scaffold(body: Text('login page'))),
      ],
    ));
    await tester.pump();
    return c;
  }

  Future<void> frames(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tapReply(WidgetTester tester, {bool openSheet = true}) async {
    unawaited(Get.toNamed<void>(Routes.MANGA_DETAIL,
        arguments: mangaPushDetailArguments('frieren', openSheet: openSheet)));
    await frames(tester);
  }

  testWidgets('the thread opens over the page of an ordinary title',
      (tester) async {
    await pumpApp(tester);
    await tapReply(tester);

    expect(find.byType(MangaDetailView), findsOneWidget);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(comments.listed, ['manga:frieren']);
    expect(prompts, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('it waits for the title to load', (tester) async {
    await pumpApp(tester, held: true);
    await tapReply(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);

    api.detailGate!.complete();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(comments.listed, ['manga:frieren']);
  });

  testWidgets(
      'released while another page covers this one, the thread opens when '
      'the page is back on top, once', (tester) async {
    await pumpApp(tester, held: true);
    await tapReply(tester);
    unawaited(Get.to<void>(() => const Scaffold(body: Text('cover'))));
    await frames(tester);
    expect(find.text('cover'), findsOneWidget);

    api.detailGate!.complete();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing,
        reason: 'not over a page it does not belong to');
    expect(comments.listed, isEmpty);

    Get.key.currentState!.pop();
    await frames(tester);
    expect(find.text('cover'), findsNothing);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(comments.listed, ['manga:frieren']);

    // Closed, the page does not open it a second time.
    Get.key.currentState!.pop();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(find.byType(MangaDetailView), findsOneWidget);
    expect(comments.listed, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'an 18+ title with the mode off: the page, no thread, no locked '
      'sheet, and the phone is not asked', (tester) async {
    final c = await pumpApp(tester, adult: true);
    await tapReply(tester);

    expect(find.byType(MangaDetailView), findsOneWidget);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(find.text(kCommentsLockedTitle), findsNothing);
    expect(comments.listed, isEmpty);
    expect(prompts, 0);
    expect(c.commentsToOpen.value, isFalse);

    // The page's own Comments button is where the unlock is offered.
    await tester.tap(find.byKey(const ValueKey('manga-comments-button')));
    await frames(tester);
    expect(find.text(kCommentsLockedTitle), findsOneWidget);
    expect(prompts, 0);
    await tester.tap(find.byKey(AdultLockedSheet.primaryKey));
    await frames(tester);
    expect(prompts, 1);
    expect(mode.isOn, isTrue);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(comments.listed, ['manga:frieren']);
    // The "18+ mode on" notice's timer.
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('an 18+ title with the mode on opens its thread', (tester) async {
    mode.setEnabled(true);
    await pumpApp(tester, adult: true);
    await tapReply(tester);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(prompts, 0);
  });

  testWidgets(
      'a title that did not load opens nothing, and Retry brings the '
      'thread the tap was for, once', (tester) async {
    final c = await pumpApp(tester, fails: true);
    await tapReply(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
    expect(c.commentsToOpen.value, isFalse);

    // The page's Retry, and this time the title loads.
    api.detailFor = (slug) => MangaDetail.fromJson(_json());
    await tester.tap(find.text('Retry'));
    await frames(tester);
    expect(find.byType(CommentsSheet), findsOneWidget);
    expect(comments.listed, ['manga:frieren']);
    expect(prompts, 0);

    // Closed, a later load does not open it again.
    Get.key.currentState!.pop();
    await frames(tester);
    await c.load();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, hasLength(1));
  });

  testWidgets(
      'a title that did not load and turns out 18+ on Retry: its page, no '
      'thread, and the phone is not asked', (tester) async {
    await pumpApp(tester, fails: true);
    await tapReply(tester);

    api.detailFor = (slug) => MangaDetail.fromJson(_json(adult: true));
    await tester.tap(find.text('Retry'));
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
    expect(prompts, 0);

    // Unlocking later does not bring the old tap back.
    mode.setEnabled(true);
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
  });

  testWidgets(
      'a title the server will not serve opens nothing, now or later',
      (tester) async {
    final c = await pumpApp(tester, unavailable: true);
    await tapReply(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(c.unavailable.value, isTrue);

    api.detailFor = (slug) => MangaDetail.fromJson(_json());
    await c.load();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
  });

  testWidgets(
      'released while a sheet of the page itself is open, the thread opens '
      'at once, not when that sheet is closed', (tester) async {
    await pumpApp(tester, held: true);
    await tapReply(tester);
    unawaited(showModalBottomSheet<void>(
      context: tester.element(find.byType(MangaDetailView)),
      builder: (_) =>
          const SizedBox(height: 200, child: Text('a sheet of the page')),
    ));
    await frames(tester);
    expect(find.text('a sheet of the page'), findsOneWidget);

    api.detailGate!.complete();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsOneWidget,
        reason: 'the page is still the one on screen under its sheet');
    expect(comments.listed, ['manga:frieren']);
  });

  testWidgets('a like or a new-chapter push opens the page alone',
      (tester) async {
    await pumpApp(tester);
    await tapReply(tester, openSheet: false);
    expect(find.byType(MangaDetailView), findsOneWidget);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
  });

  // A second copy of the route that is on top is never pushed, so a reply
  // tapped on a manga's page has no new page to open its thread: the
  // notification opens it over the page that is there.
  group('tapped while a manga\'s page is the page on screen', () {
    /// A manga's page, opened the ordinary way and loaded.
    Future<MangaDetailController> openPage(
      WidgetTester tester, {
      bool adult = false,
      bool fails = false,
    }) async {
      final c = await pumpApp(tester, adult: adult, fails: fails);
      unawaited(Get.toNamed<void>(Routes.MANGA_DETAIL, arguments: 'frieren'));
      await frames(tester);
      expect(find.byType(MangaDetailView), findsOneWidget);
      expect(Get.currentRoute, Routes.MANGA_DETAIL);
      return c;
    }

    /// The tap, as the tray hands it to the app.
    Future<void> tap(WidgetTester tester, String slug,
        {String title = 'Frieren'}) async {
      notificationTapBackground(NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: jsonEncode({
          'type': 'comment_reply',
          'targetType': 'manga',
          'targetId': slug,
          'detailUrl': slug,
          'title': title,
        }),
      ));
      await frames(tester);
    }

    /// What another title's details answer from here on.
    void otherAnswers({bool adult = false, bool fails = false}) {
      api.detailFor = (slug) {
        if (fails) throw const MangaApiException(502, 'down');
        return MangaDetail.fromJson(_json(adult: adult, title: 'One Piece'));
      };
    }

    testWidgets(
        'a reply on the manga that is open: its thread opens over the page '
        'that is there, with nothing asked again and no second page',
        (tester) async {
      await openPage(tester);
      await tap(tester, 'frieren');

      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(comments.listed, ['manga:frieren']);
      expect(find.byType(MangaDetailView), findsOneWidget);
      expect(api.detailCalls, ['frieren'], reason: 'the page already knows');
      expect(prompts, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'tapped while a sheet is open over the page: the thread opens at '
        'once, over it', (tester) async {
      await openPage(tester);
      unawaited(showModalBottomSheet<void>(
        context: tester.element(find.byType(MangaDetailView)),
        builder: (_) =>
            const SizedBox(height: 200, child: Text('a sheet of the page')),
      ));
      await frames(tester);

      await tap(tester, 'frieren');
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(find.text('a sheet of the page'), findsOneWidget);
    });

    testWidgets(
        'the manga that is open is 18+ with the mode off: the viewer is '
        'told it is locked, and Unlock on the notice opens the thread once '
        'the mode is on', (tester) async {
      await openPage(tester, adult: true);
      await tap(tester, 'frieren');

      expect(find.byType(CommentsSheet), findsNothing);
      expect(find.text(kCommentsLockedTitle), findsNothing);
      expect(comments.listed, isEmpty);
      expect(prompts, 0, reason: 'the tap asks the phone nothing');
      expect(notices.single.$1, kCommentsLockedNoticeMessage);

      // The viewer takes Unlock and the phone confirms.
      mode.setEnabled(true);
      notices.single.$2!();
      await frames(tester);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(comments.listed, ['manga:frieren']);
    });

    testWidgets(
        'a reply on another manga: that title is asked about first, and '
        'its thread opens over the page that is there', (tester) async {
      await openPage(tester);
      otherAnswers();
      await tap(tester, 'one-piece', title: 'One Piece');

      expect(api.detailCalls, ['frieren', 'one-piece']);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(comments.listed, ['manga:one-piece']);
      expect(find.byType(MangaDetailView), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(gate.isAdult('one-piece'), isFalse);
      expect(prompts, 0);
    });

    testWidgets(
        'another manga that is 18+: remembered as such, the viewer is told '
        'it is locked, and Unlock opens the thread', (tester) async {
      await openPage(tester);
      otherAnswers(adult: true);
      await tap(tester, 'one-piece');

      expect(api.detailCalls, ['frieren', 'one-piece']);
      expect(gate.isAdult('one-piece'), isTrue);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(comments.listed, isEmpty);
      expect(prompts, 0);
      expect(notices.single.$1, kCommentsLockedNoticeMessage);

      mode.setEnabled(true);
      notices.single.$2!();
      await frames(tester);
      expect(comments.listed, ['manga:one-piece']);
    });

    testWidgets(
        'another manga already known to be 18+ is not asked about: the '
        'locked notice at once', (tester) async {
      await openPage(tester);
      gate.mark('one-piece', adult: true);
      await tap(tester, 'one-piece');
      expect(api.detailCalls, ['frieren']);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(notices, hasLength(1));
      expect(prompts, 0);
    });

    testWidgets(
        'another manga whose details do not come: the viewer is told the '
        'reply could not be opened', (tester) async {
      await openPage(tester);
      otherAnswers(fails: true);
      await tap(tester, 'one-piece');
      expect(find.byType(CommentsSheet), findsNothing);
      expect(comments.listed, isEmpty);
      expect(find.text(kReplyThreadFailedTitle), findsOneWidget);
      expect(find.text(kReplyThreadFailedMessage), findsOneWidget);
      expect(notices, isEmpty);
      // AppNotice's timer.
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets(
        'another manga whose details take too long: a spinner for five '
        'seconds, then the same notice, and a late answer opens nothing',
        (tester) async {
      await openPage(tester);
      otherAnswers();
      api.detailGate = Completer<void>();
      await tap(tester, 'one-piece');
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(CommentsSheet), findsNothing);

      await tester.pump(const Duration(seconds: 5));
      await frames(tester);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(kReplyThreadFailedTitle), findsOneWidget);

      api.detailGate!.complete();
      await frames(tester);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(comments.listed, isEmpty);
      // AppNotice's timer.
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('with 18+ mode on another manga opens at once, unasked',
        (tester) async {
      mode.setEnabled(true);
      await openPage(tester);
      otherAnswers(adult: true);
      await tap(tester, 'one-piece');
      expect(api.detailCalls, ['frieren']);
      expect(comments.listed, ['manga:one-piece']);
      expect(prompts, 0);
    });

    testWidgets(
        'the open manga\'s own page did not load: the title is asked about '
        'again for the thread', (tester) async {
      await openPage(tester, fails: true);
      otherAnswers();
      await tap(tester, 'frieren');
      expect(api.detailCalls, ['frieren', 'frieren']);
      expect(comments.listed, ['manga:frieren']);
    });

    testWidgets('only with a manga\'s page on screen', (tester) async {
      await pumpApp(tester);
      expect(
          handMangaReplyToOpenDetailPage('frieren',
              title: 'Frieren', currentRoute: '/home-screen'),
          isFalse);
      // From anywhere else the tap pushes the page, as before.
      await tap(tester, 'frieren');
      expect(find.byType(MangaDetailView), findsOneWidget);
      expect(find.byType(CommentsSheet), findsOneWidget);
    });
  });
}
