import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/content_share.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_detail_controller.dart';
import 'package:suraj_anime/app/modules/news/views/article_body.dart';
import 'package:suraj_anime/app/modules/news/views/article_motion.dart';
import 'package:suraj_anime/app/modules/news/views/news_detail_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/empty_state.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

const _sourceUrl = 'https://animecorner.me/x/';

/// Body (a): two paragraphs and the source link.
const _bodyA = '<p>One.</p><p>Two <strong>bold</strong> and <em>it</em>.</p>'
    '<p><a href="$_sourceUrl">Read the full story</a></p>';

/// An in-house body: no source link, links of every kind.
const _bodyHouse = '<h2>Lore</h2>'
    '<p>Intro with <a href="/news/other-slug">our story</a>, '
    '<a href="https://a.test/out">an outside page</a> and '
    '<a href="javascript:alert(1)">a trap</a>.</p>'
    '<ul><li>First point</li></ul>'
    '<ol><li>Step one</li><li>Step two</li></ol>'
    '<hr><blockquote>Quoted</blockquote>'
    '<h3>More</h3>'
    '<img src="https://i.test/in-body.jpg">'
    '<iframe src="https://www.youtube-nocookie.com/embed/abc"></iframe>'
    '<script>alert(1)</script>';

// 85 characters.
const _long85 =
    'Daoko Releases New Album With Many Guests On Every Track In Red Or Tan '
    'Editions Today';

String _hoursAgo(int hours) => DateTime.now()
    .toUtc()
    .subtract(Duration(hours: hours, minutes: 4))
    .toIso8601String();

Post _post(
  int n, {
  String? title,
  String summary = 'One.',
  String image = '',
  String? content,
  String? createdAt,
}) =>
    Post(
      id: 'p$n',
      title: title ?? 'Post $n',
      slug: 'post-$n',
      summary: summary,
      imageUrl: image,
      createdAt: createdAt ?? _hoursAgo(3),
      content: content,
    );

Finder _in(Type host, Finder what) =>
    find.descendant(of: find.byType(host), matching: what);

IconButton _shareButton(WidgetTester tester) => tester.widget<IconButton>(
    find.ancestor(
        of: find.byIcon(Icons.share_rounded),
        matching: find.byType(IconButton)));

/// The spans of the paragraph that reads [text], flattened.
List<TextSpan> _spansOf(WidgetTester tester, String text) {
  final widget = tester.widget<Text>(_in(ArticleBody, find.text(text)));
  final out = <TextSpan>[];
  widget.textSpan!.visitChildren((span) {
    if (span is TextSpan && span.text != null) out.add(span);
    return true;
  });
  return out;
}

/// Lets an answer land and the page's motion finish: the opening (540 ms)
/// and a cross-fade (220 ms). Not `pumpAndSettle`: while a load is out the
/// skeleton's shimmer never settles.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump();
}

