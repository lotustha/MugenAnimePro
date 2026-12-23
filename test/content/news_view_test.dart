import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/modules/news/views/news_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/paged_list.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

const _retryMore = 'Couldn’t load more · Retry';

// 85 characters. The test font is one em per glyph, so this is 6 lines in a
// phone row (14 glyphs a line beside the thumb, cut at 2) and 5 in the
// lead card.
const _long85 =
    'Daoko Releases New Album With Many Guests On Every Track In Red Or Tan '
    'Editions Today';

final _list = find.byKey(const ValueKey('news-list'));
final _spacer = find.byKey(const ValueKey('news-bottom-spacer'));

List<Post> _posts(int from, int to) =>
    [for (var i = from; i <= to; i++) postFixture(i)];

Finder _in(Type host, Finder what) =>
    find.descendant(of: find.byType(host), matching: what);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
        find.descendant(of: _list, matching: find.byType(Scrollable)).first)
    .position;

/// Drags far past the end, a few times: every drag is a run of scroll ticks.
Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.drag(_list, const Offset(0, -3000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pull(WidgetTester tester, Finder on) async {
  await tester.fling(on, const Offset(0, 300), 1000);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1)); // the scroll settles
  await tester.pump(const Duration(seconds: 1)); // the indicator arms
  await tester.pump(const Duration(seconds: 1)); // and leaves
}

/// Taps `Retry` and lets the refresher snap in, ask, and leave again.
Future<void> _tapRetry(WidgetTester tester) async {
  await tester.tap(find.text('Retry'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50)); // the spinner starts
  await tester.pump(const Duration(milliseconds: 200)); // the call goes out
  await tester.pump(); // its answer is drawn
  await tester.pump(const Duration(seconds: 1)); // the indicator leaves
}

/// How wide the refresher's spinner is on screen, with the scale it is drawn
/// at: about 40 when it is up, down to nothing as it leaves.
double _spinnerWidth(WidgetTester tester) =>
    tester.getRect(find.byType(RefreshProgressIndicator)).width;

