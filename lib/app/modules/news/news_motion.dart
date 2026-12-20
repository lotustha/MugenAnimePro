import 'dart:math' as math;

import 'package:suraj_anime/app/data/content/post.dart';

// The sums behind the article page's motion, kept apart from its widgets so
// each can be checked on its own: how full the reading line is, how far the
// picture lags, when the bar's title becomes the headline.

/// The share of the page's scroll the picture stays behind by: it moves at
/// three quarters of the text's speed.
const double kArticleParallax = 0.25;

/// The most the picture is dimmed (black over it) as it scrolls away.
const double kArticleDimMax = 0.32;

/// The most the picture grows when the page is pulled down at its top.
const double kArticleStretchMax = 0.08;

/// The furthest a pull at the top is counted, in logical pixels.
const double kArticlePullMax = 160;

/// An article shorter than this many screens has no reading line.
const double kArticleProgressMinScreens = 1.5;

/// Scrolled further than this, the article's picture no longer flies back
/// into the list's card: it is partly folded away, and would jump.
const double kArticleHeroReturnLimit = 24;

/// The tag the picture of [post] flies under, from its card in the list to
/// the article. The list's own key for the post (its id, or its slug when it
/// came without one), so no two cards of a list share one.
String newsHeroTag(Post post) =>
    'news-picture:${post.id.isNotEmpty ? post.id : post.slug}';

/// How much of the article has been read, 0 to 1, at scroll [offset] of a
/// page that scrolls [maxExtent] in a window [viewport] tall. Null for an
/// article under [kArticleProgressMinScreens] screens long (and before the
/// page has a size): it shows no line.
double? articleProgress({
  required double offset,
  required double maxExtent,
  required double viewport,
}) {
  if (!(viewport > 0) || !maxExtent.isFinite || !offset.isFinite) return null;
  if (maxExtent < viewport * (kArticleProgressMinScreens - 1)) return null;
  return (offset / maxExtent).clamp(0.0, 1.0);
}

/// The reading line's next value: what it [shown] at scroll offset [from],
/// carried to offset [to] of a page that now scrolls [maxExtent].
///
/// The page's extent is a guess until its end has been laid out (the body
/// is a lazy list, and its blocks are not one height), and it moves as the
/// reader does. Dividing by it would make the line step back and forth with
/// each guess. Instead the line shares what it has left over the distance
/// that is left, in the direction of travel: towards full at the end going
/// down, towards empty at the top going up. So it only ever moves the way
/// the reader does, a new guess changes its pace and not its place, and it
/// is exactly full at the end and empty at the top. While the extent holds
/// still this is `offset / maxExtent`.
double articleProgressFollow({
  required double shown,
  required double from,
  required double to,
  required double maxExtent,
}) {
  final was = shown.clamp(0.0, 1.0);
  if (!(maxExtent > 0) || !from.isFinite || !to.isFinite) return was;
  final a = from.clamp(0.0, maxExtent);
  final b = to.clamp(0.0, maxExtent);
  if (b >= maxExtent) return 1;
  if (b <= 0) return 0;
  if (b > a) return 1 - (1 - was) * (maxExtent - b) / (maxExtent - a);
  if (b < a) return was * b / a;
  return was;
}

/// How far down its box the picture, [height] tall, is drawn at scroll
/// [offset]. Nothing at the top of the page or above it, and no more than
/// [kArticleParallax] of its height, reached as it leaves the screen.
double articleParallax(double offset, double height) {
  if (!(height > 0) || !offset.isFinite) return 0;
  return offset.clamp(0.0, height) * kArticleParallax;
}

/// The black over the picture at scroll [offset]: none at the top, up to
/// [kArticleDimMax] as it leaves.
double articleDim(double offset, double height) {
  if (!(height > 0) || !offset.isFinite) return 0;
  return (offset / height).clamp(0.0, 1.0) * kArticleDimMax;
}

/// The picture's scale when the top of the page is pulled [pull] past its
/// end: 1 at rest, 1 + [kArticleStretchMax] at [kArticlePullMax] and beyond.
double articleStretch(double pull) {
  if (!(pull > 0)) return 1;
  return 1 + kArticleStretchMax * math.min(1.0, pull / kArticlePullMax);
}

/// Whether the bar shows the headline instead of the section's name: once
/// the headline, which ends [headlineEnd] down the page, has scrolled under
/// the bar. [headlineEnd] is null until it has been measured.
bool articleTitleIsHeadline(double offset, double? headlineEnd) =>
    headlineEnd != null && headlineEnd > 0 && offset >= headlineEnd;
