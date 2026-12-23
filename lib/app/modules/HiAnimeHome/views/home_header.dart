import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/ShowAnimeListWithLink/bindings/show_anime_list_with_link_binding.dart';
import 'package:suraj_anime/app/modules/ShowAnimeListWithLink/views/show_anime_list_with_link_view.dart';
import 'package:suraj_anime/app/modules/search/bindings/search_binding.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/vip_badge.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/filter_pill.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

export 'package:suraj_anime/widget/ui/page_app_bar.dart'
    show headerSolidity, kHeaderFadeDistance;

/// Home's app bar: transparent over the billboard with a dark top scrim so the
/// icons read on bright art, fading to the page colour as the page scrolls.
/// The Kiro mark, "Kiro" and the VIP badge on the left; search on the right.
/// On a tablet the mark and the name are in the side rail, one logo for the
/// whole shell, and the bar keeps the badge and search, with no scrim.
class HomeHeaderBar extends StatelessWidget implements PreferredSizeWidget {
  const HomeHeaderBar({super.key, required this.scroll});

  final ScrollController scroll;

  /// The solid background layer, for tests.
  static const backgroundKey = ValueKey('homeHeaderBackground');

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    // On a tablet the bar sits beside the shell's rail.
    final tablet = context.isTabletUi;
    final bar = AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: kSystemBars,
      // The badge brings 8 of its own, which puts it on the tablet's 24
      // gutter when it leads the bar.
      titleSpacing: 16,
      title: Row(
        children: [
          // The rail is headed by the mark (and the name, when it is
          // extended): a second logo a few dp to its right would say it
          // twice.
          if (!tablet) ...const [
            // 32 x 20, as the design's Home header draws it. No label of its
            // own: the name is written beside it.
            KiroMark(width: 32, semanticLabel: null),
            SizedBox(width: 8),
            // Flexible: AppBar.title is an unconstrained Row, so the name
            // must be able to shrink rather than push the badge off-screen.
            Flexible(
              child: Text(
                kAppName,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: kDisplayFont,
                  color: AppColors.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          const VipBadge(),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Search',
          icon: const Icon(Icons.search_rounded, color: AppColors.text),
          onPressed: () => Get.to(
            () => SearchViewPage(),
            binding: SearchBinding(),
            fullscreenDialog: true,
            transition: Transition.rightToLeftWithFade,
          ),
        ),
        const SizedBox(width: 4),
      ],
    );

    return AnimatedBuilder(
      animation: scroll,
      child: bar,
      builder: (context, child) {
        final t = headerSolidity(scroll);
        return Stack(
          fit: StackFit.passthrough,
          children: [
            // Not on a tablet: its billboard is a card on `surface`, so no
            // bright art runs under the bar, and the bar starts at the rail,
            // where a dark band that stops short reads as a box.
            if (!tablet)
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 1 - t,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          // A scrim over whatever art scrolls under the bar.
                          colors: [Color(0x99000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(
                  key: backgroundKey,
                  color: AppColors.background.withValues(alpha: t),
                ),
              ),
            ),
            child!,
          ],
        );
      },
    );
  }
}

/// The language pills under the header: `All`, `Sub/Dub`, `Hindi`, plus
/// `Categories` (Hindi listings) whenever the filter shows Hindi. Scrolls with
/// the page. The selected pill is the off-white action fill; the accent is not used here.
class HomeFilterPills extends StatelessWidget {
  const HomeFilterPills({super.key});

  @override
  Widget build(BuildContext context) {
    final filter = Get.find<HomeFilter>();
    final tablet = context.isTabletUi;
    // The tablet gutter on a tablet; a phone keeps 16 however it is held.
    final gutter = tablet ? kPageGutterTablet : kPageGutter;
    final pills = Obx(() {
      final current = filter.filter.value;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: Row(
          children: [
            for (final f in LanguageFilter.values) ...[
              FilterPill(
                label: f.label,
                selected: f == current,
                onTap: () => filter.set(f),
              ),
              const SizedBox(width: 8),
            ],
            if (filter.showsHindi)
              FilterPill(
                label: 'Categories',
                trailing: Icons.keyboard_arrow_down_rounded,
                onTap: () => Get.to(
                  () => ShowAnimeListWithLinkView(),
                  binding: ShowAnimeListWithLinkBinding(),
                  fullscreenDialog: true,
                ),
              ),
          ],
        ),
      );
    });
    // The row is only as wide as its pills, and Home centres what does not
    // fill a wide window. On a tablet it starts at the gutter instead, in
    // line with the billboard and the shelf titles under it.
    if (!tablet) return pills;
    return Align(alignment: AlignmentDirectional.centerStart, child: pills);
  }
}
