import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/article_parser.dart';
import 'package:suraj_anime/app/data/content/content_share.dart';

const _source =
    '<p><a href="https://animecorner.me/x/">Read the full story</a></p>';

List<String> _texts(Article a) => [
      for (final b in a.blocks) b.spans.map((s) => s.text).join(),
    ];

String _text(ArticleBlock b) => b.spans.map((s) => s.text).join();

void main() {
  group('parseArticle', () {
    test('(a) paragraphs, bold and italic spans, and the source link',
        () {
      final a = parseArticle(
          '<p>One.</p><p>Two <strong>bold</strong> and <em>it</em>.</p>$_source');
      expect(a.blocks.map((b) => b.type),
          [ArticleBlockType.paragraph, ArticleBlockType.paragraph]);
      expect(_texts(a), ['One.', 'Two bold and it.']);

      final spans = a.blocks[1].spans;
      expect(spans.map((s) => s.text), ['Two ', 'bold', ' and ', 'it', '.']);
      expect(spans.map((s) => s.bold), [false, true, false, false, false]);
      expect(spans.map((s) => s.italic), [false, false, false, true, false]);
      expect(spans.every((s) => !s.underline && s.href == null), isTrue);
      expect(a.blocks.every((b) => b.level == 0 && b.src == null), isTrue);

      expect(a.sourceUrl, 'https://animecorner.me/x/');
      expect(a.sourceHost, 'animecorner.me');
      expect(a.plainText, 'One.\nTwo bold and it.');
    });

    test('(a) the source host loses a leading www.', () {
      final a = parseArticle('<p>One.</p><p><a href="https://www.'
          'animenewsnetwork.com/news/2026-12-03/x">Read the full story</a></p>');
      expect(a.sourceUrl, 'https://www.animenewsnetwork.com/news/2026-12-03/x');
      expect(a.sourceHost, 'animenewsnetwork.com');
      expect(_texts(a), ['One.']);
    });

    test('(b) no source link: no source', () {
      final a = parseArticle('<p>Only.</p>');
      expect(_texts(a), ['Only.']);
      expect(a.sourceUrl, isNull);
      expect(a.sourceHost, isNull);
    });

    test('(b) the link inside a sentence stays in the body', () {
      final a = parseArticle(
          '<p>See <a href="https://a.test/">Read the full story</a> now</p>');
      expect(a.sourceUrl, isNull);
      expect(_texts(a), ['See Read the full story now']);
      final link = a.blocks.single.spans[1];
      expect(link.text, 'Read the full story');
      expect(link.href, 'https://a.test/');
    });

    test('(b) the link text is matched whatever its case and padding', () {
      final a = parseArticle(
          '<p>Body.</p><p> <a href="https://a.test/s">  read the FULL story </a> </p>');
      expect(_texts(a), ['Body.']);
      expect(a.sourceUrl, 'https://a.test/s');
    });

    test('(b) only the last block can be the source', () {
      final a = parseArticle('$_source<p>After.</p>');
      expect(a.sourceUrl, isNull);
      expect(_texts(a), ['Read the full story', 'After.']);
    });

    test('(b) a link to another article of ours is not a source', () {
      final a = parseArticle(
          '<p>Body.</p><p><a href="/news/other">Read the full story</a></p>');
      expect(a.sourceUrl, isNull);
      expect(a.blocks, hasLength(2));
      expect(a.blocks.last.spans.single.href, '/news/other');
    });

    test('(b) other link text is not a source', () {
      final a = parseArticle(
          '<p>Body.</p><p><a href="https://a.test/">Watch the trailer</a></p>');
      expect(a.sourceUrl, isNull);
      expect(a.blocks, hasLength(2));
    });

    test('(c) headings, lists, a rule and a quote, in order', () {
      final a = parseArticle('<h2>Lore</h2>'
          '<ul><li>One</li><li><strong>Two</strong></li></ul>'
          '<ol><li>A</li><li>B</li></ol>'
          '<hr><blockquote>Q</blockquote><h3>More</h3>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.heading,
        ArticleBlockType.bullet,
        ArticleBlockType.bullet,
        ArticleBlockType.numbered,
        ArticleBlockType.numbered,
        ArticleBlockType.rule,
        ArticleBlockType.quote,
        ArticleBlockType.heading,
      ]);
      expect(a.blocks.map((b) => b.level), [2, 0, 0, 1, 2, 0, 0, 3]);
      expect(_texts(a), ['Lore', 'One', 'Two', 'A', 'B', '', 'Q', 'More']);
      expect(a.blocks[2].spans.single.bold, isTrue);
      expect(a.blocks[5].spans, isEmpty);
      expect(a.plainText, 'Lore\nOne\nTwo\nA\nB\nQ\nMore');
    });

    test('(c) every heading level keeps its number', () {
      final a = parseArticle(
          '<h1>a</h1><h2>b</h2><h3>c</h3><h4>d</h4><h5>e</h5><h6>f</h6>');
      expect(a.blocks.map((b) => b.level), [1, 2, 3, 4, 5, 6]);
      expect(a.blocks.every((b) => b.type == ArticleBlockType.heading), isTrue);
    });

    test('(c) a quote made of paragraphs is still a quote', () {
      final a = parseArticle('<blockquote><p>One</p><p>Two</p></blockquote>');
      expect(a.blocks.map((b) => b.type),
          [ArticleBlockType.quote, ArticleBlockType.quote]);
      expect(_texts(a), ['One', 'Two']);
    });

    test('(c) a wrapper around paragraphs does not glue them together', () {
      final a = parseArticle(
          '<div><h2>T</h2><p>One</p><p>Two</p></div><section><p>Three</p></section>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.heading,
        ArticleBlockType.paragraph,
        ArticleBlockType.paragraph,
        ArticleBlockType.paragraph,
      ]);
      expect(_texts(a), ['T', 'One', 'Two', 'Three']);
    });

    // A list is not always one li after another. What an editor leaves
    // between them still reaches the page.
    test('(c) a list put straight inside a list keeps its items', () {
      final a =
          parseArticle('<ol><li>A</li><ul><li>n</li><li>m</li></ul><li>B</li></ol>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.numbered,
        ArticleBlockType.bullet,
        ArticleBlockType.bullet,
        ArticleBlockType.numbered,
      ]);
      expect(a.blocks.map((b) => b.level), [1, 0, 0, 2]);
      expect(_texts(a), ['A', 'n', 'm', 'B']);
      expect(a.blocks.any((b) => b.continued), isFalse);
    });

    test('(c) items inside a wrapper are still items of their list', () {
      final a = parseArticle(
          '<ul><div><li>x</li><li>y</li></div><li>z</li></ul>'
          '<ol><li>a</li><div><section><li>b</li></section></div><li>c</li></ol>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.bullet,
        ArticleBlockType.bullet,
        ArticleBlockType.bullet,
        ArticleBlockType.numbered,
        ArticleBlockType.numbered,
        ArticleBlockType.numbered,
      ]);
      expect(a.blocks.map((b) => b.level), [0, 0, 0, 1, 2, 3]);
      expect(_texts(a), ['x', 'y', 'z', 'a', 'b', 'c']);
    });

    test('(c) text in a list but in no item is a paragraph, not lost', () {
      final a = parseArticle(
          '<ul><p>Note</p><li>x</li>loose <b>bold</b><li>y</li></ul>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.paragraph,
        ArticleBlockType.bullet,
        ArticleBlockType.paragraph,
        ArticleBlockType.bullet,
      ]);
      expect(_texts(a), ['Note', 'x', 'loose bold', 'y']);
      expect(a.blocks[2].spans.last.bold, isTrue);
      // What is dropped everywhere is dropped here too.
      expect(parseArticle('<ul><script>alert(1)</script><li>x</li></ul>').plainText,
          'x');
    });

    test('(c) an item made of several blocks has its mark once', () {
      final two = parseArticle('<ol><li><p>a</p><p>b</p></li><li>c</li></ol>');
      expect(two.blocks.map((b) => b.type).toSet(),
          {ArticleBlockType.numbered});
      expect(_texts(two), ['a', 'b', 'c']);
      // The second block is still item 1's, with no mark of its own.
      expect(two.blocks.map((b) => b.level), [1, 1, 2]);
      expect(two.blocks.map((b) => b.continued), [false, true, false]);

      final nested =
          parseArticle('<ul><li>Intro<ul><li>x</li></ul>tail</li><li>y</li></ul>');
      expect(nested.blocks.map((b) => b.type).toSet(),
          {ArticleBlockType.bullet});
      expect(_texts(nested), ['Intro', 'x', 'tail', 'y']);
      expect(nested.blocks.map((b) => b.continued), [false, false, true, false]);

      // A picture is not the item's mark: the first text after it is.
      final pictures = parseArticle(
          '<ul><li>t<img src="https://i.test/a.jpg">more</li>'
          '<li><img src="https://i.test/b.jpg">after</li></ul>');
      expect(pictures.blocks.map((b) => b.type), [
        ArticleBlockType.bullet,
        ArticleBlockType.image,
        ArticleBlockType.bullet,
        ArticleBlockType.image,
        ArticleBlockType.bullet,
      ]);
      expect(pictures.blocks.map((b) => b.continued),
          [false, false, true, false, false]);
    });

    test('(c) nothing outside a list is ever a continued block', () {
      final a = parseArticle('<p>One</p><blockquote><p>a</p><p>b</p></blockquote>'
          '<h2>T</h2><li>stray</li><li>stray too</li>');
      expect(a.blocks.any((b) => b.continued), isFalse);
    });

    test('(d) iframe, script and style never reach the page', () {
      final a = parseArticle('<div style="x"><iframe '
          'src="https://www.youtube-nocookie.com/embed/abc"></iframe></div>'
          '<script>alert(1)</script><style>p{}</style><p>Kept</p>');
      expect(a.blocks, hasLength(1));
      expect(a.blocks.single.type, ArticleBlockType.paragraph);
      expect(_texts(a), ['Kept']);
      expect(a.plainText, isNot(contains('alert')));
      expect(a.plainText, isNot(contains('p{}')));
    });

    test('(d) everything inside a dropped element goes with it', () {
      const inside = '<a href="https://a.test/">gone</a><b>gone</b>';
      for (final html in const [
        '<iframe src="https://a.test/">gone</iframe>',
        '<script>var gone = "<p>gone</p>";</script>',
        '<style>.gone { color: red }</style>',
        '<video controls>$inside<source src="https://a.test/gone.mp4"></video>',
        '<audio>$inside</audio>',
        '<object data="https://a.test/gone.swf">$inside</object>',
        '<embed src="https://a.test/gone.swf">',
        '<form action="https://a.test/gone">$inside<input value="gone">'
            '<button>gone</button></form>',
        '<svg><text>gone</text><a href="https://a.test/">gone</a></svg>',
        '<noscript>$inside</noscript>',
        // Raw text to the parser: left alone, their markup would be shown
        // as it is written.
        '<noembed>$inside<script>alert(1)</script></noembed>',
        '<noframes>$inside</noframes>',
        '<xmp>$inside</xmp>',
      ]) {
        final a = parseArticle('<p>Kept</p>$html<p>Too</p>');
        expect(a.plainText, 'Kept\nToo', reason: html);
        expect(a.blocks, hasLength(2), reason: html);
        expect(
            a.blocks.expand((b) => b.spans).every((s) => s.href == null), isTrue,
            reason: html);
      }
      // Dropped inside a paragraph too, with the text around it kept.
      final a = parseArticle('<p>a<script>alert(1)</script>b</p>');
      expect(_texts(a), ['ab']);
    });

    test('(d) plaintext takes the rest of the body with it', () {
      final a = parseArticle(
          '<p>Kept</p><plaintext><script>alert(1)</script><p>gone</p>');
      expect(a.plainText, 'Kept');
      expect(a.blocks, hasLength(1));
    });

    test('(d) an unknown element degrades to its text', () {
      final a = parseArticle(
          '<table><tr><td>Cell</td></tr></table><custom-thing>Odd</custom-thing>');
      expect(a.plainText, contains('Cell'));
      expect(a.plainText, contains('Odd'));
      expect(
          a.blocks.every((b) => b.type == ArticleBlockType.paragraph), isTrue);
    });

    test('(e) loose text before the source link is a paragraph', () {
      final a = parseArticle('Animezing North\n\n$_source');
      expect(a.blocks, hasLength(1));
      expect(a.blocks.single.type, ArticleBlockType.paragraph);
      expect(_texts(a), ['Animezing North']);
      expect(a.sourceUrl, 'https://animecorner.me/x/');
    });

    test('(e) loose text and inline tags share one paragraph', () {
      final a = parseArticle('Loose <b>bold</b> <a href="https://a.test/">'
          'link</a><p>Next</p>tail');
      expect(_texts(a), ['Loose bold link', 'Next', 'tail']);
      expect(a.blocks.first.spans.map((s) => s.text),
          ['Loose ', 'bold', ' ', 'link']);
    });

    test('(f) a javascript: link is plain text', () {
      final a = parseArticle('<p><a href="javascript:alert(1)">x</a></p>');
      expect(a.blocks.single.spans.single.text, 'x');
      expect(a.blocks.single.spans.single.href, isNull);
      for (final href in const [
        'data:text/html,x',
        'intent://x#Intent;scheme=http;end',
        'mailto:a@b.c',
        '/other/page',
        '',
        '#top',
      ]) {
        final b = parseArticle('<p><a href="$href">x</a></p>');
        expect(b.blocks.single.spans.single.href, isNull, reason: href);
        expect(b.blocks.single.spans.single.text, 'x', reason: href);
      }
      final noHref = parseArticle('<p><a>x</a></p>');
      expect(noHref.blocks.single.spans.single.href, isNull);
    });

    test('(f) links that resolve keep their href, underline is read', () {
      final a = parseArticle('<p><a href=" https://a.test/x ">out</a> '
          '<a href="/news/abc-1"><u>in</u></a></p>');
      final spans = a.blocks.single.spans;
      expect(spans.map((s) => s.text), ['out', ' ', 'in']);
      expect(spans[0].href, 'https://a.test/x');
      expect(spans[1].href, isNull);
      expect(spans[2].href, '/news/abc-1');
      expect(spans[2].underline, isTrue);
      expect(spans[0].underline, isFalse);
    });

    test('(g) images: http and https only', () {
      final a = parseArticle('<img src="https://i.test/a.jpg">');
      expect(a.blocks.single.type, ArticleBlockType.image);
      expect(a.blocks.single.src, 'https://i.test/a.jpg');
      expect(a.blocks.single.spans, isEmpty);

      expect(
          parseArticle('<img src="data:image/png;base64,AAAA">').blocks, isEmpty);
      expect(parseArticle('<img src="/rel.jpg">').blocks, isEmpty);
      expect(parseArticle('<img>').blocks, isEmpty);
      expect(parseArticle('<img src="javascript:alert(1)">').blocks, isEmpty);
    });

    test('(g) a figure is its picture, then its caption', () {
      final a = parseArticle('<figure><img src="https://i.test/b.jpg">'
          '<figcaption>Cap</figcaption></figure>');
      expect(a.blocks.map((b) => b.type),
          [ArticleBlockType.image, ArticleBlockType.paragraph]);
      expect(a.blocks.first.src, 'https://i.test/b.jpg');
      expect(_text(a.blocks.last), 'Cap');
    });

    test('(g) a picture inside a paragraph splits it', () {
      final a =
          parseArticle('<p>Before<img src="https://i.test/c.jpg">After</p>');
      expect(a.blocks.map((b) => b.type), [
        ArticleBlockType.paragraph,
        ArticleBlockType.image,
        ArticleBlockType.paragraph,
      ]);
      expect(_texts(a), ['Before', '', 'After']);
    });

    // A tracking pixel or an emoji drawn as an image would otherwise cut
    // its paragraph in two and take a full-width 16:9 box.
    test('(g) a pixel or a smiley is not a picture and splits nothing', () {
      for (final img in const [
        '<img width="1" height="1" src="https://t.test/p.gif">',
        '<img height="1" src="https://t.test/p.gif">',
        '<img width="2" src="https://t.test/p.gif">',
        '<img width="0" height="0" src="https://t.test/p.gif">',
        '<img width="1px" height="300" src="https://t.test/p.gif">',
        '<img width=" 1 " src="https://t.test/p.gif">',
        '<img class="wp-smiley" src="https://s.test/1f642.svg">',
        '<img class="emoji WP-Smiley x" width="72" height="72" '
            'src="https://s.test/1f642.svg">',
      ]) {
        final a = parseArticle('<p>Before $img after</p>');
        expect(a.blocks.map((b) => b.type), [ArticleBlockType.paragraph],
            reason: img);
        expect(_texts(a), ['Before after'], reason: img);
      }
      // Anything larger, or with a size that is not a number, is a picture.
      for (final img in const [
        '<img width="3" height="3" src="https://i.test/a.jpg">',
        '<img width="100%" src="https://i.test/a.jpg">',
        '<img width="auto" height="" src="https://i.test/a.jpg">',
        '<img class="not-wp-smiley size-full" src="https://i.test/a.jpg">',
      ]) {
        final a = parseArticle('<p>Before $img after</p>');
        expect(a.blocks.map((b) => b.type), [
          ArticleBlockType.paragraph,
          ArticleBlockType.image,
          ArticleBlockType.paragraph,
        ], reason: img);
      }
    });

    test('(h) whitespace collapses, empty blocks go, br is a line break', () {
      expect(_texts(parseArticle('<p>  a \n  b </p>')), ['a b']);
      expect(parseArticle('<p> </p>').blocks, isEmpty);
      expect(parseArticle('<p>&nbsp;</p><div></div><h2> </h2>').blocks, isEmpty);
      expect(_texts(parseArticle('a<br>b')), ['a\nb']);
      expect(_texts(parseArticle('<p>a <br> b<br></p>')), ['a\nb']);
      expect(_texts(parseArticle('<p>Tom &amp; Jerry &lt;3</p>')),
          ['Tom & Jerry <3']);
      // Across spans too: one space between words, none at the ends.
      final a = parseArticle('<p> <b> a </b> <i> b </i> </p>');
      expect(_texts(a), ['a b']);
    });

    test('(i) empty and broken input: no blocks, no throw', () {
      expect(parseArticle('').blocks, isEmpty);
      expect(parseArticle('').sourceUrl, isNull);
      expect(parseArticle('').plainText, '');
      expect(parseArticle('   \n ').blocks, isEmpty);

      final a = parseArticle('<p>unclosed <b>x');
      expect(a.blocks, hasLength(1));
      expect(_texts(a), ['unclosed x']);
      expect(a.blocks.single.spans.last.bold, isTrue);

      expect(() => parseArticle('<<<>>></p></div><a href="%%%">x'),
          returnsNormally);
      expect(() => parseArticle('<ul><li><ul><li>deep</li></ul></li></ul>'),
          returnsNormally);
    });
  });

  group('articleNeedsStandfirst', () {
    test('(j) a lede that is only in the summary is needed', () {
      final a = parseArticle(
          '<p>The compilation also includes three new songs.</p>$_source');
      expect(
          articleNeedsStandfirst(
              'Singer Daoko released her ninth album…', a),
          isTrue);
    });

    test('(j) a summary that opens the body is not', () {
      const summary = 'November will be a month to remember for Gintama and '
          'Haikyu!! fans, as SPYAIR…';
      final a = parseArticle('<p>November will be a month to remember for '
          'Gintama and Haikyu!! fans, as SPYAIR returns to London.</p>'
          '<p>As one of the early birds…</p>$_source');
      expect(articleNeedsStandfirst(summary, a), isFalse);
      expect(
          articleNeedsStandfirst(
              '  NOVEMBER  will be a month to   remember for gintama and '
              'Haikyu!! fans, as SPYAIR...',
              a),
          isFalse);
    });

    test('(j) a short summary is compared whole', () {
      final a = parseArticle('<p>Short one. Then more.</p>');
      expect(articleNeedsStandfirst('Short one.', a), isFalse);
      expect(articleNeedsStandfirst('Short one…', a), isFalse);
      expect(articleNeedsStandfirst('Short two.', a), isTrue);
    });

    test('(j) no summary: nothing to keep', () {
      final a = parseArticle('<p>Body.</p>');
      expect(articleNeedsStandfirst('', a), isFalse);
      expect(articleNeedsStandfirst('  \n ', a), isFalse);
      expect(articleNeedsStandfirst('…', a), isFalse);
    });

    test('(j) an empty body keeps the summary', () {
      expect(articleNeedsStandfirst('A summary.', parseArticle('')), isTrue);
    });
  });

  group('resolveArticleLink', () {
    test('(f) http and https open outside', () {
      expect(resolveArticleLink('https://a.test/x'),
          (external: 'https://a.test/x', newsSlug: null));
      expect(resolveArticleLink('  http://a.test/x?y=1#z '),
          (external: 'http://a.test/x?y=1#z', newsSlug: null));
      expect(resolveArticleLink('HTTPS://A.test/x').external, 'HTTPS://A.test/x');
      // Our own site, but not an article: the browser.
      expect(resolveArticleLink('https://mugenstream.fun/anime/x'),
          (external: 'https://mugenstream.fun/anime/x', newsSlug: null));
      expect(
          resolveArticleLink('https://mugenstream.fun/news/a/b').newsSlug, isNull);
    });

    test('(f) /news/<slug> stays in the app', () {
      expect(resolveArticleLink('/news/hell-mode-season-2-light-novel-lore'),
          (external: null, newsSlug: 'hell-mode-season-2-light-novel-lore'));
      expect(resolveArticleLink('https://mugenstream.fun/news/abc-1'),
          (external: null, newsSlug: 'abc-1'));
      expect(resolveArticleLink('https://www.mugenstream.fun/news/abc-1/'),
          (external: null, newsSlug: 'abc-1'));
      expect(resolveArticleLink(' /news/abc-1/ ').newsSlug, 'abc-1');
    });

    test('(f) everything else is inert', () {
      for (final href in const [
        'javascript:alert(1)',
        'JavaScript:alert(1)',
        ' javascript:alert(1)',
        'java\nscript:alert(1)',
        'data:text/html,x',
        'intent://x',
        'intent://x#Intent;scheme=https;end',
        'mailto:a@b.c',
        'tel:123',
        'file:///etc/hosts',
        'content://x',
        'market://details?id=x',
        '/other/page',
        '/news/',
        '/news/a/b',
        '/news/a b',
        'news/abc',
        '//evil.test/news/abc',
        'https://',
        'https:///news/abc',
        '#top',
        '',
        '   ',
      ]) {
        expect(resolveArticleLink(href), (external: null, newsSlug: null),
            reason: '"$href"');
      }
    });
  });

  group('newsShareText', () {
    test('the Play Store link', () {
      expect(kPlayStoreUrl,
          'https://play.google.com/store/apps/details?id=com.mugenstream.pro');
    });

    test('with a source', () {
      expect(
        newsShareText(
            title: 'SPYAIR Rocked London',
            sourceUrl: 'https://animecorner.me/x/'),
        'SPYAIR Rocked London\nhttps://animecorner.me/x/\n\n'
        'Shared from Mugen Pro\n'
        'https://play.google.com/store/apps/details?id=com.mugenstream.pro',
      );
    });

    test('without a source', () {
      expect(
        newsShareText(title: 'Hell Mode Season 2'),
        'Hell Mode Season 2\n\nRead it on Mugen Pro\n'
        'https://play.google.com/store/apps/details?id=com.mugenstream.pro',
      );
    });
  });
}
