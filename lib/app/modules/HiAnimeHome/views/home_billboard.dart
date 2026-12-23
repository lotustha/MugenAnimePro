import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// How long one featured title stays up before the next slides in.
const kBillboardInterval = Duration(seconds: 7);

/// Most titles the billboard cycles through.
const kBillboardMax = 10;

/// Gap between the card and the screen edges.
const double _kInset = 16;

/// Widest the card gets: portrait key art cropped to a tablet-wide card turns
/// into an unreadable strip, so on large windows the card is centred instead.
const double _kMaxCardWidth = 640;

/// Height of the dot row under the card.
const double _kDotsHeight = 26;

/// Height of the card for a card [width] on a screen [screenHeight] tall:
/// poster-shaped (width × 1.32) but never more than 62% of the screen, so the
/// first row still shows above the fold. Never zero or non-finite (a 0×0
/// window on a cold start).
double billboardCardHeight(double width, double screenHeight) {
  if (!width.isFinite || width <= 0) return 420;
  final byWidth = width * 1.32;
  if (!screenHeight.isFinite || screenHeight <= 0) return byWidth;
  return math.max(240.0, math.min(byWidth, screenHeight * 0.62));
}

// ── The tablet card ─────────────────────────────────────────────────────────
//
// The catalogue only has portrait posters, and one stretched across a tablet
// is a blurred, cropped strip. So there the billboard is a card on `surface`:
// what the title is and what to do with it at the leading side, the poster
// sharp and in its own shape at the trailing side, the dots inside.

/// Height of the tablet card at the usual text sizes.
const double _kTabletCardHeight = 360;

/// Narrowest the tablet card is drawn. Under this (a window still being
/// sized) the poster card is drawn instead, which copes with any width.
const double _kTabletCardMinWidth = 360;

/// Air under the tablet card: its dots are inside it.
const double _kTabletCardGap = 12;

/// Between the tablet card's edge and its text, and its text and its poster.
const double _kTabletCardPad = 24;

/// Between the tablet card's edge and its poster.
const double _kTabletPosterInset = 16;

/// Width / height of the tablet card's poster.
const double _kTabletPosterAspect = 2 / 3;

/// Most of a tablet card's width its poster takes, so the text keeps the
/// larger side of a narrow card (a small tablet beside the shell's rail).
const double _kTabletPosterShare = 0.38;

/// The dot row at the foot of the tablet card's text side, and the space
/// kept clear between it and the buttons.
const double _kTabletDotsHeight = 6;
const double _kTabletDotsGap = 16;

/// Gaps of the tablet card's text side: under the badge, over the facts
/// line, over the buttons and between them.
const double _kTabletBadgeGap = 10;
const double _kTabletFactsGap = 6;
const double _kTabletActionsGap = 20;
const double _kTabletButtonGap = 10;

/// Widest the two buttons get side by side, and one over the other.
const double _kTabletActionsWidth = 440;
const double _kTabletStackedWidth = 280;

/// What a button needs beside its label (side padding, icon, gap), and the
/// width of the longest label it takes ("In My List") at 15 px, a little
/// over. Side by side only when both fit whole.
const double _kButtonChrome = 74;
const double _kButtonLabel = 72;

/// The tablet card's facts line.
final TextStyle _kTabletFactsStyle =
    kLabelStyle.copyWith(color: AppColors.textMuted);

/// Height of a button of the kit at the system text size.
double _buttonHeight(TextScaler scaler) =>
    math.max(48.0, scaler.scale(15) * 1.5);

