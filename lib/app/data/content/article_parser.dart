import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

// A news post's body arrives as HTML written by someone else. It is never
// handed to a WebView or an HTML widget: it is read here into plain data
// (blocks of styled text, pictures, rules) and the page draws that data with
// its own widgets. What this file does not name does not reach the screen.

enum ArticleBlockType { paragraph, heading, bullet, numbered, quote, image, rule }

/// A run of text with one style. [href] is set only for a link the app will
/// open (see [resolveArticleLink]); any other link is plain text.
class ArticleSpan {
  const ArticleSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.href,
  });

  final String text;
  final bool bold, italic, underline;
  final String? href;
}

/// One piece of the body. [level] is 1–6 for a heading and the 1-based
/// number for a numbered item, else 0. [src] is set only for an image, and
/// is always an `http`/`https` address. An image and a rule have no [spans].
///
/// [continued] is true for a bullet or numbered block that is a later part
/// of a list item whose first part came before it (an item of two
/// paragraphs, text after a nested list): it is drawn in line with the
/// item's text and has no mark of its own.
class ArticleBlock {
  const ArticleBlock(
    this.type, {
    this.spans = const [],
    this.level = 0,
    this.src,
    this.continued = false,
  });

  final ArticleBlockType type;
  final List<ArticleSpan> spans;
  final int level;
  final String? src;
  final bool continued;

  /// The block's text with no styling.
  String get text => spans.map((s) => s.text).join();
}

class Article {
  const Article({this.blocks = const [], this.sourceUrl});

  final List<ArticleBlock> blocks;

  /// Where the story came from: the target of the closing
  /// "Read the full story" link, which is taken out of [blocks].
  final String? sourceUrl;

  /// The source's host without a leading `www.`, e.g. `animecorner.me`.
  String? get sourceHost {
    final url = sourceUrl;
    if (url == null) return null;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return null;
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  /// The body's text, one line per block that has any.
  String get plainText => [
        for (final b in blocks)
          if (b.spans.isNotEmpty) b.text,
      ].join('\n');
}

final _newsPath = RegExp(r'^/news/([A-Za-z0-9-]+)/?$');
const _ownHosts = {'mugenstream.fun', 'www.mugenstream.fun'};

/// Where a link in a body goes.
///
/// - `external`: an `http`/`https` address, for the browser.
/// - `newsSlug`: another article of ours (`/news/<slug>`, relative or on
///   mugenstream.fun), which opens in the app: the site has no page for it.
/// - both null: anything else (`javascript:`, `data:`, `intent:`, `mailto:`,
///   another relative path, nothing at all). Such a link is drawn as plain
///   text and cannot be tapped.
({String? external, String? newsSlug}) resolveArticleLink(String href) {
  const none = (external: null, newsSlug: null);
  final trimmed = href.trim();
  if (trimmed.isEmpty) return none;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return none;
  if (uri.hasScheme) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return none;
    if (uri.host.isEmpty) return none;
    if (_ownHosts.contains(uri.host.toLowerCase())) {
      final slug = _newsPath.firstMatch(uri.path)?.group(1);
      if (slug != null) return (external: null, newsSlug: slug);
    }
    return (external: trimmed, newsSlug: null);
  }
  // `//host/news/x` names another site; only a path of ours stays in the app.
  if (uri.hasAuthority) return none;
  final slug = _newsPath.firstMatch(uri.path)?.group(1);
  return slug == null ? none : (external: null, newsSlug: slug);
}

/// Whether the list's [summary] still has to be shown above a loaded body.
///
/// Usually the summary is the body's own opening, and the body replaces it.
/// On some posts the lede exists only in the summary and the body starts
/// mid-story; there the summary stays. Compared without case, with spaces
/// collapsed and without the summary's trailing `…`, on its first 40
/// characters (the whole summary when it is shorter).
bool articleNeedsStandfirst(String summary, Article article) {
  final lede = _comparable(summary);
  if (lede.isEmpty) return false;
  final head = lede.length > 40 ? lede.substring(0, 40) : lede;
  return !_comparable(article.plainText).startsWith(head);
}

