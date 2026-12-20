import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shimmer/shimmer.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

// The moving parts of the article page: the picture that flies in from the
// list, the pieces that rise as the page opens, the reading line, the
// skeleton that stands for a body on its way, and a press that gives.
//
// None of them runs while the page is at rest with its content up: the
// entrance plays once and stops, the skeleton's shimmer goes with the
// skeleton, and the rest only move with a finger.

/// A cross-fade between two states of the page: the kit's `surfaceEnter`.
const Duration kArticleCrossFade = KiroTokens.surfaceEnter;

/// How long an article's picture takes to fade in once it is decoded.
const Duration kArticlePictureFade = Duration(milliseconds: 240);

/// The clip of the article's pictures.
const BorderRadius kArticlePictureRadius =
    BorderRadius.all(Radius.circular(12));

/// A news picture that flies between its card in the list and the article.
///
/// It wraps the picture alone. The clip stays where it was, around it, so
/// nothing about either page changes at rest; in flight the picture is
/// clipped to a radius that goes from the card's [radius] to the article's,
/// so its corners do not pop at either end.
///
/// In flight it is the card's picture (decoded already, so there at once)
/// with the article's over it (the larger decode, as soon as it is ready):
/// going in it sharpens as it grows, coming back it is still sharp as it
/// shrinks. A card's [overlay] (the lead story's gradient) fades off it on
/// the way in and back on to it on the way out.
///
/// With animations off in the system it does not fly at all.
class NewsPictureHero extends StatelessWidget {
  const NewsPictureHero({
    super.key,
    required this.tag,
    required this.radius,
    required this.child,
    this.flight,
    this.overlay,
    this.enabled = true,
  });

  /// `newsHeroTag` of the post.
  final Object tag;

  /// The clip this picture has on its own page.
  final BorderRadius radius;

  /// The picture. It fills the box it is given.
  final Widget child;

  /// What the article flies instead of [child]: its picture with nothing
  /// behind it, so the card's shows through until it is decoded. Null flies
  /// [child].
  final Widget? flight;

  /// What its page draws over the picture, to carry along in flight.
  final Widget? overlay;

  /// False where the picture is not where a flight would start or end: the
  /// article scrolled away from its top.
  final bool enabled;