/// Height of the tablet card: 360, or as much more as its text needs at a
/// large system text size, so nothing on it is cut or pushed off.
///
/// Counted for the tallest the text side gets (the badge, a two-line title,
/// the facts line, the two buttons one over the other), so the card is one
/// height whatever title is on it.
double tabletBillboardHeight(TextScaler scaler) {
  // The badge is one 10.5 px line at 1.25, inside 2 + 2 of its own.
  final badge = scaler.scale(10.5) * 1.25 + 4;
  final title =
      scaler.scale(kDisplayStyle.fontSize!) * kDisplayStyle.height! * 2;
  final facts = scaler.scale(_kTabletFactsStyle.fontSize!) *
      _kTabletFactsStyle.height!;
  final needed = _kTabletCardPad +
      badge +
      _kTabletBadgeGap +
      title +
      _kTabletFactsGap +
      facts +
      _kTabletActionsGap +
      _buttonHeight(scaler) * 2 +
      _kTabletButtonGap +
      _kTabletDotsGap +
      _kTabletDotsHeight +
      _kTabletCardPad;
  return math.max(_kTabletCardHeight, needed.ceilToDouble());
}

/// The poster box of a tablet card [cardWidth] by [cardHeight]: 2:3 and as
/// tall as the card allows, but never more than [_kTabletPosterShare] of its
/// width.
Size _tabletPosterSize(double cardWidth, double cardHeight) {
  final height = cardHeight - _kTabletPosterInset * 2;
  final widest = cardWidth * _kTabletPosterShare;
  if (height * _kTabletPosterAspect <= widest) {
    return Size(height * _kTabletPosterAspect, height);
  }
  return Size(widest, widest / _kTabletPosterAspect);
}

/// Whether any of the billboard is still below the header, for a page
/// scrolled [scrollOffset] with [above] px of content between the header and
/// the billboard (whose own extent is [height]). The header covers the top of
/// the viewport, so the billboard has left view once the offset passes it.
bool billboardOnScreen({
  required double scrollOffset,
  required double above,
  required double height,
}) =>
    !scrollOffset.isFinite || scrollOffset < above + height;

/// "TV  ·  24 eps  ·  13+" -- only the parts the listing actually carries.
String spotlightMeta(SmallAnimeDetail a) {
  final parts = <String>[];
  final type = a.type?.trim() ?? '';
  if (type.isNotEmpty) parts.add(capitaliseType(type));
  final eps = a.episodeCount ?? (a.subCount > 0 ? a.subCount : null);
  if (eps != null && eps > 0) parts.add(eps == 1 ? '1 ep' : '$eps eps');
  final duration = a.duration?.trim() ?? '';
  if (duration.isNotEmpty && type.toLowerCase() == 'movie') {
    parts.add(duration);
  }
  final age = a.ageRating?.trim() ?? '';
  if (age.isNotEmpty) parts.add(age);
  return parts.join('  ·  ');
}

/// Test seam: replaces [openAnimeDetail]'s navigation (the real detail page
/// reaches the network on construction).
@visibleForTesting
void Function(SmallAnimeDetail item)? openAnimeDetailOverride;

/// Opens [item]'s detail page. Shared by the billboard and the poster rows.
void openAnimeDetail(SmallAnimeDetail item) {
  final override = openAnimeDetailOverride;
  if (override != null) return override(item);
  Get.to(
    () => AnimeDetailView(),
    binding: AnimeDetailBinding(),
    arguments: item,
  );
}

/// The top of Home: one featured title at a time on an inset poster card,
/// with Play and My List, swipeable, auto-advancing, and a dot row below.
///
/// On a tablet the card is laid out for its width instead (see "The tablet
/// card" above). Only the card differs: the page view, its controller, the
/// timer and the order of the titles are the same ones, so turning the
/// tablet keeps the title that was showing.
class HomeBillboard extends StatefulWidget {
  const HomeBillboard({
    super.key,
    required this.items,
    required this.showBadges,
    this.onScreen,
  });

  final List<SmallAnimeDetail> items;

  /// Whether the card is in view. Auto-advance is paused while this is false:
  /// nobody sees it, and a moving page view off-screen is wasted frames.
  /// Null means always on screen.
  final ValueListenable<bool>? onScreen;

  /// Show the language badge above the title (the `All` filter).
  final bool showBadges;

  @override
  State<HomeBillboard> createState() => _HomeBillboardState();
}

class _HomeBillboardState extends State<HomeBillboard> {
  PageController _pages = PageController(keepPage: false);

