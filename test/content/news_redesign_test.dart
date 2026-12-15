import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';
import 'package:suraj_anime/app/modules/news/news_format.dart';
import 'package:suraj_anime/app/modules/news/views/news_cards.dart';
import 'package:suraj_anime/app/modules/news/views/news_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

// The News page in the Kiro mock (docs/design/news-redesign.html): the lead
// card, the row cards, the chips and their filtering, the states, and the
// sizes it must fit. The list's behaviour (paging, refresh, Retry, turning a
// tablet) is news_view_test.dart's.

final _now = DateTime(2026, 12, 14, 18);

String _ago(Duration d) => _now.subtract(d).toUtc().toIso8601String();

Post _post(
  int n, {
  List<String> categories = const [],
  String image = '',
  String? title,
  Duration age = const Duration(hours: 2),
}) =>
    Post(
      id: 'p$n',
      title: title ?? 'Post $n',
      slug: 'post-$n',
      summary: 'Summary $n',
      imageUrl: image,
      createdAt: _ago(age),
      categories: categories,
    );

Finder _in(Type host, Finder what) =>
    find.descendant(of: find.byType(host), matching: what);

Future<void> _pumpCard(WidgetTester tester, Widget card,
    {double width = 360}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: darkTheme,
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: width, child: card),
      ),
    ),
  ));
}

