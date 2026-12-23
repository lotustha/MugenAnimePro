import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_detail_controller.dart';
import 'package:suraj_anime/app/modules/news/news_motion.dart';
import 'package:suraj_anime/app/modules/news/views/article_body.dart';
import 'package:suraj_anime/app/modules/news/views/article_motion.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/modules/news/views/news_detail_view.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

// The motion of the article page: the picture shared with the list, the
// header that follows the scroll, the reading line, the opening, the
// skeleton, and what all of it does with animations off.

const _image = 'https://img.test/hero.jpg';
const _sourceUrl = 'https://animecorner.me/x/';

/// Long enough to scroll for many screens. No source: the meta line is the
/// same before and after it loads.
final String _longPlain = [
  for (var i = 0; i < 120; i++) '<p>Paragraph $i of a long story.</p>',
].join();

/// The same, with the link to where the story came from.
final String _longBody =
    '$_longPlain<p><a href="$_sourceUrl">Read the full story</a></p>';

Post _post(int n,
        {String? title,
        String summary = '',
        String image = '',
        String? content}) =>
    Post(
      id: 'p$n',
      title: title ?? 'Post $n',
      slug: 'post-$n',
      summary: summary,
      imageUrl: image,
      createdAt: '2026-12-03T03:52:02.340Z',
      content: content,
    );

Finder _inBar(Finder what) =>
    find.descendant(of: find.byType(PageAppBar), matching: what);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(find
        .descendant(
            of: find.byKey(const ValueKey('article')),
            matching: find.byType(Scrollable))
        .first)
    .position;

/// Scrolls the article to [offset] and lets what follows the scroll build.
Future<void> _scrollTo(WidgetTester tester, double offset) async {
  _position(tester).jumpTo(offset);
  await tester.pump();
  await tester.pump();
}

/// The answer lands, the opening and a cross-fade finish.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

List<double> _rises(WidgetTester tester) => [
      for (final rise in tester.widgetList<Rise>(find.byType(Rise)))
        rise.animation.value,
    ];