  /// Bumped whenever [_pages] is replaced, so the PageView is rebuilt fresh
  /// on its new initial page instead of absorbing the old scroll offset.
  int _generation = 0;
  int _index = 0;

  /// The title on screen, by detail URL: what a late catalogue must not move.
  String? _currentUrl;
  Timer? _auto;
  bool _held = false;

  List<SmallAnimeDetail> get _items =>
      widget.items.take(kBillboardMax).toList(growable: false);

  @override
  void initState() {
    super.initState();
    final items = _items;
    if (items.isNotEmpty) _currentUrl = items.first.detailUrl;
    widget.onScreen?.addListener(_onVisibility);
    _schedule();
  }

  bool get _visible => widget.onScreen?.value ?? true;

  void _onVisibility() {
    if (_visible) {
      if (!(_auto?.isActive ?? false)) _schedule();
    } else {
      _auto?.cancel();
    }
  }

  @override
  void didUpdateWidget(covariant HomeBillboard old) {
    super.didUpdateWidget(old);
    if (old.onScreen != widget.onScreen) {
      old.onScreen?.removeListener(_onVisibility);
      widget.onScreen?.addListener(_onVisibility);
    }
    final items = _items;
    if (items.isEmpty) {
      _index = 0;
      _currentUrl = null;
      _auto?.cancel();
      return;
    }
    // Keep the title the user is looking at when the list changes around it
    // (a late catalogue interleaves into All); start over only when it left.
    final kept = _currentUrl == null
        ? -1
        : items.indexWhere((i) => i.detailUrl == _currentUrl);
    final target = kept < 0 ? 0 : kept;
    final shown = _pages.hasClients && _pages.positions.length == 1
        ? (_pages.page ?? _index.toDouble()).round()
        : _pages.initialPage;
    final moved = target != shown;
    if (moved) _replaceController(target);
    _index = target;
    _currentUrl = items[target].detailUrl;
    if (moved || !(_auto?.isActive ?? false)) _schedule();
  }

  void _replaceController(int page) {
    final old = _pages;
    // keepPage: false, or an ancestor PageStorage restores the stale page
    // over initialPage and the old title flashes back.
    _pages = PageController(initialPage: page, keepPage: false);
    _generation++;
    // The old PageView still holds it until this frame unmounts it.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _schedule() {
    _auto?.cancel();
    if (_held || !_visible || _items.length < 2) return;
    _auto = Timer(kBillboardInterval, _advance);
  }

  void _advance() {
    if (!mounted) return;
    final n = _items.length;
    if (n < 2) return;
    // No page view this frame (a zero-width pass, a controller swap): try
    // again next interval rather than letting auto-advance die.
    if (!_pages.hasClients) return _schedule();
    _pages.animateToPage(
      (_index + 1) % n,
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeInOutCubic,
    );
  }

  void _onPage(int i) {
    final items = _items;
    if (i < 0 || i >= items.length) return;
    setState(() {
      _index = i;
      _currentUrl = items[i].detailUrl;
    });
    _schedule();
  }

  void _hold(bool down) {
    _held = down;
    if (down) {
      _auto?.cancel();
    } else {
      _schedule();
    }
  }

  /// The art last asked for by [_warmNext], as `width|url`.
  String? _warmed;