void main() {
  group('the format', () {
    test('ages in the mock\'s short form, never a guess', () {
      expect(newsAgeLabel(null, _now), isNull);
      expect(newsAgeLabel(_now.add(const Duration(minutes: 3)), _now),
          'just now');
      expect(newsAgeLabel(_now.subtract(const Duration(seconds: 30)), _now),
          'just now');
      expect(newsAgeLabel(_now.subtract(const Duration(minutes: 5)), _now),
          '5m ago');
      expect(newsAgeLabel(_now.subtract(const Duration(hours: 2)), _now),
          '2h ago');
      expect(newsAgeLabel(_now.subtract(const Duration(hours: 25)), _now),
          '1d ago');
      expect(
          newsAgeLabel(_now.subtract(const Duration(days: 15)), _now), '2w ago');
      expect(newsAgeLabel(DateTime(2026, 10, 3, 12), _now), 'OCT 3');
      expect(newsAgeLabel(DateTime(2025, 10, 3, 12), _now), 'OCT 3, 2025');
    });

    test('new is under a day old', () {
      expect(newsIsFresh(null, _now), isFalse);
      expect(newsIsFresh(_now.subtract(const Duration(hours: 23)), _now),
          isTrue);
      expect(newsIsFresh(_now.subtract(const Duration(hours: 24)), _now),
          isFalse);
      // A server clock a little ahead is still new; a far-future date is
      // not.
      expect(newsIsFresh(_now.add(const Duration(minutes: 2)), _now), isTrue);
      expect(newsIsFresh(_now.add(const Duration(days: 2)), _now), isFalse);
    });

    test('the section date is the mock\'s "DEC 14"', () {
      expect(newsDateLabel(_now), 'DEC 14');
      expect(newsDateLabel(DateTime(2027, 1, 2)), 'JAN 2');
    });

    test('chips come from the categories there are: the three first', () {
      expect(newsFilters([_post(1), _post(2)]), isEmpty);
      final posts = [
        _post(1, categories: ['Industry']),
        _post(2, categories: ['manga', 'Industry']),
        _post(3, categories: ['Simulcast']),
        _post(4, categories: ['Anime', 'Music']),
        _post(5, categories: ['Manga']),
      ];
      // Anime, Manga, Simulcast first, then the most used.
      expect(newsFilters(posts), ['Anime', 'manga', 'Simulcast', 'Industry',
          'Music']);
      expect(newsFilters(posts, max: 2), ['Anime', 'manga']);
      expect(newsMatches(posts[1], 'Manga'), isTrue);
      expect(newsMatches(posts[0], 'Manga'), isFalse);
      expect(newsMatches(posts[0], null), isTrue);
      expect(newsCategoryLine(posts[3]), 'ANIME · MUSIC');
      expect(newsCategoryLine(posts[0]), 'INDUSTRY');
      expect(newsCategoryLine(_post(9)), '');
      expect(newsTagIsAccent('anime'), isTrue);
      expect(newsTagIsAccent('MANGA'), isTrue);
      expect(newsTagIsAccent('Simulcast'), isFalse);
    });

    test('a post reads its categories and tags, and today has none', () {
      // GET /api/posts as it is on 2026-12-15.
      final today = Post.fromJson({
        'id': 'a',
        'title': 'T',
        'slug': 's',
        'summary': 'x',
        'featuredImage': 'https://img.test/a.png',
        'createdAt': '2026-12-15T06:52:20.291Z',
      });
      expect(today.categories, isEmpty);
      expect(today.createdTime,
          DateTime.utc(2026, 12, 15, 6, 52, 20, 291).toLocal());

      final tagged = Post.fromJson({
        'id': 'b',
        'title': 'T',
        'slug': 's',
        'category': 'Anime',
        'categories': [
          {'name': 'Premiere'},
          {'slug': 'anime'},
          ' ',
        ],
        'tags': ['Hindi', 'premiere', 7],
      });
      // Tags are left out: they would make the chips a tag cloud.
      expect(tagged.categories, ['Anime', 'Premiere']);
      // The cache keeps them.
      expect(Post.fromJson(tagged.toJson()).categories, ['Anime', 'Premiere']);
      expect(today.toJson().containsKey('categories'), isFalse);
      expect(Post.fromJson({'createdAt': 'garbage'}).createdTime, isNull);
    });
  });

  group('the lead card', () {
    testWidgets(
        'surface-container, hairline, radius md; 16:9 picture with the '
        'gradient, NEW and the age; category, headline, two lines of excerpt',
        (tester) async {
      useFakeImages();
      final post = _post(1,
          image: 'https://img.test/hero.jpg',
          categories: ['Anime', 'Premiere'],
          title: 'Solo Leveling Season 2 Sets January Premiere');
      await _pumpCard(
          tester, NewsHeroCard(post: post, now: _now, onTap: () {}));
      expect(tester.takeException(), isNull);

      final card = tester.getRect(find.byType(NewsHeroCard));
      final material =
          tester.widget<Material>(_in(NewsHeroCard, find.byType(Material)));
      expect(material.color, KiroTokens.surfaceContainer);
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, KiroTokens.borderMd);
      expect(shape.side.color, KiroTokens.outlineVariant);
      expect(material.clipBehavior, Clip.antiAlias);

      final picture = tester.getRect(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(picture.topLeft, card.topLeft);
      expect(picture.width, 360);
      expect(picture.height, closeTo(360 * 9 / 16, 0.01));
      final image =
          tester.widget<ContentImage>(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(image.cacheWidth, 360);
      expect(image.background, KiroTokens.surfaceContainerHigh);

      // The gradient from surface-container-lowest at the foot.
      final gradient = tester
          .widgetList<DecoratedBox>(_in(NewsHeroCard, find.byType(DecoratedBox)))
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .singleWhere((d) => d.gradient != null)
          .gradient! as LinearGradient;
      expect(gradient.begin, Alignment.bottomCenter);
      expect(gradient.colors.first, KiroTokens.surfaceContainerLowest);
      expect(gradient.colors.last.a, 0);

      // NEW, top-left at 8, primary-container, label-sm.
      final badge = tester.getRect(find.text('NEW'));
      expect(badge.left, card.left + 8 + 8);
      expect(badge.top, card.top + 8 + 2);
      final badgeText = tester.widget<Text>(find.text('NEW'));
      expect(badgeText.style!.fontSize, 11);
      expect(badgeText.style!.color, KiroTokens.onPrimaryContainer);
      final badgeBox = tester.widget<DecoratedBox>(find
          .ancestor(of: find.text('NEW'), matching: find.byType(DecoratedBox))
          .first);
      expect((badgeBox.decoration as BoxDecoration).color,
          KiroTokens.primaryContainer);

      // The age, bottom-right at 8, on-surface-variant.
      final age = tester.getRect(find.text('2h ago'));
      expect(age.right, picture.right - 8);
      expect(age.bottom, picture.bottom - 8);
      expect(tester.widget<Text>(find.text('2h ago')).style!.color,
          KiroTokens.onSurfaceVariant);

      // Under the picture, 12 in: the category line, the headline, the
      // excerpt.
      final category = tester.getRect(find.text('ANIME · PREMIERE'));
      expect(category.left, card.left + 12);
      expect(category.top, picture.bottom + 12);
      final categoryText = tester.widget<Text>(find.text('ANIME · PREMIERE'));
      expect(categoryText.style!.color, KiroTokens.tertiary);
      expect(categoryText.style!.fontSize, 11);
      final title = tester.getRect(
          find.text('Solo Leveling Season 2 Sets January Premiere'));
      expect(title.top, category.bottom + 4);
      expect(
          tester
              .widget<Text>(
                  find.text('Solo Leveling Season 2 Sets January Premiere'))
              .style,
          KiroText.headlineMd);
      final excerpt = tester.widget<Text>(find.text('Summary 1'));
      expect(excerpt.maxLines, 2);
      expect(excerpt.style!.fontSize, 12);
      expect(excerpt.style!.color, KiroTokens.onSurfaceVariant);
      expect(tester.getRect(find.text('Summary 1')).bottom, card.bottom - 12);
    });

    testWidgets('a day old or more: no badge; no categories: no line',
        (tester) async {
      await _pumpCard(
          tester,
          NewsHeroCard(
              post: _post(1, age: const Duration(hours: 30)),
              now: _now,
              onTap: () {}));
      expect(find.text('NEW'), findsNothing);
      expect(find.byKey(const ValueKey('news-badge')), findsNothing);
      expect(find.text('1d ago'), findsOneWidget);
      // The headline comes straight under the picture's 12.
      final picture =
          tester.getRect(_in(NewsHeroCard, find.byType(ContentImage)));
      expect(tester.getRect(find.text('Post 1')).top, picture.bottom + 12);
    });

    testWidgets('one tap target, read out as one button', (tester) async {
      var taps = 0;
      final handle = tester.ensureSemantics();
      await _pumpCard(
          tester,
          NewsHeroCard(
              post: _post(1, categories: ['Anime']),
              now: _now,
              onTap: () => taps++));
      await tester.tap(find.text('Summary 1'));
      await tester.tap(find.text('NEW'));
      expect(taps, 2);
      expect(
          tester.getSemantics(find.byType(NewsHeroCard)),
          matchesSemantics(
            label: 'NEW, ANIME, Post 1, 2h ago',
            isButton: true,
            hasTapAction: true,
          ));
      handle.dispose();
    });
  });

  group('a row card', () {
    testWidgets(
        'surface-container, hairline, radius md, padding 8; the 80×80 thumb '
        'with a hairline; tag and age; the title in two lines', (tester) async {
      useFakeImages();
      final post = _post(2,
          image: 'https://img.test/a.jpg',
          categories: ['Anime'],
          age: const Duration(hours: 4),
          title: 'Frieren Season 2 Confirmed With Returning Madhouse Staff '
              'And A Very Long Title That Will Not Fit');
      await _pumpCard(tester, NewsRow(post: post, now: _now, onTap: () {}));
      expect(tester.takeException(), isNull);

      final card = tester.getRect(find.byType(NewsRow));
      expect(card.height, 96);
      final material =
          tester.widget<Material>(_in(NewsRow, find.byType(Material)));
      expect(material.color, KiroTokens.surfaceContainer);
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, KiroTokens.borderMd);
      expect(shape.side.color, KiroTokens.outlineVariant);

      final thumb = tester.getRect(_in(NewsRow, find.byType(ContentImage)));
      expect(thumb, Rect.fromLTWH(8, 8, 80, 80));
      final hairline = tester.widget<DecoratedBox>(find
          .ancestor(
              of: _in(NewsRow, find.byType(ContentImage)),
              matching: find.byType(DecoratedBox))
          .first);
      expect(hairline.position, DecorationPosition.foreground);
      final border = (hairline.decoration as BoxDecoration).border! as Border;
      expect(border.top.color, KiroTokens.outlineVariant);

      // The tag: surface-container-high, hairline, label-sm in tertiary.
      final tag = tester.widget<KiroTag>(find.byType(KiroTag));
      expect(tag.label, 'ANIME');
      expect(tag.accent, isTrue);
      expect(tag.fill, KiroTokens.surfaceContainerHigh);
      final tagText = tester.widget<Text>(find.text('ANIME'));
      expect(tagText.style!.color, KiroTokens.tertiary);
      expect(tagText.style!.fontSize, 11);
      final tagRect = tester.getRect(find.byType(KiroTag));
      expect(tagRect.left, thumb.right + 12);
      // The age beside it, 4 on.
      expect(tester.getRect(find.text('4h ago')).left, tagRect.right + 4);

      // The title under them, title-md, cut at two lines.
      final title = find.textContaining('Frieren');
      expect(tester.widget<Text>(title).style, KiroText.titleMd);
      expect(tester.widget<Text>(title).maxLines, 2);
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isTrue);
      expect(tester.getRect(title).top, tagRect.bottom + 4);
      expect(tester.getRect(title).right, lessThanOrEqualTo(card.right - 8));
    });

    testWidgets('SIMULCAST is on-surface; no category and no date: the title',
        (tester) async {
      await _pumpCard(
          tester,
          Column(children: [
            NewsRow(
                post: _post(3, categories: ['Simulcast']),
                now: _now,
                onTap: () {}),
            NewsRow(
                post: const Post(id: 'x', title: 'Bare', slug: 'bare'),
                now: _now,
                onTap: () {}),
          ]));
      expect(tester.widget<Text>(find.text('SIMULCAST')).style!.color,
          KiroTokens.onSurface);
      expect(find.byType(KiroTag), findsOneWidget);
      // The bare row: its title centred beside the thumb, nothing above.
      final bare = tester.getRect(find.text('Bare'));
      final row = tester.getRect(find.widgetWithText(NewsRow, 'Bare'));
      expect(bare.center.dy, closeTo(row.center.dy, 0.5));
    });

    testWidgets('one tap target of 96, read out as one button',
        (tester) async {
      var taps = 0;
      final handle = tester.ensureSemantics();
      await _pumpCard(
          tester,
          NewsRow(
              post: _post(2, categories: ['Manga']),
              now: _now,
              onTap: () => taps++));
      await tester.tapAt(const Offset(350, 90));
      await tester.tapAt(const Offset(10, 10));
      expect(taps, 2);
      expect(tester.getSize(find.byType(NewsRow)).height,
          greaterThanOrEqualTo(44));
      expect(
          tester.getSemantics(find.byType(NewsRow)),
          matchesSemantics(
            label: 'Manga, Post 2, 2h ago',
            isButton: true,
            hasTapAction: true,
          ));
      handle.dispose();
    });
  });

  group('on the page', () {
    var n = 0;
    late GetStorage box;
    late FakeContentApi fake;

    setUp(Get.reset);
    setUp(() async {
      box = await tempBox('news_redesign_${n++}');
      fake = FakeContentApi();
    });
    tearDown(Get.reset);

    Future<NewsController> pump(
      WidgetTester tester, {
      Size size = const Size(360, 800),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = Get.put(NewsController(api: fake, box: box));
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: NewsView(onOpen: (_) {}),
      ));
      await tester.pump();
      await tester.pump();
      return controller;
    }

    List<Post> categorised() => [
          _post(1, categories: ['Anime', 'Premiere']),
          _post(2, categories: ['Anime']),
          _post(3, categories: ['Simulcast']),
          _post(4, categories: ['Manga']),
          _post(5, categories: ['Anime']),
          _post(6, categories: ['Manga']),
        ];

    Finder chip(String name) => find.byKey(ValueKey('news-chip:$name'));

    testWidgets(
        'chips: All, then the categories the posts carry; All is selected',
        (tester) async {
      fake.postPages = {1: categorised()};
      await pump(tester);
      expect(tester.takeException(), isNull);

      final controller = Get.find<NewsController>();
      expect(controller.filters, ['Anime', 'Manga', 'Simulcast', 'Premiere']);
      // The row is lazy: what fits 360 is built, the rest as it scrolls.
      final chips = tester.widgetList<KiroChip>(find.byType(KiroChip)).toList();
      expect([for (final c in chips) c.label].take(4),
          ['All', 'Anime', 'Manga', 'Simulcast']);
      expect(chips.first.selected, isTrue);
      expect(chips.skip(1).every((c) => !c.selected), isTrue);
      await tester.drag(find.byKey(const ValueKey('news-chips')),
          const Offset(-400, 0));
      await tester.pump();
      expect(chip('Premiere'), findsOneWidget);
      await tester.drag(find.byKey(const ValueKey('news-chips')),
          const Offset(400, 0));
      await tester.pump();
      // The anime home's chip: inverse-surface when selected.
      final all = tester.widget<AnimatedContainer>(
          find.descendant(of: chip('All'), matching: find.byType(AnimatedContainer)));
      expect((all.decoration! as BoxDecoration).color, KiroTokens.inverseSurface);
      // The row is the 44 dp touch height, 12 over the chips' face, and the
      // lead card 24 under it.
      final row = tester.getRect(find.byKey(const ValueKey('news-chips')));
      expect(row.height, 44);
      final list = tester.getRect(find.byKey(const ValueKey('news-list')));
      expect(row.top, list.top + 12 - kKiroChipSlack);
      expect(tester.getRect(find.byType(NewsHeroCard)).top,
          row.bottom - kKiroChipSlack + 24);
      // It scrolls sideways.
      expect(
          tester
              .widget<ListView>(find.descendant(
                  of: find.byKey(const ValueKey('news-chips')),
                  matching: find.byType(ListView)))
              .scrollDirection,
          Axis.horizontal);
    });

    testWidgets('a chip filters the lead card and the list; All brings all back',
        (tester) async {
      fake.postPages = {1: categorised()};
      final controller = await pump(tester);

      await tester.tap(chip('Manga'));
      await tester.pump();
      expect(controller.activeFilter, 'Manga');
      expect(tester.widget<KiroChip>(chip('Manga')).selected, isTrue);
      expect(tester.widget<KiroChip>(chip('All')).selected, isFalse);
      // The newest manga story leads, the other is the one row.
      expect(_in(NewsHeroCard, find.text('Post 4')), findsOneWidget);
      expect(find.byType(NewsRow), findsOneWidget);
      expect(find.widgetWithText(NewsRow, 'Post 6'), findsOneWidget);
      expect(find.text('Post 1'), findsNothing);

      await tester.tap(chip('Anime'));
      await tester.pump();
      expect(_in(NewsHeroCard, find.text('Post 1')), findsOneWidget);
      expect(find.byType(NewsRow), findsNWidgets(2));

      await tester.tap(chip('All'));
      await tester.pump();
      expect(controller.activeFilter, isNull);
      expect(find.byType(NewsHeroCard), findsOneWidget);
      // Rows are built lazily; the first are there.
      expect(find.widgetWithText(NewsRow, 'Post 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'a rare category asks for the next page by itself, and the chip '
        'falls back to All when a refresh drops it', (tester) async {
      fake
        ..postPagesTotal = 2
        ..postPages = {
          1: [for (var i = 1; i <= 20; i++) _post(i, categories: ['Anime'])]
            ..[5] = _post(6, categories: ['Simulcast']),
          2: [
            for (var i = 21; i <= 25; i++) _post(i, categories: ['Simulcast'])
          ],
        };
      final controller = await pump(tester);
      expect(fake.postCalls, [1]);

      await tester.tap(chip('Simulcast'));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(fake.postCalls, [1, 2]);
      expect(controller.visible.length, 6);
      expect(tester.takeException(), isNull);

      // A refresh whose posts carry no Simulcast any more.
      fake
        ..postPagesTotal = 1
        ..postPages = {
          1: [_post(1, categories: ['Anime']), _post(2, categories: ['Anime'])]
        };
      await controller.reload();
      await tester.pump();
      expect(controller.activeFilter, isNull);
      expect(tester.widget<KiroChip>(chip('All')).selected, isTrue);
      expect(find.byType(NewsHeroCard), findsOneWidget);
    });

    testWidgets('the heading: Latest updates in title-lg, the date at right',
        (tester) async {
      fake.postPages = {1: categorised()};
      await pump(tester);
      final heading = tester.widget<KiroSectionHeading>(
          find.byKey(const ValueKey('news-latest')));
      expect(heading.title, 'Latest updates');
      expect(heading.label, newsDateLabel(DateTime.now()));
      expect(heading.labelColor, KiroTokens.onSurfaceVariant);
      expect(tester.widget<Text>(find.text('Latest updates')).style,
          KiroText.sectionTitle);
      // A single story has no section under it.
      fake.postPages = {1: [_post(1)]};
      await Get.find<NewsController>().reload();
      await tester.pump();
      expect(find.text('Latest updates'), findsNothing);
    });

    testWidgets('the states: the Mugen Pro skeleton, then the error card',
        (tester) async {
      fake.postsFail = true;
      await pump(tester);
      final error = tester.widget<KiroHomeError>(find.byType(KiroHomeError));
      expect(error.title, 'Couldn’t load news');
      expect(error.icon, Icons.wifi_off_rounded);
      final face = tester.widget<DecoratedBox>(find
          .descendant(
              of: find.byType(KiroHomeError),
              matching: find.byType(DecoratedBox))
          .first);
      expect((face.decoration as BoxDecoration).color,
          KiroTokens.surfaceContainer);
      final card = tester.getRect(find.byType(KiroHomeError));
      expect(card.left, 16);
      expect(card.right, 360 - 16);
      // Retry is a full tap target.
      expect(
          tester
              .getSize(find.ancestor(
                  of: find.text('Retry'), matching: find.byType(KiroButton)))
              .height,
          greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });

    const sizes = <String, Size>{
      'a 360×800 phone': Size(360, 800),
      'a phone on its side': Size(800, 360),
      'an upright tablet': Size(800, 1280),
      'a tablet on its side': Size(1280, 800),
    };
    const long = 'Daoko Releases New Album With Many Guests On Every Track In '
        'Red Or Tan Editions Today And Tomorrow As Well';

    for (final entry in sizes.entries) {
      for (final scale in const [1.0, 1.3]) {
        testWidgets('${entry.key} at ${scale}x text: no overflow',
            (tester) async {
          useFakeImages();
          fake.postPages = {
            1: [
              _post(1,
                  title: long,
                  image: 'https://img.test/hero.jpg',
                  categories: ['Anime', 'Premiere', 'A Very Long Category']),
              for (var i = 2; i <= 12; i++)
                _post(i,
                    title: i.isEven ? long : 'Short $i',
                    image: i % 3 == 0 ? '' : 'https://img.test/$i.jpg',
                    categories: i % 4 == 0
                        ? const []
                        : ['A Very Long Category Name That Goes On']),
            ]
          };
          await pump(tester, size: entry.value, textScale: scale);
          expect(tester.takeException(), isNull);
          // Every card is at least a 44 dp target.
          for (final e in find.byType(NewsRow).evaluate()) {
            expect((e.renderObject! as RenderBox).size.height,
                greaterThanOrEqualTo(44));
          }
          expect(tester.getSize(find.byKey(const ValueKey('news-chips'))).height,
              44);
          // Scroll the whole list and back.
          final list = find.byKey(const ValueKey('news-list'));
          for (var i = 0; i < 6; i++) {
            await tester.drag(list, const Offset(0, -600));
            await tester.pump();
          }
          expect(tester.takeException(), isNull);
          // And the skeleton at the same size.
          await tester.pumpWidget(const SizedBox());
          Get.reset();
          await tester.runAsync(box.erase);
          fake = FakeContentApi()..postsGate = Completer<void>();
          await pump(tester, size: entry.value, textScale: scale);
          expect(find.byType(NewsSkeleton), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
