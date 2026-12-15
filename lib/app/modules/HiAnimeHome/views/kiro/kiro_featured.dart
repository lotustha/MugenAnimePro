import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/title_facts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart'
    show openAnimeDetail, kBillboardInterval, kBillboardMax;
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// "TV · Ep 14": the type and the newest episode, whichever are known.
String featuredMeta(SmallAnimeDetail item, TitleFacts? facts) {
  final type = capitaliseType(
      (item.type?.trim().isNotEmpty ?? false) ? item.type! : facts?.type ?? '');
  var ep = facts?.latestEpisode ?? 0;
  if (ep <= 0) ep = item.episodeCount ?? item.subCount;
  return [
    if (type.isNotEmpty) type,
    if (ep > 0) 'Ep $ep',
  ].join(' · ');
}

/// "Featured premiere": the spotlight titles (the billboard's list: both
/// catalogues interleaved under All), one at a time on the mock's split card,
/// changing every [kBillboardInterval] as the billboard did, and on a swipe.
///
/// The listing has no synopsis, genres or newest episode; those come from
/// [TitleFactsCache], asked for the title on show and the next one.
class KiroFeatured extends StatelessWidget {
  const KiroFeatured({super.key, required this.controller});
  final HiAnimeHomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pad = pageGutter(context);
    return Obx(() {
      final items = c.heroItems.take(kBillboardMax).toList(growable: false);
      if (items.isEmpty && c.feedSettled.value) return const SizedBox.shrink();
      return Padding(
        padding: EdgeInsets.fromLTRB(pad, kKiroSectionGap, pad, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const KiroSectionHeading(
                title: 'Featured premiere', label: 'SPOTLIGHT'),
            const SizedBox(height: kKiroHeadingGap),
            items.isEmpty
                ? const KiroFeaturedSkeleton()
                : _FeaturedRotator(items: items, facts: c.facts),
          ],
        ),
      );
    });
  }
}

/// Test seam: whether the rotation may move now. The real check asks
/// whether Home is the tab and route on screen and the card is in view.
@visibleForTesting
bool Function()? featuredMayAdvanceOverride;

class _FeaturedRotator extends StatelessWidget {
  const _FeaturedRotator({required this.items, required this.facts});
  final List<SmallAnimeDetail> items;
  final TitleFactsCache facts;

  @override
  Widget build(BuildContext context) {
    return KiroSpotlightRotator<SmallAnimeDetail>(
      items: items,
      keyOf: (i) => i.detailUrl,
      tab: HomeTab.home,
      onShow: (item, next) {
        facts.want(item);
        if (next != null) facts.want(next);
      },
      precache: (context, next, width) =>
          KiroFeaturedCard.precacheArt(context, next, facts, width),
      cardBuilder: (_, item) => KiroFeaturedCard(
        key: ValueKey(item.detailUrl),
        item: item,
        facts: facts,
      ),
    );
  }
}

/// One spotlight card at a time, changing every [kBillboardInterval] while
/// it is on screen, and on a swipe; page dots under it when there are two
/// or more. Shared by Home's "Featured premiere" and the Manga tab's
/// spotlight.
///
/// [cardBuilder] must key its card by the item (the switcher animates on a
/// new key). [onShow] runs on every build with the item on show and the next
/// one, to fetch what the card will need. [tab] is the shell tab the
/// rotator lives on: it holds still while another tab is up. Null when the
/// page is a route of its own.
class KiroSpotlightRotator<T> extends StatefulWidget {
  const KiroSpotlightRotator({
    super.key,
    required this.items,
    required this.keyOf,
    required this.cardBuilder,
    this.onShow,
    this.tab,
    this.precache,
    this.dotsGap = KiroTokens.gutterXs,
    this.dotActive = KiroTokens.primary,
    this.dotInactive = KiroTokens.outlineVariant,
  });

  /// Puts the art of the slide after the one on show into the image cache,
  /// given the card's width (the decode size the card will ask for).
  final void Function(BuildContext context, T next, double width)? precache;

  /// Room between the card and its dots, and the dots' colours.
  final double dotsGap;
  final Color dotActive;
  final Color dotInactive;