/// Lets an [AppNotice] run its four seconds and remove itself.
Future<void> _letNoticeGo(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

void main() {
  var n = 0;
  late GetStorage box;
  late FakeContentApi fake;

  setUp(Get.reset);
  setUp(() async {
    box = await tempBox('news_view_${n++}');
    fake = FakeContentApi();
  });
  tearDown(Get.reset);

  void seedCache(List<Post> posts) =>
      box.write(NewsController.cacheKey, [for (final p in posts) p.toJson()]);

  Future<NewsController> pumpNews(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    double textScale = 1,
    void Function(Post post)? onOpen,
    Widget Function(Widget news)? wrap,
    bool embedded = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = Get.put(NewsController(api: fake, box: box));
    final news = NewsView(embedded: embedded, onOpen: onOpen ?? (_) {});
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: wrap == null ? news : wrap(news),
    ));
    await tester.pump();
    await tester.pump();
    return controller;
  }

  test('NEWS_DETAIL is /news-detail', () {
    expect(Routes.NEWS_DETAIL, '/news-detail');
  });

  group('the list', () {
    testWidgets('three posts with no images: a lead card and two row cards',
        (tester) async {
      fake.postPages = {1: _posts(1, 3)};
      await pumpNews(tester);

      final scaffold =
          tester.widget<Scaffold>(_in(NewsView, find.byType(Scaffold)));
      expect(scaffold.backgroundColor, KiroTokens.surface);
      final bar =
          tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar));
      expect(bar.title, 'News');
      expect(_in(KiroPageAppBar, find.text('News')), findsOneWidget);
      // The posts carry no categories: no chips.
      expect(find.byKey(const ValueKey('news-chips')), findsNothing);

      // The lead card.
      expect(find.byType(NewsHeroCard), findsOneWidget);
      final hero = tester.getRect(find.byType(NewsHeroCard));
      expect(hero.left, 16);
      expect(hero.width, 368);
      expect(hero.top, tester.getRect(_list).top + 12);
      final heroTitle =
          tester.widget<Text>(_in(NewsHeroCard, find.text('Post 1')));
      // headline-md: Space Grotesk SemiBold 20 on a 24 px line.
      expect(heroTitle.style, KiroText.headlineMd);
      expect(heroTitle.maxLines, isNull);
      expect(heroTitle.overflow, isNot(TextOverflow.ellipsis));
      final summary =
          tester.widget<Text>(_in(NewsHeroCard, find.text('Summary 1')));
      expect(summary.maxLines, 2);
      expect(summary.style!.fontFamily, KiroTokens.bodyFont);
      expect(summary.style!.fontSize, 12);
      expect(summary.style!.color, KiroTokens.onSurfaceVariant);
      // No picture: the card still holds its 16:9 box, with nothing to load.
      final heroImage = tester
          .widget<ContentImage>(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(heroImage.url, '');
      expect(heroImage.cache, ContentCache.news);
      final heroBox =
          tester.getSize(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(heroBox.width, 368);
      expect(heroBox.height, closeTo(368 * 9 / 16, 0.01));

      // The section heading, 24 under the card, and the rows 12 under it.
      final heading = tester.getRect(find.text('Latest updates'));
      expect(heading.top, closeTo(hero.bottom + 24, 0.01));
      expect(tester.getRect(find.widgetWithText(NewsRow, 'Post 2')).top,
          closeTo(heading.bottom + 12, 0.01));

      // The rows.
      expect(find.byType(NewsRow), findsNWidgets(2));
      for (final title in ['Post 2', 'Post 3']) {
        final row = find.widgetWithText(NewsRow, title);
        final text = tester
            .widget<Text>(find.descendant(of: row, matching: find.text(title)));
        expect(text.style, KiroText.titleMd);
        expect(text.maxLines, 2);
        // No picture: the 80×80 box shows the article glyph.
        expect(find.descendant(of: row, matching: find.byType(ContentImage)),
            findsNothing);
        expect(
            find.descendant(
                of: row, matching: find.byIcon(Icons.article_outlined)),
            findsOneWidget);
        expect(tester.getSize(row).width, 368);
        expect(tester.getSize(row).height, 96);
      }
      // Cards 12 apart.
      expect(
          tester.getRect(find.widgetWithText(NewsRow, 'Post 3')).top -
              tester.getRect(find.widgetWithText(NewsRow, 'Post 2')).bottom,
          12);
      // A summary is the lead card's alone.
      expect(find.text('Summary 2'), findsNothing);
      // Cards, not rules.
      expect(find.byType(Divider), findsNothing);

      final refresh =
          tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      expect(refresh.color, KiroTokens.primary);
      expect(refresh.backgroundColor, KiroTokens.surfaceContainer);
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(NewsSkeleton), findsNothing);
    });

    testWidgets('a row with a picture has an 80×80 thumb decoded at 80 tall',
        (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [
          postFixture(1, image: 'https://img.test/hero.jpg'),
          postFixture(2, image: 'https://img.test/a.jpg'),
          postFixture(3),
        ]
      };
      await pumpNews(tester);

      final row = find.widgetWithText(NewsRow, 'Post 2');
      final thumb =
          find.descendant(of: row, matching: find.byType(ContentImage));
      expect(thumb, findsOneWidget);
      expect(tester.getSize(thumb), const Size(80, 80));
      final image = tester.widget<ContentImage>(thumb);
      expect(image.url, 'https://img.test/a.jpg');
      // News pictures are wide: bounded by height, cover crops them sharp.
      expect(image.cacheHeight, 80);
      expect(image.cacheWidth, isNull);
      expect(image.cache, ContentCache.news);
      final clip = tester.widget<ClipRRect>(
          find.ancestor(of: thumb, matching: find.byType(ClipRRect)));
      expect(clip.borderRadius, KiroTokens.borderSm);
      // It leads the card, inside its 8 of padding.
      expect(tester.getRect(thumb).left, tester.getRect(row).left + 8);
      expect(tester.getRect(thumb).top, tester.getRect(row).top + 8);
      // The row without a picture has the glyph box instead.
      expect(
          find.descendant(
              of: find.widgetWithText(NewsRow, 'Post 3'),
              matching: find.byType(ContentImage)),
          findsNothing);

      // The lead picture is decoded at its slot: 400 − 2 × 16.
      final hero = tester
          .widget<ContentImage>(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(hero.url, 'https://img.test/hero.jpg');
      expect(hero.cacheWidth, 368);
      expect(hero.cache, ContentCache.news);
    });

    testWidgets('at 700 wide the thumb is still 80×80', (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [postFixture(1), postFixture(2, image: 'https://img.test/a.jpg')]
      };
      await pumpNews(tester, size: const Size(700, 800));
      final thumb = _in(NewsRow, find.byType(ContentImage));
      expect(tester.getSize(thumb), const Size(80, 80));
      expect(tester.widget<ContentImage>(thumb).cacheHeight, 80);
    });

    testWidgets('decode bounds follow the pixel ratio, inside their limits',
        (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [
          postFixture(1, image: 'https://img.test/hero.jpg'),
          postFixture(2, image: 'https://img.test/a.jpg'),
        ]
      };
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Get.put(NewsController(api: fake, box: box));
      await tester.pumpWidget(GetMaterialApp(home: NewsView(onOpen: (_) {})));
      await tester.pump();
      await tester.pump();
      // 400 dp wide at 3×: the lead picture is 368 dp → 1104 px, capped at
      // 1080.
      expect(
          tester
              .widget<ContentImage>(
                  _in(NewsHeroCard, find.byType(ContentImage)))
              .cacheWidth,
          1080);
      // The thumb is 80 dp → 240 px tall.
      expect(
          tester
              .widget<ContentImage>(_in(NewsRow, find.byType(ContentImage)))
              .cacheHeight,
          240);
    });

    testWidgets('the lead headline is not cut at 360 dp; a row is two lines',
        (tester) async {
      useFakeImages();
      expect(_long85.length, 85);
      fake.postPages = {
        1: [
          postFixture(1, title: _long85, image: 'https://img.test/hero.jpg'),
          postFixture(2, title: '$_long85!', image: 'https://img.test/a.jpg'),
        ]
      };
      await pumpNews(tester, size: const Size(360, 800));

      final hero = _in(NewsHeroCard, find.text(_long85));
      final row = _in(NewsRow, find.text('$_long85!'));
      expect(hero, findsOneWidget);
      expect(row, findsOneWidget);
      expect(_in(NewsRow, find.byType(ContentImage)), findsOneWidget);
      final heroParagraph = tester.renderObject<RenderParagraph>(hero);
      final rowParagraph = tester.renderObject<RenderParagraph>(row);
      expect(heroParagraph.didExceedMaxLines, isFalse);
      // The mock's line-clamp-2 beside the thumb (220 dp of text: 360 − 32
      // − 16 of padding − 80 − 12).
      expect(rowParagraph.didExceedMaxLines, isTrue);
      expect(rowParagraph.size.width, 220);
      expect(rowParagraph.size.height, 2 * 20);
      expect(tester.widget<Text>(row).overflow, TextOverflow.ellipsis);
      // Nothing can draw an ellipsis on the lead headline.
      expect(tester.widget<Text>(hero).overflow, isNot(TextOverflow.ellipsis));
      expect(tester.widget<Text>(hero).maxLines, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('taps open the post: the hero, then a row', (tester) async {
      final opened = <Post>[];
      fake.postPages = {1: _posts(1, 3)};
      await pumpNews(tester, onOpen: opened.add);

      await tester.tap(find.byType(NewsHeroCard));
      expect([for (final p in opened) p.id], ['p1']);
      await tester.tap(find.widgetWithText(NewsRow, 'Post 3'));
      expect([for (final p in opened) p.id], ['p1', 'p3']);
      // The whole card is the target, not only its headline.
      await tester.tapAt(
          tester.getTopLeft(find.widgetWithText(NewsRow, 'Post 2')) +
              const Offset(360, 8));
      expect([for (final p in opened) p.id], ['p1', 'p3', 'p2']);
    });

    testWidgets(
        'with no onOpen a tap goes to NEWS_DETAIL with the slug and the post',
        (tester) async {
      fake.postPages = {1: _posts(1, 2)};
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put(NewsController(api: fake, box: box));
      Object? arguments;
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => const NewsView()),
          GetPage(
              name: Routes.NEWS_DETAIL,
              page: () {
                arguments = Get.arguments;
                return const Scaffold(body: Text('the article'));
              }),
        ],
      ));
      await tester.pump();
      await tester.pump();

      await tester.tap(find.widgetWithText(NewsRow, 'Post 2'));
      await tester.pumpAndSettle();
      expect(find.text('the article'), findsOneWidget);
      final args = arguments as Map;
      expect(args['slug'], 'post-2');
      expect((args['post'] as Post).id, 'p2');
    });

    testWidgets(
        'a post from three hours ago says so; an unreadable date says nothing',
        (tester) async {
      final threeHours = DateTime.now()
          .toUtc()
          .subtract(const Duration(hours: 3, minutes: 4))
          .toIso8601String();
      fake.postPages = {
        1: [
          postFixture(1, createdAt: threeHours),
          postFixture(2, createdAt: threeHours),
        ]
      };
      await pumpNews(tester);
      expect(_in(NewsHeroCard, find.text('3h ago')), findsOneWidget);
      expect(_in(NewsRow, find.text('3h ago')), findsOneWidget);
      final age = tester.widget<Text>(_in(NewsRow, find.text('3h ago')));
      // label-sm in on-surface-variant.
      expect(age.style!.fontSize, 11);
      expect(age.style!.fontWeight, FontWeight.w400);
      expect(age.style!.color, KiroTokens.onSurfaceVariant);
      // Under a day old: the lead card says NEW.
      expect(_in(NewsHeroCard, find.text('NEW')), findsOneWidget);
    });

    testWidgets('an unreadable date shows no age, never "now"', (tester) async {
      fake.postPages = {
        1: [
          postFixture(1, createdAt: 'garbage'),
          postFixture(2, createdAt: 'garbage'),
          postFixture(3, createdAt: ''),
        ]
      };
      await pumpNews(tester);
      expect(find.byType(NewsRow), findsNWidgets(2));
      expect(find.textContaining('ago'), findsNothing);
      expect(find.textContaining('now'), findsNothing);
      expect(tester.takeException(), isNull);
      // No badge for an undated lead story either.
      expect(find.text('NEW'), findsNothing);
      // The card is the thumb's 80 and its 8 above and below.
      expect(tester.getSize(find.widgetWithText(NewsRow, 'Post 2')).height, 96);
      expect(tester.getSize(find.widgetWithText(NewsRow, 'Post 3')).height, 96);
    });

    testWidgets('the pictures get the reload count as their retry token',
        (tester) async {
      useBrokenImages();
      fake.postPages = {
        1: [
          postFixture(1, image: 'https://img.test/hero.jpg'),
          postFixture(2, image: 'https://img.test/a.jpg'),
        ]
      };
      final controller = await pumpNews(tester);
      expect(controller.feed.reloads.value, 1);
      expect(
          tester.widget<NewsHeroCard>(find.byType(NewsHeroCard)).retryToken, 1);
      expect(tester.widget<NewsRow>(find.byType(NewsRow)).retryToken, 1);
      expect(
          tester
              .widget<ContentImage>(_in(NewsRow, find.byType(ContentImage)))
              .retryToken,
          1);
      // A failed picture is the broken-image glyph, not a blank box.
      expect(find.byIcon(Icons.broken_image_outlined), findsNWidgets(2));

      await _pull(tester, _list);
      expect(fake.postCalls, [1, 1]);
      expect(
          tester.widget<NewsHeroCard>(find.byType(NewsHeroCard)).retryToken, 2);
      expect(
          tester
              .widget<ContentImage>(_in(NewsRow, find.byType(ContentImage)))
              .retryToken,
          2);
    });

    testWidgets(
        'cards are keyed by post id, so a picture never sits beside another story',
        (tester) async {
      fake.postPages = {1: _posts(1, 2)};
      await pumpNews(tester);
      expect(tester.widget<NewsHeroCard>(find.byType(NewsHeroCard)).key,
          const ValueKey('p1'));

      fake.postPages = {
        1: [postFixture(9), ..._posts(1, 2)]
      };
      await _pull(tester, _list);
      expect(tester.widget<NewsHeroCard>(find.byType(NewsHeroCard)).key,
          const ValueKey('p9'));
      expect(tester.widget<NewsRow>(find.widgetWithText(NewsRow, 'Post 1')).key,
          const ValueKey('p1'));
    });

    testWidgets('posts that come with no id are all listed, keyed by slug',
        (tester) async {
      Post bare(int n) => Post(id: '', title: 'Post $n', slug: 'post-$n');
      fake.postPages = {
        1: [bare(1), bare(2), bare(3)]
      };
      final controller = await pumpNews(tester);
      expect(controller.feed.items.length, 3);
      expect(tester.widget<NewsHeroCard>(find.byType(NewsHeroCard)).key,
          const ValueKey('post-1'));
      expect(find.byType(NewsRow), findsNWidgets(2));
      expect(tester.widget<NewsRow>(find.widgetWithText(NewsRow, 'Post 2')).key,
          const ValueKey('post-2'));
      expect(tester.widget<NewsRow>(find.widgetWithText(NewsRow, 'Post 3')).key,
          const ValueKey('post-3'));
    });

    testWidgets('a blank summary leaves no gap, and a padded one is trimmed',
        (tester) async {
      Post lead(String summary) =>
          Post(id: 'p1', title: 'Post 1', slug: 'post-1', summary: summary);
      fake.postPages = {
        1: [lead(' \n\t '), postFixture(2)]
      };
      await pumpNews(tester);
      // The headline alone: no summary line and (no date) no age.
      expect(_in(NewsHeroCard, find.byType(Text)), findsOneWidget);
      // The 16:9 picture + 12 + one 24 px line + 12.
      expect(tester.getSize(find.byType(NewsHeroCard)).height,
          closeTo(207 + 12 + 24 + 12, 0.01));

      fake.postPages = {
        1: [lead('\n  Lead line \n'), postFixture(2)]
      };
      await _pull(tester, _list);
      expect(fake.postCalls, [1, 1]);
      expect(_in(NewsHeroCard, find.text('Lead line')), findsOneWidget);
    });
  });

  group('loading, empty and failed', () {
    testWidgets('a held first load with no cache is the skeleton',
        (tester) async {
      final gate = Completer<void>();
      fake
        ..postsGate = gate
        ..postPages = {1: _posts(1, 3)};
      await pumpNews(tester);
      expect(find.byType(NewsSkeleton), findsOneWidget);
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(NewsHeroCard), findsNothing);
      expect(_in(KiroPageAppBar, find.text('News')), findsOneWidget);
      // Still: nothing in it animates, and it cannot be dragged.
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(NewsSkeleton), findsNothing);
      expect(find.byType(NewsHeroCard), findsOneWidget);
    });

    testWidgets('the skeleton: the lead card, a heading, six row cards',
        (tester) async {
      fake.postsGate = Completer<void>();
      await pumpNews(tester);
      final blocks = _in(NewsSkeleton, find.byType(DecoratedBox));
      for (final box in tester.widgetList<DecoratedBox>(blocks)) {
        final decoration = box.decoration as BoxDecoration;
        expect(
            decoration.color,
            anyOf(KiroTokens.surfaceContainer,
                KiroTokens.surfaceContainerHigh));
        expect(decoration.gradient, isNull);
      }
      // It cannot be dragged.
      for (final s in tester
          .widgetList<Scrollable>(_in(NewsSkeleton, find.byType(Scrollable)))) {
        expect(s.physics, isA<NeverScrollableScrollPhysics>());
      }
      final lead = tester.getRect(find.byKey(const ValueKey('news-skeleton-lead')));
      expect(lead.left, 16);
      expect(lead.width, 368);
      final rows = find.byKey(const ValueKey('news-skeleton-row'));
      expect(rows, findsNWidgets(6));
      expect(tester.getSize(rows.first), const Size(368, 96));
      final all = tester.renderObjectList<RenderBox>(blocks).toList();
      // The 16:9 picture, and an 80×80 thumb in each row.
      expect(all.where((b) => b.size == const Size(368, 207)).length, 1);
      expect(all.where((b) => b.size == const Size(80, 80)).length, 6);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the skeleton fits a short window without overflowing',
        (tester) async {
      fake.postsGate = Completer<void>();
      await pumpNews(tester, size: const Size(700, 360));
      expect(find.byType(NewsSkeleton), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first load: the message, and Retry loads the list',
        (tester) async {
      fake
        ..postsFail = true
        ..postPages = {1: _posts(1, 3)};
      await pumpNews(tester);

      expect(find.text('Couldn’t load news'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      final empty = tester.widget<KiroHomeError>(find.byType(KiroHomeError));
      expect(empty.icon, Icons.wifi_off_rounded);
      expect(find.byType(NewsSkeleton), findsNothing);
      // Nothing was on screen, so there is nothing to say in a notice.
      expect(find.text('Couldn’t refresh'), findsNothing);
      // It sits inside the refresher, in a scroll view that always drags.
      expect(
          find.ancestor(
              of: find.byType(KiroHomeError),
              matching: find.byType(RefreshIndicator)),
          findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(KiroHomeError),
              matching: find.byType(SliverFillRemaining)),
          findsOneWidget);

      // Retry while it still fails. The page is drawn now, so a notice
      // could show: with no list behind it there is still nothing to say.
      await _tapRetry(tester);
      expect(fake.postCalls, [1, 1]);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(find.text('Showing the news you already have.'), findsNothing);
      expect(find.text('Couldn’t load news'), findsOneWidget);

      fake.postsFail = false;
      await _tapRetry(tester);
      expect(fake.postCalls, [1, 1, 1]);
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(NewsHeroCard), findsOneWidget);
      expect(find.byType(NewsRow), findsNWidgets(2));
    });

    testWidgets('Retry shows the refresher while it asks, and asks once',
        (tester) async {
      fake.postsFail = true;
      await pumpNews(tester);
      expect(find.text('Couldn’t load news'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);

      // The next answer is held, as it is on a slow connection.
      final gate = Completer<void>();
      fake
        ..postsGate = gate
        ..postsFail = false
        ..postPages = {1: _posts(1, 2)};
      // Two quick taps.
      await tester.tap(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.postCalls, [1, 1]);
      // Something is seen to happen, over the message that is still there.
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('Couldn’t load news'), findsOneWidget);

      // A tap while the call is out asks for nothing more.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.postCalls, [1, 1]);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(NewsHeroCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(fake.postCalls, [1, 1]);
    });

    testWidgets('Retry on the empty message shows the refresher too',
        (tester) async {
      await pumpNews(tester);
      expect(find.text('No news yet'), findsOneWidget);
      final gate = Completer<void>();
      fake.postsGate = gate;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.postCalls, [1, 1]);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('No news yet'), findsOneWidget);
    });

    testWidgets(
        'Retry tapped while the last spinner is still leaving draws a new one',
        (tester) async {
      fake.postsFail = true;
      await pumpNews(tester);
      expect(find.text('Couldn’t load news'), findsOneWidget);

      // A Retry whose answer is held, and then fails.
      var gate = Completer<void>();
      fake.postsGate = gate;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.postCalls, [1, 1]);
      expect(_spinnerWidth(tester), greaterThan(30));
      gate.complete();
      await tester.pump(); // the failure lands and the spinner starts to go
      await tester.pump(const Duration(milliseconds: 100));
      // Half way out: still there, already smaller.
      expect(find.text('Couldn’t load news'), findsOneWidget);
      expect(_spinnerWidth(tester), inExclusiveRange(5, 30));

      // Tapped now, twice: one request, and a spinner at its full size for
      // as long as that request is out.
      gate = Completer<void>();
      fake.postsGate = gate;
      await tester.tap(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      expect(fake.postCalls, [1, 1, 1]);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(_spinnerWidth(tester), greaterThan(30));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(fake.postCalls, [1, 1, 1]);
      expect(_spinnerWidth(tester), greaterThan(30));

      // It fails again, and this time the spinner is left to go.
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Couldn’t load news'), findsOneWidget);
      expect(find.text('Couldn’t refresh'), findsNothing);

      // A Retry long after the last one is drawn the same way.
      gate = Completer<void>();
      fake
        ..postsGate = gate
        ..postsFail = false
        ..postPages = {1: _posts(1, 2)};
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      expect(fake.postCalls, [1, 1, 1, 1]);
      expect(_spinnerWidth(tester), greaterThan(30));
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(NewsHeroCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(fake.postCalls, [1, 1, 1, 1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first load can be pulled too', (tester) async {
      fake
        ..postsFail = true
        ..postPages = {1: _posts(1, 2)};
      await pumpNews(tester);
      expect(find.text('Couldn’t load news'), findsOneWidget);
      // A pull that fails too: the message stays, and no notice is shown
      // over it.
      await _pull(tester, find.byType(KiroHomeError));
      expect(fake.postCalls, [1, 1]);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(find.text('Couldn’t load news'), findsOneWidget);

      fake.postsFail = false;
      await _pull(tester, find.byType(KiroHomeError));
      expect(fake.postCalls, [1, 1, 1]);
      expect(find.byType(NewsHeroCard), findsOneWidget);
    });

    testWidgets('no posts: the empty message, Retry asks again, a pull loads',
        (tester) async {
      await pumpNews(tester);
      expect(find.text('No news yet'), findsOneWidget);
      expect(find.text('New stories show up here as they are published.'),
          findsOneWidget);
      expect(tester.widget<KiroHomeError>(find.byType(KiroHomeError)).icon,
          Icons.article_outlined);
      expect(find.text('Retry'), findsOneWidget);
      expect(fake.postCalls, [1]);

      await _tapRetry(tester);
      expect(fake.postCalls, [1, 1]);
      expect(find.text('No news yet'), findsOneWidget);

      fake.postPages = {1: _posts(1, 3)};
      await _pull(tester, find.byType(KiroHomeError));
      expect(fake.postCalls, [1, 1, 1]);
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(NewsHeroCard), findsOneWidget);
      expect(find.byType(NewsRow), findsNWidgets(2));
    });

    testWidgets('a cache, then a failing network: the cached stories stay',
        (tester) async {
      seedCache(_posts(1, 3));
      // The call is out while the tab draws, as it is on a phone; it fails
      // once the cached list is up.
      final gate = Completer<void>();
      fake
        ..postsGate = gate
        ..postsFail = true;
      await pumpNews(tester);
      expect(_in(NewsHeroCard, find.text('Post 1')), findsOneWidget);
      expect(find.text('Couldn’t refresh'), findsNothing);
      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(fake.postCalls, [1]);
      expect(_in(NewsHeroCard, find.text('Post 1')), findsOneWidget);
      expect(find.widgetWithText(NewsRow, 'Post 2'), findsOneWidget);
      expect(find.widgetWithText(NewsRow, 'Post 3'), findsOneWidget);
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.byType(NewsSkeleton), findsNothing);
      // The user is told, once, in words.
      expect(find.text('Couldn’t refresh'), findsOneWidget);
      expect(find.text('Showing the news you already have.'), findsOneWidget);
      expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
      await _letNoticeGo(tester);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(_in(NewsHeroCard, find.text('Post 1')), findsOneWidget);
    });

    testWidgets('a cache is on screen while the first call is still held',
        (tester) async {
      seedCache(_posts(1, 2));
      final gate = Completer<void>();
      fake
        ..postsGate = gate
        ..postPages = {
          1: [postFixture(7, title: 'Fresh 7')]
        };
      await pumpNews(tester);
      expect(find.byType(NewsSkeleton), findsNothing);
      expect(_in(NewsHeroCard, find.text('Post 1')), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(_in(NewsHeroCard, find.text('Fresh 7')), findsOneWidget);
      expect(find.text('Post 1'), findsNothing);
    });

    testWidgets('a refresh that fails over a list keeps it and says so',
        (tester) async {
      fake.postPages = {1: _posts(1, 3)};
      await pumpNews(tester);
      fake.postsFail = true;
      await _pull(tester, _list);
      expect(fake.postCalls, [1, 1]);
      expect(find.byType(NewsRow), findsNWidgets(2));
      expect(find.byType(KiroHomeError), findsNothing);
      expect(find.text('Couldn’t refresh'), findsOneWidget);
      expect(find.text('Showing the news you already have.'), findsOneWidget);
      await _letNoticeGo(tester);
    });
  });

  group('paging', () {
    testWidgets('scrolling to the end asks for page 2 and appends it',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {
          1: _posts(1, 20),
          // Page offsets drift: post 5 comes round again.
          2: [postFixture(5), ..._posts(21, 30)],
        };
      final controller = await pumpNews(tester);
      expect(fake.postCalls, [1]);

      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);
      expect(controller.feed.items.length, 30);
      expect(controller.feed.items.where((p) => p.id == 'p5').length, 1);
      expect(find.widgetWithText(NewsRow, 'Post 30'), findsOneWidget);
      // The end of the list: no spinner, no retry.
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
      expect(find.text(_retryMore), findsNothing);

      // Walking back up, the repeated post is there once.
      var seen = 0;
      final position = _position(tester);
      for (var offset = position.maxScrollExtent;
          offset > -200;
          offset -= 200) {
        position.jumpTo(offset < 0 ? 0 : offset);
        await tester.pump();
        if (find.text('Post 5').evaluate().isNotEmpty) seen++;
        expect(find.text('Post 5').evaluate().length, lessThanOrEqualTo(1));
      }
      expect(seen, greaterThan(0));
    });

    testWidgets('a held page 2 shows the spinner in the footer',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {1: _posts(1, 20), 2: _posts(21, 30)};
      await pumpNews(tester);
      final gate = Completer<void>();
      fake.postsGate = gate;
      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
    });

    // A page being asked for changes the footer and nothing else. The flag
    // used to be read by the whole page, so every story on screen was built
    // again when the request went out and once more when it came back.
    testWidgets(
        'the footer’s spinner and Retry come and go without the stories',
        (tester) async {
      fake.postPages = {1: _posts(1, 3)};
      final controller = await pumpNews(tester);
      final feed = controller.feed;
      expect(find.byType(PagedFooter), findsOneWidget);

      var stories = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        final widget = element.widget;
        if (widget is NewsHeroCard || widget is NewsRow) stories++;
      };
      try {
        feed.loadingMore.value = true;
        await tester.pump();
        expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
            findsOneWidget);

        feed.moreError.value = Exception('offline');
        feed.loadingMore.value = false;
        await tester.pump();
        expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
            findsNothing);
        expect(find.text(_retryMore), findsOneWidget);

        feed.moreError.value = null;
        await tester.pump();
        expect(find.text(_retryMore), findsNothing);
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(stories, 0);
      expect(find.widgetWithText(NewsRow, 'Post 3'), findsOneWidget);
    });

    testWidgets('a failed page 2: Retry in the footer, no call per scroll tick',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {1: _posts(1, 20), 2: _posts(21, 30)};
      await pumpNews(tester);
      fake.postsFail = true;

      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);
      expect(find.text(_retryMore), findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(PagedFooter),
              matching: find.byType(SliverToBoxAdapter)),
          findsOneWidget);
      // The first twenty are still there.
      expect(find.widgetWithText(NewsRow, 'Post 20'), findsOneWidget);
      expect(find.byType(KiroHomeError), findsNothing);

      // More scrolling, up and down, asks for nothing.
      await tester.drag(_list, const Offset(0, 500));
      await tester.pump();
      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);

      fake.postsFail = false;
      await tester.tap(find.text(_retryMore));
      await tester.pump();
      await tester.pump();
      expect(fake.postCalls, [1, 2, 2]);
      expect(find.text(_retryMore), findsNothing);
      await _scrollToEnd(tester);
      expect(find.widgetWithText(NewsRow, 'Post 30'), findsOneWidget);
    });

    testWidgets('a refresh that fails mid-page does not kill paging',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {1: _posts(1, 20), 2: _posts(21, 30)};
      final controller = await pumpNews(tester);

      // Page 2 is asked for and held.
      final gate = Completer<void>();
      fake.postsGate = gate;
      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);
      expect(controller.feed.loadingMore.value, isTrue);

      // Back at the top, a pull to refresh that will fail.
      _position(tester).jumpTo(0);
      await tester.pump();
      fake.postsFail = true;
      await _pull(tester, _list);
      expect(fake.postCalls, [1, 2, 1]);

      // Both answers land, both failures.
      gate.complete();
      await tester.pump();
      await tester.pump();
      fake
        ..postsGate = null
        ..postsFail = false;
      await _letNoticeGo(tester);

      expect(controller.feed.items.length, 20);
      expect(controller.feed.loadingMore.value, isFalse);
      await tester.drag(_list, const Offset(0, -3000));
      await tester.pump();
      // No spinner is left behind in the footer…
      // (the drag above asked again; let that answer land first)
      await tester.pump();
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
      // …and the end of the list asked for page 2 again.
      expect(fake.postCalls, [1, 2, 1, 2]);
      await _scrollToEnd(tester);
      expect(controller.feed.items.length, 30);
      expect(find.widgetWithText(NewsRow, 'Post 30'), findsOneWidget);
    });

    testWidgets('a held page 2 that is refreshed away leaves no spinner',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {1: _posts(1, 20), 2: _posts(21, 30)};
      final controller = await pumpNews(tester);
      final gate = Completer<void>();
      fake.postsGate = gate;
      await _scrollToEnd(tester);
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsOneWidget);

      _position(tester).jumpTo(0);
      await tester.pump();
      fake.postsFail = true;
      await _pull(tester, _list);
      gate.complete();
      await tester.pump();
      await tester.pump();
      await _letNoticeGo(tester);

      // Still failing, so nothing new can have covered a stuck spinner up.
      expect(controller.feed.loadingMore.value, isFalse);
      _position(tester).jumpTo(_position(tester).maxScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(find.byType(PagedFooter), findsOneWidget);
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
    });
  });

  group('layout', () {
    testWidgets('360 dp at 1.3× text with 170-character headlines: no overflow',
        (tester) async {
      useFakeImages();
      final long = '$_long85 $_long85'.substring(0, 170);
      expect(long.length, 170);
      fake.postPages = {
        1: [
          postFixture(1, title: long, image: 'https://img.test/hero.jpg'),
          postFixture(2, title: '$long!', image: 'https://img.test/a.jpg'),
          postFixture(3, title: '$long?'),
        ]
      };
      await pumpNews(tester, size: const Size(360, 800), textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.byType(NewsHeroCard), findsOneWidget);
      await _scrollToEnd(tester);
      expect(tester.takeException(), isNull);
      // A row's headline stops at two lines.
      final row = tester
          .renderObject<RenderParagraph>(_in(NewsRow, find.text('$long!')));
      expect(row.didExceedMaxLines, isTrue);
      // Two lines of 15 × 1.3 (text scale) on a 20 / 15 line, which the
      // engine rounds a line at a time.
      expect(row.size.height, closeTo(2 * 15 * 1.3 * 20 / 15, 4));
    });

    testWidgets('inside the real shell the list clears the bar exactly once',
        (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      fake.postPages = {1: _posts(1, 2)};
      await pumpNews(
        tester,
        embedded: true,
        wrap: (news) => Scaffold(
          extendBody: true,
          bottomNavigationBar: AppBottomNav(
              currentIndex: HomeTab.news.index, onTap: (_) {}),
          body: news,
        ),
      );
      expect(tester.getSize(_spacer).height, kBottomNavHeight + 24 + 16);
      // A tab root wears the shell's header: the mark and search, no back.
      expect(find.byType(KiroHomeHeader), findsOneWidget);
      expect(find.byType(KiroPageAppBar), findsNothing);
    });

    testWidgets(
        'inside the real shell a message and its Retry stay above the bar',
        (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      fake.postsFail = true;
      // A phone on its side: the message is as tall as the page.
      await pumpNews(
        tester,
        size: const Size(800, 360),
        embedded: true,
        wrap: (news) => Scaffold(
          extendBody: true,
          bottomNavigationBar: AppBottomNav(
              currentIndex: HomeTab.news.index, onTap: (_) {}),
          body: news,
        ),
      );
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byType(AppBottomNav));
      expect(bar.height, kBottomNavHeight + 24);
      // The message is laid out in what the bar leaves, so it is centred
      // there and scrolls when it does not fit.
      final scroll = tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byKey(const ValueKey('news-error')),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.text('Retry')).bottom,
          lessThanOrEqualTo(bar.top));

      fake
        ..postsFail = false
        ..postPages = {};
      await _tapRetry(tester);
      expect(find.text('No news yet'), findsOneWidget);
      final empty = tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byKey(const ValueKey('news-empty')),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      empty.jumpTo(empty.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.text('Retry')).bottom,
          lessThanOrEqualTo(bar.top));
    });

    testWidgets('a message taller than a short window scrolls, no overflow',
        (tester) async {
      fake.postsFail = true;
      await pumpNews(tester, size: const Size(700, 260), textScale: 1.3);
      expect(find.text('Couldn’t load news'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Every Retry after the first one gives the page a new refresher (see
    // NewsView._retry). The message under it must not be built again with
    // it: it would start from the top, and on a window this short Retry
    // would be out of sight again.
    testWidgets('a short window: Retry leaves the message where it was '
        'scrolled to', (tester) async {
      fake.postsFail = true;
      await pumpNews(tester, size: const Size(700, 260), textScale: 1.3);
      ScrollableState scrollable() => tester.state<ScrollableState>(find
          .descendant(
              of: find.byKey(const ValueKey('news-error')),
              matching: find.byType(Scrollable))
          .first);
      final before = scrollable();
      final end = before.position.maxScrollExtent;
      expect(end, greaterThan(0));
      before.position.jumpTo(end);
      await tester.pump();
      final retryAt = tester.getRect(find.text('Retry'));

      for (var i = 1; i <= 3; i++) {
        await _tapRetry(tester);
        expect(fake.postCalls.length, 1 + i);
        expect(find.text('Couldn’t load news'), findsOneWidget);
        expect(identical(scrollable(), before), isTrue, reason: 'Retry $i');
        expect(scrollable().position.pixels, end, reason: 'Retry $i');
        expect(tester.getRect(find.text('Retry')), retryAt, reason: 'Retry $i');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('not embedded: 16 under the list', (tester) async {
      fake.postPages = {1: _posts(1, 2)};
      await pumpNews(tester);
      expect(tester.getSize(_spacer).height, 16);
      expect(find.byType(KiroPageAppBar), findsOneWidget);
      expect(
          find.ancestor(of: _spacer, matching: find.byType(SliverToBoxAdapter)),
          findsOneWidget);
    });

    // An upright tablet. Sideways the rows are two columns: see the group
    // below.
    testWidgets('on a tablet the column is centred and no wider than 720',
        (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [
          postFixture(1, image: 'https://img.test/hero.jpg'),
          postFixture(2, image: 'https://img.test/a.jpg'),
        ]
      };
      await pumpNews(tester, size: const Size(800, 1000));
      // The 720 column, less its 24 gutters.
      final hero = tester.getRect(find.byType(NewsHeroCard));
      expect(hero.width, 720 - 48);
      expect(hero.center.dx, 400);
      final row = tester.getRect(find.byType(NewsRow));
      expect(row.width, 720 - 48);
      expect(row.center.dx, 400);
      // The tablet gutter is 24, and the picture is decoded for its slot.
      expect(
          tester
              .widget<ContentImage>(
                  _in(NewsHeroCard, find.byType(ContentImage)))
              .cacheWidth,
          720 - 48);
      // The heading keeps to the column too.
      expect(tester.getRect(find.text('Latest updates')).left, hero.left);
      // The list itself still spans the window, so it drags from the margins.
      expect(tester.getSize(_list).width, 800);
    });

    testWidgets('the tablet skeleton is capped the same way', (tester) async {
      fake.postsGate = Completer<void>();
      await pumpNews(tester, size: const Size(800, 1000));
      final lead =
          tester.getRect(find.byKey(const ValueKey('news-skeleton-lead')));
      expect(lead.width, 720 - 48);
      expect(lead.center.dx, 400);
    });
  });

  // A tablet held sideways (the Pad 7: 1164 wide, 944 beside the side bar):
  // the lead story across the pane with its picture beside the text, and the
  // rows under it in two columns. Decided by the width the page is given,
  // not the window's.
  group('two columns', () {
    const sideways = Size(1164, 776);
    const upright = Size(776, 1242);
    const rail = 220.0;
    const pane = 1164 - rail;

    /// The page beside a side bar [rail] wide, as in the shell.
    Widget inPane(Widget news) => Row(children: [
          const SizedBox(width: rail),
          Expanded(child: news),
        ]);

    Rect row(WidgetTester tester, String title) =>
        tester.getRect(find.widgetWithText(NewsRow, title));

    testWidgets('the lead story on top, its picture beside the text',
        (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [
          postFixture(1, image: 'https://img.test/hero.jpg'),
          ..._posts(2, 5),
        ]
      };
      await pumpNews(tester, size: sideways, wrap: inPane);
      expect(tester.takeException(), isNull);

      final hero = tester.getRect(find.byType(NewsHeroCard));
      expect(hero.left, rail + 24);
      expect(hero.width, pane - 48);
      final picture =
          tester.getRect(_in(NewsHeroCard, find.byType(ContentImage)));
      // The card's trailing half.
      expect(picture.width, (pane - 48) / 2);
      expect(picture.right, 1164 - 24);
      expect(picture.height, closeTo(picture.width * 9 / 16, 0.01));
      expect(
          tester
              .widget<ContentImage>(
                  _in(NewsHeroCard, find.byType(ContentImage)))
              .cacheWidth,
          (pane - 48) / 2);
      for (final text in ['Post 1', 'Summary 1']) {
        final at = tester.getRect(_in(NewsHeroCard, find.text(text)));
        expect(at.left, rail + 24 + 12, reason: text);
        expect(at.right, lessThanOrEqualTo(picture.left - 12), reason: text);
      }
      // Every row is under it.
      expect(row(tester, 'Post 2').top, greaterThanOrEqualTo(hero.bottom));
      expect(tester.getSize(_list).width, pane);
    });

    testWidgets('the rows are two columns, read left to right', (tester) async {
      useFakeImages();
      fake.postPages = {
        1: [
          postFixture(1),
          postFixture(2, image: 'https://img.test/a.jpg'),
          ..._posts(3, 6),
        ]
      };
      final opened = <String>[];
      await pumpNews(tester,
          size: sideways, wrap: inPane, onOpen: (p) => opened.add(p.title));

      // Two cards in the pane's gutters, 12 apart.
      const half = (pane - 48 - 12) / 2;
      final second = row(tester, 'Post 2');
      final third = row(tester, 'Post 3');
      final fourth = row(tester, 'Post 4');
      final fifth = row(tester, 'Post 5');
      expect(second.left, rail + 24);
      expect(second.width, half);
      expect(third.left, rail + 24 + half + 12);
      expect(third.width, half);
      expect(third.top, second.top);
      expect(fourth.left, second.left);
      expect(fourth.top, greaterThan(second.top));
      expect(fifth.left, third.left);
      expect(fifth.top, fourth.top);
      // An odd one out keeps its half: it is not stretched across the pane.
      final sixth = row(tester, 'Post 6');
      expect(sixth.left, rail + 24);
      expect(sixth.width, half);
      // A row's thumb and text keep to its own card.
      final thumb = tester.getRect(find.descendant(
          of: find.widgetWithText(NewsRow, 'Post 2'),
          matching: find.byType(ContentImage)));
      expect(thumb.size, const Size(80, 80));
      expect(thumb.left, second.left + 8);
      expect(tester.getRect(find.text('Post 3')).left, third.left + 8 + 80 + 12);
      expect(find.byType(Divider), findsNothing);

      await tester.tap(find.text('Post 3'));
      await tester.tap(find.text('Post 4'));
      await tester.tap(_in(NewsHeroCard, find.text('Post 1')));
      expect(opened, ['Post 3', 'Post 4', 'Post 1']);
    });

    testWidgets('every row can be reached, and the end asks for the next page',
        (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {1: _posts(1, 20), 2: _posts(21, 31)};
      final controller = await pumpNews(tester, size: sideways, wrap: inPane);
      expect(fake.postCalls, [1]);

      await _scrollToEnd(tester);
      expect(fake.postCalls, [1, 2]);
      expect(controller.feed.items.length, 31);

      // Walking back up, every story is on screen once and only once.
      final seen = <String>{};
      final position = _position(tester);
      for (var offset = position.maxScrollExtent;
          offset > -100;
          offset -= 100) {
        position.jumpTo(offset < 0 ? 0 : offset);
        await tester.pump();
        for (var i = 1; i <= 31; i++) {
          final found = find.text('Post $i').evaluate().length;
          expect(found, lessThanOrEqualTo(1), reason: 'Post $i');
          if (found == 1) seen.add('Post $i');
        }
      }
      expect(seen.length, 31);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pushed page uses the whole window, each column at most 720',
        (tester) async {
      fake.postPages = {1: _posts(1, 4)};
      await pumpNews(tester, size: const Size(1600, 900));

      // The 1440 column from 80, less its 24 gutters, in two cards 12 apart.
      const half = (1440 - 48 - 12) / 2;
      final second = row(tester, 'Post 2');
      final third = row(tester, 'Post 3');
      expect(second.width, half);
      expect(third.width, half);
      expect(second.left, 80 + 24);
      expect(third.left, 80 + 24 + half + 12);
      final hero = tester.getRect(find.byType(NewsHeroCard));
      expect(hero.width, 1440 - 48);
      expect(hero.center.dx, 800);
      expect(tester.getSize(_list).width, 1600);
    });

    testWidgets('an upright tablet is one column of 720', (tester) async {
      fake.postPages = {1: _posts(1, 4)};
      await pumpNews(tester, size: upright);

      final hero = tester.getRect(find.byType(NewsHeroCard));
      expect(hero.width, 720 - 48);
      expect(hero.center.dx, 388);
      for (final title in ['Post 2', 'Post 3', 'Post 4']) {
        expect(row(tester, title).width, 720 - 48, reason: title);
        expect(row(tester, title).center.dx, 388, reason: title);
      }
      expect(row(tester, 'Post 3').top,
          greaterThan(row(tester, 'Post 2').top));
    });

    testWidgets('a wide window whose pane is narrow stays one column',
        (tester) async {
      fake.postPages = {1: _posts(1, 4)};
      // 960 wide is an expanded window; beside the side bar 740 is left.
      await pumpNews(tester, size: const Size(960, 700), wrap: inPane);

      expect(row(tester, 'Post 2').width, 720 - 48);
      expect(row(tester, 'Post 3').top,
          greaterThan(row(tester, 'Post 2').top));
      final picture =
          tester.getRect(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(picture.width, 720 - 48);
    });

    testWidgets('a phone on its side stays one column', (tester) async {
      fake.postPages = {1: _posts(1, 4)};
      await pumpNews(tester, size: const Size(900, 400));

      final picture =
          tester.getRect(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(picture.width, 720 - 40);
      // The rows are under the fold of a window this short.
      _position(tester).jumpTo(_position(tester).maxScrollExtent);
      await tester.pump();
      final second = row(tester, 'Post 2');
      expect(second.width, 720 - 40);
      expect(second.center.dx, 450);
      expect(row(tester, 'Post 3').top, greaterThan(second.top));
    });

    testWidgets('turning the tablet keeps the list and where it was scrolled',
        (tester) async {
      fake.postPages = {1: _posts(1, 40)};
      await pumpNews(tester, size: upright);
      final before = _position(tester);
      before.jumpTo(240);
      await tester.pump();

      tester.view.physicalSize = sideways;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(identical(_position(tester), before), isTrue);
      expect(before.pixels, 240);
      // Now in two columns.
      before.jumpTo(0);
      await tester.pump();
      expect(row(tester, 'Post 3').top, row(tester, 'Post 2').top);

      tester.view.physicalSize = upright;
      await tester.pump();
      expect(identical(_position(tester), before), isTrue);
      expect(row(tester, 'Post 3').top,
          greaterThan(row(tester, 'Post 2').top));
    });

    // The same offset is another story once the rows are two to a line (and
    // back): what a turn keeps is the story under the top of the list.
    group('turning keeps the story being read', () {
      double top(WidgetTester tester) => tester.getRect(_list).top;

      /// The line [title] is in: its own row upright, the two side by side
      /// sideways.
      Rect line(WidgetTester tester, String title) =>
          tester.getRect(find.ancestor(
              of: find.widgetWithText(NewsRow, title),
              matching: find.byType(NewsColumn)));

      /// How far the top of the list is into [title]'s line, as a part of
      /// the line's height.
      double into(WidgetTester tester, String title) =>
          (top(tester) - line(tester, title).top) / line(tester, title).height;

      /// Scrolls until the top of the list is [part] of the way into
      /// [title]'s line.
      Future<void> read(WidgetTester tester, String title,
          {double part = 0}) async {
        final position = _position(tester);
        while (find.text(title).evaluate().isEmpty) {
          position.jumpTo(position.pixels + 300);
          await tester.pump();
        }
        final at = line(tester, title);
        position
            .jumpTo(position.pixels + at.top - top(tester) + part * at.height);
        await tester.pump();
        expect(into(tester, title), closeTo(part, 0.001));
      }

      Future<void> turn(WidgetTester tester, Size size) async {
        tester.view.physicalSize = size;
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      testWidgets('the story at the top of the list is still there',
          (tester) async {
        fake.postPages = {1: _posts(1, 100)};
        await pumpNews(tester, size: upright);
        await read(tester, 'Post 30');
        final position = _position(tester);

        await turn(tester, sideways);
        expect(identical(_position(tester), position), isTrue);
        expect(row(tester, 'Post 31').top, row(tester, 'Post 30').top);
        expect(into(tester, 'Post 30'), closeTo(0, 0.001));
        expect(position.outOfRange, isFalse);

        await turn(tester, upright);
        expect(identical(_position(tester), position), isTrue);
        expect(row(tester, 'Post 31').top,
            greaterThan(row(tester, 'Post 30').top));
        expect(into(tester, 'Post 30'), closeTo(0, 0.001));
      });

      testWidgets(
          'part of the way into a story, with headlines of every length',
          (tester) async {
        // Every third headline wraps, and wraps again in a narrower column:
        // no line is as tall sideways as its stories were upright.
        String name(int i) => i % 3 == 0 ? 'Post $i: $_long85' : 'Post $i';
        fake.postPages = {
          1: [for (var i = 1; i <= 100; i++) postFixture(i, title: name(i))]
        };
        await pumpNews(tester, size: upright);
        // The 30th row: the second story of its line.
        await read(tester, name(31), part: 0.5);
        final uprightHeight = line(tester, name(31)).height;

        await turn(tester, sideways);
        expect(row(tester, name(31)).top, row(tester, name(30)).top);
        // The cards are the thumb's height whatever the headline (it is cut
        // at two lines), so a line is as tall either way.
        expect(line(tester, name(31)).height, uprightHeight);
        expect(into(tester, name(31)), closeTo(0.5, 0.001));

        // Back upright it is the first story of that line that is carried.
        await turn(tester, upright);
        expect(into(tester, name(30)), closeTo(0.5, 0.001));
        final next = line(tester, name(31));
        expect(next.top, greaterThan(top(tester)));
        expect(next.bottom, lessThan(tester.getRect(_list).bottom));

        // And far down the list, from two columns first.
        await turn(tester, sideways);
        await read(tester, name(80), part: 0.25);
        await turn(tester, upright);
        expect(into(tester, name(80)), closeTo(0.25, 0.001));
        await turn(tester, sideways);
        expect(into(tester, name(80)), closeTo(0.25, 0.001));
      });

      // The story is then too far from the old offset to be laid out there:
      // it is found in a few layouts, inside the one frame.
      testWidgets('far down a long list', (tester) async {
        String name(int i) => i % 3 == 0 ? 'Post $i: $_long85' : 'Post $i';
        fake.postPages = {
          1: [for (var i = 1; i <= 400; i++) postFixture(i, title: name(i))]
        };
        await pumpNews(tester, size: upright);
        await read(tester, name(350), part: 0.5);

        final position = _position(tester);
        for (final size in const [sideways, upright]) {
          await turn(tester, size);
          expect(into(tester, name(350)), closeTo(0.5, 0.001),
              reason: '$size');
          // It is there in the first frame, and nothing moves it after.
          final pixels = position.pixels;
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(position.pixels, pixels, reason: '$size');
          expect(into(tester, name(350)), closeTo(0.5, 0.001),
              reason: '$size');
        }
      });

      testWidgets('a turn in the middle of the list asks for no page',
          (tester) async {
        fake
          ..postPagesTotal = 2
          ..postPages = {1: _posts(1, 100), 2: _posts(101, 120)};
        await pumpNews(tester, size: upright);
        await read(tester, 'Post 30');
        expect(fake.postCalls, [1]);

        // Sideways the list is half as long: the old offset is near its end.
        await turn(tester, sideways);
        expect(_position(tester).extentAfter, greaterThan(700));
        await tester.drag(_list, const Offset(0, -20));
        await tester.pump();
        expect(fake.postCalls, [1]);
        expect(find.text('Post 30'), findsOneWidget);
      });

      testWidgets('with the lead story showing, its rows stay under it',
          (tester) async {
        fake.postPages = {1: _posts(1, 100)};
        await pumpNews(tester, size: upright);
        final position = _position(tester);
        // The last 40 dp of the lead story, then the first row.
        final lead = row(tester, 'Post 2').top - top(tester);
        position.jumpTo(lead - 40);
        await tester.pump();
        expect(row(tester, 'Post 2').top, top(tester) + 40);

        // Sideways the lead story is shorter than that offset: it is just
        // off the top, not three lines of stories with it.
        await turn(tester, sideways);
        expect(row(tester, 'Post 2').top, closeTo(top(tester), 0.001));
        expect(row(tester, 'Post 3').top, row(tester, 'Post 2').top);

        // The other way the offset is inside the taller lead story: kept.
        position.jumpTo(100);
        await tester.pump();
        await turn(tester, upright);
        expect(position.pixels, 100);
        expect(find.byType(NewsHeroCard), findsOneWidget);
      });

      testWidgets('at the end of the list it stays in range, both ways',
          (tester) async {
        fake.postPages = {1: _posts(1, 100)};
        await pumpNews(tester, size: upright);
        final position = _position(tester);
        while (find.text('Post 100').evaluate().isEmpty) {
          position.jumpTo(position.pixels + 300);
          await tester.pump();
        }
        position.jumpTo(position.maxScrollExtent);
        await tester.pump();

        /// The first story of the line the top of the list is in.
        String reading() {
          final at = top(tester);
          final rows = [
            for (final e in find.byType(NewsRow).evaluate())
              (e.widget as NewsRow).post.title,
          ].where((title) =>
              line(tester, title).top <= at + 0.01 &&
              line(tester, title).bottom > at + 0.01);
          return rows.first;
        }

        // Sideways the stories from the top one on do not fill the window:
        // the end of the list is shown, with nothing to spring back from.
        await turn(tester, sideways);
        expect(position.outOfRange, isFalse);
        expect(position.extentAfter, lessThan(200));
        expect(row(tester, 'Post 100').bottom,
            lessThanOrEqualTo(tester.getRect(_list).bottom));
        await tester.pump(const Duration(milliseconds: 300));
        expect(position.outOfRange, isFalse);
        expect(position.extentAfter, lessThan(200));

        // And from there the story at the top is carried as anywhere else.
        for (final size in const [upright, sideways]) {
          final story = reading();
          final part = into(tester, story);
          await turn(tester, size);
          expect(position.outOfRange, isFalse, reason: '$size');
          expect(into(tester, story), closeTo(part, 0.001), reason: '$size');
          await tester.pump(const Duration(milliseconds: 300));
          expect(position.outOfRange, isFalse, reason: '$size');
          expect(into(tester, story), closeTo(part, 0.001), reason: '$size');
        }
      });

      testWidgets('a phone that is turned keeps its offset, as before',
          (tester) async {
        fake.postPages = {1: _posts(1, 100)};
        await pumpNews(tester);
        final position = _position(tester);
        position.jumpTo(2000);
        await tester.pump();

        await turn(tester, const Size(800, 400));
        expect(identical(_position(tester), position), isTrue);
        expect(position.pixels, 2000);
        await turn(tester, const Size(400, 800));
        expect(position.pixels, 2000);
      });
    });

    testWidgets('large text and long headlines: no overflow, nothing cut short',
        (tester) async {
      useFakeImages();
      final long = '$_long85 $_long85'.substring(0, 170);
      for (final scale in const [1.3, 2.0]) {
        // At 2× text the title of the shared app bar is taller than its
        // 56 dp bar, on every page and at every width (PageAppBar, not this
        // page's). That one is set aside so the stories are still checked
        // at that size; anything else fails the test.
        final errors = <FlutterErrorDetails>[];
        final report = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = report);
        List<FlutterErrorDetails> ours() => [
              for (final e in errors)
                if (!e.toString().contains('page_app_bar.dart')) e,
            ];

        fake.postPages = {
          1: [
            postFixture(1, title: long, image: 'https://img.test/hero.jpg'),
            postFixture(2, title: _long85, image: 'https://img.test/a.jpg'),
            postFixture(3, title: 'Short'),
            postFixture(4, title: '$_long85!'),
          ]
        };
        await pumpNews(tester,
            size: sideways, textScale: scale, wrap: inPane);
        expect(ours(), isEmpty, reason: 'x$scale');
        if (scale < 2) expect(errors, isEmpty, reason: 'x$scale');
        // The lead headline is never cut.
        final lead = tester.renderObject<RenderParagraph>(
            _in(NewsHeroCard, find.text(long)));
        expect(lead.didExceedMaxLines, isFalse, reason: 'x$scale');
        // A short story beside a long one starts level with it.
        await tester.scrollUntilVisible(find.text('Short'), 200,
            scrollable:
                find.descendant(of: _list, matching: find.byType(Scrollable)));
        expect(row(tester, 'Short').top, row(tester, _long85).top,
            reason: 'x$scale');
        expect(row(tester, 'Short').left,
            greaterThan(row(tester, _long85).left),
            reason: 'x$scale');
        await _scrollToEnd(tester);
        expect(ours(), isEmpty, reason: 'x$scale');

        await tester.pumpWidget(const SizedBox());
        FlutterError.onError = report;
        Get.reset();
      }
    });

    testWidgets('the skeleton has the same shape', (tester) async {
      fake.postsGate = Completer<void>();
      await pumpNews(tester, size: sideways, wrap: inPane);
      expect(tester.takeException(), isNull);

      final boxes = [
        for (final box in tester.renderObjectList<RenderBox>(
            _in(NewsSkeleton, find.byType(DecoratedBox))))
          box.localToGlobal(Offset.zero) & box.size,
      ];
      // The lead picture: the card's trailing half, 16:9.
      final picture = boxes.singleWhere((b) =>
          b.width == (pane - 48) / 2 &&
          (b.height - b.width * 9 / 16).abs() < 0.01);
      expect(picture.right, 1164 - 24);
      // Six row cards, two to a line, each with its 80×80 thumb.
      const half = (pane - 48 - 12) / 2;
      final thumbs =
          boxes.where((b) => b.size == const Size(80, 80)).toList();
      expect(thumbs, hasLength(6));
      expect(thumbs[0].top, thumbs[1].top);
      expect(thumbs[0].left, rail + 24 + 8);
      expect(thumbs[1].left, rail + 24 + half + 12 + 8);
      expect(thumbs[2].top, greaterThan(thumbs[0].top));
    });
  });
}
