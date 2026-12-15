import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The Mugen Pro logo (Kiro's mark, recoloured): a mint rising sun with a
/// charcoal M cut into it, sitting on an off-white horizon line.
///
/// Painted from the three shapes of the design's SVG
/// (docs/design/kiro-stitch/splash/code.html, view box 88 x 54), so it is
/// sharp at any [width]; the height is always `width * 54 / 88`. The launcher
/// icon and the native splash image are the same geometry, drawn by
/// tool/make_kiro_assets.py.
///
/// The M is filled with [AppColors.background], so the mark belongs on the
/// page background.
class KiroMark extends StatelessWidget {
  const KiroMark({super.key, this.width = 88, this.semanticLabel = kAppName});

  final double width;

  /// What a screen reader calls the mark. Null where the name is already
  /// written beside it, as in [KiroWordmark].
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final Widget mark = SizedBox(
      width: width,
      height: width * _kViewBox.height / _kViewBox.width,
      child: const CustomPaint(painter: _KiroMarkPainter()),
    );
    if (semanticLabel == null) return ExcludeSemantics(child: mark);
    return Semantics(label: semanticLabel, image: true, child: mark);
  }
}

/// The mark with the app's name beside it: page headers and sign-in.
class KiroWordmark extends StatelessWidget {
  const KiroWordmark({super.key, this.markWidth = 36, this.style});

  final double markWidth;

  /// The style of the name; [kRowTitleStyle] when null.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KiroMark(width: markWidth, semanticLabel: null),
        const SizedBox(width: 8),
        // Flexible: "Mugen Pro" is twice Kiro's length, and at the largest
        // text on a narrow phone it wraps instead of overflowing.
        Flexible(child: Text(kAppName, style: style ?? kRowTitleStyle)),
      ],
    );
  }
}

const Size _kViewBox = Size(88, 54);

/// Below this width the horizon is drawn heavier.
const double _kSmallMark = 48;

class _KiroMarkPainter extends CustomPainter {
  const _KiroMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // One unit of the view box, in pixels.
    final double s = size.width / _kViewBox.width;

    // M16 44 C16 28.536 28.536 16 44 16 C59.464 16 72 28.536 72 44 H16 Z
    final Path sun = Path()
      ..moveTo(16 * s, 44 * s)
      ..cubicTo(16 * s, 28.536 * s, 28.536 * s, 16 * s, 44 * s, 16 * s)
      ..cubicTo(59.464 * s, 16 * s, 72 * s, 28.536 * s, 72 * s, 44 * s)
      ..lineTo(16 * s, 44 * s)
      ..close();

    // The M (Mugen Pro): 18 x 16 units, centred on the sun, strokes 4.2
    // wide; tool/make_kiro_assets.py draws the same polygon.
    final Path k = Path()
      ..moveTo(35 * s, 44 * s)
      ..lineTo(35 * s, 28 * s)
      ..lineTo(39.4 * s, 28 * s)
      ..lineTo(44 * s, 35.6 * s)
      ..lineTo(48.6 * s, 28 * s)
      ..lineTo(53 * s, 28 * s)
      ..lineTo(53 * s, 44 * s)
      ..lineTo(48.8 * s, 44 * s)
      ..lineTo(48.8 * s, 35.2 * s)
      ..lineTo(45.1 * s, 41.2 * s)
      ..lineTo(42.9 * s, 41.2 * s)
      ..lineTo(39.2 * s, 35.2 * s)
      ..lineTo(39.2 * s, 44 * s)
      ..close();

    // <rect x="4" y="45" width="80" height="1.5" rx="0.75">; the design's
    // header-size marks draw it 2 units thick so it survives being small.
    final double line = size.width < _kSmallMark ? 2 : 1.5;
    final RRect horizon = RRect.fromRectAndRadius(
      Rect.fromLTWH(4 * s, 45 * s, 80 * s, line * s),
      Radius.circular(line / 2 * s),
    );

    canvas
      ..drawPath(sun, Paint()..color = AppColors.brand)
      ..drawPath(k, Paint()..color = AppColors.background)
      ..drawRRect(horizon, Paint()..color = AppColors.text);
  }

  @override
  bool shouldRepaint(_KiroMarkPainter oldDelegate) => false;
}