  final List<T> items;
  final String Function(T item) keyOf;
  final Widget Function(BuildContext context, T item) cardBuilder;
  final void Function(T item, T? next)? onShow;
  final HomeTab? tab;

  @override
  State<KiroSpotlightRotator<T>> createState() =>
      _KiroSpotlightRotatorState<T>();
}

class _KiroSpotlightRotatorState<T> extends State<KiroSpotlightRotator<T>> {
  int _index = 0;

  /// The title on show, by key: a late list that reorders the items must
  /// not move it.
  String? _current;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _current = widget.keyOf(widget.items.first);
    _schedule();
  }

  @override
  void didUpdateWidget(covariant KiroSpotlightRotator<T> old) {
    super.didUpdateWidget(old);
    final kept = widget.items.indexWhere((i) => widget.keyOf(i) == _current);
    _index = kept < 0 ? 0 : kept;
    _current = widget.keyOf(widget.items[_index]);
    if (!(_timer?.isActive ?? false)) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Keys of the slides whose art was asked into the image cache.
  final _warmed = <String>{};

  /// Asks the next slide's art into the image cache once the card has its
  /// width, so its fade never shows a blank or loading frame.
  void _warm(T next) {
    final precache = widget.precache;
    final key = widget.keyOf(next);
    if (precache == null || !_warmed.add(key)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        precache(context, next, box.size.width);
      } else {
        _warmed.remove(key);
      }
    });
  }

  void _schedule() {
    _timer?.cancel();
    if (widget.items.length < 2) return;
    _timer = Timer(kBillboardInterval, _tick);
  }

  bool _mayAdvance() {
    final override = featuredMayAdvanceOverride;
    if (override != null) return override();
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    // The shell keeps its tabs built under the one on show.
    final tab = widget.tab;
    if (tab != null && Get.isRegistered<HomeScreenController>()) {
      final shell = Get.find<HomeScreenController>();
      final i = shell.currentIndex.value;
      if (i < 0 || i >= shell.tabs.length || shell.tabs[i] != tab) {
        return false;
      }
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.sizeOf(context).height;
    return top < screen && top + box.size.height > 0;
  }

  void _tick() {
    if (!mounted) return;
    if (_mayAdvance()) _go(1);
    _schedule();
  }

  void _go(int step) {
    final n = widget.items.length;
    if (n < 2) return;
    _show((_index + step) % n);
  }

  void _show(int index) {
    final n = widget.items.length;
    setState(() {
      _index = index < 0 ? index + n : index;
      _current = widget.keyOf(widget.items[_index]);
    });
    // A slide chosen by hand gets the full interval before the next move.
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final item = items[_index.clamp(0, items.length - 1)];
    final next = items.length > 1 ? items[(_index + 1) % items.length] : null;
    widget.onShow?.call(item, next);
    if (next != null) _warm(next);
    final still = MediaQuery.disableAnimationsOf(context);
    final card = GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -200) _go(1);
        if (v > 200) _go(-1);
      },
      // Only the card repaints while a slide changes.
      child: RepaintBoundary(
        child: AnimatedSwitcher(
          // The outgoing card stays for the whole change: its frame is the
          // backdrop the incoming art and text fade in over.
          duration: still ? Duration.zero : kSpotlightSlideDuration,
          reverseDuration: still ? Duration.zero : kSpotlightSlideDuration,
          // Each part applies its own interval and curve.
          switchInCurve: Curves.linear,
          switchOutCurve: Curves.linear,
          transitionBuilder: (child, animation) =>
              KiroSlideScope(animation: animation, child: child),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          child: widget.cardBuilder(context, item),
        ),
      ),
    );
    if (items.length < 2) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        card,
        SizedBox(height: widget.dotsGap),
        KiroPageDots(
          count: items.length,
          index: _index.clamp(0, items.length - 1),
          activeColor: widget.dotActive,
          inactiveColor: widget.dotInactive,
          onSelect: (i) {
            if (i != _index) _show(i);
          },
        ),
      ],
    );
  }
}

/// How long a spotlight slide takes to change: the art's crossfade over
/// [KiroTokens.surfaceEnter], the text following a beat behind.
const Duration kSpotlightSlideDuration = Duration(milliseconds: 300);