void main() {
  late FakeContentApi fake;
  late List<String> launched;
  late List<(String, String)> shared;
  late List<String> opened;

  setUp(Get.reset);
  setUp(() {
    fake = FakeContentApi();
    launched = [];
    shared = [];
    opened = [];
  });
  tearDown(Get.reset);

  NewsDetailController controllerFor({String? slug, Post? seed}) =>
      NewsDetailController(
        api: fake,
        slug: slug,
        seed: seed,
        launch: (url) async {
          launched.add(url);
          return true;
        },
        shareText: (text, subject) async => shared.add((text, subject)),
        openArticle: opened.add,
      );

  Future<NewsDetailController> pumpArticle(
    WidgetTester tester, {
    String? slug = 'post-1',
    Post? seed,
    Size size = const Size(400, 800),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = controllerFor(slug: slug, seed: seed);
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: NewsDetailView(controller: controller),
    ));
    await _settle(tester);
    return controller;
  }

  test('the route is registered with no binding', () {
    final pages =
        AppPages.routes.where((p) => p.name == Routes.NEWS_DETAIL).toList();
    expect(pages, hasLength(1));
    expect(pages.single.binding, isNull);
    expect(pages.single.bindings, isEmpty);
    expect(pages.single.page(), isA<NewsDetailView>());
  });

  test('kArticleBodyStyle is Mulish 16/500 at 1.6', () {
    expect(kArticleBodyStyle.fontFamily, 'Mulish');
    expect(kArticleBodyStyle.color, AppColors.text);
    expect(kArticleBodyStyle.fontSize, 16);
    expect(kArticleBodyStyle.fontWeight, FontWeight.w500);
    expect(kArticleBodyStyle.height, 1.6);
  });

  group('opened from the list', () {
    testWidgets('while the request is out: the headline and the summary',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1, summary: 'The seed summary.'));

      final scaffold = tester
          .widget<Scaffold>(_in(NewsDetailView, find.byType(Scaffold)).first);
      expect(scaffold.backgroundColor, AppColors.background);
      expect(tester.widget<PageAppBar>(find.byType(PageAppBar)).title, 'News');
      expect(find.byTooltip('Share'), findsOneWidget);
      expect(_shareButton(tester).onPressed, isNotNull);

      final headline = tester.widget<Text>(find.text('Post 1'));
      expect(headline.style!.fontFamily, kDisplayFont);
      expect(headline.style!.fontFamily, 'Poppins');
      // The export's headline-lg: Poppins SemiBold 24 on a 32 px line.
      expect(headline.style, kPageTitleStyle);
      expect(headline.style!.fontSize, 24);
      expect(headline.style!.fontWeight, FontWeight.w600);
      expect(headline.style!.color, AppColors.text);
      expect(headline.maxLines, isNull);

      final summary = tester.widget<Text>(find.text('The seed summary.'));
      expect(summary.style!.color, AppColors.textMuted);
      expect(summary.style!.fontSize, 14);
      expect(summary.maxLines, isNull);

      expect(find.text('3 hours ago'), findsOneWidget);
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(ArticleBody), findsNothing);
      expect(find.byType(SecondaryButton), findsNothing);
      expect(fake.detailCalls, ['post-1']);
      // The body is on its way: its skeleton under the summary, not a
      // spinner.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final skeleton = tester.widget<ArticleSkeleton>(
          find.byType(ArticleSkeleton));
      expect(skeleton.header, isFalse);
      expect(
          tester.getTopLeft(find.byType(ArticleSkeleton)).dy,
          greaterThanOrEqualTo(
              tester.getBottomLeft(find.text('The seed summary.')).dy));
      // Inside the 16 gutter, like the body it stands for.
      expect(tester.getRect(find.byType(ArticleSkeleton)).left, 16);
      expect(tester.getRect(find.byType(ArticleSkeleton)).width, 400 - 32);

      fake.detailGate!.complete();
      await _settle(tester);
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(find.byType(ArticleBody), findsOneWidget);
    });

    testWidgets('loaded, with a summary that opens the body: the body '
        'takes its place', (tester) async {
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1));

      // Both paragraphs, drawn by the body; the summary is gone.
      expect(find.text('One.'), findsOneWidget);
      expect(_in(ArticleBody, find.text('One.')), findsOneWidget);
      expect(_in(ArticleBody, find.text('Two bold and it.')), findsOneWidget);
      final spans = _spansOf(tester, 'Two bold and it.');
      expect(spans.map((s) => s.text), ['Two ', 'bold', ' and ', 'it', '.']);
      expect(spans[1].style!.fontWeight, FontWeight.w700);
      expect(spans[3].style!.fontStyle, FontStyle.italic);

      // The source host joins the age.
      final meta = tester.widget<MetaLine>(find.byType(MetaLine));
      expect(meta.parts, ['3 hours ago', 'animecorner.me']);
      expect(find.text('3 hours ago${kMetaSeparator}animecorner.me'),
          findsOneWidget);

      // The link left the body and became the button and the caption.
      expect(find.text('Read the full story'), findsOneWidget);
      expect(find.byType(SecondaryButton), findsOneWidget);
      final button = tester.widget<SecondaryButton>(find.byType(SecondaryButton));
      expect(button.label, 'Read the full story');
      expect(button.icon, Icons.open_in_new_rounded);
      final caption = tester.widget<Text>(find.text('Source: animecorner.me'));
      expect(caption.style, kCaptionStyle);
      // Full width inside the 16 gutter.
      expect(tester.getSize(find.byType(SecondaryButton)).width, 400 - 32);
      expect(find.byType(EmptyState), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loaded, with a lede that is only in the summary: it stays '
        'above the body', (tester) async {
      const lede = 'Singer Daoko released her ninth album…';
      fake.details = {
        'post-1': _post(1,
            summary: lede,
            content: '<p>The compilation also includes three new songs.</p>'
                '<p><a href="$_sourceUrl">Read the full story</a></p>')
      };
      await pumpArticle(tester, seed: _post(1, summary: lede));

      final summary = tester.widget<Text>(find.text(lede));
      expect(summary.style!.color, AppColors.textMuted);
      expect(_in(ArticleBody, find.text(lede)), findsNothing);
      final first = _in(ArticleBody,
          find.text('The compilation also includes three new songs.'));
      expect(first, findsOneWidget);
      expect(tester.getBottomLeft(find.text(lede)).dy,
          lessThan(tester.getTopLeft(first).dy));
      expect(tester.getTopLeft(find.text(lede)).dy,
          greaterThan(tester.getBottomLeft(find.byType(MetaLine)).dy));
    });

    testWidgets('the summary of the answer is the one that is judged',
        (tester) async {
      // The list item had no summary; the full post has one the body lacks.
      fake.details = {
        'post-1': _post(1, summary: 'Only in the answer.', content: '<p>Body.</p>')
      };
      await pumpArticle(tester, seed: _post(1, summary: '  '));
      expect(find.text('Only in the answer.'), findsOneWidget);
      expect(_in(ArticleBody, find.text('Body.')), findsOneWidget);
    });

    testWidgets('an in-house body has no source: no button, no caption',
        (tester) async {
      useFakeImages();
      fake.details = {'post-1': _post(1, summary: '', content: _bodyHouse)};
      await pumpArticle(tester, seed: _post(1, summary: ''));

      expect(find.byType(ArticleBody), findsOneWidget);
      // The only SecondaryButton would be the source button.
      expect(find.byType(SecondaryButton), findsNothing);
      expect(find.text('Read the full story'), findsNothing);
      expect(find.textContaining('Source:'), findsNothing);
      expect(tester.widget<MetaLine>(find.byType(MetaLine)).parts,
          ['3 hours ago', null]);
      expect(find.text('3 hours ago'), findsOneWidget);
      // Nothing dropped by the parser is drawn.
      expect(find.textContaining('alert'), findsNothing);
      expect(find.textContaining('youtube'), findsNothing);
    });

    testWidgets('the button opens the source in the browser', (tester) async {
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1));
      await tester.tap(find.byType(SecondaryButton));
      await tester.pump();
      expect(launched, [_sourceUrl]);
      expect(opened, isEmpty);
    });

    testWidgets('Share sends the title, the source and the store link',
        (tester) async {
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1));
      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(shared, [
        (newsShareText(title: 'Post 1', sourceUrl: _sourceUrl), 'Post 1'),
      ]);
      expect(shared.single.$1,
          'Post 1\n$_sourceUrl\n\nShared from Mugen Pro\n$kPlayStoreUrl');
    });

    testWidgets('Share with no source says where to read it', (tester) async {
      fake.details = {'post-1': _post(1, content: '<p>Body.</p>')};
      await pumpArticle(tester, seed: _post(1));
      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(shared.single,
          ('Post 1\n\nRead it on Mugen Pro\n$kPlayStoreUrl', 'Post 1'));
    });

    testWidgets('Share before the body is in shares the title alone',
        (tester) async {
      fake.detailGate = Completer<void>();
      await pumpArticle(tester, seed: _post(1));
      await tester.tap(find.byTooltip('Share'));
      await tester.pump();
      expect(shared.single, (newsShareText(title: 'Post 1'), 'Post 1'));
      fake.detailGate!.complete();
    });

    testWidgets('a share sheet that fails does not throw', (tester) async {
      fake.details = {'post-1': _post(1, content: _bodyA)};
      final controller = NewsDetailController(
        api: fake,
        slug: 'post-1',
        launch: (_) async => throw StateError('no browser'),
        shareText: (_, __) async => throw StateError('no share sheet'),
        openArticle: opened.add,
      );
      await tester.pumpWidget(GetMaterialApp(
          theme: darkTheme, home: NewsDetailView(controller: controller)));
      await _settle(tester);
      await tester.tap(find.byTooltip('Share'));
      await tester.tap(find.byType(SecondaryButton));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('links in the body', () {
    testWidgets('/news/<slug> opens in the app, https in the browser, '
        'javascript: is plain text', (tester) async {
      useFakeImages();
      fake.details = {'post-1': _post(1, summary: '', content: _bodyHouse)};
      await pumpArticle(tester, seed: _post(1, summary: ''));

      final spans = _spansOf(tester,
          'Intro with our story, an outside page and a trap.');
      TextSpan span(String text) => spans.singleWhere((s) => s.text == text);

      final ours = span('our story');
      expect(ours.recognizer, isA<TapGestureRecognizer>());
      expect(ours.style!.decoration, TextDecoration.underline);
      expect(ours.style!.decorationColor, AppColors.textMuted);
      expect(ours.style!.color, AppColors.text);
      (ours.recognizer! as TapGestureRecognizer).onTap!();
      expect(opened, ['other-slug']);
      expect(launched, isEmpty);

      final outside = span('an outside page');
      (outside.recognizer! as TapGestureRecognizer).onTap!();
      expect(launched, ['https://a.test/out']);
      expect(opened, ['other-slug']);

      // The trap is not a link at all: it is part of the plain text around
      // it, with no recognizer and no underline.
      expect(spans.where((s) => s.text == 'a trap'), isEmpty);
      final trap = span(' and a trap.');
      expect(trap.recognizer, isNull);
      expect(trap.style?.decoration, isNot(TextDecoration.underline));
      expect(span('Intro with ').recognizer, isNull);
      expect(spans.where((s) => s.recognizer != null), hasLength(2));
    });

    testWidgets('a real tap on a link reaches the controller',
        (tester) async {
      fake.details = {
        'post-1': _post(1,
            summary: '', content: '<p><a href="/news/tapped-1">Tap me</a></p>')
      };
      await pumpArticle(tester, seed: _post(1, summary: ''));
      await tester.tapOnText(find.textRange.ofSubstring('Tap me'));
      await tester.pump();
      expect(opened, ['tapped-1']);
    });

    test('openLink ignores what does not resolve', () {
      final c = controllerFor(slug: 'post-1');
      for (final href in const [
        'javascript:alert(1)',
        'data:text/html,x',
        'intent://x',
        'mailto:a@b.c',
        '/other/page',
        '',
      ]) {
        c.openLink(href);
      }
      expect(launched, isEmpty);
      expect(opened, isEmpty);
      c.openLink('https://mugenstream.fun/news/abc-1');
      expect(opened, ['abc-1']);
      c.openLink(' https://a.test/x ');
      expect(launched, ['https://a.test/x']);
    });
  });

  group('the body', () {
    testWidgets('is a SliverList of blocks in the kit styles', (tester) async {
      useFakeImages();
      fake.details = {'post-1': _post(1, summary: '', content: _bodyHouse)};
      await pumpArticle(tester,
          seed: _post(1, summary: ''), size: const Size(400, 2400));

      expect(_in(CustomScrollView, find.byType(ArticleBody)), findsOneWidget);
      expect(_in(ArticleBody, find.byType(SliverList)), findsOneWidget);

      final paragraph = tester.widget<Text>(_in(ArticleBody,
          find.text('Intro with our story, an outside page and a trap.')));
      expect(paragraph.style, kArticleBodyStyle);
      expect(paragraph.maxLines, isNull);

      expect(tester.widget<Text>(_in(ArticleBody, find.text('Lore'))).style,
          kHeadlineStyle);
      expect(tester.widget<Text>(_in(ArticleBody, find.text('More'))).style,
          kSectionTitleStyle);

      // A bullet: a 20-wide dot in the muted colour, then the text.
      final dot = _in(ArticleBody, find.text('•'));
      expect(dot, findsOneWidget);
      expect(tester.widget<Text>(dot).style!.color, AppColors.textMuted);
      final point = _in(ArticleBody, find.text('First point'));
      expect(tester.getTopLeft(point).dx - tester.getTopLeft(dot).dx, 20);
      expect(tester.widget<Text>(point).style, kArticleBodyStyle);

      // Numbered items carry their number.
      expect(_in(ArticleBody, find.text('1.')), findsOneWidget);
      expect(_in(ArticleBody, find.text('2.')), findsOneWidget);
      expect(
          tester.getTopLeft(_in(ArticleBody, find.text('2.'))).dy,
          closeTo(
              tester.getTopLeft(_in(ArticleBody, find.text('Step two'))).dy,
              0.5));

      // A quote: italic, muted, behind a 3 px bar in the border colour.
      final quote = tester.widget<Text>(_in(ArticleBody, find.text('Quoted')));
      expect(quote.style!.fontStyle, FontStyle.italic);
      expect(quote.style!.color, AppColors.textMuted);
      final bar = tester
          .widgetList<DecoratedBox>(find.ancestor(
              of: find.text('Quoted'), matching: find.byType(DecoratedBox)))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.border)
          .whereType<Border>()
          .single;
      expect(bar.left.width, 3);
      expect(bar.left.color, AppColors.border);

      // A rule in the border colour.
      expect(
          tester.widget<Divider>(_in(ArticleBody, find.byType(Divider))).color,
          AppColors.border);

      // A picture in the body: 16:9, radius 12, the news cache, a bound.
      final image = _in(ArticleBody, find.byType(ContentImage));
      final picture = tester.widget<ContentImage>(image);
      expect(picture.url, 'https://i.test/in-body.jpg');
      expect(picture.cache, ContentCache.news);
      expect(picture.cacheWidth, 400 - 32);
      final box = tester.getSize(image);
      expect(box.width, 400 - 32);
      expect(box.width / box.height, closeTo(16 / 9, 0.01));
      final clip = tester.widget<ClipRRect>(
          find.ancestor(of: image, matching: find.byType(ClipRRect)).first);
      expect(clip.borderRadius, BorderRadius.circular(12));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a paragraph is followed by 16, blocks keep the gutter',
        (tester) async {
      fake.details = {
        'post-1': _post(1, summary: '', content: '<p>First</p><p>Second</p>')
      };
      await pumpArticle(tester, seed: _post(1, summary: ''));
      final first = tester.getRect(_in(ArticleBody, find.text('First')));
      final second = tester.getRect(_in(ArticleBody, find.text('Second')));
      expect(second.top - first.bottom, 16);
      expect(first.left, 16);
    });

    testWidgets('a new article under the same page swaps the blocks, and '
        'each link recognizer is disposed with its article', (tester) async {
      // A TextSpan does not own its recognizer: one that is not disposed
      // by the body stays alive after it.
      final disposed = <Object>[];
      void note(ObjectEvent event) {
        if (event is ObjectDisposed && event.object is GestureRecognizer) {
          disposed.add(event.object);
        }
      }

      FlutterMemoryAllocations.instance.addListener(note);
      addTearDown(() => FlutterMemoryAllocations.instance.removeListener(note));
      GestureRecognizer tapOf(String text) =>
          _spansOf(tester, text).single.recognizer!;

      Widget host(Article article) => MaterialApp(
            home: Scaffold(
              body: CustomScrollView(slivers: [
                ArticleBody(article: article, onLink: opened.add),
              ]),
            ),
          );
      await tester.pumpWidget(
          host(parseArticle('<p><a href="/news/one">First link</a></p>')));
      await tester.tapOnText(find.textRange.ofSubstring('First link'));
      expect(opened, ['/news/one']);
      final first = tapOf('First link');
      expect(first, isA<TapGestureRecognizer>());
      expect(disposed, isNot(contains(first)));

      await tester.pumpWidget(
          host(parseArticle('<p><a href="/news/two">Second link</a></p>')));
      expect(find.text('First link'), findsNothing);
      await tester.tapOnText(find.textRange.ofSubstring('Second link'));
      expect(opened, ['/news/one', '/news/two']);
      // The first article's recognizer went with it.
      expect(disposed, contains(first));
      final second = tapOf('Second link');
      expect(second, isNot(same(first)));
      expect(disposed, isNot(contains(second)));

      // Taken down: its recognizers go with it, nothing throws.
      await tester.pumpWidget(const SizedBox());
      expect(disposed, contains(second));
      expect(tester.takeException(), isNull);
    });

    // A long article must not build every block, nor make a recognizer for
    // every link in it, before the first frame.
    testWidgets('only the blocks near the screen are built', (tester) async {
      var recognizers = 0;
      void note(ObjectEvent event) {
        if (event is ObjectCreated && event.object is TapGestureRecognizer) {
          recognizers++;
        }
      }

      FlutterMemoryAllocations.instance.addListener(note);
      addTearDown(() => FlutterMemoryAllocations.instance.removeListener(note));
      final html = [
        for (var i = 0; i < 300; i++)
          '<p>Paragraph $i <a href="https://a.test/$i">link $i</a></p>',
      ].join();
      fake.details = {'post-1': _post(1, summary: '', content: html)};
      await pumpArticle(tester, seed: _post(1, summary: ''));

      final list =
          tester.widget<SliverList>(_in(ArticleBody, find.byType(SliverList)));
      expect(list.delegate, isA<SliverChildBuilderDelegate>());
      expect(list.delegate.estimatedChildCount, 300);
      expect(_in(ArticleBody, find.text('Paragraph 0 link 0')), findsOneWidget);
      expect(_in(ArticleBody, find.text('Paragraph 299 link 299')), findsNothing);
      // 800 dp of 16 px text is a few dozen paragraphs, not three hundred.
      expect(recognizers, inInclusiveRange(1, 80));
    });

    testWidgets('an item of several blocks shows its mark once, and the rest '
        'line up under its text', (tester) async {
      final semantics = tester.ensureSemantics();
      final items = [
        '<li><p>First</p><p>Second</p></li>',
        for (var i = 2; i <= 9; i++) '<li>Item $i</li>',
        '<li><p>Tenth</p><p>Eleventh</p></li>',
      ].join();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: CustomScrollView(slivers: [
            ArticleBody(
                article: parseArticle('<ol>$items</ol>'
                    '<ul><li><p>Dot</p><p>Under</p></li><li>Next</li></ul>'),
                onLink: opened.add),
          ]),
        ),
      ));
      double left(String text) => tester.getTopLeft(find.text(text)).dx;

      // One mark an item, on screen: the later blocks have none.
      for (final mark in ['1.', '2.', '10.']) {
        expect(find.text(mark).hitTestable(), findsOneWidget, reason: mark);
      }
      expect(find.text('•').hitTestable(), findsNWidgets(2));
      expect(tester.getTopLeft(find.text('1.').hitTestable()).dy,
          closeTo(tester.getTopLeft(find.text('First')).dy, 0.5));
      expect(tester.getTopLeft(find.text('10.').hitTestable()).dy,
          closeTo(tester.getTopLeft(find.text('Tenth')).dy, 0.5));

      // The item's other blocks start where its first one does, also under
      // a number that is wider than a bullet.
      expect(left('Second'), left('First'));
      expect(left('Eleventh'), left('Tenth'));
      expect(left('Tenth'), greaterThan(left('First')));
      expect(left('Under'), left('Dot'));
      expect(left('Dot') - tester.getTopLeft(find.text('•').hitTestable().first).dx,
          20);
      expect(tester.getTopLeft(find.text('Second')).dy,
          greaterThan(tester.getBottomLeft(find.text('First')).dy));
      // A mark that is not shown is not read out either.
      String read(String text) => tester.getSemantics(find.text(text)).label;
      expect(read('First'), '1.\nFirst');
      expect(read('Second'), 'Second');
      expect(read('Tenth'), '10.\nTenth');
      expect(read('Eleventh'), 'Eleventh');
      expect(read('Dot'), '•\nDot');
      expect(read('Under'), 'Under');
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('an empty body keeps the headline and the summary',
        (tester) async {
      fake.details = {'post-1': _post(1, summary: 'All there is.')};
      await pumpArticle(tester, seed: _post(1, summary: 'All there is.'));
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('All there is.'), findsOneWidget);
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(SecondaryButton), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('failures', () {
    testWidgets('a slug that is gone: the message, and Go back pops',
        (tester) async {
      fake.missing = {'gone-1'};
      final controller = controllerFor(slug: 'gone-1');
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: const Scaffold(body: Text('the list')),
      ));
      unawaited(Get.to<void>(() => NewsDetailView(controller: controller)));
      await tester.pumpAndSettle();

      expect(controller.error.value, NewsDetailError.gone);
      final empty = tester.widget<EmptyState>(find.byType(EmptyState));
      expect(empty.icon, Icons.article_outlined);
      expect(empty.title, 'This article is gone');
      expect(empty.body, 'It may have been removed. There is more in News.');
      expect(empty.actionLabel, 'Go back');
      expect(find.text('This article is gone'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(_shareButton(tester).onPressed, isNull);

      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(find.byType(NewsDetailView), findsNothing);
      expect(find.text('the list'), findsOneWidget);
      expect(fake.detailCalls, ['gone-1']);
    });

    testWidgets('a seeded article that is gone keeps its headline',
        (tester) async {
      fake.missing = {'post-1'};
      await pumpArticle(tester, seed: _post(1, summary: 'The seed summary.'));
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('This article is gone'), findsOneWidget);
      expect(find.text('Go back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed load over a seed: the message under the summary, '
        'and Retry shows the body', (tester) async {
      fake.detailFails = true;
      fake.details = {'post-1': _post(1, content: _bodyA)};
      final controller = await pumpArticle(tester,
          seed: _post(1, summary: 'The seed summary.'));

      expect(controller.error.value, NewsDetailError.offline);
      final empty = tester.widget<EmptyState>(find.byType(EmptyState));
      expect(empty.icon, Icons.wifi_off_rounded);
      expect(empty.title, 'Couldn’t load this article');
      expect(empty.body, 'Check your connection and try again.');
      expect(empty.actionLabel, 'Retry');
      // What the list handed over is still there, above the message.
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('The seed summary.'), findsOneWidget);
      expect(tester.getBottomLeft(find.text('The seed summary.')).dy,
          lessThan(tester.getTopLeft(find.byType(EmptyState)).dy));
      expect(find.byType(ArticleBody), findsNothing);
      expect(_shareButton(tester).onPressed, isNotNull);

      fake.detailFails = false;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(fake.detailCalls, ['post-1', 'post-1']);
      expect(fake.detailCalls.length, 2);
      expect(find.byType(EmptyState), findsNothing);
      expect(_in(ArticleBody, find.text('Two bold and it.')), findsOneWidget);
      expect(controller.error.value, isNull);
    });

    testWidgets('Retry while a load is out asks once', (tester) async {
      fake.detailFails = true;
      final controller = await pumpArticle(tester, seed: _post(1));
      fake.detailFails = false;
      fake.details = {'post-1': _post(1, content: _bodyA)};
      fake.detailGate = Completer<void>();
      unawaited(controller.load());
      unawaited(controller.load());
      await tester.pump();
      expect(fake.detailCalls.length, 2);
      // The message gives way to the skeleton while it asks.
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(ArticleSkeleton), findsOneWidget);
      fake.detailGate!.complete();
      await _settle(tester);
      expect(find.byType(ArticleBody), findsOneWidget);
    });
  });

  group('opened without an item', () {
    testWidgets('a skeleton, no headline and no Share until the post is in',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _bodyA)};
      final controller = await pumpArticle(tester);

      expect(controller.post.value, isNull);
      expect(controller.loading.value, isTrue);
      // The whole page's skeleton, where the page will be: under the bar,
      // inside the gutter. No spinner.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final skeleton = find.byType(ArticleSkeleton);
      expect(skeleton, findsOneWidget);
      expect(tester.widget<ArticleSkeleton>(skeleton).header, isTrue);
      expect(tester.getTopLeft(skeleton), const Offset(16, 56 + 8));
      expect(tester.getSize(skeleton).width, 400 - 32);
      expect(find.text('Post 1'), findsNothing);
      expect(find.byType(EmptyState), findsNothing);
      expect(find.byType(MetaLine), findsNothing);
      expect(_shareButton(tester).onPressed, isNull);
      // The title is the app bar's only text.
      expect(find.text('News'), findsOneWidget);

      fake.detailGate!.complete();
      await _settle(tester);
      expect(find.byType(ArticleSkeleton), findsNothing);
      expect(find.text('Post 1'), findsOneWidget);
      expect(_in(ArticleBody, find.text('Two bold and it.')), findsOneWidget);
      expect(_shareButton(tester).onPressed, isNotNull);
      await tester.tap(find.byTooltip('Share'));
      expect(shared, hasLength(1));
    });

    testWidgets('a failure: the message is the only content, Share stays off',
        (tester) async {
      fake.detailFails = true;
      fake.details = {'post-1': _post(1, content: _bodyA)};
      final controller = await pumpArticle(tester);

      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.text('Couldn’t load this article'), findsOneWidget);
      expect(_in(CustomScrollView, find.byType(SliverFillRemaining)),
          findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(MetaLine), findsNothing);
      expect(find.byType(ArticleBody), findsNothing);
      expect(find.byType(SecondaryButton), findsOneWidget); // Retry
      expect(_shareButton(tester).onPressed, isNull);
      // Centred in what the app bar leaves.
      expect(tester.getCenter(find.byType(EmptyState)).dy,
          closeTo(56 + (800 - 56) / 2, 1));

      controller.share();
      await tester.pump();
      expect(shared, isEmpty);

      fake.detailFails = false;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.byType(EmptyState), findsNothing);
      expect(fake.detailCalls.length, 2);
    });

    testWidgets('no slug at all: gone, and the API is not asked',
        (tester) async {
      final controller = await pumpArticle(tester, slug: null);
      expect(controller.error.value, NewsDetailError.gone);
      expect(find.text('This article is gone'), findsOneWidget);
      expect(fake.detailCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('the picture', () {
    testWidgets('a post with no image has no picture', (tester) async {
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1));
      expect(find.byType(ContentImage), findsNothing);
      expect(find.byType(AspectRatio), findsNothing);
      // The headline starts under the app bar.
      expect(tester.getTopLeft(find.text('Post 1')).dy, lessThan(56 + 24));
    });

    testWidgets('a post with one: 16:9, radius 12, a bound from 300 to 1080',
        (tester) async {
      useFakeImages();
      const url = 'https://img.test/hero.jpg';
      fake.details = {'post-1': _post(1, image: url, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1, image: url));

      final image = tester.widget<ContentImage>(find.byType(ContentImage));
      expect(image.url, url);
      expect(image.cache, ContentCache.news);
      expect(image.cacheWidth, inInclusiveRange(300, 1080));
      expect(image.cacheWidth, 400 - 32);
      final box = tester.getRect(find.byType(ContentImage));
      expect(box.left, 16);
      expect(box.width, 400 - 32);
      expect(box.width / box.height, closeTo(16 / 9, 0.01));
      expect(
          tester
              .widget<AspectRatio>(find
                  .ancestor(
                      of: find.byType(ContentImage),
                      matching: find.byType(AspectRatio))
                  .first)
              .aspectRatio,
          16 / 9);
      expect(
          tester
              .widget<ClipRRect>(find
                  .ancestor(
                      of: find.byType(ContentImage),
                      matching: find.byType(ClipRRect))
                  .first)
              .borderRadius,
          BorderRadius.circular(12));
      expect(tester.getTopLeft(find.text('Post 1')).dy,
          greaterThan(box.bottom));
    });

    testWidgets('the bound follows the pixel ratio and stops at 1080',
        (tester) async {
      useFakeImages();
      const url = 'https://img.test/hero.jpg';
      fake.details = {'post-1': _post(1, image: url, content: _bodyA)};
      tester.view.physicalSize = const Size(1600, 3200);
      tester.view.devicePixelRatio = 4;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: NewsDetailView(
            controller: controllerFor(slug: 'post-1', seed: _post(1, image: url))),
      ));
      await _settle(tester);
      // (400 - 32) × 4 = 1472, held at 1080.
      expect(
          tester.widget<ContentImage>(find.byType(ContentImage)).cacheWidth,
          1080);
    });

    // Off line, the post and its picture both fail. Retry is for both: the
    // picture has the same url after it, so nothing else would ask again.
    testWidgets('Retry also loads the picture that failed with the post',
        (tester) async {
      useBrokenImages();
      const url = 'https://img.test/hero.jpg';
      fake
        ..detailFails = true
        ..details = {'post-1': _post(1, image: url, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1, image: url));
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Back on line.
      useFakeImages();
      fake.detailFails = false;
      await tester.tap(find.text('Retry'));
      await _settle(tester);
      expect(fake.detailCalls, hasLength(2));
      expect(_in(ArticleBody, find.text('One.')), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a picture in the body is asked again with the post too',
        (tester) async {
      useBrokenImages();
      const url = 'https://img.test/hero.jpg';
      fake.details = {
        'post-1': _post(1,
            image: url,
            content: '<p>One.</p><img src="https://i.test/in-body.jpg">')
      };
      final controller = await pumpArticle(tester, seed: _post(1, image: url));
      Set<Object?> tokens() => tester
          .widgetList<ContentImage>(find.byType(ContentImage))
          .map((image) => image.retryToken)
          .toSet();
      expect(find.byType(ContentImage), findsNWidgets(2));
      expect(_in(ArticleBody, find.byType(ContentImage)), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsNWidgets(2));
      // One token for the page, and no change of it while nothing is asked.
      final before = tokens();
      expect(before, hasLength(1));
      expect(before.single, isNotNull);

      useFakeImages();
      unawaited(controller.load());
      await _settle(tester);
      expect(fake.detailCalls, hasLength(2));
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(tokens(), hasLength(1));
      expect(tokens().single, isNot(before.single));
    });

    testWidgets('a picture that fails leaves the article readable',
        (tester) async {
      useBrokenImages();
      const url = 'https://img.test/hero.jpg';
      fake.details = {'post-1': _post(1, image: url, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1, image: url));
      expect(find.text('Post 1'), findsOneWidget);
      expect(_in(ArticleBody, find.text('One.')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('what the route hands over', () {
    Future<void> pumpRoutes(WidgetTester tester) async {
      Get.put<MugenContentApi>(fake);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/', page: () => const Scaffold(body: Text('the list'))),
          GetPage(
              name: Routes.NEWS_DETAIL, page: () => const NewsDetailView()),
        ],
      ));
      await tester.pump();
    }

    // The skeleton's shimmer never settles, so the push is pumped by hand.
    Future<void> pumpPush(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets("the list's item is on screen before the answer",
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpRoutes(tester);
      unawaited(Get.toNamed<void>(Routes.NEWS_DETAIL, arguments: {
        'slug': 'post-1',
        'post': _post(1, summary: 'From the list.'),
      }));
      await pumpPush(tester);
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('From the list.'), findsOneWidget);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(find.byTooltip('Back'), findsOneWidget);
      expect(fake.detailCalls, ['post-1']);

      fake.detailGate!.complete();
      await _settle(tester);
      expect(_in(ArticleBody, find.text('Two bold and it.')), findsOneWidget);
    });

    testWidgets('a slug alone: the skeleton, then the article', (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpRoutes(tester);
      unawaited(Get.toNamed<void>(Routes.NEWS_DETAIL,
          arguments: {'slug': 'post-1'}));
      await pumpPush(tester);
      expect(find.byType(ArticleSkeleton), findsOneWidget);
      expect(find.text('Post 1'), findsNothing);
      expect(_shareButton(tester).onPressed, isNull);

      fake.detailGate!.complete();
      await _settle(tester);
      expect(find.text('Post 1'), findsOneWidget);
    });

    testWidgets("a slug in the route's parameters is read too",
        (tester) async {
      fake.details = {'post-7': _post(7, content: _bodyA)};
      await pumpRoutes(tester);
      unawaited(Get.toNamed<void>('${Routes.NEWS_DETAIL}?slug=post-7'));
      await tester.pumpAndSettle();
      expect(fake.detailCalls, ['post-7']);
      expect(find.text('Post 7'), findsOneWidget);
    });

    testWidgets('arguments that are not a map: gone, nothing thrown',
        (tester) async {
      await pumpRoutes(tester);
      unawaited(Get.toNamed<void>(Routes.NEWS_DETAIL, arguments: 'post-1'));
      await tester.pumpAndSettle();
      expect(find.text('This article is gone'), findsOneWidget);
      expect(fake.detailCalls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    test('a seed alone gives the slug', () {
      final c = controllerFor(seed: _post(4));
      expect(c.slug, 'post-4');
      expect(c.post.value!.id, 'p4');
      expect(c.article.value, isNull);
      expect(c.loading.value, isFalse);
      expect(c.error.value, isNull);
    });

    test('a seed for another article is not used', () {
      final c = controllerFor(slug: 'post-2', seed: _post(1));
      expect(c.slug, 'post-2');
      expect(c.post.value, isNull);
    });
  });

  group('pages do not share a controller', () {
    testWidgets('an article opened from a link in another shows its own '
        'headline, and the first is unchanged on the way back',
        (tester) async {
      Get.put<MugenContentApi>(fake);
      fake.details = {
        'post-1': _post(1,
            summary: '',
            content: '<p>See <a href="/news/post-2">the other one</a>.</p>'),
        'post-2':
            _post(2, title: 'The second story', summary: '', content: '<p>B</p>'),
      };
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        initialRoute: '/',
        getPages: [
          GetPage(
              name: '/', page: () => const Scaffold(body: Text('the list'))),
          GetPage(
              name: Routes.NEWS_DETAIL, page: () => const NewsDetailView()),
        ],
      ));
      await tester.pump();

      // From the list: the slug and the item.
      unawaited(Get.toNamed<void>(Routes.NEWS_DETAIL,
          arguments: {'slug': 'post-1', 'post': _post(1, summary: '')}));
      await tester.pumpAndSettle();
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('See the other one.'), findsOneWidget);
      // The page did not put its controller in Get.
      expect(Get.isRegistered<NewsDetailController>(), isFalse);

      // From a link inside it: the slug alone.
      await tester.tapOnText(find.textRange.ofSubstring('the other one'));
      await tester.pumpAndSettle();
      expect(find.byType(NewsDetailView, skipOffstage: false), findsNWidgets(2));
      expect(find.text('The second story'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('Post 1'), findsNothing);
      expect(find.text('Post 1', skipOffstage: false), findsOneWidget);
      expect(fake.detailCalls, ['post-1', 'post-2']);

      Get.back<void>();
      await tester.pumpAndSettle();
      expect(find.byType(NewsDetailView), findsOneWidget);
      expect(find.text('Post 1'), findsOneWidget);
      expect(find.text('See the other one.'), findsOneWidget);
      expect(find.text('The second story'), findsNothing);
      expect(fake.detailCalls, ['post-1', 'post-2']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('two pages with injected controllers keep their own',
        (tester) async {
      fake.details = {
        'post-1': _post(1, summary: '', content: '<p>A</p>'),
        'post-2': _post(2, summary: '', content: '<p>B</p>'),
      };
      final first = controllerFor(slug: 'post-1');
      final second = controllerFor(slug: 'post-2');
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: NewsDetailView(controller: first),
      ));
      await _settle(tester);
      unawaited(Get.to<void>(() => NewsDetailView(controller: second),
          preventDuplicates: false));
      await tester.pumpAndSettle();
      expect(find.text('Post 2'), findsOneWidget);
      expect(find.text('Post 1', skipOffstage: false), findsOneWidget);
      expect(first.post.value!.slug, 'post-1');
      expect(second.post.value!.slug, 'post-2');
    });

    testWidgets('the page starts its controller and closes it when it goes',
        (tester) async {
      fake.detailGate = Completer<void>();
      fake.details = {'post-1': _post(1, content: _bodyA)};
      final controller = await pumpArticle(tester, seed: _post(1));
      expect(controller.initialized, isTrue);
      expect(controller.isClosed, isFalse);

      await tester.pumpWidget(const SizedBox());
      expect(controller.isClosed, isTrue);
      // The answer lands on a closed page: dropped, nothing throws.
      fake.detailGate!.complete();
      await _settle(tester);
      expect(controller.article.value, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('layout', () {
    testWidgets('360×800 at 1.3× text with a 170-character headline: no '
        'overflow, and the headline is whole', (tester) async {
      useFakeImages();
      final long = '$_long85 $_long85'.substring(0, 170);
      expect(long.length, 170);
      const url = 'https://img.test/hero.jpg';
      fake.details = {
        'post-1': _post(1,
            title: long,
            image: url,
            summary: 'A summary that the body does not start with.',
            content: '$_bodyHouse$_bodyA')
      };
      await pumpArticle(tester,
          seed: _post(1, title: long, image: url),
          size: const Size(360, 800),
          textScale: 1.3);
      expect(tester.takeException(), isNull);

      final headline = tester.renderObject<RenderParagraph>(find.text(long));
      expect(headline.didExceedMaxLines, isFalse);
      expect(headline.size.width, lessThanOrEqualTo(360 - 32));

      // To the end of the article and back: nothing overflows on the way.
      for (var i = 0; i < 6; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(SecondaryButton), findsOneWidget);
      expect(find.text('Source: animecorner.me'), findsOneWidget);
    });

    testWidgets('on a tablet a headline with no picture starts at the gutter',
        (tester) async {
      fake.detailGate = Completer<void>();
      await pumpArticle(tester,
          seed: _post(1, summary: 'Short.'), size: const Size(1000, 800));
      // The 720 column's edge, then the tablet gutter of 24.
      expect(tester.getRect(find.text('Post 1')).left, 500 - 336);
      expect(tester.getRect(find.text('Short.')).left, 500 - 336);
      // The skeleton keeps the column: its edge, then the tablet gutter.
      expect(tester.getCenter(find.byType(ArticleSkeleton)).dx, 500);
      expect(tester.getRect(find.byType(ArticleSkeleton)).left, 500 - 336);
      fake.detailGate!.complete();
    });

    testWidgets('the page ends 24 above the system inset', (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 30);
      tester.view.viewPadding = const FakeViewPadding(bottom: 30);
      fake.details = {'post-1': _post(1, content: _bodyA)};
      await pumpArticle(tester, seed: _post(1));
      expect(
          tester
              .getSize(find.byKey(const ValueKey('article-bottom-spacer')))
              .height,
          24 + 30);
    });

    testWidgets('on a tablet the column is centred and no wider than 720',
        (tester) async {
      useFakeImages();
      const url = 'https://img.test/hero.jpg';
      fake.details = {'post-1': _post(1, image: url, content: _bodyA)};
      await pumpArticle(tester,
          seed: _post(1, image: url), size: const Size(1000, 800));

      // 720 less the tablet gutter of 24 on each side.
      final hero = tester.getRect(find.byType(ContentImage));
      expect(hero.width, 672);
      expect(hero.center.dx, 500);
      expect(tester.widget<ContentImage>(find.byType(ContentImage)).cacheWidth,
          672);
      final button = tester.getRect(find.byType(SecondaryButton));
      expect(button.width, 672);
      expect(button.center.dx, 500);
      // Short blocks start at the column's gutter, they are not centred.
      final paragraph = tester.getRect(_in(ArticleBody, find.text('One.')));
      expect(paragraph.left, 500 - 336);
      expect(tester.getRect(find.text('Post 1')).left, 500 - 336);
      expect(tester.getRect(find.text('Source: animecorner.me')).left,
          500 - 336);
      // The scroll view still spans the window.
      expect(tester.getSize(find.byType(CustomScrollView)).width, 1000);
    });
  });
}