  /// Asks for the key art of the title after [index] while this one rests.
  ///
  /// The next slide is first built when it starts to slide in, so without
  /// this its art was read and decoded during the slide and the card came in
  /// as an empty box. Asked for under the slide's own key, it is decoded once
  /// and the slide finds it in the image cache.
  void _warmNext(List<SmallAnimeDetail> items, int index, int artWidth) {
    if (items.length < 2) return;
    final url = items[(index + 1) % items.length].imageUrl;
    if (url.isEmpty) return;
    final key = '$artWidth|$url';
    if (key == _warmed) return;
    _warmed = key;
    // After the frame: this is called while the card is being laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A failed load is the slide's to show (its own image asks again).
      precacheImage(_artProvider(url, artWidth), context, onError: (_, __) {});
    });
  }

  @override
  void dispose() {
    widget.onScreen?.removeListener(_onVisibility);
    _auto?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      // A zero-width pass (no window metrics yet) must not reach the page
      // view -- see canLayoutCarousel.
      if (!canLayoutCarousel(constraints)) {
        return const SizedBox(height: 420 + _kDotsHeight);
      }
      // The tablet card, from the width this is given: inside the shell
      // that is the pane beside the rail, not the window.
      final tabletWidth = constraints.maxWidth - kPageGutterTablet * 2;
      final tablet = context.isTabletUi && tabletWidth >= _kTabletCardMinWidth;
      final cardWidth = tablet
          ? tabletWidth
          : math.min(constraints.maxWidth - _kInset * 2, _kMaxCardWidth);
      if (cardWidth <= 0) {
        return const SizedBox(height: 420 + _kDotsHeight);
      }
      final cardHeight = tablet
          ? tabletBillboardHeight(scaler)
          : billboardCardHeight(cardWidth, screenHeight);
      final poster =
          tablet ? _tabletPosterSize(cardWidth, cardHeight) : Size.zero;
      // The width the art is drawn at (the card's, or on a tablet the poster
      // box's); decoding larger buys nothing. Worked out once, so the slide
      // and the warm-up of the next one share a decoded image.
      final artWidth = context
          .cacheWidthFor(tablet ? poster.width : cardWidth)
          .clamp(300, 1440);
      final items = _items;
      final index = items.isEmpty ? 0 : math.min(_index, items.length - 1);
      _warmNext(items, index, artWidth);

      final Widget pages = items.isEmpty
          ? (tablet ? _TabletPlaceholder(poster: poster) : const _Placeholder())
          : Listener(
              onPointerDown: (_) => _hold(true),
              onPointerUp: (_) => _hold(false),
              onPointerCancel: (_) => _hold(false),
              child: PageView.builder(
                key: ValueKey(_generation),
                controller: _pages,
                itemCount: items.length,
                onPageChanged: _onPage,
                itemBuilder: (context, i) => tablet
                    ? _TabletSlide(
                        item: items[i],
                        artWidth: artWidth,
                        showBadge: widget.showBadges,
                        poster: poster,
                      )
                    : _Slide(
                        item: items[i],
                        artWidth: artWidth,
                        showBadge: widget.showBadges,
                      ),
              ),
            );
      final dots =
          items.length > 1 ? _Dots(count: items.length, index: index) : null;

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: SizedBox(
              width: cardWidth,
              height: cardHeight,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tablet ? kCardRadius : 14),
                child: tablet ? _tabletCard(pages, items.length, index) : pages,
              ),
            ),
          ),
          if (tablet)
            const SizedBox(height: _kTabletCardGap)
          else
            SizedBox(height: _kDotsHeight, child: dots),
        ],
      );
    });
  }

  /// The tablet card around its [pages]: the `surface` they slide over, and
  /// the dots at the foot of the text side. The dots are on the card, not on
  /// a slide, so they stay put while the titles slide past them.
  Widget _tabletCard(Widget pages, int count, int index) {
    return ColoredBox(
      color: AppColors.surface,
      child: Stack(
        fit: StackFit.expand,
        children: [
          pages,
          if (count > 1)
            PositionedDirectional(
              // Each dot brings 3 of its own at either side.
              start: _kTabletCardPad - 3,
              bottom: _kTabletCardPad,
              child: IgnorePointer(
                child: _Dots(count: count, index: index, centred: false),
              ),
            ),
        ],
      ),
    );
  }
}

/// One title: artwork, the bottom gradient, and its text and buttons. The text
/// lives on the page (not over the PageView) so swiping anywhere on the card
/// works and the info slides with its art.
class _Slide extends StatelessWidget {
  const _Slide({
    required this.item,
    required this.artWidth,
    required this.showBadge,
  });

  final SmallAnimeDetail item;