/// The art's share of a slide change: the first [KiroTokens.surfaceEnter].
const Interval _artInterval =
    Interval(0, 220 / 300, curve: KiroTokens.surfaceEnterCurve);

/// The text's share: starting 60 ms in, to the end.
const Interval _textInterval =
    Interval(60 / 300, 1, curve: KiroTokens.surfaceEnterCurve);

/// How far the incoming text rises as it fades in.
const double kSpotlightTextRise = 10;

/// The scale the incoming art settles from.
const double kSpotlightArtScale = 1.03;

/// The animation of the spotlight slide a card is (incoming: forward;
/// outgoing: reverse; on show: completed). Absent outside a
/// [KiroSpotlightRotator], where the parts below draw as they are.
class KiroSlideScope extends InheritedWidget {
  const KiroSlideScope(
      {super.key, required this.animation, required super.child});
  final Animation<double> animation;

  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KiroSlideScope>()?.animation;

  @override
  bool updateShouldNotify(KiroSlideScope oldWidget) =>
      oldWidget.animation != animation;
}

bool _outgoing(Animation<double> a) =>
    a.status == AnimationStatus.reverse ||
    a.status == AnimationStatus.dismissed;

enum _SlideRole { art, text, steady }

/// One part of a spotlight card, moving with its slide ([KiroSlideScope]):
///
/// * [KiroSlidePart.art] crossfades, the incoming art settling from
///   [kSpotlightArtScale] to 1;
/// * [KiroSlidePart.text] fades, the incoming text rising
///   [kSpotlightTextRise] dp into place; the outgoing text is gone by
///   half-way, so the two never read over each other;
/// * [KiroSlidePart.steady] (the buttons) does not move: the incoming
///   card's is there from the first frame and the outgoing card's hidden,
///   so the buttons never flicker.
class KiroSlidePart extends StatelessWidget {
  const KiroSlidePart.art({super.key, required this.child})
      : _role = _SlideRole.art;
  const KiroSlidePart.text({super.key, required this.child})
      : _role = _SlideRole.text;
  const KiroSlidePart.steady({super.key, required this.child})
      : _role = _SlideRole.steady;

  final Widget child;
  final _SlideRole _role;

  @override
  Widget build(BuildContext context) {
    final a = KiroSlideScope.of(context);
    if (a == null) return child;
    return AnimatedBuilder(
      animation: a,
      child: child,
      builder: (context, child) {
        final v = a.value;
        final out = _outgoing(a);
        switch (_role) {
          case _SlideRole.art:
            if (out) return Opacity(opacity: v, child: child);
            final t = _artInterval.transform(v);
            if (t >= 1) return child!;
            return Opacity(
              opacity: t,
              child: Transform.scale(
                scale: kSpotlightArtScale - (kSpotlightArtScale - 1) * t,
                child: child,
              ),
            );
          case _SlideRole.text:
            if (out) {
              return IgnorePointer(
                child: Opacity(
                    opacity: const Interval(0.5, 1).transform(v), child: child),
              );
            }
            final t = _textInterval.transform(v);
            if (t >= 1) return child!;
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, kSpotlightTextRise * (1 - t)),
                child: child,
              ),
            );
          case _SlideRole.steady:
            return IgnorePointer(
              ignoring: out,
              child: Opacity(opacity: out ? 0 : 1, child: child),
            );
        }
      },
    );
  }
}

/// A spotlight card's frame (fill, hairline, radius). While a slide changes
/// the outgoing card's frame is the one drawn, under both cards' art and
/// text, so the art crossfades over a steady frame instead of the incoming
/// frame covering the outgoing art.
class KiroSlideBackdrop extends StatefulWidget {
  const KiroSlideBackdrop({
    super.key,
    required this.decoration,
    required this.child,
    this.clip = Clip.none,
  });
  final BoxDecoration decoration;
  final Widget child;
  final Clip clip;

  @override
  State<KiroSlideBackdrop> createState() => _KiroSlideBackdropState();
}

class _KiroSlideBackdropState extends State<KiroSlideBackdrop> {
  Animation<double>? _a;