  static Widget _shuttle(
    BuildContext flight,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    // The article is the page pushed over the list: where a push goes to,
    // and where a pop comes from. The animation is 0 at the list either way.
    final push = direction == HeroFlightDirection.push;
    final card =
        (push ? from : to).findAncestorWidgetOfExactType<NewsPictureHero>();
    final article =
        (push ? to : from).findAncestorWidgetOfExactType<NewsPictureHero>();
    if (card == null || article == null) return (to.widget as Hero).child;
    final radius = BorderRadiusTween(begin: card.radius, end: article.radius);
    final overlay = card.overlay;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value.clamp(0.0, 1.0);
        return ClipRRect(
          borderRadius: radius.transform(t)!,
          child: Stack(
            fit: StackFit.expand,
            children: [
              card.child,
              article.flight ?? article.child,
              if (overlay != null) Opacity(opacity: 1 - t, child: overlay),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return HeroMode(
      enabled: enabled && !MediaQuery.disableAnimationsOf(context),
      child: Hero(
        tag: tag,
        // Straight there: the page under it slides in a straight line too.
        createRectTween: (begin, end) => RectTween(begin: begin, end: end),
        flightShuttleBuilder: _shuttle,
        child: child,
      ),
    );
  }
}

/// The article's opening: its headline, meta line, summary and first few
/// blocks each rise [rise] dp and fade in, one [step] after the other.
///
/// One controller for the page, played once ([play]); every piece is a
/// slice of it. A piece built after it has finished (the body of a slow
/// answer) is simply there.
class ArticleEntrance {
  ArticleEntrance({required TickerProvider vsync})
      : controller = AnimationController(vsync: vsync, duration: total) {
    final whole = total.inMicroseconds;
    _pieces = [
      for (var i = 0; i < pieces; i++)
        CurvedAnimation(
          parent: controller,
          curve: Interval(
            step.inMicroseconds * i / whole,
            (step.inMicroseconds * i + each.inMicroseconds) / whole,
            curve: Curves.easeOutCubic,
          ),
        ),
    ];
  }

  static const Duration step = Duration(milliseconds: 40);
  static const Duration each = Duration(milliseconds: 300);
  static const double rise = 12;

  static const int headline = 0;
  static const int meta = 1;
  static const int summary = 2;

  /// The body's first [blocks] blocks follow the summary.
  static const int firstBlock = 3;
  static const int blocks = 4;
  static const int pieces = firstBlock + blocks;

  /// From the first piece starting to the last one landing.
  static final Duration total = each + step * (pieces - 1);

  final AnimationController controller;
  late final List<CurvedAnimation> _pieces;
  bool _played = false;

  /// Whether [play] has been called.
  bool get played => _played;

  /// 0 to 1 for piece [index].
  Animation<double> piece(int index) => _pieces[index];

  /// The animation of the body's block [index], or null past the first
  /// [blocks]: those are below the fold, or near enough.
  Animation<double>? block(int index) =>
      index >= 0 && index < blocks ? _pieces[firstBlock + index] : null;

  /// Plays it, the first time it is called. [still] (animations are off in
  /// the system) puts every piece in place at once.
  void play({required bool still}) {
    if (_played) return;
    _played = true;
    if (still) {
      controller.value = 1;
    } else {
      controller.forward();
    }
  }

  void dispose() {
    for (final piece in _pieces) {
      piece.dispose();
    }
    controller.dispose();
  }
}

/// One piece of the [ArticleEntrance]: [child] rises into place and fades
/// in as [animation] goes from 0 to 1. At 1 it is [child], untouched.
///
/// The child is its own layer, so while it moves it is composited, not
/// painted again.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation,
      child: AnimatedBuilder(
        animation: animation,
        child: RepaintBoundary(child: child),
        builder: (context, child) => Transform.translate(
          offset: Offset(0, (1 - animation.value) * ArticleEntrance.rise),
          child: child,
        ),
      ),
    );
  }
}

/// The reading line: 2 dp of the accent colour, as wide as the share of the
/// article that has been read. Nothing while [progress] is null (a short
/// article, or none yet).
///
/// It listens for itself: a scroll builds this line again and nothing else.
class ReadingProgressLine extends StatelessWidget {
  const ReadingProgressLine({super.key, required this.progress});

  final ValueListenable<double?> progress;

  /// The filled part, for tests: its `widthFactor` is the progress.
  static const fillKey = ValueKey('article-progress');