  /// Width in physical pixels the key art is decoded at.
  final int artWidth;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    // By the window, as it was before tablets had a card of their own
    // ([_TabletSlide]): this is the phone's slide.
    final wide = context.isTabletLayout;
    final meta = spotlightMeta(item);
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onTap: () => openAnimeDetail(item),
          child: _Artwork(url: item.imageUrl, artWidth: artWidth),
        ),
        // Bottom 55% fades to black so the text reads on any art (a scrim over
        // key art, so black and not a surface token).
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [0, 0.45, 0.7, 1],
                colors: [
                  Color(0x00000000),
                  Color(0x00000000),
                  Color(0xB3000000),
                  Color(0xF2000000),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showBadge) ...[
                LanguageBadge(catalogueOfItem(item)),
                const SizedBox(height: 10),
              ],
              Text(
                item.title,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: kDisplayFont,
                  color: AppColors.text,
                  fontSize: wide ? 30 : 26,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  meta,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Mulish',
                    color: AppColors.textMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: HomePlayAction(item: item)),
                  const SizedBox(width: 10),
                  Expanded(child: HomeMyListButton(item: item)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// What [_Artwork]'s `CachedNetworkImage` resolves for [url] decoded
/// [artWidth] wide (octo_image wraps the provider in the same `ResizeImage`),
/// so warming it fills the cache entry the slide reads.
ImageProvider _artProvider(String url, int artWidth) =>
    ResizeImage.resizeIfNeeded(artWidth, null, CachedNetworkImageProvider(url));

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.url,
    required this.artWidth,
    this.alignment = const Alignment(0, -0.3),
    this.fill = AppColors.surface,
  });
  final String url;
  final int artWidth;

  /// Which part of the art is kept when its box is another shape: a little
  /// above the middle on the phone card, where faces are.
  final Alignment alignment;

  /// What stands in its place until it loads, and when it cannot.
  final Color fill;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return ColoredBox(color: fill);
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      alignment: alignment,
      // Same url and width as [_artProvider], or the warm-up decodes a copy.
      memCacheWidth: artWidth,
      placeholder: (_, __) => ColoredBox(color: fill),
      errorWidget: (_, __, ___) => ColoredBox(color: fill),
    );
  }
}

/// One title on the tablet card: its badge, title, facts line and the two
/// actions at the leading side, its poster at the trailing side. Like the
/// phone slide, the whole of it opens the title.
class _TabletSlide extends StatelessWidget {
  const _TabletSlide({
    required this.item,
    required this.artWidth,
    required this.showBadge,
    required this.poster,
  });

  final SmallAnimeDetail item;

  /// Width in physical pixels the poster is decoded at.
  final int artWidth;
  final bool showBadge;

  /// Size of the poster box.
  final Size poster;

  @override
  Widget build(BuildContext context) {
    final meta = spotlightMeta(item);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => openAnimeDetail(item),
      child: _TabletCardLayout(
        poster: poster,
        art: _Artwork(
          url: item.imageUrl,
          artWidth: artWidth,
          alignment: Alignment.center,
          // On `surface` here, so an empty box has to be a step lighter.
          fill: AppColors.surfaceElevated,
        ),
        children: [
          if (showBadge) ...[
            LanguageBadge(catalogueOfItem(item)),
            const SizedBox(height: _kTabletBadgeGap),
          ],
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: kDisplayStyle,
          ),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: _kTabletFactsGap),
            Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _kTabletFactsStyle,
            ),
          ],
          const SizedBox(height: _kTabletActionsGap),
          _TabletActions(item: item),
        ],
      ),
    );
  }
}

/// The two sides of the tablet card: [children] in a column at the leading
/// side, centred in the height above the dots, and [art] in the 2:3 poster
/// box at the trailing side.
class _TabletCardLayout extends StatelessWidget {
  const _TabletCardLayout({
    required this.poster,
    required this.art,
    required this.children,
  });

