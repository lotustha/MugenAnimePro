import 'dart:async';

import 'package:flutter/material.dart';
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
import 'package:suraj_anime/app/modules/manga_detail/controllers/manga_detail_controller.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_detail_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';

import '../support/storage_probe.dart';
import 'fake_manga_api.dart';

// A tapped reply notification on a manga thread: the push only says "open
// the thread" in the route's arguments. The page opens it once the title
// has loaded and is not closed to this viewer; an 18+ title with 18+ mode
// off is just its page, and the phone's lock is never asked for.

Map<String, dynamic> _json({bool adult = false}) => {
      'title': 'Frieren',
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
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    MangaAdultGate.debugInstance = null;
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
  /// answers, held back until [FakeMangaApi.detailGate] completes.
  Future<MangaDetailController> pumpApp(
    WidgetTester tester, {
    bool adult = false,
    bool fails = false,
    bool held = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    api = FakeMangaApi()
      ..detailGate = held ? Completer<void>() : null
      ..detailFor = (slug) {
        if (fails) throw const MangaApiException(502, 'down');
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

  testWidgets('a title that did not load opens nothing', (tester) async {
    final c = await pumpApp(tester, fails: true);
    await tapReply(tester);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
    expect(c.commentsToOpen.value, isFalse);
    // A retry that works is an ordinary load: the dropped thread stays so.
    api.detailFor = (slug) => MangaDetail.fromJson(_json());
    await c.load();
    await frames(tester);
    expect(find.byType(CommentsSheet), findsNothing);
  });

  testWidgets('a like or a new-chapter push opens the page alone',
      (tester) async {
    await pumpApp(tester);
    await tapReply(tester, openSheet: false);
    expect(find.byType(MangaDetailView), findsOneWidget);
    expect(find.byType(CommentsSheet), findsNothing);
    expect(comments.listed, isEmpty);
  });
}
