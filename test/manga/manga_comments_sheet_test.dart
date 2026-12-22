import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_comments_sheet.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/adult_titles.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_lock_guard.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/filter_pill.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';

import '../support/fake_device_lock.dart';
import '../support/storage_probe.dart';

/// A signed-out viewer with an empty thread; nothing touches the network.
class _SignedOutComments extends GetxService implements CommentService {
  final listed = <String>[];

  bool signedIn = false;

  @override
  bool get isSignedIn => signedIn;

  @override
  int get composerMaxLength => 500;

  String? uid;

  @override
  String? get currentUid => uid;

  List<AnimeComment> thread = const [];
  final reacted = <int>[];

  /// The calls the backend refuses for the 18+ lock: any of `list`,
  /// `replies`, `react`, `post`.
  final refused = <String>{};

  /// The title each call said its thread belongs to.
  final paths = <String?>[];

  /// What was sent with each post.
  final posted = <String>[];

  @override
  Future<({bool reacted, int count})?> react({
    required int commentId,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    reacted.add(commentId);
    paths.add(titlePath);
    if (refused.contains('react')) {
      onLocked?.call();
      return null;
    }
    return (reacted: true, count: 5);
  }

  @override
  Future<List<AnimeComment>> replies({
    required int commentId,
    String? titlePath,
    void Function()? onLocked,
  }) async {
    paths.add(titlePath);
    if (refused.contains('replies')) onLocked?.call();
    return const [];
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
    paths.add(titlePath);
    if (refused.contains('list')) {
      onLocked?.call();
      return const [];
    }
    return thread;
  }

  @override
  Future<CommentPostResult> post({
    required String targetType,
    required String targetId,
    required String body,
    int? parentId,
    int? videoPosition,
    String? titlePath,
  }) async {
    posted.add(body);
    paths.add(titlePath);
    if (refused.contains('post')) {
      return const CommentPostResult(
          false, 'This title is 18+.', null, kCommentAdultLockedCode);
    }
    return const CommentPostResult(true);
  }

  // Not banned: the sheet asks on open, and the answer is "no".
  @override
  final Rxn<CommentBan> ban = Rxn<CommentBan>();

  @override
  CommentBan? get activeBan => ban.value;

  @override
  Future<CommentBan?> refreshBanStatus() async => null;

  @override
  void clearEndedBan() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_SignedOutComments> _pump(
    WidgetTester tester, void Function(BuildContext) open) async {
  final service = _SignedOutComments();
  Get.put<CommentService>(service);
  await tester.pumpWidget(GetMaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
            onPressed: () => open(context), child: const Text('open')),
      ),
    ),
    getPages: [
      GetPage(
          name: Routes.LOGIN,
          page: () => const Scaffold(body: Text('login page'))),
    ],
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return service;
}

