import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// What a screen reader calls the art of each slide.
const List<String> kOnboardingArtLabels = [
  'Three anime posters with Sub, Dub and Hindi to choose from',
  'A manga page, a news story and a phone wallpaper',
  'A video playing for four friends who are chatting',
];

/// The art of an onboarding slide, drawn from the design tokens: there are no
/// image files behind it.
///
/// It fills the box it is given, keeps its composition centred, sizes it from
/// the width (and from the height once that is the tighter side), and fades
/// into the page colour along its bottom edge. To a screen reader it is one
/// image; nothing inside it is announced.
///
/// The accent appears twice only: in the mark on the first slide and in the
/// progress line on the third.
class OnboardingArt extends StatelessWidget {
  const OnboardingArt({super.key, required this.slide});

  /// 0: posters and languages. 1: manga, news, wallpapers. 2: watch together.
  final int slide;

  static const Key fadeKey = ValueKey<String>('onboarding-art-fade');

  /// The composition of the first two slides: the fan with its pills, and the
  /// row of tiles.
  static const Key compositionKey =
      ValueKey<String>('onboarding-art-composition');

  /// The manga page, the news card and the wallpaper, left to right.
  static const List<Key> tileKeys = [
    ValueKey<String>('onboarding-art-manga'),
    ValueKey<String>('onboarding-art-news'),
    ValueKey<String>('onboarding-art-wallpaper'),
  ];

