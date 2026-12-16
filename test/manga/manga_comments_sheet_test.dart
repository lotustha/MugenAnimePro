import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/comment_service.dart';
import 'package:suraj_anime/app/modules/manga_detail/views/manga_comments_sheet.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/views/views/comments_sheet.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/filter_pill.dart';
import 'package:suraj_anime/widget/ui/app_sheet.dart';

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

  @override
  Future<({bool reacted, int count})?> react({required int commentId}) async {
    reacted.add(commentId);
    return (reacted: true, count: 5);
  }

  @override
  Future<List<AnimeComment>> replies({required int commentId}) async =>
      const [];

  @override
  Future<List<AnimeComment>> list({
    required String targetType,
    required String targetId,
    int page = 1,
    CommentSort sort = CommentSort.latest,
  }) async {
    listed.add('$targetType:$targetId');
    return thread;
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
  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('anime and episode sheets keep the plain signed-out text',
      (tester) async {
    for (final type in ['anime', 'episode']) {
      Get.reset();
      await _pump(
          tester,
          (context) => CommentsSheet.show(context,
              targetType: type, targetId: '/series/one-piece/', title: 'OP'));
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
            targetType: 'anime', targetId: '/series/one-piece/', title: 'OP'));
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
            targetType: 'anime', targetId: 'x', title: 'OP'));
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
                  targetType: 'anime', targetId: 'x', title: 'OP'),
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
                    targetType: 'anime', targetId: 'x', title: 'OP'),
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
}