  static const double height = 2;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (context, value, _) {
              if (value == null) return const SizedBox.shrink();
              return SizedBox(
                height: height,
                width: double.infinity,
                child: FractionallySizedBox(
                  key: fillKey,
                  alignment: Alignment.centerLeft,
                  widthFactor: value,
                  child: const ColoredBox(color: AppColors.brand),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Stands for an article that is on its way: lines of text and one picture
/// block in the surface colour, with a soft shimmer across them.
///
/// With [header] it is the whole page (the picture, the headline, the meta
/// line, then the body), for an article opened with nothing to show yet;
/// without, the body alone, under a headline that is already up.
///
/// [still] draws the same blocks with no shimmer: for a system with
/// animations off, and for the moment it fades out over the body.
class ArticleSkeleton extends StatelessWidget {
  const ArticleSkeleton({super.key, this.header = false, this.still = false});

  final bool header;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final blocks = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (header) ...const [
          _Picture(),
          SizedBox(height: 12),
          // The headline's two lines (headline-lg, a 32 px line).
          _Line(line: 32, bar: 20, widthFactor: 0.94),
          _Line(line: 32, bar: 20, widthFactor: 0.62),
          SizedBox(height: 8),
          // The meta line.
          _Line(line: 16, bar: 10, widthFactor: 0.38),
          SizedBox(height: 16),
        ],
        const _Line(widthFactor: 1),
        const _Line(widthFactor: 0.96),
        const _Line(widthFactor: 0.9),
        const _Line(widthFactor: 0.58),
        const SizedBox(height: 16),
        const _Picture(),
        const SizedBox(height: 16),
        const _Line(widthFactor: 0.98),
        const _Line(widthFactor: 0.86),
        const _Line(widthFactor: 0.44),
        const SizedBox(height: 16),
      ],
    );
    return ExcludeSemantics(
      child: still || MediaQuery.disableAnimationsOf(context)
          ? blocks
          : RepaintBoundary(
              child: Shimmer.fromColors(
                baseColor: AppColors.surface,
                highlightColor: AppColors.surfaceElevated,
                child: blocks,
              ),
            ),
    );
  }
}

/// One line of text in the skeleton: a bar centred in the line's height.
/// The defaults are a line of the article's body (16 px at 1.6).
class _Line extends StatelessWidget {
  const _Line({required this.widthFactor, this.line = 26, this.bar = 12});

  final double widthFactor;
  final double line;
  final double bar;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: line,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        alignment: Alignment.centerLeft,
        child: Center(
          child: SizedBox(
            height: bar,
            width: double.infinity,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: KiroTokens.borderXs,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The skeleton's picture: 16:9 at the article's radius.
class _Picture extends StatelessWidget {
  const _Picture();

  @override
  Widget build(BuildContext context) {
    return const AspectRatio(
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: kArticlePictureRadius,
        ),
      ),
    );
  }
}

/// A sliver that takes no room in the scroll and paints [child] from where
/// it stands, over the slivers after it.
///
/// For what is on its way out of a list: the skeleton a body is replacing
/// stays where it stood, fading, while the body is laid out under it as if
/// it were already gone. It is painted whatever else of the list is on
/// screen, so it does not depend on a neighbour being in view. With no
/// extent it cannot be touched: a touch goes to what is under it.
class SliverOverlay extends SingleChildRenderObjectWidget {
  const SliverOverlay({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverOverlay();
}

class _RenderSliverOverlay extends RenderSliverSingleBoxAdapter {
  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      geometry = SliverGeometry.zero;
      return;
    }
    child.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    // No extent of any kind: nothing after it moves, and nothing in it can
    // be touched. Visible all the same, and past its own (empty) box, which
    // the viewport has to clip.
    geometry = const SliverGeometry(visible: true, hasVisualOverflow: true);
    setChildParentData(child, constraints, geometry!);
  }
}

/// Gives a little under a press: [child] goes to [scale] while a finger is
/// on it, and back when it lifts or moves off into a drag (a scroll that
/// starts on a button is not a press of it, and the button's own tap gives
/// up at the same distance). It only watches the pointer, so the tap still
/// belongs to [child].
///
/// Does nothing while not [enabled], or with animations off in the system.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.scale = 0.97,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  /// The finger that is pressing, and where it came down.
  int? _pointer;
  Offset _downAt = Offset.zero;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  void _onDown(PointerDownEvent event) {
    _pointer = event.pointer;
    _downAt = event.position;
    _set(true);
  }

  void _onMove(PointerMoveEvent event) {
    if (!_down || event.pointer != _pointer) return;
    final slop =
        MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;
    if ((event.position - _downAt).distance > slop) _set(false);
  }

  void _onEnd(PointerEvent event) {
    if (event.pointer == _pointer) _set(false);
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.enabled && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onEnd,
      onPointerCancel: _onEnd,
      child: AnimatedScale(
        scale: _down && live ? widget.scale : 1,
        duration: KiroTokens.stateChange,
        curve: KiroTokens.stateChangeCurve,
        child: widget.child,
      ),
    );
  }
}
