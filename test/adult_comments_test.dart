import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/controllers/anime_detail_controller.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';
import 'package:suraj_anime/app/views/views/community_comments_shelf.dart';
import 'package:suraj_anime/app/views/views/episode_comment_ticker.dart';

import 'support/fake_device_lock.dart';
import 'support/storage_probe.dart';

// Comments of an 18+ title while 18+ mode is off. The backend answers every
// gated comment call with HTTP 200 and
// `{"status":"error","code":"adult_locked"}`; these pin that the refusal
// reaches whoever asked, that the title is remembered, and that the places
// showing comments (the episode card under the player, the home shelf) show
// none of a locked title's.

const _path = '/series/overflow/';
const _episode = '/episode/overflow-1x1/';

const _lockedBody = {
  'status': 'error',
  'code': 'adult_locked',
  'message': 'This title is 18+. Turn on 18+ mode to see its comments.',
};

Map<String, dynamic> _commentJson(int id, {int? at}) => {
      'id': id,
      'uid': 'u$id',
      'displayName': 'Asha',
      'body': 'comment $id',
      'createdAt': '2h',
      if (at != null) 'videoPosition': at,
    };

/// The backend, answering each path with what the test put in [answers]
/// (the 18+ refusal for every path in [refused]) and recording the calls.
class _Backend implements HttpClientAdapter {
  final answers = <String, Object?>{};
  final refused = <String>{};
  final seen = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final path = options.uri.path;
    seen.add('${options.method} $path');
    final body = refused.contains(path) ? _lockedBody : answers[path];
    return ResponseBody.fromString(jsonEncode(body ?? {}), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// The comment service as the widgets see it: a timeline and a feed the
/// test sets, and a count of what was asked.
class _Comments extends GetxService implements CommentService {
  EpisodeCommentTimeline timelineAnswer = const EpisodeCommentTimeline();
  List<CommentFeedItem> feed = const [];

  final timelines = <String>[];
  final timelinePaths = <String?>[];
  final listed = <String>[];
  int recents = 0;

  @override
  bool get isSignedIn => false;

  @override
  String? get currentUid => null;

  @override
  int get composerMaxLength => 500;

  @override
  final Rxn<CommentBan> ban = Rxn<CommentBan>();

  @override
  CommentBan? get activeBan => ban.value;

  @override
  Future<CommentBan?> refreshBanStatus() async => null;

  @override
  void clearEndedBan() {}

  @override
  Future<EpisodeCommentTimeline> timeline({
    required String targetId,
    String? titlePath,
  }) async {
    timelines.add(targetId);
    timelinePaths.add(titlePath);
    return timelineAnswer;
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
    listed.add('$targetType:$targetId');
    return const [];
  }

  @override
  Future<List<CommentFeedItem>> recent({int limit = 12}) async {
    recents++;
    return feed;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CommentFeedItem _card(String title, String detailUrl, int total) =>
    CommentFeedItem(
      title: title,
      imageUrl: '',
      detailUrl: detailUrl,
      total: total,
      comments: [
        FeedComment(
          displayName: 'Asha',
          body: 'about $title',
          targetType: 'anime',
          targetId: detailUrl,
        ),
      ],
    );

void main() {
  late Map<String, Object?> flags;
  late AdultMode mode;
  late AdultTitles titles;

  setUpAll(() async {
    // The episode card reads its "hidden" preference, and turning 18+ mode
    // on drops cached lists: both from the default box.
    useTempStorageDir('gs_adult_comments');
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    flags = {};
    mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
    AdultMode.debugInstance = mode;
    titles = AdultTitles.memory(mode: mode);
    AdultTitles.debugInstance = titles;
  });

  tearDown(() {
    AdultMode.debugInstance = null;
    AdultTitles.debugInstance = null;
    DeviceLock.debugInstance = null;
    Get.reset();
  });

  group('the backend\'s refusal', () {
    test('is told apart from every other answer', () {
      expect(commentAnswerLocked(_lockedBody), isTrue);
      expect(commentAnswerLocked({'status': 'error', 'code': 'comment_banned'}),
          isFalse);
      expect(
          commentAnswerLocked({'status': 'error', 'message': 'no'}), isFalse);
      expect(commentAnswerLocked({'status': 'success', 'code': 'adult_locked'}),
          isFalse);
      expect(commentAnswerLocked(null), isFalse);
      expect(commentAnswerLocked('adult_locked'), isFalse);
      expect(commentAnswerLocked(const []), isFalse);
    });

    test('an episode timeline parsed from it is locked and empty', () {
      final t = EpisodeCommentTimeline.fromJson(_lockedBody);
      expect(t.locked, isTrue);
      expect(t.total, 0);
      expect(t.isEmpty, isTrue);
      expect(const EpisodeCommentTimeline().locked, isFalse);
      expect(const CommentSummary().locked, isFalse);
      expect(const CommentPostResult(true).locked, isFalse);
      expect(const CommentPostResult(false, 'no').locked, isFalse);
    });
  });

  group('CommentService', () {
    late _Backend backend;
    late CommentService service;
    String? uid;

    setUp(() {
      backend = _Backend();
      uid = 'me';
      final dio = Dio(BaseOptions(baseUrl: 'https://backend.example'))
        ..httpClientAdapter = backend;
      service = CommentService(dio: () => dio, uid: () => uid);
    });

    group('a thread', () {
      test('refused: empty, the caller is told, the title is remembered',
          () async {
        backend.refused.add('/comments');
        var told = 0;
        final got = await service.list(
            targetType: 'anime',
            targetId: _path,
            titlePath: _path,
            onLocked: () => told++);
        expect(got, isEmpty);
        expect(told, 1);
        expect(titles.isAdult(_path), isTrue);
        expect(titles.blocks(_path), isTrue);
      });

      test('refused with nobody listening still answers empty', () async {
        backend.refused.add('/comments');
        expect(
            await service.list(targetType: 'anime', targetId: _path), isEmpty);
        expect(titles.isAdult(_path), isFalse,
            reason: 'nothing is remembered without the title');
      });

      test('answered: the comments, and nothing else happens', () async {
        backend.answers['/comments'] = {
          'status': 'success',
          'comments': [_commentJson(1), _commentJson(2)],
        };
        var told = 0;
        final got = await service.list(
            targetType: 'anime',
            targetId: _path,
            titlePath: _path,
            onLocked: () => told++);
        expect([for (final c in got) c.id], [1, 2]);
        expect(told, 0);
        expect(titles.isAdult(_path), isFalse);
      });

      test('any other error is an empty thread, not a locked one', () async {
        backend.answers['/comments'] = {'status': 'error', 'message': 'busy'};
        var told = 0;
        final got = await service.list(
            targetType: 'anime',
            targetId: _path,
            titlePath: _path,
            onLocked: () => told++);
        expect(got, isEmpty);
        expect(told, 0);
        expect(titles.isAdult(_path), isFalse);
      });
    });

    group('replies', () {
      test('refused: empty, told, remembered', () async {
        backend.refused.add('/comments/replies');
        var told = 0;
        final got = await service.replies(
            commentId: 7, titlePath: _path, onLocked: () => told++);
        expect(got, isEmpty);
        expect(told, 1);
        expect(titles.isAdult(_path), isTrue);
      });

      test('answered: the replies', () async {
        backend.answers['/comments/replies'] = {
          'status': 'success',
          'comments': [_commentJson(8)],
        };
        var told = 0;
        final got = await service.replies(
            commentId: 7, titlePath: _path, onLocked: () => told++);
        expect(got.single.id, 8);
        expect(told, 0);
      });
    });

    group('the summary', () {
      test('refused: locked, with no count and no preview', () async {
        backend.refused.add('/comments/summary');
        final s = await service.summary(
            targetType: 'anime', targetId: _path, titlePath: _path);
        expect(s.locked, isTrue);
        expect(s.total, 0);
        expect(s.latest, isNull);
        expect(titles.isAdult(_path), isTrue);
      });

      test('answered: the count and the latest comment', () async {
        backend.answers['/comments/summary'] = {
          'status': 'success',
          'total': 12,
          'latest': _commentJson(3),
        };
        final s = await service.summary(
            targetType: 'anime', targetId: _path, titlePath: _path);
        expect(s.locked, isFalse);
        expect(s.total, 12);
        expect(s.latest?.id, 3);
        expect(titles.isAdult(_path), isFalse);
      });

      test('any other error is an empty, unlocked summary', () async {
        backend.answers['/comments/summary'] = {'status': 'error'};
        final s = await service.summary(
            targetType: 'anime', targetId: _path, titlePath: _path);
        expect(s.locked, isFalse);
        expect(s.total, 0);
      });
    });

    group('an episode timeline', () {
      test('refused: locked, and the title is remembered', () async {
        backend.refused.add('/comments/timeline');
        final t = await service.timeline(targetId: _episode, titlePath: _path);
        expect(t.locked, isTrue);
        expect(t.recent, isEmpty);
        expect(titles.isAdult(_path), isTrue);
      });

      test('answered: the comments by position', () async {
        backend.answers['/comments/timeline'] = {
          'status': 'success',
          'total': 2,
          'anchored': [_commentJson(2, at: 90), _commentJson(1, at: 30)],
          'recent': [_commentJson(2, at: 90)],
        };
        final t = await service.timeline(targetId: _episode, titlePath: _path);
        expect(t.locked, isFalse);
        expect(t.total, 2);
        expect([for (final c in t.anchored) c.id], [1, 2]);
        expect(titles.isAdult(_path), isFalse);
      });
    });

    group('a like', () {
      test('refused: nothing changed, told, remembered', () async {
        backend.refused.add('/comments/react');
        var told = 0;
        final r = await service.react(
            commentId: 7, titlePath: _path, onLocked: () => told++);
        expect(r, isNull);
        expect(told, 1);
        expect(titles.isAdult(_path), isTrue);
      });

      test('answered: the new state', () async {
        backend.answers['/comments/react'] = {
          'status': 'success',
          'reacted': true,
          'reactionCount': 5,
        };
        var told = 0;
        final r = await service.react(
            commentId: 7, titlePath: _path, onLocked: () => told++);
        expect(r, isNotNull);
        expect(r!.reacted, isTrue);
        expect(told, 0);
      });

      test('any other failure is the plain "did not work"', () async {
        backend.answers['/comments/react'] = {'status': 'error'};
        var told = 0;
        expect(
            await service.react(
                commentId: 7, titlePath: _path, onLocked: () => told++),
            isNull);
        expect(told, 0);
      });

      test('signed out: nothing is sent', () async {
        uid = null;
        expect(await service.react(commentId: 7, titlePath: _path), isNull);
        expect(backend.seen, isEmpty);
      });
    });

    group('a post', () {
      Future<CommentPostResult> send() => service.post(
          targetType: 'episode',
          targetId: _episode,
          body: 'first!',
          titlePath: _path);

      test('refused: not posted, the code says why, remembered', () async {
        backend.refused.add('/comments');
        final r = await send();
        expect(r.ok, isFalse);
        expect(r.locked, isTrue);
        expect(r.code, kCommentAdultLockedCode);
        expect(r.message, _lockedBody['message']);
        expect(r.ban, isNull);
        expect(titles.isAdult(_path), isTrue);
        expect(backend.seen, ['POST /comments']);
      });

      test('posted', () async {
        backend.answers['/comments'] = {'status': 'success'};
        final r = await send();
        expect(r.ok, isTrue);
        expect(r.locked, isFalse);
        expect(titles.isAdult(_path), isFalse);
      });

      test('a rate limit keeps its own message and is not a lock', () async {
        backend.answers['/comments'] = {
          'status': 'error',
          'code': 'rate_limited',
          'message': 'Slow down.',
        };
        final r = await send();
        expect(r.ok, isFalse);
        expect(r.locked, isFalse);
        expect(r.code, 'rate_limited');
        expect(r.message, 'Slow down.');
      });

      test('an error with no code reads as before', () async {
        backend.answers['/comments'] = {
          'status': 'error',
          'message': 'Too long.'
        };
        final r = await send();
        expect(r.ok, isFalse);
        expect(r.code, isNull);
        expect(r.message, 'Too long.');
      });
    });
  });

  group('a comment push', () {
    final anime = SmallAnimeDetail(
        title: 'Overflow', imageUrl: '', detailUrl: _path, subCount: 0);

    test('a reply hands the page its thread instead of opening it', () {
      final args = commentPushDetailArguments(
          anime, {'targetType': 'episode', 'targetId': _episode},
          openSheet: true);
      expect(args, isA<AnimeDetailArguments>());
      final a = args as AnimeDetailArguments;
      expect(a.anime, same(anime));
      expect(a.openComments!.targetType, 'episode');
      expect(a.openComments!.targetId, _episode);
      expect(a.openComments!.title, 'Overflow');
    });

    test('with no target of its own the thread is the title\'s', () {
      final a = commentPushDetailArguments(anime, const {}, openSheet: true)
          as AnimeDetailArguments;
      expect(a.openComments!.targetType, 'anime');
      expect(a.openComments!.targetId, _path);
    });

    test('a like opens the page alone, as before', () {
      expect(
          commentPushDetailArguments(
              anime, {'targetType': 'episode', 'targetId': _episode},
              openSheet: false),
          same(anime));
    });

    test('a reply about nothing nameable opens the page alone', () {
      final nameless = SmallAnimeDetail(
          title: 'Overflow', imageUrl: '', detailUrl: '', subCount: 0);
      expect(commentPushDetailArguments(nameless, const {}, openSheet: true),
          same(nameless));
    });
  });

  group('the episode card under the player', () {
    late _Comments comments;
    late FakeDeviceLock lock;
    late RxInt playhead;

    setUp(() async {
      await GetStorage().erase();
      comments = Get.put<CommentService>(_Comments()) as _Comments
        ..timelineAnswer = EpisodeCommentTimeline(
          total: 3,
          recent: [
            AnimeComment.fromJson(_commentJson(1))!,
          ],
        );
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
      playhead = 0.obs;
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const Spacer(),
              EpisodeCommentTicker(
                targetId: _episode,
                sheetTitle: 'Overflow · E1',
                titlePath: _path,
                playhead: playhead,
              ),
            ],
          ),
        ),
      ));
      await tester.pump();
      await tester.pump();
    }

    /// The card rotates on a timer; taking it off the tree ends that.
    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    }

    final lockedLine = find.byKey(EpisodeCommentTicker.lockedKey);

    testWidgets(
        'a title known to be 18+ with the mode off: one locked line, and '
        'the conversation is not asked for', (tester) async {
      titles.mark(_path, adult: true);
      await pump(tester);

      expect(lockedLine, findsOneWidget);
      expect(find.text(kCommentsLockedTitle), findsOneWidget);
      expect(find.text(kAdultUnlockLabel), findsOneWidget);
      expect(find.textContaining('Comments:'), findsNothing);
      expect(find.text('comment 1'), findsNothing);
      expect(comments.timelines, isEmpty);
      expect(tester.getSize(lockedLine).height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });

    testWidgets('the locked line reads as one button', (tester) async {
      final handle = tester.ensureSemantics();
      titles.mark(_path, adult: true);
      await pump(tester);
      expect(
          find.bySemanticsLabel('$kCommentsLockedTitle. $kCommentsLockedBody'),
          findsOneWidget);
      handle.dispose();
      await unmount(tester);
    });

    testWidgets('an ordinary title shows its conversation as before',
        (tester) async {
      await pump(tester);
      expect(lockedLine, findsNothing);
      expect(find.text('Comments: 3'), findsOneWidget);
      expect(find.text('comment 1'), findsOneWidget);
      expect(comments.timelines, [_episode]);
      expect(comments.timelinePaths, [_path],
          reason: 'asked for with its title');
      await unmount(tester);
    });

    testWidgets('with the mode on an 18+ title shows its conversation',
        (tester) async {
      titles.mark(_path, adult: true);
      mode.setEnabled(true);
      await pump(tester);
      expect(lockedLine, findsNothing);
      expect(find.text('comment 1'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('the backend refusing the conversation locks the card',
        (tester) async {
      comments.timelineAnswer = const EpisodeCommentTimeline(locked: true);
      await pump(tester);
      expect(comments.timelines, [_episode]);
      expect(lockedLine, findsOneWidget);
      expect(find.textContaining('Comments:'), findsNothing);
      await unmount(tester);
    });

    testWidgets('turning the mode off empties an open card at once',
        (tester) async {
      titles.mark(_path, adult: true);
      mode.setEnabled(true);
      await pump(tester);
      expect(find.text('comment 1'), findsOneWidget);

      mode.turnOff();
      await tester.pump();
      expect(lockedLine, findsOneWidget);
      expect(find.text('comment 1'), findsNothing);
      // Nothing more is asked while it is locked, whatever the player does.
      final asked = comments.timelines.length;
      playhead.value = 40;
      await tester.pump(const Duration(seconds: 8));
      expect(comments.timelines, hasLength(asked));
      await unmount(tester);
    });

    testWidgets('an ordinary title is untouched by the mode going off',
        (tester) async {
      mode.setEnabled(true);
      await pump(tester);
      mode.turnOff();
      await tester.pump();
      expect(lockedLine, findsNothing);
      expect(find.text('comment 1'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets(
        'the locked line opens the "Comments are locked" sheet; unlocking '
        'there brings the conversation back to the card', (tester) async {
      titles.mark(_path, adult: true);
      await pump(tester);
      await tester.tap(lockedLine);
      await tester.pumpAndSettle();
      expect(find.text(kCommentsLockedBody), findsOneWidget);
      expect(lock.prompts, 0);

      await tester.tap(find.byKey(AdultLockedSheet.primaryKey));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(lock.prompts, 1);
      expect(mode.isOn, isTrue);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(comments.listed, ['episode:$_episode']);
      expect(comments.timelines, [_episode],
          reason: 'the card loaded once the mode came on');

      Navigator.of(tester.element(find.byType(CommentsSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(lockedLine, findsNothing);
      expect(find.text('comment 1'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('the home comments shelf', () {
    late _Comments comments;

    setUp(() {
      comments = Get.put<CommentService>(_Comments()) as _Comments
        ..feed = [_card('Naruto', '/series/naruto/', 5)];
    });

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const GetMaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: CommunityCommentsShelf()),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('turning 18+ mode on asks for the feed again', (tester) async {
      await pump(tester);
      expect(comments.recents, 1);
      expect(find.text('5 comments'), findsOneWidget);

      // What the backend sends once it is told the mode is on.
      comments.feed = [
        _card('Naruto', '/series/naruto/', 5),
        _card('Overflow', _path, 3),
      ];
      mode.setEnabled(true);
      await tester.pumpAndSettle();
      expect(comments.recents, 2);
      expect(find.text('3 comments'), findsOneWidget);
      expect(find.text('5 comments'), findsOneWidget);
    });

    testWidgets(
        'turning it off takes a known 18+ title off the shelf at once, '
        'then asks again', (tester) async {
      titles.mark(_path, adult: true);
      mode.setEnabled(true);
      comments.feed = [
        _card('Naruto', '/series/naruto/', 5),
        _card('Overflow', _path, 3),
      ];
      await pump(tester);
      expect(find.text('3 comments'), findsOneWidget);

      comments.feed = [_card('Naruto', '/series/naruto/', 5)];
      mode.turnOff();
      await tester.pump();
      expect(find.text('3 comments'), findsNothing,
          reason: 'gone before the new feed is in');
      expect(find.text('5 comments'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(comments.recents, 2);
      expect(find.text('3 comments'), findsNothing);
    });

    testWidgets(
        'a feed that still carries a known 18+ title (an older cache) '
        'does not show it while the mode is off', (tester) async {
      titles.mark(_path, adult: true);
      comments.feed = [
        _card('Naruto', '/series/naruto/', 5),
        _card('Overflow', _path, 3),
      ];
      await pump(tester);
      expect(find.text('5 comments'), findsOneWidget);
      expect(find.text('3 comments'), findsNothing);
    });

    testWidgets('a shelf that has left the page is not reloaded',
        (tester) async {
      await pump(tester);
      await tester.pumpWidget(const SizedBox());
      mode.setEnabled(true);
      await tester.pump();
      expect(comments.recents, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
