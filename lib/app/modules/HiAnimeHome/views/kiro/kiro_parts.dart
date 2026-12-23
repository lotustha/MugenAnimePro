import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';

/// Height a section heading takes in the layout: the 44 dp touch target of
/// its "See all", although the heading's text is only one 22 px line.
const double kKiroHeadingHeight = 44;

/// What [kKiroHeadingHeight] adds above and below the 22 px line. Sections
/// take it back from the gaps around the heading, so the text lands where
/// the mock puts it: 24 under the section above, 12 over its content.
const double kKiroHeadingSlack = (kKiroHeadingHeight - 22) / 2;

/// Gap between two designed sections, before the heading's slack.
const double kKiroSectionGap = KiroTokens.gutterXl - kKiroHeadingSlack;

/// Gap between a heading and what it heads, after the heading's slack.
const double kKiroHeadingGap = KiroTokens.gutterMd - kKiroHeadingSlack;

/// A section heading of the mock: the title in Space Grotesk at title-lg,
/// and at the right either a "See all" link (label-md, `primary`) or a
/// small label (label-sm, `tertiary`), on one baseline.
class KiroSectionHeading extends StatelessWidget {
  const KiroSectionHeading({
    super.key,
    required this.title,
    this.onSeeAll,
    this.label,
    this.trailing,
    this.labelColor = KiroTokens.tertiary,
  });

  final String title;
  final VoidCallback? onSeeAll;

  /// Shown at the right when there is no [onSeeAll].
  final String? label;

  /// A widget at the right (a status chip), when there is neither
  /// [onSeeAll] nor [label]. It sits on the title's baseline.
  final Widget? trailing;
  /// [label]'s colour: `tertiary`, or `on-surface-variant` for a date.
  final Color labelColor;

  /// Width of the "See all" touch target, from the right edge.
  static const double linkHitWidth = 72;

  @override
  Widget build(BuildContext context) {
    final Widget? link = onSeeAll != null
        ? Text('See all',
            style: KiroText.labelMd.copyWith(color: KiroTokens.primary))
        : label != null
            ? Text(label!,
                style: KiroText.labelSm.copyWith(
                    color: labelColor, fontFeatures: KiroText.tabular))
            : null;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KiroText.sectionTitle,
            ),
          ),
        ),
        if (link != null) ...[
          const SizedBox(width: KiroTokens.gutterSm),
          ExcludeSemantics(excluding: onSeeAll != null, child: link),
        ] else if (trailing != null) ...[
          const SizedBox(width: KiroTokens.gutterSm),
          trailing!,
        ],
      ],
    );
    return SizedBox(
      height: kKiroHeadingHeight,
      child: Stack(
        children: [
          Positioned.fill(
              child: Align(alignment: Alignment.centerLeft, child: row)),
          if (onSeeAll != null)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: linkHitWidth,
              child: Semantics(
                button: true,
                label: 'See all $title',
                child: GestureDetector(
                  key: ValueKey('seeAll:$title'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onSeeAll,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A loading block in the shape of what it stands for: `surface-container`
/// with a hairline, at the radius given.
class KiroSkeleton extends StatelessWidget {
  const KiroSkeleton({
    super.key,
    this.width,
    this.height,
    this.radius = KiroTokens.borderSm,
    this.border = true,
  });

  final double? width;
  final double? height;
  final BorderRadius radius;
  final bool border;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: border
              ? KiroTokens.surfaceContainer
              : KiroTokens.surfaceContainerHigh,
          borderRadius: radius,
          border: border ? Border.all(color: KiroTokens.outlineVariant) : null,
        ),
      ),
    );
  }
}

/// A one-line text placeholder: a `surface-container-high` bar as tall as
/// the text's glyphs, centred in its line.
class KiroTextSkeleton extends StatelessWidget {
  const KiroTextSkeleton({
    super.key,
    required this.lineHeight,
    this.widthFactor = 1,
  });

  final double lineHeight;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: lineHeight,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        alignment: Alignment.centerLeft,
        child: Center(
          child: KiroSkeleton(
            height: lineHeight * 0.6,
            radius: KiroTokens.borderXs,
            border: false,
          ),
        ),
      ),
    );
  }
}

/// The small label laid over art or beside a title: label-sm on a fill with
/// a hairline, radius 4. [accent] writes it in `tertiary`.
class KiroTag extends StatelessWidget {
  const KiroTag({
    super.key,
    required this.label,
    this.accent = true,
    this.fill = KiroTokens.surfaceContainerLowest90,
    this.horizontal = KiroTokens.gutterSm,
  });

  final String label;
  final bool accent;
  final Color fill;
  final double horizontal;