void main() {
  setUpAll(() async {
    // Turning 18+ mode on drops cached lists from the default box. Opened
    // here, before any test: a box first touched inside a widget test never
    // finishes opening.
    useTempStorageDir('gs_comments_sheet');
    await GetStorage.init();
  });

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('anime and episode sheets keep the plain signed-out text',
      (tester) async {
    for (final type in ['anime', 'episode']) {
      Get.reset();
      await _pump(
          tester,
          (context) => CommentsSheet.show(context,
              targetType: type, targetId: '/series/one-piece/',
              title: 'OP',
              titlePath: '/series/one-piece/'));
      expect(find.text('Sign in to join the conversation.'), findsOneWidget,
          reason: type);
      expect(find.byKey(const ValueKey('comments-sign-in')), findsNothing,
          reason: type);
    }
  });

  testWidgets('the manga sheet offers sign-in, which opens LOGIN',
      (tester) async {
    final service = await _pump(
        tester,
        (context) =>
            showMangaComments(context, slug: 'solo-leveling', title: 'SL'));
    expect(service.listed, ['manga:solo-leveling']);
    expect(find.byKey(const ValueKey('comments-sign-in')), findsOneWidget);
    expect(find.text('Sign in to join the conversation.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('comments-sign-in')));
    await tester.pumpAndSettle();
    expect(find.text('login page'), findsOneWidget);
    expect(find.byType(CommentsSheet), findsNothing);
  });

  testWidgets('the sheet frame is the elevated surface with a handle',
      (tester) async {
    await _pump(
        tester,
        (context) => CommentsSheet.show(context,
            targetType: 'anime', targetId: '/series/one-piece/',
              title: 'OP',
              titlePath: '/series/one-piece/'));
    expect(find.byType(AppSheetHandle), findsOneWidget);
    final frame = tester.widgetList<Container>(find.byType(Container)).where(
        (c) =>
            c.decoration is BoxDecoration &&
            (c.decoration as BoxDecoration).color == AppColors.surfaceElevated);
    expect(frame, isNotEmpty);
    expect((frame.first.decoration as BoxDecoration).borderRadius,
        const BorderRadius.vertical(top: Radius.circular(16)));
    expect(find.text('OP'), findsOneWidget);
  });

  testWidgets('sort options are FilterPills and switching reloads',
      (tester) async {
    final service = await _pump(
        tester,
        (context) => CommentsSheet.show(context,
            targetType: 'anime', targetId: 'x', title: 'OP', titlePath: 'x'));
    expect(find.byType(FilterPill), findsNWidgets(CommentSort.values.length));
    expect(find.byType(ChoiceChip), findsNothing);
    final other = CommentSort.values.last;
    await tester.tap(find.widgetWithText(FilterPill, other.label));
    await tester.pumpAndSettle();
    expect(service.listed.length, 2);
    expect(
        tester
            .widget<FilterPill>(find.widgetWithText(FilterPill, other.label))
            .selected,
        isTrue);
  });

  testWidgets('send icon is the text colour with text and textFaint without',
      (tester) async {
    final service = _SignedOutComments()..signedIn = true;
    Get.put<CommentService>(service);
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
              onPressed: () => CommentsSheet.show(context,
                  targetType: 'anime', targetId: 'x', title: 'OP', titlePath: 'x'),
              child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    Color sendColor() =>
        tester.widget<Icon>(find.byIcon(Icons.send_rounded)).color!;
    expect(sendColor(), AppColors.textFaint);
    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump();
    expect(sendColor(), AppColors.text);
  });

  group('thread actions', () {
    const mine = AnimeComment(
        id: 1, uid: 'me', displayName: 'Me', body: 'my words', createdAt: '');
    const other = AnimeComment(
        id: 2,
        uid: 'zed',
        displayName: 'Zed',
        body: 'zed words',
        createdAt: '',
        reactionCount: 4);

    Future<_SignedOutComments> open(WidgetTester tester) async {
      final service = _SignedOutComments()
        ..signedIn = true
        ..uid = 'me'
        ..thread = [mine, other];
      Get.put<CommentService>(service);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => CommentsSheet.show(context,
                    targetType: 'anime', targetId: 'x', title: 'OP', titlePath: 'x'),
                child: const Text('open')),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return service;
    }

    testWidgets('like calls the reaction handler for that comment',
        (tester) async {
      final service = await open(tester);
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();
      expect(service.reacted, [2]);
    });

    testWidgets('reply enters reply mode for that comment', (tester) async {
      await open(tester);
      expect(find.textContaining('Replying to'), findsNothing);
      await tester.tap(find.text('Reply').last);
      await tester.pumpAndSettle();
      expect(find.text('Replying to Zed'), findsOneWidget);
    });

    testWidgets('overflow menu: Delete on mine, Report and Block on others',
        (tester) async {
      await open(tester);
      final menus = find.byIcon(Icons.more_vert);
      await tester.tap(menus.first);
      await tester.pumpAndSettle();
      expect(find.text('Delete my comment'), findsOneWidget);
      expect(find.text('Report this comment'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(menus.last);
      await tester.pumpAndSettle();
      expect(find.text('Report this comment'), findsOneWidget);
      expect(find.text('Block Zed'), findsOneWidget);
      expect(find.text('Delete my comment'), findsNothing);
    });
  });

  group('the 18+ lock', () {
    const path = '/series/overflow/';
    const thread = [
      AnimeComment(
          id: 7,
          uid: 'zed',
          displayName: 'Zed',
          body: 'zed words',
          createdAt: '',
          reactionCount: 4,
          replyCount: 2),
    ];

    late Map<String, Object?> flags;
    late AdultMode mode;
    late AdultTitles titles;
    late FakeDeviceLock lock;
    late List<(String, VoidCallback?)> notices;

    setUp(() {
      flags = {};
      mode = AdultMode(read: (k) => flags[k], write: (k, v) => flags[k] = v);
      AdultMode.debugInstance = mode;
      titles = AdultTitles.memory(mode: mode);
      AdultTitles.debugInstance = titles;
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
      notices = [];
      adultLockedNoticeOverride =
          (message, then) => notices.add((message, then));
    });

    tearDown(() {
      AdultMode.debugInstance = null;
      AdultTitles.debugInstance = null;
      DeviceLock.debugInstance = null;
      MangaAdultGate.debugInstance = null;
      adultLockedNoticeOverride = null;
    });

    /// A page with one button that opens [path]'s thread.
    Future<_SignedOutComments> pumpPage(
      WidgetTester tester, {
      String targetType = 'anime',
      Set<String> refused = const {},
    }) async {
      final service = _SignedOutComments()
        ..signedIn = true
        ..uid = 'me'
        ..thread = thread
        ..refused.addAll(refused);
      Get.put<CommentService>(service);
      await tester.pumpWidget(GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
                onPressed: () => CommentsSheet.show(context,
                    targetType: targetType,
                    targetId: targetType == 'episode'
                        ? '/episode/overflow-1x1/'
                        : path,
                    title: 'Overflow',
                    titlePath: path),
                child: const Text('open')),
          ),
        ),
      ));
      return service;
    }

    Future<void> tapOpen(WidgetTester tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    final unlock = find.byKey(AdultLockedSheet.primaryKey);
    final panel = find.byKey(CommentsSheet.lockedKey);

    testWidgets(
        'a title known to be 18+ with the mode off: a sheet says the '
        'comments are locked, and nothing is asked of the server',
        (tester) async {
      titles.mark(path, adult: true);
      final service = await pumpPage(tester);
      await tapOpen(tester);

      expect(find.text(kCommentsLockedTitle), findsOneWidget);
      expect(find.text(kCommentsLockedBody), findsOneWidget);
      expect(find.text(kAdultUnlockLabel), findsOneWidget);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(service.listed, isEmpty);
      expect(lock.prompts, 0, reason: 'the phone is asked only on a tap');
    });

    testWidgets('an episode of that title is locked by the title\'s path',
        (tester) async {
      titles.mark(path, adult: true);
      final service = await pumpPage(tester, targetType: 'episode');
      await tapOpen(tester);
      expect(find.text(kCommentsLockedTitle), findsOneWidget);
      expect(service.listed, isEmpty);
    });

    testWidgets('Unlock 18+ asks the phone, then opens the real thread',
        (tester) async {
      titles.mark(path, adult: true);
      final service = await pumpPage(tester);
      await tapOpen(tester);
      await tester.tap(unlock);
      await tester.pumpAndSettle();

      expect(lock.prompts, 1);
      expect(mode.isOn, isTrue);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(find.text('zed words'), findsOneWidget);
      expect(service.listed, ['anime:$path']);
      expect(find.text(kCommentsLockedTitle), findsNothing);
      // The "18+ mode on" notice stays up for two seconds.
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('the phone not confirming opens nothing', (tester) async {
      titles.mark(path, adult: true);
      lock.answer = DeviceLockResult.cancelled;
      final service = await pumpPage(tester);
      await tapOpen(tester);
      await tester.tap(unlock);
      await tester.pumpAndSettle();

      expect(lock.prompts, 1);
      expect(mode.isOn, isFalse);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(service.listed, isEmpty);
    });

    testWidgets('"Not now" closes the sheet and asks nobody', (tester) async {
      titles.mark(path, adult: true);
      final service = await pumpPage(tester);
      await tapOpen(tester);
      await tester.tap(find.byKey(AdultLockedSheet.secondaryKey));
      await tester.pumpAndSettle();

      expect(lock.prompts, 0);
      expect(find.text(kCommentsLockedTitle), findsNothing);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(service.listed, isEmpty);
    });

    testWidgets('with the mode on, and for an ordinary title, it just opens',
        (tester) async {
      titles.mark(path, adult: true);
      mode.setEnabled(true);
      var service = await pumpPage(tester);
      await tapOpen(tester);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(service.listed, ['anime:$path']);
      expect(service.paths, [path],
          reason: 'the thread is asked for with its title');

      Get.reset();
      mode.setEnabled(false);
      titles.mark(path, adult: false);
      service = await pumpPage(tester);
      await tapOpen(tester);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(find.text('zed words'), findsOneWidget);
      expect(lock.prompts, 0);
    });

    testWidgets(
        'the server refusing an open thread swaps it for the locked panel: '
        'no "say something first", no sort bar, no composer', (tester) async {
      final service = await pumpPage(tester, refused: {'list'});
      await tapOpen(tester);

      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(panel, findsOneWidget);
      expect(find.text(kCommentsLockedTitle), findsOneWidget);
      expect(find.text(kCommentsLockedBody), findsOneWidget);
      expect(find.textContaining('No comments yet'), findsNothing);
      expect(find.byType(FilterPill), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Sign in to join the conversation.'), findsNothing);
      expect(service.listed, hasLength(1));
      expect(tester.takeException(), isNull);

      // Drawn straight on the sheet: no card of the page's darker shade
      // inside it.
      final boxes = tester.widgetList<DecoratedBox>(
          find.descendant(of: panel, matching: find.byType(DecoratedBox)));
      expect(
          boxes.where((b) =>
              b.decoration is BoxDecoration &&
              (b.decoration as BoxDecoration).color ==
                  KiroTokens.surfaceContainer),
          isEmpty);
      expect(tester.getSize(find.byKey(AdultLockedPanel.unlockKey)).height,
          greaterThanOrEqualTo(44));
    });

    group('an open thread follows the lock', () {
      Future<_SignedOutComments> openThread(WidgetTester tester) async {
        mode.setEnabled(true);
        titles.mark(path, adult: true);
        final service = await pumpPage(tester);
        await tapOpen(tester);
        expect(find.text('zed words'), findsOneWidget);
        return service;
      }

      testWidgets(
          '18+ mode turned off under it: the thread, the sort bar and the '
          'composer give way to the locked panel at once', (tester) async {
        await openThread(tester);
        mode.turnOff();
        await tester.pumpAndSettle();

        expect(panel, findsOneWidget);
        expect(find.text('zed words'), findsNothing);
        expect(find.byType(FilterPill), findsNothing);
        expect(find.byType(TextField), findsNothing);
        expect(notices, isEmpty,
            reason: 'the viewer turned it off themselves');
        expect(tester.takeException(), isNull);
      });

      testWidgets('the mode coming back on loads the thread again',
          (tester) async {
        final service = await openThread(tester);
        mode.turnOff();
        await tester.pumpAndSettle();
        mode.setEnabled(true);
        await tester.pumpAndSettle();

        expect(panel, findsNothing);
        expect(find.text('zed words'), findsOneWidget);
        expect(service.listed, hasLength(2));
      });

      testWidgets('its title turning out 18+ with the mode off closes it too',
          (tester) async {
        await pumpPage(tester);
        await tapOpen(tester);
        expect(find.text('zed words'), findsOneWidget);
        titles.mark(path, adult: true);
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        expect(find.text('zed words'), findsNothing);
      });

      testWidgets('an ordinary title\'s thread is untouched by the mode',
          (tester) async {
        mode.setEnabled(true);
        final service = await pumpPage(tester);
        await tapOpen(tester);
        mode.turnOff();
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text('zed words'), findsOneWidget);
        expect(service.listed, hasLength(1));
      });

      testWidgets(
          'a manga thread closes the same, and nothing more is sent from it',
          (tester) async {
        mode.setEnabled(true);
        final gate = MangaAdultGate.memory(ask: () async => true)
          ..mode = mode
          ..mark('solo-leveling', adult: true);
        MangaAdultGate.debugInstance = gate;
        final service = _SignedOutComments()
          ..signedIn = true
          ..uid = 'me'
          ..thread = thread;
        Get.put<CommentService>(service);
        await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => showMangaComments(context,
                      slug: 'solo-leveling', title: 'SL'),
                  child: const Text('open')),
            ),
          ),
        ));
        await tapOpen(tester);
        expect(find.text('zed words'), findsOneWidget);

        mode.turnOff();
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        expect(find.text('zed words'), findsNothing);
        expect(service.posted, isEmpty);
        expect(service.reacted, isEmpty);
      });
    });

    // The backend refuses only the threads it can tell are 18+; a manga
    // (like a Sub/Dub title) has nobody else to refuse it, so the sheet
    // checks before it sends anything. The manga is marked 18+ behind the
    // open sheet here, which stands in for the moment between the lock
    // changing and the panel being drawn.
    group('nothing is sent from a thread that is closed', () {
      late MangaAdultGate gate;

      Future<_SignedOutComments> pumpSheet(WidgetTester tester) async {
        gate = MangaAdultGate.memory(ask: () async => true)..mode = mode;
        MangaAdultGate.debugInstance = gate;
        final service = _SignedOutComments()
          ..signedIn = true
          ..uid = 'me'
          ..thread = thread;
        Get.put<CommentService>(service);
        await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                  onPressed: () => showMangaComments(context,
                      slug: 'solo-leveling', title: 'SL'),
                  child: const Text('open')),
            ),
          ),
        ));
        await tapOpen(tester);
        expect(find.text('zed words'), findsOneWidget);
        gate.mark('solo-leveling', adult: true);
        return service;
      }

      testWidgets('a comment is not posted, and stays in the box',
          (tester) async {
        final service = await pumpSheet(tester);
        await tester.enterText(find.byType(TextField), 'first!');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(service.posted, isEmpty);
        expect(panel, findsOneWidget);
        expect(notices.single.$1, kCommentsLockedNoticeMessage);

        mode.setEnabled(true);
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        expect(find.text('first!'), findsOneWidget);
      });

      testWidgets('a like is not sent', (tester) async {
        final service = await pumpSheet(tester);
        await tester.tap(find.text('4'));
        await tester.pumpAndSettle();
        expect(service.reacted, isEmpty);
        expect(panel, findsOneWidget);
        expect(notices.single.$1, kCommentsLockedNoticeMessage);
      });

      testWidgets('replies are not asked for', (tester) async {
        final service = await pumpSheet(tester);
        final before = service.paths.length;
        await tester.tap(find.text('2 replies'));
        await tester.pumpAndSettle();
        expect(service.paths, hasLength(before));
        expect(panel, findsOneWidget);
      });
    });

    testWidgets('the page\'s own locked panel keeps its card', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: AdultLockedPanel(key: ValueKey('page-panel')))));
      final boxes = tester.widgetList<DecoratedBox>(find.descendant(
          of: find.byKey(const ValueKey('page-panel')),
          matching: find.byType(DecoratedBox)));
      expect(
          boxes.where((b) =>
              b.decoration is BoxDecoration &&
              (b.decoration as BoxDecoration).color ==
                  KiroTokens.surfaceContainer),
          hasLength(1));
    });

    testWidgets('Unlock 18+ on that panel loads the thread in place',
        (tester) async {
      final service = await pumpPage(tester, refused: {'list'});
      await tapOpen(tester);
      service.refused.clear();
      await tester.tap(find.byKey(AdultLockedPanel.unlockKey));
      await tester.pumpAndSettle();

      expect(lock.prompts, 1);
      expect(mode.isOn, isTrue);
      expect(panel, findsNothing);
      expect(find.text('zed words'), findsOneWidget);
      expect(find.byType(FilterPill), findsNWidgets(CommentSort.values.length));
      expect(find.byType(TextField), findsOneWidget);
      expect(service.listed, hasLength(2));
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('a refused unlock leaves the panel where it is',
        (tester) async {
      lock.answer = DeviceLockResult.cancelled;
      final service = await pumpPage(tester, refused: {'list'});
      await tapOpen(tester);
      await tester.tap(find.byKey(AdultLockedPanel.unlockKey));
      await tester.pumpAndSettle();

      expect(panel, findsOneWidget);
      expect(service.listed, hasLength(1));
    });

    testWidgets('a like the server refuses: the locked notice and the panel',
        (tester) async {
      final service = await pumpPage(tester, refused: {'react'});
      await tapOpen(tester);
      await tester.tap(find.text('4'));
      await tester.pumpAndSettle();

      expect(service.reacted, [7]);
      expect(notices.single.$1, kCommentsLockedNoticeMessage);
      expect(panel, findsOneWidget);
      expect(find.text('zed words'), findsNothing);
    });

    testWidgets('replies the server refuses close the thread too',
        (tester) async {
      await pumpPage(tester, refused: {'replies'});
      await tapOpen(tester);
      await tester.tap(find.text('2 replies'));
      await tester.pumpAndSettle();

      expect(panel, findsOneWidget);
      expect(find.text('zed words'), findsNothing);
    });

    testWidgets(
        'a post the server refuses: the panel, the notice, and what was '
        'typed is still there after unlocking', (tester) async {
      final service = await pumpPage(tester, refused: {'post'});
      await tapOpen(tester);
      await tester.enterText(find.byType(TextField), 'first!');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(service.posted, ['first!']);
      expect(panel, findsOneWidget);
      expect(find.text('Not posted'), findsNothing);
      expect(notices.single.$1, kCommentsLockedNoticeMessage);

      service.refused.clear();
      mode.setEnabled(true);
      notices.single.$2!();
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      expect(find.text('first!'), findsOneWidget);
    });

    testWidgets(
        'a manga the gate keeps closed: the locked sheet, then the thread '
        'once the phone confirms', (tester) async {
      final gate = MangaAdultGate.memory(ask: () async => true)
        ..mode = mode
        ..unlock = (() async => DeviceLockResult.success)
        ..mark('solo-leveling', adult: true);
      MangaAdultGate.debugInstance = gate;
      final service = await _pump(
          tester,
          (context) =>
              showMangaComments(context, slug: 'solo-leveling', title: 'SL'));

      expect(find.text(kCommentsLockedTitle), findsOneWidget);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(service.listed, isEmpty);

      await tester.tap(unlock);
      await tester.pumpAndSettle();
      expect(mode.isOn, isTrue);
      expect(find.byType(CommentsSheet), findsOneWidget);
      expect(service.listed, ['manga:solo-leveling']);
      expect(service.paths, [null],
          reason: 'a manga slug is never recorded as an anime title');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('a manga the phone does not confirm stays closed',
        (tester) async {
      final gate = MangaAdultGate.memory(ask: () async => true)
        ..mode = mode
        ..unlock = (() async => DeviceLockResult.cancelled)
        ..mark('solo-leveling', adult: true);
      MangaAdultGate.debugInstance = gate;
      final service = await _pump(
          tester,
          (context) =>
              showMangaComments(context, slug: 'solo-leveling', title: 'SL'));
      await tester.tap(unlock);
      await tester.pumpAndSettle();

      expect(mode.isOn, isFalse);
      expect(find.byType(CommentsSheet), findsNothing);
      expect(service.listed, isEmpty);
    });

    testWidgets('an ordinary manga, and an 18+ one with the mode on, open',
        (tester) async {
      final gate = MangaAdultGate.memory(ask: () async => true)
        ..mode = mode
        ..mark('adult-one', adult: true);
      MangaAdultGate.debugInstance = gate;
      var service = await _pump(tester,
          (context) => showMangaComments(context, slug: 'plain', title: 'P'));
      expect(service.listed, ['manga:plain']);

      Get.reset();
      mode.setEnabled(true);
      service = await _pump(
          tester,
          (context) =>
              showMangaComments(context, slug: 'adult-one', title: 'A'));
      expect(service.listed, ['manga:adult-one']);
    });
  });
}