final _spaceRun = RegExp(r'\s+');
final _trailingDots = RegExp(r'(?:…|\.\.\.)+$');

String _comparable(String s) {
  var out = s.toLowerCase().replaceAll(_spaceRun, ' ').trim();
  for (;;) {
    final cut = out.replaceFirst(_trailingDots, '').trimRight();
    if (cut == out) return out;
    out = cut;
  }
}

const _sourceLabel = 'read the full story';

/// Reads a post's HTML into an [Article]. Never throws: input that cannot be
/// read at all is an empty article.
Article parseArticle(String html) {
  if (html.trim().isEmpty) return const Article();
  final builder = _Builder();
  try {
    final body = html_parser.parse(html).body;
    if (body != null) builder.walk(body.nodes, const _Style(), _Kind.paragraph);
    builder.flush();
  } catch (_) {
    // Keep what was read before the failure.
    try {
      builder.flush();
    } catch (_) {}
  }
  final blocks = builder.blocks;

  // The source rule: a closing paragraph that is nothing but a
  // "Read the full story" link to another site is the attribution, not text.
  String? sourceUrl;
  if (blocks.isNotEmpty) {
    final last = blocks.last;
    final href = last.spans.isEmpty ? null : last.spans.first.href;
    if (last.type == ArticleBlockType.paragraph &&
        href != null &&
        last.spans.every((s) => s.href == href) &&
        last.text.trim().toLowerCase() == _sourceLabel) {
      final external = resolveArticleLink(href).external;
      if (external != null) {
        sourceUrl = external;
        blocks.removeLast();
      }
    }
  }
  return Article(blocks: List.unmodifiable(blocks), sourceUrl: sourceUrl);
}

/// Gone with everything inside them.
const _dropped = {
  'iframe', 'script', 'style', 'video', 'audio', 'object', 'embed', 'form',
  'svg', 'noscript', //
  // Raw text to the parser: the markup inside would be shown as written.
  'noembed', 'noframes', 'xmp', 'plaintext',
  // Never text either: page furniture and controls.
  'head', 'template', 'canvas', 'math', 'button', 'input', 'select',
  'textarea', 'map', 'link', 'meta', 'title',
};

/// Elements that start a new block but give it no meaning of their own: the
/// text inside is a paragraph, or whatever the enclosing list item, quote or
/// heading says it is. Anything not named in this file is inline: it adds
/// nothing but its text.
const _containers = {
  'p', 'div', 'section', 'figure', 'picture', 'article', 'figcaption', //
  'main', 'header', 'footer', 'aside', 'nav', 'address', 'details', 'summary',
  'dl', 'dt', 'dd', 'pre', 'center', 'fieldset', 'hgroup', 'dialog',
  'table', 'caption', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th',
  // A list item with no list around it.
  'li',
};

const _headings = {'h1': 1, 'h2': 2, 'h3': 3, 'h4': 4, 'h5': 5, 'h6': 6};

/// How deep the walk follows nesting. Real bodies are a few levels deep; a
/// hostile one must not be able to exhaust the stack.
const _maxDepth = 64;

/// What the text being collected will become when it is flushed.
class _Kind {
  const _Kind(this.type, [this.level = 0, this.item]);
  final ArticleBlockType type;
  final int level;

  /// The list item the text belongs to; null outside a list.
  final _Item? item;

  static const paragraph = _Kind(ArticleBlockType.paragraph);
}

/// One `li` while it is being read.
class _Item {
  /// A block of this item is out already, with the item's bullet or number.
  bool marked = false;
}

/// How far a list has counted, shared with the wrappers inside it.
class _Counter {
  int value = 0;
}

final _leadingDigits = RegExp(r'^\s*(\d+)');

class _Style {
  const _Style({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.href,
  });

  final bool bold, italic, underline;
  final String? href;

  _Style copyWith({bool? bold, bool? italic, bool? underline, String? href}) =>
      _Style(
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        underline: underline ?? this.underline,
        href: href ?? this.href,
      );

  bool same(_Style o) =>
      bold == o.bold &&
      italic == o.italic &&
      underline == o.underline &&
      href == o.href;
}