  void _onStatus(AnimationStatus _) {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final a = KiroSlideScope.of(context);
    if (a == _a) return;
    _a?.removeStatusListener(_onStatus);
    _a = a?..addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _a?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    final shown = a == null || a.status != AnimationStatus.forward;
    final d = widget.decoration;
    final r = d.borderRadius;
    final body = widget.clip == Clip.none || r == null
        ? widget.child
        : ClipRRect(
            borderRadius: r, clipBehavior: widget.clip, child: widget.child);
    // A DecoratedBox, not a Container: a bordered Container pads its child
    // by the border, and the card would be 2 dp off its designed size.
    return DecoratedBox(
      decoration: shown ? d : BoxDecoration(borderRadius: r),
      child: body,
    );
  }
}

/// Size of an inactive page dot; the active one is a pill [kDotActiveWidth]
/// wide.
const double kDotSize = 6;
const double kDotActiveWidth = 20;

/// How long a dot takes to grow into the pill (and back).
const Duration kDotDuration = Duration(milliseconds: 220);

/// The carousel's page dots, centred: the slide on show is an elongated pill
/// in `primary`, the others small `outline-variant` dots. Each dot is a
/// 24 dp tap target that goes to its slide, read as "Slide n of m".
class KiroPageDots extends StatelessWidget {
  const KiroPageDots({
    super.key = const ValueKey('featured-dots'),
    required this.count,
    required this.index,
    required this.onSelect,
    this.activeColor = KiroTokens.primary,
    this.inactiveColor = KiroTokens.outlineVariant,
  });

  final int count;
  final int index;
  final ValueChanged<int> onSelect;

  /// The pill's and the other dots' colours (the Manga tab's mock draws
  /// them `primary-container` on `surface-container-highest`).
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    final duration =
        MediaQuery.disableAnimationsOf(context) ? Duration.zero : kDotDuration;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          Semantics(
            button: true,
            selected: i == index,
            label: 'Slide ${i + 1} of $count',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelect(i),
              child: SizedBox(
                height: 24,
                child: Padding(
                  // 6 between dots; the padding widens the tap target too.
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Center(
                    child: AnimatedContainer(
                      key: ValueKey('featured-dot-$i'),
                      duration: duration,
                      curve: KiroTokens.surfaceEnterCurve,
                      width: i == index ? kDotActiveWidth : kDotSize,
                      height: kDotSize,
                      decoration: BoxDecoration(
                        color: i == index ? activeColor : inactiveColor,
                        borderRadius: KiroTokens.borderXs * 2,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Splits the card's inner width as the mock's 12-column grid does (12 px
/// gaps): 5 columns for the poster, 7 for the text.
({double poster, double text}) featuredColumns(double inner) {
  final col = (inner - 11 * KiroTokens.gutterMd) / 12;
  return (
    poster: 5 * col + 4 * KiroTokens.gutterMd,
    text: 7 * col + 6 * KiroTokens.gutterMd,
  );
}

/// The fixed parts of the card's text column at a text scale: the tag row
/// (one label-sm line in a tag) and the block that holds two title lines and
/// three synopsis lines. Every slide reserves the same room, whatever its
/// title and synopsis, so the card never changes height between slides.
({double tagRow, double block}) featuredTextMetrics(TextScaler scaler) =>
    _metrics[scaler] ??= (
      tagRow: _lines(KiroText.labelSm, 1, scaler) + 2 * 2 + 2,
      block: _lines(KiroText.headlineLg, 2, scaler) +
          KiroTokens.gutterXs +
          _lines(KiroText.bodySm, 3, scaler),
    );

final Map<TextScaler, ({double tagRow, double block})> _metrics = {};

double _lines(TextStyle style, int n, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: List.filled(n, 'Ag').join('\n'), style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: n,
  )..layout();
  final h = painter.height;
  painter.dispose();
  return h;
}

/// A fixed-height slot whose content is laid out from the top and never
/// overflows it.
class _Slot extends StatelessWidget {
  const _Slot({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: 0,
          maxHeight: double.infinity,
          child: child,
        ),
      ),
    );
  }
}

/// The text column's layout, shared by the card and its skeleton: the tag
/// row, the title and synopsis block, then the actions at the bottom.
class _TextColumn extends StatelessWidget {
  const _TextColumn({
    required this.tagRow,
    required this.block,
    required this.actions,
    this.onTap,
  });
  final Widget tagRow;
  final Widget block;
  final Widget actions;

  /// For a tap on the tag row, the title or the synopsis.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final m = featuredTextMetrics(MediaQuery.textScalerOf(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        KiroSlidePart.text(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Slot(height: m.tagRow, child: tagRow),
                const SizedBox(height: KiroTokens.gutterXs),
                _Slot(height: m.block, child: block),
              ],
            ),
          ),
        ),
        const SizedBox(height: KiroTokens.gutterMd),
        // The buttons hold still while the slide changes.
        KiroSlidePart.steady(child: actions),
      ],
    );
  }
}