  final Size poster;
  final Widget art;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              _kTabletCardPad,
              _kTabletCardPad,
              _kTabletCardPad,
              // The dots sit under the text, on the card.
              _kTabletCardPad + _kTabletDotsHeight + _kTabletDotsGap,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
        Padding(
          padding:
              const EdgeInsetsDirectional.only(end: _kTabletPosterInset),
          child: Center(
            child: SizedBox(
              width: poster.width,
              height: poster.height,
              child: AspectRatio(
                aspectRatio: _kTabletPosterAspect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kPosterRadius),
                  child: art,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Play and My List on the tablet card: side by side when both fit with
/// their longest labels whole, one over the other when they would not (a
/// narrow card, a large system text size).
class _TabletActions extends StatelessWidget {
  const _TabletActions({required this.item});
  final SmallAnimeDetail item;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final play = HomePlayAction(item: item);
    final list = HomeMyListButton(item: item);
    return LayoutBuilder(builder: (context, constraints) {
      final width = math.min(constraints.maxWidth, _kTabletActionsWidth);
      final each = (width - _kTabletButtonGap) / 2;
      if (each >= _kButtonChrome + scaler.scale(_kButtonLabel)) {
        return SizedBox(
          width: width,
          child: Row(
            children: [
              Expanded(child: play),
              const SizedBox(width: _kTabletButtonGap),
              Expanded(child: list),
            ],
          ),
        );
      }
      return SizedBox(
        width: math.min(
            constraints.maxWidth, scaler.scale(_kTabletStackedWidth)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            play,
            const SizedBox(height: _kTabletButtonGap),
            list,
          ],
        ),
      );
    });
  }
}

/// White-filled primary action (the wired one is `HomePlayAction`).
class HomePlayButton extends StatelessWidget {
  const HomePlayButton(
      {super.key, required this.onPressed, this.label = 'Play'});
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    return PrimaryButton(
      label: label,
      onPressed: onPressed,
      icon: Icons.play_arrow_rounded,
      iconSize: 26,
    );
  }
}

/// Translucent add/remove-favourite button.
class HomeMyListButton extends StatelessWidget {
  const HomeMyListButton({super.key, required this.item});
  final SmallAnimeDetail item;

  @override
  Widget build(BuildContext context) {
    final storage = Get.find<LocalStorageService>();
    return Obx(() {
      // Read the list so the button follows changes made elsewhere.
      storage.myAnimeList.length;
      final saved = storage.isAnimeInMyList(item);
      return SecondaryButton(
        onPressed: () => storage.toggleFavorite(item),
        icon: saved ? Icons.check_rounded : Icons.add_rounded,
        label: saved ? 'In My List' : 'My List',
      );
    });
  }
}

/// Position dots: the current one is a short off-white bar, the rest faint
/// dots. They sit under the card, on the page.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, this.centred = true});
  final int count;
  final int index;

  /// Centred across the width given (under the phone card), or only as wide
  /// as the dots (at the foot of the tablet card's text side).
  final bool centred;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Title ${index + 1} of $count',
      child: Row(
        mainAxisSize: centred ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index
                    ? AppColors.text
                    : AppColors.text.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// Holds the card's shape while the first listing loads, so nothing reflows
/// when it lands. Static on purpose (no shimmer).
class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(6),
          ),
        );
    return ColoredBox(
      color: AppColors.surface,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            bar(200, 26),
            const SizedBox(height: 8),
            bar(130, 14),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: bar(double.infinity, 44)),
              const SizedBox(width: 10),
              Expanded(child: bar(double.infinity, 44)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// [_Placeholder] in the tablet card's shape: bars where the text will be,
/// an empty box where the poster will be.
class _TabletPlaceholder extends StatelessWidget {
  const _TabletPlaceholder({required this.poster});
  final Size poster;

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(6),
          ),
        );
    return _TabletCardLayout(
      poster: poster,
      art: const ColoredBox(color: AppColors.surfaceElevated),
      children: [
        bar(240, 30),
        const SizedBox(height: 12),
        bar(150, 14),
        const SizedBox(height: _kTabletActionsGap),
        bar(_kTabletStackedWidth, 48),
      ],
    );
  }
}