/// Text as it was read: a text node's data, or a `<br>`.
typedef _Run = ({String text, _Style style, bool lineBreak});

class _Builder {
  final List<ArticleBlock> blocks = [];

  // The inline text read since the last block, with its kind.
  final List<_Run> _pending = [];
  _Kind _pendingKind = _Kind.paragraph;

  void walk(List<dom.Node> nodes, _Style style, _Kind kind, [int depth = 0]) {
    if (depth > _maxDepth) return;
    for (final node in nodes) {
      if (node is dom.Text) {
        _add(node.data, style, kind);
        continue;
      }
      if (node is! dom.Element) continue; // comments, doctype
      final tag = node.localName?.toLowerCase() ?? '';
      if (_dropped.contains(tag)) continue;

      switch (tag) {
        case 'br':
          _add('', style, kind, lineBreak: true);
        case 'b' || 'strong':
          walk(node.nodes, style.copyWith(bold: true), kind, depth + 1);
        case 'i' || 'em':
          walk(node.nodes, style.copyWith(italic: true), kind, depth + 1);
        case 'u':
          walk(node.nodes, style.copyWith(underline: true), kind, depth + 1);
        case 'a':
          walk(node.nodes, style.copyWith(href: _link(node)), kind, depth + 1);
        case 'img':
          // Not a picture, and not a break in the text it sits in.
          if (_isPixelOrSmiley(node)) continue;
          flush();
          final src = _imageSrc(node);
          if (src != null) {
            blocks.add(ArticleBlock(ArticleBlockType.image, src: src));
          }
        case 'hr':
          flush();
          blocks.add(const ArticleBlock(ArticleBlockType.rule));
        case 'ul' || 'ol':
          flush();
          _walkList(
              node.nodes, tag == 'ol', _Counter(), style, kind, depth + 1);
          flush();
        case 'blockquote':
          flush();
          walk(node.nodes, style, const _Kind(ArticleBlockType.quote),
              depth + 1);
          flush();
        case 'figcaption':
          flush();
          walk(node.nodes, style, _Kind.paragraph, depth + 1);
          flush();
        default:
          final level = _headings[tag];
          if (level != null) {
            flush();
            walk(node.nodes, style, _Kind(ArticleBlockType.heading, level),
                depth + 1);
            flush();
          } else if (_containers.contains(tag)) {
            flush();
            walk(node.nodes, style, kind, depth + 1);
            flush();
          } else {
            // span and every element this file does not know: its text.
            walk(node.nodes, style, kind, depth + 1);
          }
      }
    }
  }

  /// The children of a `ul`/`ol`: one item per `li`, each a block of its own
  /// (or several: see [ArticleBlock.continued]).
  ///
  /// A list is not always `li` after `li`. A container around items
  /// (`<ul><div><li>`) is looked into, and its items count on from
  /// [counter]. Anything else is read as it would be outside the list, in
  /// [outer]: a list put straight inside the list gives its own items, loose
  /// text and a `<p>` give their text.
  void _walkList(List<dom.Node> nodes, bool ordered, _Counter counter,
      _Style style, _Kind outer, int depth) {
    if (depth > _maxDepth) return;
    for (final node in nodes) {
      final tag =
          node is dom.Element ? node.localName?.toLowerCase() ?? '' : null;
      if (tag == 'li') {
        flush();
        final item = ordered
            ? _Kind(ArticleBlockType.numbered, ++counter.value, _Item())
            : _Kind(ArticleBlockType.bullet, 0, _Item());
        walk(node.nodes, style, item, depth + 1);
        flush();
      } else if (tag != null && _containers.contains(tag)) {
        flush();
        _walkList(node.nodes, ordered, counter, style, outer, depth + 1);
        flush();
      } else {
        walk([node], style, outer, depth);
      }
    }
  }

  /// A tracking pixel (a width or height of 2 or less) or WordPress's emoji
  /// image: neither is part of the story.
  static bool _isPixelOrSmiley(dom.Element img) {
    for (final side in const ['width', 'height']) {
      final digits =
          _leadingDigits.firstMatch(img.attributes[side] ?? '')?.group(1);
      final size = digits == null ? null : int.tryParse(digits);
      if (size != null && size <= 2) return true;
    }
    final classes = img.attributes['class']?.toLowerCase() ?? '';
    return classes.split(_spaceRun).contains('wp-smiley');
  }