class _CardFrame extends StatelessWidget {
  const _CardFrame({required this.poster, required this.text});
  final Widget poster;
  final Widget text;

  @override
  Widget build(BuildContext context) {
    return KiroSlideBackdrop(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(KiroTokens.gutterMd + 1),
        child: LayoutBuilder(builder: (context, constraints) {
          final cols = featuredColumns(constraints.maxWidth);
          // The design's 3:4 poster box, the same on every slide; the art
          // is cropped into it (BoxFit.cover), never the box to the art.
          final posterHeight = cols.poster * 4 / 3;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    key: const ValueKey('featured-poster'),
                    width: cols.poster,
                    height: posterHeight,
                    child: poster,
                  ),
                ),
                const SizedBox(width: KiroTokens.gutterMd),
                SizedBox(width: cols.text, child: text),
              ],
            ),
          );
        }),
      ),
    );
  }
}

/// The poster box: radius 6, hairline, `surface-container-high` under the art.
class _PosterBox extends StatelessWidget {
  const _PosterBox({this.url = '', this.width = 0});
  final String url;
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainerHigh,
        borderRadius: KiroTokens.borderSm,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (url.isNotEmpty)
            Positioned.fill(
              child: Image(
                image: ResizeImage.resizeIfNeeded(
                  context.cacheWidthFor(width).clamp(1, 1440),
                  null,
                  CachedNetworkImageProvider(url),
                ),
                fit: BoxFit.cover,
                // object-top
                alignment: Alignment.topCenter,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
        ],
      ),
    );
  }
}

/// One featured title on the split card.
class KiroFeaturedCard extends StatelessWidget {
  const KiroFeaturedCard({super.key, required this.item, required this.facts});
  final SmallAnimeDetail item;
  final TitleFactsCache facts;

