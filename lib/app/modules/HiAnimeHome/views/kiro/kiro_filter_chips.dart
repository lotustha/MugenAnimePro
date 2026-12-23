import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/ShowAnimeListWithLink/bindings/show_anime_list_with_link_binding.dart';
import 'package:suraj_anime/app/modules/ShowAnimeListWithLink/views/show_anime_list_with_link_view.dart';
import 'package:suraj_anime/app/views/views/hindi_switch_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Height of the chip row: the chips' 44 dp touch targets.
const double kKiroChipRowHeight = 44;

/// Test seam: replaces the genre picker push.
@visibleForTesting
VoidCallback? openCategoriesOverride;

void _openCategories() {
  final override = openCategoriesOverride;
  if (override != null) return override();
  Get.to(
    () => ShowAnimeListWithLinkView(),
    binding: ShowAnimeListWithLinkBinding(),
    fullscreenDialog: true,
  );
}

/// The filter chips under the header: All / Sub/Dub / Hindi filter the whole
/// home by catalogue ([HomeFilter], kept across launches); Categories opens
/// the genre picker. Categories lists Hindi genres, so it is shown while
/// the filter includes Hindi (All and Hindi), as before the redesign.
///
/// With the Hindi switch off Home does not draw this row at all (Home is
/// Sub/Dub only; see HiAnimeHomeView), nor do Search and View all. Drawn
/// anyway, All and Sub/Dub both show Sub/Dub, and Hindi offers to turn Hindi
/// back on instead of selecting.
class KiroFilterChips extends StatelessWidget {
  const KiroFilterChips({super.key});

  @override
  Widget build(BuildContext context) {
    final filter = Get.find<HomeFilter>();
    final gutter = pageGutter(context);
    return SizedBox(
      height: kKiroChipRowHeight,
      child: Obx(() {
        final current = filter.shown;
        final hindiOn = filter.hindiOn;
        return ListView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: gutter),
          children: [
            for (final f in LanguageFilter.values) ...[
              KiroChip(
                label: f.label,
                selected: f == current,
                onTap: () => tapLanguageChip(context, f,
                    hindiOn: hindiOn,
                    select: filter.set,
                    language: filter.language),
              ),
              const SizedBox(width: KiroTokens.gutterSm),
            ],
            if (filter.showsHindi)
              const KiroChip(
                label: 'Categories',
                trailing: Icons.expand_more,
                onTap: _openCategories,
              ),
          ],
        );
      }),
    );
  }
}

/// One chip of the mock: label-md, 12 / 8 padding, radius 6. Selected it is
/// `inverse-surface` with `inverse-on-surface` text; otherwise
/// `surface-container` with a hairline and `on-surface-variant` text. The
/// colours move over the mock's 120 ms state change.
///
/// The selected chip keeps a border in its own fill colour, so both states
/// are the same 34 dp tall (the mock's selected chip has no border and is
/// 2 px shorter than its neighbours).
class KiroChip extends StatelessWidget {
  const KiroChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.trailing,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;

  /// An icon after the label (Categories' expand_more, 16 px).
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final fg =
        selected ? KiroTokens.inverseOnSurface : KiroTokens.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: trailing == null ? selected : null,
      inMutuallyExclusiveGroup: trailing == null,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedContainer(
            duration: KiroTokens.stateChange,
            curve: KiroTokens.stateChangeCurve,
            padding: const EdgeInsets.symmetric(
                horizontal: KiroTokens.gutterMd, vertical: KiroTokens.gutterSm),
            decoration: BoxDecoration(
              color: selected
                  ? KiroTokens.inverseSurface
                  : KiroTokens.surfaceContainer,
              borderRadius: KiroTokens.borderSm,
              border: Border.all(
                color: selected
                    ? KiroTokens.inverseSurface
                    : KiroTokens.outlineVariant,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Held at 1.15x: the row is 44 tall, and a chip that grew
                // past it would be cut.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.15,
                  child: AnimatedDefaultTextStyle(
                    duration: KiroTokens.stateChange,
                    curve: KiroTokens.stateChangeCurve,
                    style: KiroText.labelMd.copyWith(color: fg),
                    child: Text(label, maxLines: 1),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: KiroTokens.gutterXs),
                  Icon(trailing, size: 16, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Room above and below the 34 dp chips inside their 44 dp row.
const double kKiroChipSlack = (kKiroChipRowHeight - 34) / 2;