  /// The link's target as the app will use it, or null when the app will not
  /// open it: the span is then plain text.
  static String? _link(dom.Element a) {
    final href = a.attributes['href'];
    if (href == null) return null;
    final to = resolveArticleLink(href);
    if (to.external != null) return to.external;
    if (to.newsSlug != null) return href.trim();
    return null;
  }

  static String? _imageSrc(dom.Element img) {
    final src = img.attributes['src']?.trim() ?? '';
    final uri = Uri.tryParse(src);
    if (uri == null || uri.host.isEmpty) return null;
    return uri.scheme == 'http' || uri.scheme == 'https' ? src : null;
  }

  void _add(String text, _Style style, _Kind kind, {bool lineBreak = false}) {
    if (text.isEmpty && !lineBreak) return;
    // Loose text takes the kind of whatever it is first found in.
    if (_pending.isEmpty) _pendingKind = kind;
    _pending.add((text: text, style: style, lineBreak: lineBreak));
  }

  /// Turns the pending text into one block, or into nothing when there is no
  /// visible text in it.
  void flush() {
    if (_pending.isEmpty) return;
    final spans = _normalise(_pending);
    final kind = _pendingKind;
    _pending.clear();
    _pendingKind = _Kind.paragraph;
    if (spans.isEmpty) return;
    // The item's bullet or number goes on its first block only.
    final item = kind.item;
    final continued = item != null && item.marked;
    item?.marked = true;
    blocks.add(ArticleBlock(kind.type,
        spans: spans, level: kind.level, continued: continued));
  }

  /// Collapses every run of white space to one space, across span
  /// boundaries, writes a `<br>` as `\n` with no spaces around it, and trims
  /// both ends. No visible text at all is no spans.
  static List<ArticleSpan> _normalise(List<_Run> runs) {
    const space = 0x20, newline = 0x0A;
    // The block's characters, each with the style it was read in.
    final units = <int>[];
    final styles = <_Style>[];

    for (final run in runs) {
      if (run.lineBreak) {
        while (units.isNotEmpty && units.last == space) {
          units.removeLast();
          styles.removeLast();
        }
        // Nothing to break at the start of a block.
        if (units.isEmpty) continue;
        units.add(newline);
        styles.add(run.style);
        continue;
      }
      for (final unit in run.text.codeUnits) {
        if (_isSpace(unit)) {
          if (units.isEmpty || units.last == space || units.last == newline) {
            continue;
          }
          units.add(space);
        } else {
          units.add(unit);
        }
        styles.add(run.style);
      }
    }
    while (units.isNotEmpty && (units.last == space || units.last == newline)) {
      units.removeLast();
      styles.removeLast();
    }
    // Zero-width characters alone are not text.
    if (units.every((u) => u == space || u == newline || _isZeroWidth(u))) {
      return const [];
    }

    final spans = <ArticleSpan>[];
    var start = 0;
    for (var i = 1; i <= units.length; i++) {
      if (i < units.length && styles[i].same(styles[start])) continue;
      final style = styles[start];
      spans.add(ArticleSpan(
        String.fromCharCodes(units, start, i),
        bold: style.bold,
        italic: style.italic,
        underline: style.underline,
        href: style.href,
      ));
      start = i;
    }
    return spans;
  }

  /// In the text, but nothing to see: zero-width space, non-joiner and
  /// joiner, word joiner, and the byte-order mark.
  static bool _isZeroWidth(int unit) =>
      unit == 0x200B ||
      unit == 0x200C ||
      unit == 0x200D ||
      unit == 0x2060 ||
      unit == 0xFEFF;

  /// HTML's white space, plus the no-break space editors pad paragraphs with.
  static bool _isSpace(int unit) =>
      unit == 0x20 ||
      unit == 0x09 ||
      unit == 0x0A ||
      unit == 0x0C ||
      unit == 0x0D ||
      unit == 0xA0;
}
