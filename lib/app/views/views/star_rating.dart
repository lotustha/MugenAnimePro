import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Fill state of one of the five star slots.
enum StarFill { empty, half, full }

/// Resolves [value] on a 0..5 scale into the five star slots to draw.
///
/// Fractions are floored to the half rather than rounded to it: 4.9 draws as
/// 4.5 stars, so a solid row of five means the score really is five. Rounding
/// up makes "very good" and "perfect" render identically, which is the one
/// distinction a star row exists to draw — the numeric label beside it carries
/// the precision the glyphs give up.
///
/// Free of BuildContext and of any service, so it is directly testable.
List<StarFill> starFillsFor(double value) {
  // NaN passes through clamp() unchanged (and every comparison below is false
  // against it), so it is mapped to zero up front instead of drawing an empty
  // row by accident. Averages arrive as `sum / count` and count can be 0.
  final v = value.isNaN ? 0.0 : value.clamp(0.0, 5.0).toDouble();
  return List<StarFill>.generate(5, (i) {
    final remaining = v - i;
    if (remaining >= 1.0) return StarFill.full;
    if (remaining >= 0.5) return StarFill.half;
    return StarFill.empty;
  });
}

/// Five-star row: a read-only average by default, a rating input when
/// [interactive] is set.
///
/// Pure presentation: it reads no service, so the same widget serves the detail
/// header, list rows and the rate-this dialog, and a widget test can drive it
/// without registering a single GetX binding.
class StarRating extends StatelessWidget {
  /// 0..5. Values outside that range are clamped; fractions are shown as half
  /// stars unless [interactive].
  final double value;

  final double size;

  /// Turns the row into an input: whole stars only, each one tappable.
  final bool interactive;

  /// Called with 1..5. Ignored unless [interactive].
  final ValueChanged<int>? onRate;

  final Color color;

  const StarRating({
    super.key,
    required this.value,
    this.size = 18,
    this.interactive = false,
    this.onRate,
    this.color = AppColors.gold,
  });

  @override
  Widget build(BuildContext context) {
    // An input row snaps to whole stars: no tap can produce a half-lit star, so
    // showing one would promise a rating the user cannot actually submit.
    final fills = starFillsFor(interactive ? value.roundToDouble() : value);
    final dim = color.withValues(alpha: 0.28);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < fills.length; i++) _star(i, fills[i], dim),
      ],
    );
  }

  Widget _star(int index, StarFill fill, Color dim) {
    final icon = Icon(
      switch (fill) {
        StarFill.full => Icons.star_rounded,
        StarFill.half => Icons.star_half_rounded,
        StarFill.empty => Icons.star_outline_rounded,
      },
      size: size,
      color: fill == StarFill.empty ? dim : color,
    );
    if (!interactive || onRate == null) return icon;

    return GestureDetector(
      // Opaque, or the transparent padding lets taps fall through between the
      // glyphs: at the default size a star is far under the 48dp touch target,
      // and a missed tap reads as "the dialog is broken", not as "I missed".
      behavior: HitTestBehavior.opaque,
      onTap: () => onRate!(index + 1),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: size * 0.14,
          vertical: size * 0.30,
        ),
        child: icon,
      ),
    );
  }
}

/// Compact "star + 4.3 (12)" pill for list rows and cards.
class RatingBadge extends StatelessWidget {
  /// Rendered as-is, e.g. `4.3 (12)`.
  ///
  /// Deliberately pre-formatted by the caller: the detail header wants the vote
  /// count, grid tiles have no room for it, and locale/rounding rules belong
  /// with whoever owns the number. Deciding here would mean a flag per caller.
  final String label;

  final double size;
  final Color color;

  const RatingBadge({
    super.key,
    required this.label,
    this.size = 12,
    this.color = AppColors.gold,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.42)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: size, color: color),
          const SizedBox(width: 3),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: size * 0.9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}