  @override
  Widget build(BuildContext context) {
    // A catalogue tag (Hindi, Sub/Dub, SUB, DUB) wears its catalogue's
    // colours wherever it is drawn; any other label keeps [fill]/[accent].
    final cat = CatalogueTagColors.of(label);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cat?.fill ?? fill,
        borderRadius: KiroTokens.borderXs,
        border: Border.all(color: cat?.border ?? KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 2),
        child: Text(
          label,
          maxLines: 1,
          style: KiroText.labelSm.copyWith(
            color: cat?.text ??
                (accent ? KiroTokens.tertiary : KiroTokens.onSurface),
            fontFeatures: KiroText.tabular,
          ),
        ),
      ),
    );
  }
}

/// The mock's buttons: primary (`primary-container`, flex) and secondary
/// (`surface-container-high` with a hairline). label-md with an 18 px icon,
/// 12 / 8 padding, radius 6; the face is 34-36 dp, the touch target 44.
///
/// [large] is the detail page's action row: label-lg, padding 16 / 12 (12 /
/// 12 for secondary) and a 20 px icon on the primary, so the face is 42-44.
/// [loading] swaps the icon for a spinner and ignores taps, as does a null
/// [onPressed].
class KiroButton extends StatelessWidget {
  const KiroButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = true,
    this.semanticLabel,
    this.expand = false,
    this.large = false,
    this.loading = false,
    this.sheetSpacing = false,
  });

  /// The preview sheet's buttons: a [large] secondary with the primary's
  /// 16 padding and 8 gap (`px-gutter-lg gap-gutter-sm`).
  final bool sheetSpacing;

  /// Fill the width given (the mock's `flex-1` Play button).
  final bool expand;

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final String? semanticLabel;
  final bool large;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? KiroTokens.onPrimaryContainer : KiroTokens.onSurface;
    final iconSize = large && primary ? 20.0 : 18.0;
    final face = Material(
      color: primary
          ? KiroTokens.primaryContainer
          : KiroTokens.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: KiroTokens.borderSm,
        side: primary
            ? BorderSide.none
            : const BorderSide(color: KiroTokens.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.symmetric(
            horizontal:
                large && primary ? KiroTokens.gutterLg : KiroTokens.gutterMd,
            vertical: large ? KiroTokens.gutterMd : KiroTokens.gutterSm),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: iconSize,
              height: iconSize,
              child: loading
                  ? Padding(
                      padding: const EdgeInsets.all(2),
                      child:
                          CircularProgressIndicator(strokeWidth: 2, color: fg),
                    )
                  : Icon(icon, size: iconSize, color: fg),
            ),
            SizedBox(
                width: large && (primary || sheetSpacing)
                    ? KiroTokens.gutterSm
                    : KiroTokens.gutterXs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: (large ? KiroText.labelLg : KiroText.labelMd).copyWith(
                    color: fg, fontFeatures: large ? KiroText.tabular : null),
              ),
            ),
          ],
        ),
      ),
    );
    final enabled = onPressed != null && !loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      // excludeSemantics drops the GestureDetector's tap with the rest of
      // the subtree: give it back here, or a screen reader can't press it.
      onTap: onPressed,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onPressed : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(
            heightFactor: 1,
            child:
                expand ? SizedBox(width: double.infinity, child: face) : face,
          ),
        ),
      ),
    );
  }
}

/// Both catalogues down with nothing cached, in the mock's language: a
/// `surface-container` card with a hairline, the headline face, and Retry
/// as the primary button.
class KiroHomeError extends StatelessWidget {
  const KiroHomeError({
    super.key,
    required this.onRetry,
    this.title = "Couldn't load anime",
    this.message = 'Check your connection and try again.',
    this.icon = Icons.wifi_off_rounded,
  });
  final VoidCallback onRetry;
  final String title;
  final String message;

  /// Over the title: the dropped connection, or what is missing.
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: KiroTokens.surfaceContainer,
        borderRadius: KiroTokens.borderMd,
        border: Border.all(color: KiroTokens.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: KiroTokens.gutterXl, vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: KiroTokens.onSurfaceVariant),
            const SizedBox(height: KiroTokens.gutterMd),
            Text(
              title,
              textAlign: TextAlign.center,
              style: KiroText.headlineMd,
            ),
            const SizedBox(height: KiroTokens.gutterXs),
            Text(
              message,
              textAlign: TextAlign.center,
              style:
                  KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
            ),
            const SizedBox(height: KiroTokens.gutterLg),
            SizedBox(
              width: 140,
              child: KiroButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                onPressed: onRetry,
                expand: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