void main() {
  late FakeContentApi fake;
  late List<String> launched;
  late List<(String, String)> shared;

  setUp(Get.reset);
  setUp(() {
    fake = FakeContentApi();
    launched = [];
    shared = [];
  });
  tearDown(Get.reset);

  NewsDetailController controllerFor({String? slug = 'post-1', Post? seed}) =>
      NewsDetailController(
        api: fake,
        slug: slug,
        seed: seed,
        launch: (url) async {
          launched.add(url);
          return true;
        },
        shareText: (text, subject) async => shared.add((text, subject)),
        openArticle: (_) {},
      );

  /// The article alone, in a 400×800 window. One frame, no time.
  Future<NewsDetailController> pumpArticle(
    WidgetTester tester, {
    Post? seed,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = controllerFor(seed: seed);
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: NewsDetailView(controller: controller),
    ));
    return controller;
  }

  group('the sums', () {
    test('the reading line: the share of the scroll, none on a short article',
        () {
      double? at(double offset, {double max = 2000, double viewport = 800}) =>
          articleProgress(offset: offset, maxExtent: max, viewport: viewport);
      expect(at(0), 0);
      expect(at(500), 0.25);
      expect(at(2000), 1);
      // Past either end (a bounce) it stays in range.
      expect(at(-40), 0);
      expect(at(2100), 1);
      // One and a half screens is the least that gets a line: the page
      // then scrolls half a screen.
      expect(at(0, max: 400), 0);
      expect(at(200, max: 400), 0.5);
      expect(at(0, max: 399), isNull);
      expect(at(0, max: 0), isNull);
      // Before the page has a size.
      expect(at(0, viewport: 0), isNull);
      expect(at(0, max: double.infinity), isNull);
      expect(at(double.nan), isNull);
    });

    test('the reading line is carried with the scroll: a new guess at the '
        "page's length changes its pace, never its place", () {
      double follow(double shown, double from, double to, double max) =>
          articleProgressFollow(
              shown: shown, from: from, to: to, maxExtent: max);
      // While the length holds still it is the share of the scroll, in
      // either direction and however far at once.
      var shown = 0.0;
      var at = 0.0;
      for (final to in const [100.0, 450.0, 300.0, 990.0, 20.0, 640.0]) {
        shown = follow(shown, at, to, 1000);
        at = to;
        expect(shown, closeTo(to / 1000, 1e-9), reason: 'at $to');
      }
      // Half way down 1000, and the page turns out to be 1400: dividing
      // would put the line back at 0.36. It goes on from where it is, and
      // slower: what is left of it over what is left of the page.
      expect(follow(0.5, 500, 500, 1400), 0.5);
      final on = follow(0.5, 500, 510, 1400);
      expect(on, greaterThan(0.5));
      expect(on, closeTo(0.5 + 0.5 * 10 / 900, 1e-9));
      // Going up as the page turns out shorter: back, never forward.
      expect(follow(0.5, 500, 490, 700), closeTo(0.49, 1e-9));
      // Full at the end and empty at the top, whatever it showed.
      expect(follow(0.3, 500, 1400, 1400), 1);
      expect(follow(0.3, 500, 1500, 1400), 1);
      expect(follow(0.9, 500, 0, 1400), 0);
      expect(follow(0.9, 500, -40, 1400), 0);
      // A line that is off mends itself as the reader moves about.
      var off = 0.7;
      for (var i = 0; i < 6; i++) {
        final before = (off - 0.5).abs();
        off = follow(off, 500, 800, 1000);
        off = follow(off, 800, 500, 1000);
        expect((off - 0.5).abs(), lessThan(before));
      }
      // Nothing to go by: it stays.
      expect(follow(0.3, 0, 10, 0), 0.3);
      expect(follow(0.3, double.nan, 10, 1000), 0.3);
      expect(follow(0.3, 10, double.infinity, 1000), 0.3);
      expect(follow(1.4, 10, 10, 1000), 1);
    });

    test('the picture lags a quarter of the scroll, to a quarter of itself',
        () {
      expect(kArticleParallax, 0.25);
      expect(articleParallax(0, 200), 0);
      expect(articleParallax(100, 200), 25);
      expect(articleParallax(200, 200), 50);
      // It has left the screen: no further.
      expect(articleParallax(5000, 200), 50);
      // Nothing above the top of the page, nor with no picture.
      expect(articleParallax(-80, 200), 0);
      expect(articleParallax(100, 0), 0);
      expect(articleParallax(double.nan, 200), 0);
      // Always less than the picture: there is something left to clip.
      expect(articleParallax(1e9, 200), lessThan(200));
    });

    test('the picture dims as it leaves, and no more than a third', () {
      expect(articleDim(0, 200), 0);
      expect(articleDim(100, 200), closeTo(kArticleDimMax / 2, 1e-9));
      expect(articleDim(200, 200), kArticleDimMax);
      expect(articleDim(900, 200), kArticleDimMax);
      expect(articleDim(-50, 200), 0);
      expect(articleDim(50, 0), 0);
      expect(kArticleDimMax, lessThan(0.34));
    });

    test('a pull stretches the picture a little, and only so far', () {
      expect(articleStretch(0), 1);
      expect(articleStretch(-20), 1);
      expect(articleStretch(double.nan), 1);
      expect(articleStretch(kArticlePullMax / 2),
          closeTo(1 + kArticleStretchMax / 2, 1e-9));
      expect(articleStretch(kArticlePullMax), 1 + kArticleStretchMax);
      expect(articleStretch(10000), 1 + kArticleStretchMax);
      expect(kArticleStretchMax, lessThanOrEqualTo(0.1));
    });

    test('the bar takes the headline once it has scrolled under it', () {
      expect(articleTitleIsHeadline(0, 40), isFalse);
      expect(articleTitleIsHeadline(39.9, 40), isFalse);
      expect(articleTitleIsHeadline(40, 40), isTrue);
      expect(articleTitleIsHeadline(900, 40), isTrue);
      // Not measured yet, or nothing to measure.
      expect(articleTitleIsHeadline(900, null), isFalse);
      expect(articleTitleIsHeadline(0, 0), isFalse);
    });

    test("the tag is the list's key for the post: its id, else its slug", () {
      expect(newsHeroTag(_post(1)), 'news-picture:p1');
      expect(newsHeroTag(_post(1)), newsHeroTag(_post(1, title: 'Renamed')));
      expect(newsHeroTag(_post(1)), isNot(newsHeroTag(_post(2))));
      const noId = Post(id: '', title: 'T', slug: 'a-slug');
      expect(newsHeroTag(noId), 'news-picture:a-slug');
    });

    test('the opening: seven pieces, 40 ms apart, 300 ms each', () {
      expect(ArticleEntrance.step, const Duration(milliseconds: 40));
      expect(ArticleEntrance.each, const Duration(milliseconds: 300));
      expect(ArticleEntrance.rise, 12);
      expect(ArticleEntrance.pieces, 7);
      expect(ArticleEntrance.total, const Duration(milliseconds: 540));
    });
  });

  group('the shared picture', () {
    testWidgets('a card and the article opened from it share one tag, and '
        'each post has its own', (tester) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: ListView(children: [
            NewsHeroCard(post: _post(1, image: _image), onTap: () {}),
            NewsRow(post: _post(2, image: _image), onTap: () {}),
            NewsRow(post: _post(3, image: _image), onTap: () {}),
            // No picture, nothing to fly.
            NewsRow(post: _post(4), onTap: () {}),
          ]),
        ),
      ));
      Object tagIn(Finder card) => tester
          .widget<Hero>(find.descendant(of: card, matching: find.byType(Hero)))
          .tag;
      final lead = tagIn(find.byType(NewsHeroCard));
      final second = tagIn(find.widgetWithText(NewsRow, 'Post 2'));
      final third = tagIn(find.widgetWithText(NewsRow, 'Post 3'));
      expect(lead, newsHeroTag(_post(1)));
      expect({lead, second, third}, hasLength(3));
      expect(find.byType(Hero), findsNWidgets(3));
      // The hero is the picture alone, inside the card's own clip.
      expect(
          find.descendant(
              of: find.byType(Hero), matching: find.byType(ContentImage)),
          findsNWidgets(3));

      // The article opened from the second card.
      fake.details = {'post-2': _post(2, image: _image, content: '<p>B</p>')};
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: NewsDetailView(
            controller: NewsDetailController(
                api: fake, seed: _post(2, image: _image))),
      ));
      await _settle(tester);
      final inArticle = tester.widget<Hero>(find.byType(Hero));
      expect(inArticle.tag, second);
      expect(inArticle.tag, isNot(lead));
      expect(inArticle.tag, isNot(third));
      // Still the same after the full post replaced the list's item.
      expect(find.text('B'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('it flies from the row into the header and back, its corners '
        "going from the row's radius to the article's", (tester) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, image: _image, content: '<p>B</p>')};
      final seed = _post(1, image: _image);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: Scaffold(
          body: ListView(children: [
            const SizedBox(height: 300),
            NewsRow(
              post: seed,
              onTap: () => Get.to<void>(
                  () => NewsDetailView(controller: controllerFor(seed: seed))),
            ),
          ]),
        ),
      ));
      await tester.pump();
      final thumb = tester.getRect(find.byType(ContentImage));
      expect(thumb.size, const Size(80, 80));

      Iterable<BorderRadiusGeometry> radii() => tester
          .widgetList<ClipRRect>(find.byType(ClipRRect, skipOffstage: false))
          .map((clip) => clip.borderRadius);
      bool between(BorderRadiusGeometry r) =>
          r is BorderRadius &&
          r.topLeft.x > 6 &&
          r.topLeft.x < 12 &&
          r.bottomRight.x == r.topLeft.x;

      await tester.tap(find.byType(NewsRow));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      // In flight: one clip between the two radii, the picture inside it
      // between the two boxes.
      expect(radii().where(between), hasLength(1));
      expect(tester.takeException(), isNull);
      // What flies is the row's own decode, there at once, with the
      // article's over it and nothing behind that one to hide it.
      final flying =
          tester.widgetList<ContentImage>(find.byType(ContentImage)).toList();
      expect(flying, hasLength(2));
      expect(flying.first.cacheHeight, newsThumbCacheHeight(1));
      expect(flying.last.cacheWidth, 400 - 32);
      expect(flying.last.background, Colors.transparent);
      final inFlight = tester.getRect(find.byType(ContentImage).first);
      expect(inFlight.width, inExclusiveRange(80, 400 - 32));

      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(radii().where(between), isEmpty);
      final landed = tester.getRect(find.byType(ContentImage));
      expect(landed.left, 16);
      expect(landed.width, 400 - 32);
      expect(landed.top, 56 + 8);

      // And back into the row.
      Get.back<void>();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(radii().where(between), hasLength(1));
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.byType(NewsDetailView), findsNothing);
      expect(tester.getRect(find.byType(ContentImage)), thumb);
      expect(tester.takeException(), isNull);
      fake.detailGate!.complete();
    });

    testWidgets('opened by a slug alone the picture has no tag: nothing '
        'flies to the card of the same post in a tab that is not showing',
        (tester) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake.details = {'post-1': _post(1, image: _image, content: '<p>B</p>')};
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: Scaffold(
          // The home screen keeps its tabs built: News was visited, holds
          // this post's card, and is not the tab on screen.
          body: IndexedStack(
            index: 0,
            children: [
              const Center(child: Text('HOME TAB')),
              ListView(children: [
                const SizedBox(height: 150),
                NewsRow(post: _post(1, image: _image), onTap: () {}),
              ]),
            ],
          ),
        ),
      ));
      await tester.pump();
      final card = find.byType(NewsRow, skipOffstage: false);
      final inCard = find.descendant(
          of: card,
          matching: find.byType(ContentImage, skipOffstage: false),
          skipOffstage: false);
      expect(inCard, findsOneWidget);
      expect(
          tester.widget<Hero>(find.byType(Hero, skipOffstage: false)).tag,
          newsHeroTag(_post(1)));

      // The link of an in-app message: the slug and nothing else.
      unawaited(
          Get.to<void>(() => NewsDetailView(controller: controllerFor())));
      await tester.pump();
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 600));
      final article = find.byType(NewsDetailView);
      expect(find.descendant(of: article, matching: find.text('B')),
          findsOneWidget);
      final inArticle =
          find.descendant(of: article, matching: find.byType(ContentImage));
      expect(inArticle, findsOneWidget);
      // No card was tapped: no hero. The picture fades in over its box.
      expect(find.descendant(of: article, matching: find.byType(Hero)),
          findsNothing);
      final picture = tester.widget<ContentImage>(inArticle);
      expect(picture.fadeDuration, kArticlePictureFade);
      expect(picture.background, AppColors.surface);
      final top = tester.getRect(inArticle).top;
      final size = tester.getSize(inArticle);

      Get.back<void>();
      await tester.pump();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        // On the way back each picture is still in its own page, the
        // article's leaving with it: none is in flight over the home tab.
        if (article.evaluate().isEmpty) break;
        expect(inArticle, findsOneWidget);
        expect(tester.getSize(inArticle), size);
        expect(tester.getRect(inArticle).top, top);
        expect(inCard, findsOneWidget);
        expect(find.text('HOME TAB'), findsOneWidget);
      }
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(article, findsNothing);
      expect(find.byType(ContentImage), findsNothing);
      expect(inCard, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('scrolled away from its top, the picture no longer flies back',
        (tester) async {
      useFakeImages();
      fake.details = {
        'post-1': _post(1, image: _image, content: _longBody),
      };
      await pumpArticle(tester, seed: _post(1, image: _image));
      await _settle(tester);
      HeroMode mode() => tester.widget<HeroMode>(find.ancestor(
          of: find.byType(Hero), matching: find.byType(HeroMode)));
      expect(mode().enabled, isTrue);
      await _scrollTo(tester, kArticleHeroReturnLimit + 1);
      expect(mode().enabled, isFalse);
      await _scrollTo(tester, 0);
      expect(mode().enabled, isTrue);
    });

    testWidgets("opened from a row, the row's decode is under the full "
        'picture until that is ready', (tester) async {
      useFakeImages();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake.details = {'post-1': _post(1, image: _image, content: '<p>B</p>')};
      final seed = _post(1, image: _image);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => const Scaffold(body: Text('list'))),
          GetPage(
              name: '/article',
              page: () =>
                  NewsDetailView(controller: controllerFor(seed: seed))),
        ],
      ));
      await tester.pump();
      unawaited(Get.toNamed<void>('/article', arguments: {
        'slug': 'post-1',
        'post': seed,
        'thumbHeight': newsThumbCacheHeight(1),
      }));
      await tester.pumpAndSettle();
      final pictures =
          tester.widgetList<ContentImage>(find.byType(ContentImage)).toList();
      expect(pictures, hasLength(2));
      expect(pictures.first.cacheHeight, 80);
      expect(pictures.first.cacheWidth, isNull);
      expect(pictures.last.cacheWidth, 400 - 32);
      expect(pictures.last.background, Colors.transparent);
      expect(tester.takeException(), isNull);
    });
  });

  group('the header follows the scroll', () {
    testWidgets("the bar's title becomes the headline once it has scrolled "
        "under the bar, and the section's name again on the way back",
        (tester) async {
      const title = 'A headline that is long enough to need more than a line '
          'of the bar to be read in full';
      fake.details = {'post-1': _post(1, title: title, content: _longBody)};
      await pumpArticle(tester, seed: _post(1, title: title));
      await _settle(tester);

      expect(_inBar(find.text('News')), findsOneWidget);
      expect(_inBar(find.text(title)), findsNothing);
      expect(tester.widget<PageAppBar>(find.byType(PageAppBar)).title, 'News');
      final news = tester.widget<Text>(_inBar(find.text('News')));
      expect(news.style, kPageTitleStyle.copyWith(color: AppColors.text));

      // The headline ends where its box does: 8 above it, then its lines.
      final headline = tester.getRect(find.text(title));
      final end = headline.bottom - 56;
      expect(end, greaterThan(8 + 32));

      // Not yet: its last line is still in sight.
      await _scrollTo(tester, end - 1);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_inBar(find.text('News')), findsOneWidget);
      expect(_inBar(find.text(title)), findsNothing);

      await _scrollTo(tester, end);
      // A cross-fade: both for a moment.
      expect(_inBar(find.text('News')), findsOneWidget);
      expect(_inBar(find.text(title)), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_inBar(find.text('News')), findsNothing);
      final inBar = tester.widget<Text>(_inBar(find.text(title)));
      expect(inBar.maxLines, 1);
      expect(inBar.overflow, TextOverflow.ellipsis);
      expect(inBar.style, kSectionTitleStyle);
      // One line of the bar, between the back arrow's room and Share.
      final box = tester.getRect(_inBar(find.text(title)));
      expect(box.height, lessThan(56));
      expect(box.right,
          lessThanOrEqualTo(tester.getRect(find.byTooltip('Share')).left));

      await _scrollTo(tester, 0);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(_inBar(find.text('News')), findsOneWidget);
      expect(_inBar(find.text(title)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the picture stays behind, folds away and dims; nothing of '
        'the page is built again by the scroll', (tester) async {
      useFakeImages();
      fake.details = {
        'post-1': _post(1, image: _image, content: _longBody),
      };
      await pumpArticle(tester, seed: _post(1, image: _image));
      await _settle(tester);
      final picture = find.byType(ContentImage);
      final atRest = tester.getRect(picture);
      expect(atRest.top, 56 + 8);
      final height = atRest.height;
      expect(height, closeTo(368 * 9 / 16, 0.01));

      ClipRRect clip() => tester.widget<ClipRRect>(
          find.ancestor(of: picture, matching: find.byType(ClipRRect)).first);
      Color tint() => (tester
              .widget<DecoratedBox>(find
                  .ancestor(of: picture, matching: find.byType(DecoratedBox))
                  .first)
              .decoration as BoxDecoration)
          .color!;
      expect(
          clip().clipper!.getClip(atRest.size),
          RRect.fromRectAndRadius(
              Offset.zero & atRest.size, const Radius.circular(12)));
      expect(tint().a, 0);

      final rebuilt = <Type>{};
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (builtOnce) rebuilt.add(element.widget.runtimeType);
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await _scrollTo(tester, 100);
      debugOnRebuildDirtyWidget = null;

      // The text has gone up 100; the picture 75.
      expect(tester.getRect(picture).top,
          closeTo(atRest.top - 100 + articleParallax(100, height), 0.01));
      expect(articleParallax(100, height), 25);
      // Its bottom edge is the page's: 25 of it are folded away, and the
      // corners are still round.
      final window = clip().clipper!.getClip(atRest.size);
      expect(window.height, closeTo(height - 25, 0.01));
      expect(window.blRadius, const Radius.circular(12));
      expect(clip().borderRadius, BorderRadius.circular(12));
      expect(tint().a, closeTo(articleDim(100, height), 0.005));
      expect(tint().a, greaterThan(0));

      // Only what follows the scroll was built: not the page, not the body.
      expect(rebuilt, isNot(contains(NewsDetailView)));
      expect(rebuilt, isNot(contains(ArticleBody)));
      expect(rebuilt, isNot(contains(Scaffold)));
      expect(rebuilt, isNot(contains(Obx)));
      expect(rebuilt, isNot(contains(CustomScrollView)));
      expect(rebuilt, isNot(contains(ContentImage)));
      // It is its own layer.
      expect(
          find.ancestor(of: picture, matching: find.byType(RepaintBoundary)),
          findsWidgets);

      // Back at the top it is as it was.
      await _scrollTo(tester, 0);
      expect(tester.getRect(picture), atRest);
      expect(tint().a, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pull at the top stretches the picture, and it goes back',
        (tester) async {
      useFakeImages();
      fake.details = {
        'post-1': _post(1, image: _image, content: _longBody),
      };
      await pumpArticle(tester, seed: _post(1, image: _image));
      await _settle(tester);
      final picture = find.byType(ContentImage);
      double scale() => tester
          .widget<Transform>(find
              .ancestor(of: picture, matching: find.byType(Transform))
              .first)
          .transform
          .storage[0];
      expect(scale(), 1);

      final gesture = await tester.startGesture(const Offset(200, 500));
      await gesture.moveBy(const Offset(0, 40));
      await gesture.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(scale(), greaterThan(1));
      expect(scale(), lessThanOrEqualTo(1 + kArticleStretchMax));

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(scale(), 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('the reading line', () {
    testWidgets('fills with the scroll, 2 dp of the accent under the bar',
        (tester) async {
      fake.details = {'post-1': _post(1, content: _longBody)};
      await pumpArticle(tester, seed: _post(1));
      await _settle(tester);

      final fill = find.byKey(ReadingProgressLine.fillKey);
      double value() => tester.widget<FractionallySizedBox>(fill).widthFactor!;
      expect(fill, findsOneWidget);
      expect(value(), 0);
      final line = tester.getRect(
          find.ancestor(of: fill, matching: find.byType(SizedBox)).first);
      expect(line.top, 56);
      expect(line.height, 2);
      expect(line.width, 400);
      expect(
          tester
              .widget<ColoredBox>(find.descendant(
                  of: fill, matching: find.byType(ColoredBox)))
              .color,
          AppColors.brand);

      for (final offset in const [150.0, 900.0, 2400.0]) {
        await _scrollTo(tester, offset);
        final position = _position(tester);
        expect(position.pixels, offset);
        expect(value(), closeTo(offset / position.maxScrollExtent, 1e-6),
            reason: 'at $offset');
        expect(
            tester
                .getSize(find.descendant(
                    of: fill, matching: find.byType(ColoredBox)))
                .width,
            closeTo(400 * value(), 0.01));
      }
      // The end of the article is a full line.
      final position = _position(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(value(), closeTo(1, 1e-6));
      await _scrollTo(tester, 0);
      expect(value(), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('over blocks of many heights it only ever moves the way the '
        'reader does, full at the end and empty at the top', (tester) async {
      useFakeImages();
      // Short lines, long paragraphs and pictures, in no even order: the
      // lazy list's guess at its own length changes as they come and go.
      final mixed = [
        for (var i = 0; i < 90; i++)
          if (i % 7 == 3)
            '<img src="https://i.test/$i.jpg">'
          else if (i % 5 == 0)
            '<p>${List.filled(40, 'A long paragraph, number $i.').join(' ')}</p>'
          else
            '<p>Line $i.</p>',
      ].join();
      fake.details = {'post-1': _post(1, content: mixed)};
      await pumpArticle(tester, seed: _post(1));
      await _settle(tester);
      final fill = find.byKey(ReadingProgressLine.fillKey);
      double value() => tester.widget<FractionallySizedBox>(fill).widthFactor!;
      expect(value(), 0);

      final position = _position(tester);
      final guesses = <double>{};
      var dividedWentBack = false;
      var last = 0.0;
      var lastDivided = 0.0;
      for (var i = 0; i < 400; i++) {
        if (position.pixels >= position.maxScrollExtent) break;
        position.jumpTo(
            math.min(position.pixels + 170, position.maxScrollExtent));
        await tester.pump();
        await tester.pump();
        guesses.add(position.maxScrollExtent);
        final divided = position.pixels / position.maxScrollExtent;
        if (divided < lastDivided - 1e-9) dividedWentBack = true;
        lastDivided = divided;
        expect(value(), greaterThanOrEqualTo(last),
            reason: 'going down, at ${position.pixels}');
        last = value();
      }
      // The page did change its mind about its length on the way, enough
      // that the scroll divided by it stepped back.
      expect(guesses.length, greaterThan(1));
      expect(dividedWentBack, isTrue);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      await tester.pump();
      expect(position.pixels, position.maxScrollExtent);
      expect(value(), 1);

      for (var i = 0; i < 400; i++) {
        if (position.pixels <= 0) break;
        position.jumpTo(math.max(position.pixels - 170, 0));
        await tester.pump();
        await tester.pump();
        expect(value(), lessThanOrEqualTo(last),
            reason: 'going up, at ${position.pixels}');
        last = value();
      }
      expect(position.pixels, 0);
      expect(value(), 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is absent on a short article, and while there is no body',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: '<p>One.</p><p>Two.</p>')};
      await pumpArticle(tester, seed: _post(1, summary: 'The summary.'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ReadingProgressLine), findsOneWidget);
      expect(find.byKey(ReadingProgressLine.fillKey), findsNothing);

      fake.detailGate!.complete();
      await _settle(tester);
      expect(find.text('Two.'), findsOneWidget);
      expect(find.byKey(ReadingProgressLine.fillKey), findsNothing);
      expect(_position(tester).maxScrollExtent, lessThan(400));
    });
  });

  group('the opening', () {
    testWidgets('the headline, the meta line and the summary rise 12 dp and '
        'fade in, one after the other', (tester) async {
      fake.detailGate = Completer<void>();
      await pumpArticle(tester, seed: _post(1, summary: 'The summary.'));
      // The first frame: everything is laid out, nothing is shown yet.
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.byType(Rise), findsNWidgets(3));
      expect(_rises(tester), [0, 0, 0]);
      expect(tester.getTopLeft(find.text('Post 1')).dy, 56 + 8 + 12);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final early = _rises(tester);
      // 40 ms apart, easeOutCubic over 300 ms each: the headline is 100 ms
      // in, the meta line 60, the summary 20.
      expect(early[0], closeTo(Curves.easeOutCubic.transform(100 / 300), 0.02));
      expect(early[1], closeTo(Curves.easeOutCubic.transform(60 / 300), 0.02));
      expect(early[2], closeTo(Curves.easeOutCubic.transform(20 / 300), 0.02));
      expect(early[0], greaterThan(early[1]));
      expect(early[1], greaterThan(early[2]));
      expect(early[2], greaterThan(0));
      expect(early[0], lessThan(1));
      expect(tester.getTopLeft(find.text('Post 1')).dy,
          closeTo(56 + 8 + 12 * (1 - early[0]), 0.01));
      final fade = tester.widget<FadeTransition>(find
          .ancestor(
              of: find.text('Post 1'), matching: find.byType(FadeTransition))
          .first);
      expect(fade.opacity.value, early[0]);

      // Each takes 300 ms: the headline is done, the summary (80 ms
      // behind) is not.
      await tester.pump(const Duration(milliseconds: 210));
      final later = _rises(tester);
      expect(later[0], 1);
      expect(later[2], lessThan(1));

      await tester.pump(const Duration(milliseconds: 300));
      expect(_rises(tester), [1, 1, 1]);
      expect(tester.getTopLeft(find.text('Post 1')).dy, 56 + 8);
      fake.detailGate!.complete();
    });

    testWidgets('does not play again when the body arrives, nor on a retry',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _longBody)};
      final controller =
          await pumpArticle(tester, seed: _post(1, summary: 'The summary.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      expect(_rises(tester), [1, 1, 1]);
      final headlineAt = tester.getTopLeft(find.text('Post 1'));

      // The body comes in under a headline that does not move again.
      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(ArticleBody), findsOneWidget);
      // Its first blocks carry a slice of the opening, which is over.
      expect(
          find.descendant(
              of: find.byType(ArticleBody), matching: find.byType(Rise)),
          findsNWidgets(ArticleEntrance.blocks));
      expect(_rises(tester), everyElement(1));
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_rises(tester), everyElement(1));
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      // The body itself fades in instead (the cross-fade from the skeleton).
      final body = tester
          .widget<SliverFadeTransition>(find.byType(SliverFadeTransition));
      expect(body.opacity.value, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 300));
      expect(body.opacity.value, 1);

      // Asked again, with the page already up: still nothing rises.
      unawaited(controller.load());
      await tester.pump();
      await tester.pump();
      expect(_rises(tester), everyElement(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_rises(tester), everyElement(1));
      // A rebuild of the page does not start it either.
      controller.post.refresh();
      await tester.pump();
      expect(_rises(tester), everyElement(1));
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opened with no item, it plays when the post is in, once',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {
        'post-1': _post(1, summary: 'Only in the summary.', content: _longBody)
      };
      await pumpArticle(tester);
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(Rise), findsNothing);

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      final first = _rises(tester);
      expect(first, isNotEmpty);
      expect(first, everyElement(lessThan(0.05)));
      await tester.pump(const Duration(milliseconds: 700));
      expect(_rises(tester), everyElement(1));
    });

    testWidgets('once the article is up, nothing is left running',
        (tester) async {
      useFakeImages();
      fake.details = {
        'post-1': _post(1, image: _image, content: _longBody),
      };
      await pumpArticle(tester, seed: _post(1, image: _image));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(Shimmer), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      // And after a scroll has come to rest.
      await _scrollTo(tester, 700);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('the skeleton', () {
    testWidgets('stands for the body while it loads, shimmering in the '
        'surface colours, and the body cross-fades over it with no jump',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _longPlain)};
      await pumpArticle(tester, seed: _post(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      final skeleton = find.byType(ArticleSkeleton);
      expect(skeleton, findsOneWidget);
      final shimmer = tester.widget<Shimmer>(
          find.descendant(of: skeleton, matching: find.byType(Shimmer)));
      final gradient = shimmer.gradient as LinearGradient;
      expect(gradient.colors.toSet(),
          {AppColors.surface, AppColors.surfaceElevated});
      expect(shimmer.enabled, isTrue);
      // Lines of text and one picture block.
      expect(find.descendant(of: skeleton, matching: find.byType(AspectRatio)),
          findsOneWidget);
      // It moves, in a layer of its own.
      expect(tester.hasRunningAnimations, isTrue);
      expect(
          find.ancestor(
              of: find.byType(Shimmer),
              matching: find.byType(RepaintBoundary)),
          findsWidgets);
      final headlineAt = tester.getTopLeft(find.text('Post 1'));
      final skeletonAt = tester.getTopLeft(skeleton);

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      // The moment the body is in: it starts where the skeleton stood, the
      // headline has not moved, and the skeleton (still now, no shimmer) is
      // fading out over it.
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      final firstBlock = find.text('Paragraph 0 of a long story.');
      expect(tester.getTopLeft(firstBlock), skeletonAt);
      expect(find.byType(Shimmer), findsNothing);
      final leaving = find.byKey(const ValueKey('article-skeleton-leaving'));
      expect(leaving, findsOneWidget);
      expect(tester.getTopLeft(find.byType(ArticleSkeleton)), skeletonAt);
      // It takes no room in the scroll.
      final ghost = tester.renderObject<RenderSliver>(leaving).geometry!;
      expect(ghost.scrollExtent, 0);
      expect(ghost.layoutExtent, 0);

      await tester.pump(const Duration(milliseconds: 110));
      final out = tester.widget<FadeTransition>(find
          .ancestor(
              of: find.byType(ArticleSkeleton),
              matching: find.byType(FadeTransition))
          .first);
      final into = tester
          .widget<SliverFadeTransition>(find.byType(SliverFadeTransition));
      expect(into.opacity.value, closeTo(0.5, 0.05));
      expect(out.opacity.value, closeTo(1 - into.opacity.value, 1e-9));

      // 220 ms in all, then it is gone.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(leaving, findsNothing);
      expect(into.opacity.value, 1);
      expect(tester.getTopLeft(firstBlock), skeletonAt);
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a summary the body opens with leaves with the skeleton: '
        'neither jumps as the body comes in', (tester) async {
      // The usual case: the list's summary is the body's own opening, cut
      // short, so it is dropped when the body is in.
      final opening = List.filled(
              6, 'The studio confirmed the second season on Friday morning.')
          .join(' ');
      final summary = '${opening.substring(0, 200)}…';
      fake.detailGate = Completer<void>();
      fake.details = {
        'post-1':
            _post(1, summary: summary, content: '<p>$opening</p>$_longPlain'),
      };
      await pumpArticle(tester, seed: _post(1, summary: summary));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      final headlineAt = tester.getTopLeft(find.text('Post 1'));
      final summaryAt = tester.getRect(find.text(summary));
      // Several lines of it.
      expect(summaryAt.height, greaterThanOrEqualTo(80));
      final skeletonAt = tester.getTopLeft(find.byType(ArticleSkeleton));
      expect(skeletonAt.dy, summaryAt.bottom + 16);

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      // The body is laid out as it will stay, its opening where the
      // summary began, and has not begun to show.
      final first = find.text(opening);
      expect(tester.getTopLeft(first), summaryAt.topLeft);
      final into = tester
          .widget<SliverFadeTransition>(find.byType(SliverFadeTransition));
      expect(into.opacity.value, lessThan(0.1));
      // What it replaces is all still where it stood, on its way out: the
      // summary the reader was on, and the skeleton under it.
      final leaving = find.byKey(const ValueKey('article-skeleton-leaving'));
      Finder going(Finder what) =>
          find.descendant(of: leaving, matching: what);
      void nothingMoved() {
        expect(find.text(summary), findsOneWidget);
        expect(going(find.text(summary)), findsOneWidget);
        expect(tester.getRect(find.text(summary)), summaryAt);
        expect(going(find.byType(ArticleSkeleton)), findsOneWidget);
        expect(tester.getTopLeft(find.byType(ArticleSkeleton)), skeletonAt);
        expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
        expect(tester.getTopLeft(first), summaryAt.topLeft);
      }

      nothingMoved();
      final out = tester.widget<FadeTransition>(
          going(find.byType(FadeTransition)).first);
      expect(out.opacity.value, greaterThan(0.9));
      await tester.pump(const Duration(milliseconds: 110));
      nothingMoved();
      expect(into.opacity.value, closeTo(0.5, 0.05));
      expect(out.opacity.value, closeTo(1 - into.opacity.value, 1e-9));

      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(leaving, findsNothing);
      expect(find.text(summary), findsNothing);
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(into.opacity.value, 1);
      expect(tester.getTopLeft(first), summaryAt.topLeft);
      expect(tester.getTopLeft(find.text('Post 1')), headlineAt);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a summary the body does not open with stays, and the '
        'skeleton fades where it stood', (tester) async {
      const summary = 'Only the summary has the lede of this one.';
      fake.detailGate = Completer<void>();
      fake.details = {
        'post-1': _post(1, summary: summary, content: _longPlain),
      };
      await pumpArticle(tester, seed: _post(1, summary: summary));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      final summaryAt = tester.getRect(find.text(summary));
      final skeletonAt = tester.getTopLeft(find.byType(ArticleSkeleton));

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      final leaving = find.byKey(const ValueKey('article-skeleton-leaving'));
      // One summary, the header's own: not a second one going out over it.
      expect(find.text(summary), findsOneWidget);
      expect(find.descendant(of: leaving, matching: find.text(summary)),
          findsNothing);
      expect(tester.getRect(find.text(summary)), summaryAt);
      expect(tester.getTopLeft(find.byType(ArticleSkeleton)), skeletonAt);
      expect(tester.getTopLeft(find.text('Paragraph 0 of a long story.')),
          skeletonAt);
      await tester.pump(const Duration(milliseconds: 230));
      await tester.pump();
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(tester.getRect(find.text(summary)), summaryAt);
    });

    testWidgets('the skeleton fades out even with the header scrolled off '
        'the screen', (tester) async {
      // A short window (a phone on its side): the skeleton is taller than
      // it, so the header can be scrolled away while the body is out.
      tester.view.physicalSize = const Size(400, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _longPlain)};
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: NewsDetailView(controller: controllerFor(seed: _post(1))),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      final headerEnd = tester.getTopLeft(find.byType(ArticleSkeleton)).dy - 56;
      await _scrollTo(tester, headerEnd + 40);
      expect(_position(tester).pixels, headerEnd + 40);
      final skeletonAt = tester.getTopLeft(find.byType(ArticleSkeleton));
      expect(skeletonAt.dy, 56 - 40);

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      final leaving = find.byKey(const ValueKey('article-skeleton-leaving'));
      expect(leaving, findsOneWidget);
      expect(tester.getTopLeft(find.byType(ArticleSkeleton)), skeletonAt);
      // Nothing of the header is on screen, and the skeleton's bars are
      // painted all the same: it is the only thing here that draws any.
      final list = tester.renderObject(find.descendant(
          of: find.byKey(const ValueKey('article')),
          matching: find.byType(Viewport)));
      expect(tester.getBottomLeft(find.text('Post 1')).dy, lessThan(56));
      expect(list, paints..rrect(color: AppColors.surface));
      await tester.pump(const Duration(milliseconds: 110));
      expect(list, paints..rrect(color: AppColors.surface));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(leaving, findsNothing);
      expect(list, isNot(paints..rrect(color: AppColors.surface)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a load that fails fades its message in over the skeleton, '
        'with no bounce', (tester) async {
      fake.detailGate = Completer<void>();
      fake.detailFails = true;
      await pumpArticle(tester, seed: _post(1));
      await tester.pump();
      expect(find.byType(ArticleSkeleton), findsOneWidget);

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      final message = find.text('Couldn’t load this article');
      expect(message, findsOneWidget);
      final at = tester.getTopLeft(message);
      FadeTransition fade() => tester.widget<FadeTransition>(find
          .ancestor(of: message, matching: find.byType(FadeTransition))
          .first);
      expect(fade().opacity.value, lessThan(0.1));
      var last = fade().opacity.value;
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        // Up only, and in place: a fade, not a spring.
        expect(fade().opacity.value, greaterThanOrEqualTo(last));
        expect(fade().opacity.value, lessThanOrEqualTo(1));
        expect(tester.getTopLeft(message), at);
        last = fade().opacity.value;
      }
      expect(last, 1);
      expect(find.byType(ArticleSkeleton), findsNothing);
    });

    testWidgets('with no item it is the whole page, and the page fades in '
        'over it; a page that is gone fades in the same way', (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: '<p>B</p>')};
      await pumpArticle(tester);
      await tester.pump();
      expect(
          tester.widget<ArticleSkeleton>(find.byType(ArticleSkeleton)).header,
          isTrue);
      expect(
          find.descendant(
              of: find.byType(ArticleSkeleton),
              matching: find.byType(AspectRatio)),
          findsNWidgets(2));

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      // Both for 220 ms.
      expect(find.byType(ArticleSkeleton), findsOneWidget);
      expect(find.text('Post 1'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 230));
      await tester.pump();
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(find.text('B'), findsOneWidget);

      // Gone: the message over the skeleton, opacity only.
      await tester.pumpWidget(const SizedBox());
      fake = FakeContentApi()
        ..detailGate = Completer<void>()
        ..missing = {'post-1'};
      await pumpArticle(tester);
      await tester.pump();
      expect(find.byType(ArticleSkeleton), findsOneWidget);
      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      final gone = find.text('This article is gone');
      expect(gone, findsOneWidget);
      final at = tester.getTopLeft(gone);
      final fade = tester.widget<FadeTransition>(find
          .ancestor(of: gone, matching: find.byType(FadeTransition))
          .first);
      expect(fade.opacity.value, lessThan(0.1));
      await tester.pump(const Duration(milliseconds: 110));
      expect(fade.opacity.value, inExclusiveRange(0.3, 1));
      expect(tester.getTopLeft(gone), at);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(fade.opacity.value, 1);
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(tester.getTopLeft(gone), at);
    });
  });

  group('pictures and presses', () {
    testWidgets('a picture in the body fades in over 240 ms once decoded',
        (tester) async {
      useFakeImages();
      fake.details = {
        'post-1':
            _post(1, content: '<p>One.</p><img src="https://i.test/in.jpg">')
      };
      await pumpArticle(tester, seed: _post(1));
      await _settle(tester);
      final picture = tester.widget<ContentImage>(find.descendant(
          of: find.byType(ArticleBody), matching: find.byType(ContentImage)));
      expect(picture.fadeDuration, kArticlePictureFade);
      expect(kArticlePictureFade, const Duration(milliseconds: 240));
    });

    testWidgets('the source button and Share give a little under a press',
        (tester) async {
      fake.details = {'post-1': _post(1, content: _longBody)};
      await pumpArticle(tester, seed: _post(1));
      await _settle(tester);
      double scaleOf(Finder what) => tester
          .widget<AnimatedScale>(find
              .ancestor(of: what, matching: find.byType(AnimatedScale))
              .first)
          .scale;

      final share = find.byTooltip('Share');
      expect(scaleOf(share), 1);
      var gesture = await tester.startGesture(tester.getCenter(share));
      await tester.pump();
      expect(scaleOf(share), 0.97);
      await gesture.up();
      await tester.pump();
      expect(scaleOf(share), 1);
      await tester.pump(const Duration(milliseconds: 200));
      // The press was still a tap.
      expect(shared, hasLength(1));

      final position = _position(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final button = find.byType(SecondaryButton);
      expect(button, findsOneWidget);
      expect(scaleOf(button), 1);
      gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      expect(scaleOf(button), 0.97);
      await gesture.up();
      await tester.pump();
      expect(scaleOf(button), 1);
      await tester.pump(const Duration(milliseconds: 200));
      expect(launched, [_sourceUrl]);
    });

    testWidgets('a scroll that starts on the button lets it go',
        (tester) async {
      fake.details = {'post-1': _post(1, content: _longBody)};
      await pumpArticle(tester, seed: _post(1));
      await _settle(tester);
      final position = _position(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      final button = find.byType(SecondaryButton);
      double scale() => tester
          .widget<AnimatedScale>(find
              .ancestor(of: button, matching: find.byType(AnimatedScale))
              .first)
          .scale;
      final from = position.pixels;
      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      expect(scale(), 0.97);
      // A finger that only trembles is still pressing.
      await gesture.moveBy(const Offset(0, 5));
      await tester.pump();
      expect(scale(), 0.97);
      // It drags the page: no longer a press, with the finger still down.
      for (var i = 0; i < 4; i++) {
        await gesture.moveBy(const Offset(0, 20));
        await tester.pump();
      }
      expect(position.pixels, lessThan(from - 40));
      expect(scale(), 1);
      await gesture.moveBy(const Offset(0, -80));
      await tester.pump();
      expect(scale(), 1);
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(scale(), 1);
      expect(launched, isEmpty);
    });

    testWidgets('Share does not give while there is nothing to share',
        (tester) async {
      fake.detailGate = Completer<void>();
      await pumpArticle(tester);
      await tester.pump();
      final share = find.byTooltip('Share');
      final gesture = await tester.startGesture(tester.getCenter(share));
      await tester.pump();
      expect(
          tester
              .widget<AnimatedScale>(find
                  .ancestor(of: share, matching: find.byType(AnimatedScale))
                  .first)
              .scale,
          1);
      await gesture.up();
      fake.detailGate!.complete();
    });
  });

  group('with animations off', () {
    testWidgets('a loading page is still: no shimmer, nothing running',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _longBody)};
      await pumpArticle(tester, seed: _post(1, summary: 'S.'), still: true);
      // The first frame is the whole of it.
      expect(_rises(tester), everyElement(1));
      expect(tester.getTopLeft(find.text('Post 1')).dy, 56 + 8);
      expect(find.byType(ArticleSkeleton), findsOneWidget);
      expect(find.byType(Shimmer), findsNothing);
      // It settles with the request still out.
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      fake.detailGate!.complete();
    });

    testWidgets('the body is there at once, and the page works in full',
        (tester) async {
      useFakeImages();
      fake.detailGate = Completer<void>();
      fake.details = {
        'post-1': _post(1, image: _image, content: _longBody),
      };
      await pumpArticle(tester,
          seed: _post(1, image: _image, summary: 'S.'), still: true);
      await tester.pump();

      fake.detailGate!.complete();
      await tester.pump();
      await tester.pump();
      // No cross-fade: the skeleton is gone and the body is whole.
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(find.byKey(const ValueKey('article-skeleton-leaving')),
          findsNothing);
      expect(
          tester
              .widget<SliverFadeTransition>(find.byType(SliverFadeTransition))
              .opacity
              .value,
          1);
      expect(_rises(tester), everyElement(1));
      expect(find.text('Paragraph 0 of a long story.'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);

      // The picture does not fly, lag, fold or dim.
      final picture = find
          .descendant(
              of: find.byType(Hero), matching: find.byType(ContentImage))
          .first;
      expect(
          tester
              .widget<HeroMode>(find.ancestor(
                  of: find.byType(Hero), matching: find.byType(HeroMode)))
              .enabled,
          isFalse);
      expect(tester.widget<ContentImage>(picture).fadeDuration, Duration.zero);
      final atRest = tester.getRect(picture);
      await _scrollTo(tester, 100);
      expect(tester.getRect(picture).top, atRest.top - 100);
      final clip = tester.widget<ClipRRect>(
          find.ancestor(of: picture, matching: find.byType(ClipRRect)).first);
      expect(clip.clipper, isNull);
      expect(clip.borderRadius, BorderRadius.circular(12));

      // The reading line and the bar's title still follow, at once.
      expect(
          tester
              .widget<FractionallySizedBox>(
                  find.byKey(ReadingProgressLine.fillKey))
              .widthFactor,
          closeTo(100 / _position(tester).maxScrollExtent, 1e-6));
      await _scrollTo(tester, 400);
      expect(_inBar(find.text('Post 1')), findsOneWidget);
      expect(_inBar(find.text('News')), findsNothing);
      await _scrollTo(tester, 0);
      expect(_inBar(find.text('News')), findsOneWidget);
      expect(_inBar(find.text('Post 1')), findsNothing);

      // Share still works, with no press scale.
      final share = find.byTooltip('Share');
      final gesture = await tester.startGesture(tester.getCenter(share));
      await tester.pump();
      expect(
          tester
              .widget<AnimatedScale>(find
                  .ancestor(of: share, matching: find.byType(AnimatedScale))
                  .first)
              .scale,
          1);
      await gesture.up();
      await tester.pump();
      expect(shared, hasLength(1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed load and its retry change at once', (tester) async {
      fake.detailFails = true;
      fake.details = {'post-1': _post(1, content: '<p>B</p>')};
      await pumpArticle(tester, still: true);
      await tester.pump();
      await tester.pump();
      expect(find.text('Couldn’t load this article'), findsOneWidget);
      expect(find.byType(ArticleSkeleton), findsNothing);

      fake.detailFails = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.text('Couldn’t load this article'), findsNothing);
      expect(find.text('B'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the shared widgets are as they were for everyone else', () {
    testWidgets('PageAppBar draws its title unless it is given a widget',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(appBar: PageAppBar(title: 'Plain')),
      ));
      final plain = tester.widget<Text>(find.text('Plain'));
      expect(plain.maxLines, 1);
      expect(plain.overflow, TextOverflow.ellipsis);
      expect(plain.style, kPageTitleStyle.copyWith(color: AppColors.text));
      expect(tester.widget<PageAppBar>(find.byType(PageAppBar)).titleWidget,
          isNull);

      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          appBar: PageAppBar(title: 'Plain', titleWidget: Text('Its own')),
        ),
      ));
      expect(find.text('Its own'), findsOneWidget);
      expect(find.text('Plain'), findsNothing);
    });

    test('ContentImage fades in 90 ms unless told otherwise', () {
      const image =
          ContentImage(url: '', cache: ContentCache.news, cacheWidth: 100);
      expect(image.fadeDuration, const Duration(milliseconds: 90));
    });
  });
}