  static const Key videoKey = ValueKey<String>('onboarding-art-video');
  static const Key progressTrackKey =
      ValueKey<String>('onboarding-art-progress-track');
  static const Key progressFillKey =
      ValueKey<String>('onboarding-art-progress-fill');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: kOnboardingArtLabels[slide.clamp(0, 2).toInt()],
      image: true,
      child: ExcludeSemantics(
        child: LayoutBuilder(builder: (context, constraints) {
          final double width =
              constraints.hasBoundedWidth ? constraints.maxWidth : 360;
          final double height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : width * 0.9;
          // Too little room to draw anything worth reading: leave the page
          // colour.
          if (width < _kMinWidth || height < _kMinHeight) {
            return SizedBox(width: width, height: height);
          }

          final double fade = math.min(height * 0.18, _kMaxFade);
          // The tiles and the chat may dip into the first, faintest part of
          // the fade. The pills may not: a half-dimmed pill reads as a
          // gradient fill.
          final double bottom = slide == 0 ? fade : fade * 0.6;
          final Size stage = Size(
            width - 2 * _kSideInset,
            height - _kTopInset - bottom,
          );
          return SizedBox(
            width: width,
            height: height,
            child: Stack(
              children: [
                Positioned(
                  left: _kSideInset,
                  right: _kSideInset,
                  top: _kTopInset,
                  bottom: bottom,
                  child: Center(
                    child: switch (slide) {
                      0 => _PosterFan(stage: stage),
                      1 => _ThreeTiles(stage: stage),
                      _ => _WatchTogether(stage: stage),
                    },
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: fade,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: fadeKey,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            KiroTokens.background.withValues(alpha: 0),
                            KiroTokens.background,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

const double _kMinWidth = 96;
const double _kMinHeight = 72;
const double _kSideInset = 24;
const double _kTopInset = 8;
const double _kMaxFade = 56;

/// Every composition is drawn on a grid 100 units wide; this is the largest a
/// unit gets, so the art stops growing on a tablet.
const double _kMaxUnit = 3.6;

const double _kEightDegrees = 8 * math.pi / 180;

/// A corner radius that gives way on a shape too small to carry it.
BorderRadius _radius(double radius, double shortestSide) =>
    BorderRadius.circular(math.min(radius, shortestSide * 0.2));

/// A filled shape with the 1 px outline every card in the art has.
BoxDecoration _outlined(Color fill, BorderRadius radius) => BoxDecoration(
      color: fill,
      borderRadius: radius,
      border: Border.all(color: KiroTokens.outlineVariant),
    );

/// A placeholder for a line of text: a bar [widthFactor] of the row wide.
class _Bar extends StatelessWidget {
  const _Bar(this.widthFactor, this.color);

  final double widthFactor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      heightFactor: 1,
      child: DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
      ),
    );
  }
}

// ------------------------------------------------- 0: Sub, Dub and Hindi

/// A fan of three posters, the centre one carrying the mark, over the three
/// language pills.
class _PosterFan extends StatelessWidget {
  const _PosterFan({required this.stage});

  final Size stage;

  // The fan on the 100-unit grid: the centre poster is 44 x 66, the side
  // posters 36 x 54 and turned 8 degrees, which makes the fan 67 tall.
  static const double _fanHeight = 67;

  @override
  Widget build(BuildContext context) {
    // The pills keep their own size and are scaled down only when the stage
    // is too short to give them a full row.
    final double pillRow = math.min(
      MediaQuery.textScalerOf(context).scale(14) + 10,
      stage.height * 0.22,
    );
    final double gap = math.min(16, stage.height * 0.08);
    final double u = math.min(
      _kMaxUnit,
      math.min(stage.width / 100, (stage.height - gap - pillRow) / _fanHeight),
    );

    return SizedBox(
      key: OnboardingArt.compositionKey,
      width: 100 * u,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 100 * u,
            height: _fanHeight * u,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                _sidePoster(u, centre: 23, angle: -_kEightDegrees),
                _sidePoster(u, centre: 77, angle: _kEightDegrees),
                Positioned(
                  left: 28 * u,
                  top: 0,
                  width: 44 * u,
                  height: 66 * u,
                  child: DecoratedBox(
                    decoration: _outlined(
                      KiroTokens.surfaceContainerHigh,
                      _radius(kPosterRadius, 44 * u),
                    ),
                    child: Center(
                      child: KiroMark(width: 26 * u, semanticLabel: null),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: gap),
          SizedBox(
            width: 100 * u,
            height: pillRow,
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Pill('Sub', selected: true),
                  SizedBox(width: 8),
                  _Pill('Dub'),
                  SizedBox(width: 8),
                  _Pill('Hindi'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A poster set back behind the centre one: smaller, lower, turned away.
  Widget _sidePoster(double u,
      {required double centre, required double angle}) {
    return Positioned(
      left: (centre - 18) * u,
      top: (37.5 - 27) * u,
      width: 36 * u,
      height: 54 * u,
      child: Transform.rotate(
        angle: angle,
        child: DecoratedBox(
          decoration: _outlined(
            KiroTokens.surfaceContainer,
            _radius(kPosterRadius, 36 * u),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, {this.selected = false});

  final String label;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: selected
            ? KiroTokens.primaryContainer
            : KiroTokens.surfaceContainerHigh,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Text(
          label,
          maxLines: 1,
          style: KiroText.labelSm.copyWith(
            color:
                selected ? KiroTokens.onPrimaryContainer : KiroTokens.onSurface,
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------- 1: manga, news, wallpapers

/// A manga page, a news card and a phone wallpaper standing on one baseline.
class _ThreeTiles extends StatelessWidget {
  const _ThreeTiles({required this.stage});

  final Size stage;

  // On the 100-unit grid: 30 + 5 + 32 + 5 + 28 wide; the wallpaper, at 9:16,
  // is the tallest.
  static const double _wallpaperHeight = 28 * 16 / 9;

  @override
  Widget build(BuildContext context) {
    final double u = math.min(
      _kMaxUnit,
      math.min(stage.width / 100, stage.height / _wallpaperHeight),
    );

    return SizedBox(
      key: OnboardingArt.compositionKey,
      width: 100 * u,
      height: _wallpaperHeight * u,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _Tile(
            key: OnboardingArt.tileKeys[0],
            width: 30 * u,
            height: 45 * u,
            fill: KiroTokens.surfaceContainer,
            child: const CustomPaint(painter: _MangaPanelsPainter()),
          ),
          _Tile(
            key: OnboardingArt.tileKeys[1],
            width: 32 * u,
            height: 38 * u,
            fill: KiroTokens.surfaceContainer,
            child: Padding(
              padding: EdgeInsets.all(3 * u),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 32,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: KiroTokens.outlineVariant,
                        borderRadius: _radius(kPosterRadius, 16 * u),
                      ),
                    ),
                  ),
                  const Spacer(flex: 7),
                  const Expanded(
                    flex: 4,
                    child: _Bar(1, KiroTokens.outline),
                  ),
                  const Spacer(flex: 5),
                  const Expanded(
                      flex: 4, child: _Bar(0.8, KiroTokens.outlineVariant)),
                  const Spacer(flex: 5),
                  const Expanded(
                      flex: 4, child: _Bar(0.55, KiroTokens.outlineVariant)),
                  const Spacer(flex: 3),
                ],
              ),
            ),
          ),
          _Tile(
            key: OnboardingArt.tileKeys[2],
            width: 28 * u,
            height: _wallpaperHeight * u,
            fill: KiroTokens.surfaceContainerHigh,
            child: const CustomPaint(painter: _HorizonPainter()),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.width,
    required this.height,
    required this.fill,
    required this.child,
  });

  final double width;
  final double height;
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: _outlined(fill, _radius(kCardRadius, width)),
      child: child,
    );
  }
}

/// The gutters between the panels of a manga page, as hairlines.
class _MangaPanelsPainter extends CustomPainter {
  const _MangaPanelsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = KiroTokens.outlineVariant
      ..strokeWidth = 1;
    final double w = size.width;
    final double h = size.height;
    canvas
      // A wide panel over a split row over a wide panel cut on the slant.
      ..drawLine(Offset(0, h * 0.36), Offset(w, h * 0.36), line)
      ..drawLine(Offset(w * 0.58, h * 0.36), Offset(w * 0.58, h * 0.68), line)
      ..drawLine(Offset(0, h * 0.68), Offset(w, h * 0.68), line)
      ..drawLine(Offset(w * 0.34, h * 0.68), Offset(w * 0.46, h), line);
  }

  @override
  bool shouldRepaint(_MangaPanelsPainter oldDelegate) => false;
}

/// A horizon line with a half-disc resting on it: the mark's shape, in the
/// outline colour instead of the accent.
class _HorizonPainter extends CustomPainter {
  const _HorizonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = KiroTokens.outlineVariant;
    final double w = size.width;
    final double line = math.max(1, w * 0.025);
    final double horizon = size.height * 0.6;
    final double radius = w * 0.22;

    canvas
      ..drawArc(
        Rect.fromCircle(
          center: Offset(w / 2, horizon - line),
          radius: radius,
        ),
        math.pi,
        math.pi,
        true,
        paint,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, horizon, w * 0.68, line),
          Radius.circular(line / 2),
        ),
        paint,
      );
  }

  @override
  bool shouldRepaint(_HorizonPainter oldDelegate) => false;
}

// ----------------------------------------------------- 2: watch together

/// A video part-way through, the four people watching it, and their chat.
class _WatchTogether extends StatelessWidget {
  const _WatchTogether({required this.stage});

  final Size stage;

  // On the 100-unit grid, top to bottom: the 16:9 video, the viewers, and two
  // chat bubbles.
  static const double _video = 100 * 9 / 16;
  static const double _avatar = 11;
  static const double _avatarStep = 7.5;
  static const double _bubble = 11;
  static const double _height =
      _video + 6 + _avatar + 5 + _bubble + 3.5 + _bubble;

  @override
  Widget build(BuildContext context) {
    final double u = math.min(
      _kMaxUnit,
      math.min(stage.width / 100, stage.height / _height),
    );

    return SizedBox(
      width: 100 * u,
      height: _height * u,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            key: OnboardingArt.videoKey,
            width: 100 * u,
            height: _video * u,
            clipBehavior: Clip.antiAlias,
            decoration: _outlined(
              KiroTokens.surfaceContainer,
              _radius(kCardRadius, _video * u),
            ),
            child: Stack(
              children: [
                Center(
                  child: Icon(
                    Icons.play_arrow_rounded,
                    size: 20 * u,
                    color: KiroTokens.onSurface,
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3,
                  child: ColoredBox(
                    key: OnboardingArt.progressTrackKey,
                    color: KiroTokens.outlineVariant,
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: 0.4,
                      heightFactor: 1,
                      child: ColoredBox(
                        key: OnboardingArt.progressFillKey,
                        color: KiroTokens.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 6 * u),
          SizedBox(
            width: (_avatar + 3 * _avatarStep) * u,
            height: _avatar * u,
            child: Stack(
              children: [
                for (var i = 0; i < 4; i++)
                  Positioned(
                    left: i * _avatarStep * u,
                    top: 0,
                    width: _avatar * u,
                    height: _avatar * u,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: KiroTokens.surfaceContainerHigh,
                        shape: BoxShape.circle,
                        border: Border.all(color: KiroTokens.outlineVariant),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 5 * u),
          _ChatBubble(
            u: u,
            width: 58,
            fill: KiroTokens.surfaceContainerHigh,
            mine: false,
            bars: const [0.9, 0.55],
          ),
          SizedBox(height: 3.5 * u),
          Align(
            alignment: Alignment.centerRight,
            child: _ChatBubble(
              u: u,
              width: 46,
              fill: KiroTokens.surfaceContainerHigh,
              mine: true,
              bars: const [0.85, 0.5],
            ),
          ),
        ],
      ),
    );
  }
}

/// A chat bubble holding two lines of placeholder text. Its tight corner
/// points at whoever sent it: bottom left for a friend, bottom right for you.
class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.u,
    required this.width,
    required this.fill,
    required this.mine,
    required this.bars,
  });

  final double u;
  final double width;
  final Color fill;
  final bool mine;
  final List<double> bars;

  @override
  Widget build(BuildContext context) {
    final double height = _WatchTogether._bubble * u;
    final Radius round = Radius.circular(math.min(kCardRadius, height * 0.45));
    final Radius tight = Radius.circular(math.min(4, height * 0.15));
    return SizedBox(
      width: width * u,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.only(
            topLeft: round,
            topRight: round,
            bottomLeft: mine ? round : tight,
            bottomRight: mine ? tight : round,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4 * u, vertical: 2.6 * u),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 10, child: _Bar(bars[0], KiroTokens.outline)),
              const Spacer(flex: 9),
              Expanded(flex: 10, child: _Bar(bars[1], KiroTokens.outline)),
            ],
          ),
        ),
      ),
    );
  }
}
