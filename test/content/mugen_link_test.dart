import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/mugen_message_center.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';

typedef _Want = ({MugenLinkKind kind, String? slug, String? url});

void _expectLink(
  String raw,
  _Want want, {
  bool news = true,
  bool wallpapers = true,
}) {
  final got = resolveMugenLink(raw, news: news, wallpapers: wallpapers);
  expect(got.kind, want.kind, reason: '$raw: kind');
  expect(got.slug, want.slug, reason: '$raw: slug');
  expect(got.url, want.url, reason: '$raw: url');
}

void main() {
  group('resolveMugenLink with both tabs on', () {
    test('a news link with a slug opens that article', () {
      _expectLink(
        'mugenanime://news/hell-mode-season-2-light-novel-lore',
        (
          kind: MugenLinkKind.article,
          slug: 'hell-mode-season-2-light-novel-lore',
          url: null,
        ),
      );
    });

    test('a bare news link opens the News tab', () {
      _expectLink(
        'mugenanime://news',
        (kind: MugenLinkKind.newsTab, slug: null, url: null),
      );
    });

    test('a news link with an empty slug opens the News tab', () {
      _expectLink(
        'mugenanime://news/',
        (kind: MugenLinkKind.newsTab, slug: null, url: null),
      );
    });

    test('every wallpaper link opens the Wallpapers tab, never one by id', () {
      for (final raw in const [
        'mugenanime://wallpapers',
        'mugenanime://wallpaper',
        'mugenanime://wallpaper/a7758a1b',
      ]) {
        _expectLink(
          raw,
          (kind: MugenLinkKind.wallpapersTab, slug: null, url: null),
        );
      }
    });

    test('any other mugenanime link opens its page on the website', () {
      _expectLink(
        'mugenanime://apps/suraj-anime',
        (
          kind: MugenLinkKind.web,
          slug: null,
          url: 'https://mugenstream.fun/apps/suraj-anime',
        ),
      );
    });

    test('a web link is passed through unchanged', () {
      _expectLink(
        'https://example.test/x',
        (kind: MugenLinkKind.web, slug: null, url: 'https://example.test/x'),
      );
    });

    test('an empty link is a web link to nothing', () {
      _expectLink('', (kind: MugenLinkKind.web, slug: null, url: ''));
    });

    test('a link that is not a URI is passed through, not thrown on', () {
      _expectLink(
        'mugenanime://[news',
        (kind: MugenLinkKind.web, slug: null, url: 'mugenanime://[news'),
      );
    });
  });

  group('resolveMugenLink with News off', () {
    test('a bare news link opens the website', () {
      _expectLink(
        'mugenanime://news',
        (
          kind: MugenLinkKind.web,
          slug: null,
          url: 'https://mugenstream.fun/news',
        ),
        news: false,
      );
    });

    test('a news article link opens the website', () {
      _expectLink(
        'mugenanime://news/abc',
        (
          kind: MugenLinkKind.web,
          slug: null,
          url: 'https://mugenstream.fun/news/abc',
        ),
        news: false,
      );
    });

    test('wallpaper links still open the Wallpapers tab', () {
      _expectLink(
        'mugenanime://wallpapers',
        (kind: MugenLinkKind.wallpapersTab, slug: null, url: null),
        news: false,
      );
    });
  });

  group('resolveMugenLink with Wallpapers off', () {
    test('a wallpapers link opens the website', () {
      _expectLink(
        'mugenanime://wallpapers',
        (
          kind: MugenLinkKind.web,
          slug: null,
          url: 'https://mugenstream.fun/wallpapers',
        ),
        wallpapers: false,
      );
    });

    test('a wallpaper-by-id link opens the website', () {
      _expectLink(
        'mugenanime://wallpaper/a7758a1b',
        (
          kind: MugenLinkKind.web,
          slug: null,
          url: 'https://mugenstream.fun/wallpaper/a7758a1b',
        ),
        wallpapers: false,
      );
    });

    test('news links still open in the app', () {
      _expectLink(
        'mugenanime://news/abc',
        (kind: MugenLinkKind.article, slug: 'abc', url: null),
        wallpapers: false,
      );
    });
  });

  group('openMugenLink', () {
    late List<String> articles;
    late List<HomeTab> shown;
    late List<String> web;

    setUp(() {
      articles = [];
      shown = [];
      web = [];
    });

    Future<void> open(
      String raw, {
      bool news = true,
      bool wallpapers = true,
      bool shellAnswers = true,
    }) =>
        openMugenLink(
          raw,
          news: news,
          wallpapers: wallpapers,
          openArticle: articles.add,
          showTab: (tab) {
            shown.add(tab);
            return shellAnswers;
          },
          openWeb: (url) async => web.add(url),
        );

    test('an article link opens the article page and nothing else', () async {
      await open('mugenanime://news/abc');
      expect(articles, ['abc']);
      expect(shown, isEmpty);
      expect(web, isEmpty);
    });

    test('a news link switches to the News tab', () async {
      await open('mugenanime://news');
      expect(shown, [HomeTab.news]);
      expect(articles, isEmpty);
      expect(web, isEmpty);
    });

    test('a wallpapers link switches to the Wallpapers tab', () async {
      await open('mugenanime://wallpaper/a7758a1b');
      expect(shown, [HomeTab.wallpapers]);
      expect(web, isEmpty);
    });

    test('a tab the shell cannot show opens its page on the website', () async {
      await open('mugenanime://news', shellAnswers: false);
      await open('mugenanime://wallpaper/a7758a1b', shellAnswers: false);
      expect(shown, [HomeTab.news, HomeTab.wallpapers]);
      expect(web, [
        'https://mugenstream.fun/news',
        'https://mugenstream.fun/wallpaper/a7758a1b',
      ]);
    });

    test('a link to a tab that is off never asks the shell', () async {
      await open('mugenanime://news/abc', news: false);
      await open('mugenanime://wallpapers', wallpapers: false);
      expect(shown, isEmpty);
      expect(articles, isEmpty);
      expect(web, [
        'https://mugenstream.fun/news/abc',
        'https://mugenstream.fun/wallpapers',
      ]);
    });

    test('a web link goes to the browser unchanged', () async {
      await open('https://example.test/x');
      expect(web, ['https://example.test/x']);
      expect(shown, isEmpty);
      expect(articles, isEmpty);
    });
  });
}
