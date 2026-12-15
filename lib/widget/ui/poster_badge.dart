import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';

/// The page colour ([AppColors.background]) at 90%: a scrim under the label
/// that lets a little of the poster through. A literal because a default
/// argument has to be a constant.
const Color _neutralFill = Color(0xE61D1D1F);

/// The small pill laid over a poster or a tile: `Sub/Dub`, `Hindi`, `Live`.
/// One look for all of them: radius 4, Mulish 10.5 bold in off-white on a
/// fill, with an optional 12 px icon before the label.
class PosterBadge extends StatelessWidget {
  const PosterBadge({
    super.key,
    required this.label,
    this.icon,
    this.color = _neutralFill,
  });

  final String label;
  final IconData? icon;

  /// The fill. Dark neutral unless the badge has a colour of its own.
  final Color color;

  static const _style = TextStyle(
    fontFamily: 'Mulish',
    color: AppColors.text,
    fontSize: 10.5,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.2,
  );

  /// The redesign's badge (inside a [KiroScope]): label-sm in capitals on
  /// `surface-container-lowest/90` with a hairline border, as the Home mock
  /// draws SUB / DUB / HINDI over a poster. Hindi and Dub read in the
  /// tertiary blue there, the rest in `on-surface`.
  Widget _kiro() {
    final upper = label.toUpperCase();
    final cat = CatalogueTagColors.of(label);
    final style = KiroText.labelSm.copyWith(
        color: cat?.text ?? KiroTokens.onSurface);
    final text = Text(upper, maxLines: 1, style: style);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cat?.fill ??
            (color == _neutralFill ? KiroTokens.surfaceContainerLowest90 : color),
        borderRadius: KiroTokens.borderXs,
        border: Border.all(color: cat?.border ?? KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterXs, vertical: 2),
        child: icon == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 12, color: style.color),
                  const SizedBox(width: 2),
                  text,
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (KiroScope.of(context)) return _kiro();
    final cat = CatalogueTagColors.of(label);
    final text = Text(label,
        maxLines: 1,
        style: cat == null ? _style : _style.copyWith(color: cat.text));
    return DecoratedBox(
      decoration: BoxDecoration(
        // No hairline here: the badge keeps its size, the tint is enough.
        color: cat?.fill ?? color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: icon == null
            ? text
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Shorter than a line of the label, so the badge is as
                  // tall with it as without.
                  Icon(icon, size: 12, color: cat?.text ?? AppColors.text),
                  const SizedBox(width: 2),
                  text,
                ],
              ),
      ),
    );
  }
}