  /// Warms the image cache with [item]'s art at the size a card [width]
  /// wide decodes it: the detail poster when already known, and the
  /// listing's art.
  static void precacheArt(BuildContext context, SmallAnimeDetail item,
      TitleFactsCache facts, double width) {
    final poster =
        featuredColumns(width - 2 * (KiroTokens.gutterMd + 1)).poster;
    final decode = context.cacheWidthFor(poster).clamp(1, 1440);
    for (final url in {facts[item.detailUrl]?.poster ?? '', item.imageUrl}) {
      if (url.isEmpty) continue;
      precacheImage(
        ResizeImage.resizeIfNeeded(
            decode, null, CachedNetworkImageProvider(url)),
        context,
        onError: (_, __) {},
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final f = facts[item.detailUrl];
      final pending = facts.pending(item.detailUrl);
      // The detail page's poster once known; the listing's art (a banner,
      // for Sub/Dub) only when there will be none.
      final url = (f?.poster.isNotEmpty ?? false)
          ? f!.poster
          : (pending ? '' : item.imageUrl);
      final meta = featuredMeta(item, f);
      final synopsis = f?.synopsis ?? '';
      return LayoutBuilder(builder: (context, constraints) {
        final posterWidth = featuredColumns(
                constraints.maxWidth - 2 * (KiroTokens.gutterMd + 1))
            .poster;
        return _CardFrame(
          poster: GestureDetector(
            onTap: () => openAnimeDetail(item),
            child: Semantics(
              image: true,
              label: '${item.title} poster',
              child: KiroSlidePart.art(
                  child: _PosterBox(url: url, width: posterWidth)),
            ),
          ),
          text: _TextColumn(
            onTap: () => openAnimeDetail(item),
            tagRow: Row(
              children: [
                KiroTag(
                  label: LanguageBadge.labelOf(catalogueOfItem(item)),
                  fill: KiroTokens.surfaceContainerHigh,
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(width: KiroTokens.gutterXs),
                  Flexible(
                    child: Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.labelSm.copyWith(
                        color: KiroTokens.onSurfaceVariant,
                        fontFeatures: KiroText.tabular,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            block: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: KiroText.headlineLg,
                ),
                if (synopsis.isNotEmpty) ...[
                  const SizedBox(height: KiroTokens.gutterXs),
                  Text(
                    synopsis,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.bodySm
                        .copyWith(color: KiroTokens.onSurfaceVariant),
                  ),
                ] else if (pending) ...[
                  const SizedBox(height: KiroTokens.gutterXs),
                  const _SynopsisSkeleton(),
                ],
              ],
            ),
            actions: _FeaturedActions(item: item),
          ),
        );
      });
    });
  }
}

class _SynopsisSkeleton extends StatelessWidget {
  const _SynopsisSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      key: ValueKey('featured-synopsis-skeleton'),
      mainAxisSize: MainAxisSize.min,
      children: [
        KiroTextSkeleton(lineHeight: 16),
        KiroTextSkeleton(lineHeight: 16),
        KiroTextSkeleton(lineHeight: 16, widthFactor: 0.6),
      ],
    );
  }
}

/// Play (opens the title's watch flow, "Continue" once it is in the
/// history) and List (the favourites toggle; "Saved" with a tick when on).
class _FeaturedActions extends StatelessWidget {
  const _FeaturedActions({required this.item});
  final SmallAnimeDetail item;

  @override
  Widget build(BuildContext context) {
    final storage = Get.find<LocalStorageService>();
    return Obx(() {
      // Read so both labels follow changes made elsewhere.
      storage.myWatchedHistoryList.length;
      storage.myAnimeList.length;
      final saved = storage.isAnimeInMyList(item);
      return Row(
        children: [
          Expanded(
            child: KiroButton(
              key: const ValueKey('featured-play'),
              label: playLabel(item),
              icon: Icons.play_arrow,
              expand: true,
              onPressed: () => openWatchDirect(item),
            ),
          ),
          const SizedBox(width: KiroTokens.gutterSm),
          KiroButton(
            key: const ValueKey('featured-list'),
            primary: false,
            label: saved ? 'Saved' : 'List',
            icon: saved ? Icons.check : Icons.add,
            semanticLabel: saved
                ? 'Remove ${item.title} from My List'
                : 'Add ${item.title} to My List',
            onPressed: () => storage.toggleFavorite(item),
          ),
        ],
      );
    });
  }
}

/// The featured card while the first spotlight list is on its way: the same
/// frame with the poster, the lines and the two buttons as blocks.
class KiroFeaturedSkeleton extends StatelessWidget {
  const KiroFeaturedSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const _CardFrame(
      poster: KiroSkeleton(
        key: ValueKey('featured-skeleton'),
        border: false,
      ),
      text: _TextColumn(
        tagRow: KiroTextSkeleton(lineHeight: 20, widthFactor: 0.5),
        block: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            KiroTextSkeleton(lineHeight: 28, widthFactor: 0.85),
            SizedBox(height: KiroTokens.gutterXs),
            KiroTextSkeleton(lineHeight: 16),
            KiroTextSkeleton(lineHeight: 16),
            KiroTextSkeleton(lineHeight: 16, widthFactor: 0.6),
          ],
        ),
        actions: SizedBox(
          height: 44,
          child: Row(
            children: [
              Expanded(
                child: Center(
                  child: KiroSkeleton(
                      width: double.infinity, height: 34, border: false),
                ),
              ),
              SizedBox(width: KiroTokens.gutterSm),
              Center(child: KiroSkeleton(width: 72, height: 34, border: false)),
            ],
          ),
        ),
      ),
    );
  }
}
