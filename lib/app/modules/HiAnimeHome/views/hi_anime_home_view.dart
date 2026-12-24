import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/recommendation_service.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_downloads_card.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_promo_banner.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_continue_watching.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_featured.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_filter_chips.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_trending.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_party_shelf.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_top10_row.dart';
import 'package:suraj_anime/app/modules/view-more/bindings/view_more_binding.dart';
import 'package:suraj_anime/app/modules/view-more/controllers/view_more_controller.dart';
import 'package:suraj_anime/app/modules/view-more/views/view_more_view.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/community_comments_shelf.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import '../controllers/hi_anime_home_controller.dart';

/// Opens a "See all" listing for the given catalogue apis (two = mixed).
void _seeAll(String title, Map<CatalogueId, String?> apis) {
  final live = {
    for (final e in apis.entries)
      if (e.value != null) e.key: e.value!,
  };
  if (live.isEmpty) return;
  Get.to(
    () => const ViewMoreView(),
    binding: ViewMoreBinding(),
    arguments: ViewMoreArgs(title: title, apis: live),
  );
}

String? _listing(CatalogueId id, HomeShelf shelf) =>
    Get.find<Catalogue>().sourceById(id).viewMore(shelf);

/// Home, as the redesign's "Home (Resume-First)" mock draws it: the sticky
/// header, the filter chips, then Continue watching, Featured premiere and
/// Trending now. The shelves Home had before the redesign follow, in their
/// old order, in the redesign's look ([KiroScope]).
class HiAnimeHomeView extends GetView<HiAnimeHomeController> {
  const HiAnimeHomeView({super.key});

  /// The spacer that keeps the last row clear of the bottom bar, for tests.
  static const bottomSpacerKey = ValueKey('homeBottomSpacer');

  bool get _badges => Get.find<HomeFilter>().effective == LanguageFilter.all;

  static Widget _box(Widget child) =>
      SliverToBoxAdapter(child: ContentWidthLimit(child: child));

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final pad = pageGutter(context);
    return Scaffold(
      backgroundColor: KiroTokens.surface,
      appBar: const KiroHomeHeader(),
      body: KiroScope(
        child: RefreshIndicator(
          color: KiroTokens.primary,
          backgroundColor: KiroTokens.surfaceContainer,
          onRefresh: c.refreshHome,
          child: CustomScrollView(
            controller: c.scrollController,
            physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics()),
            slivers: [
              // The mock's 12 over the chips. The row is the chips' 44 dp
              // touch height; the 5 under the 34 dp chips is let overhang
              // into the next section so the 24 between them is exact.
              // With Hindi off there is nothing to choose between: Home is
              // Sub/Dub only, so the row is not drawn at all.
              _box(Obx(() => !Get.find<HomeFilter>().hindiOn
                  ? const SizedBox.shrink()
                  : const Padding(
                      padding: EdgeInsets.only(
                          top: KiroTokens.gutterMd - kKiroChipSlack),
                      child: SizedBox(
                        height: kKiroChipRowHeight - kKiroChipSlack,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          minHeight: kKiroChipRowHeight,
                          maxHeight: kKiroChipRowHeight,
                          child: KiroFilterChips(),
                        ),
                      ),
                    ))),
              // Our own promotions, at the very top. Takes no room until a
              // banner picture has loaded, then grows in.
              _box(HomePromoBanner(scroll: c.scrollController)),
              // Both catalogues down with nothing cached: say so where the
              // featured card would be, instead of a skeleton for ever.
              _box(Obx(() => c.homeFailed.value
                  ? Padding(
                      padding:
                          EdgeInsets.fromLTRB(pad, KiroTokens.gutterXl, pad, 0),
                      child: KiroHomeError(onRetry: c.refreshHome),
                    )
                  : const SizedBox.shrink())),
              _box(const KiroContinueWatching()),
              _box(Obx(() => c.homeFailed.value
                  ? const SizedBox.shrink()
                  : KiroFeatured(controller: c))),
              _box(KiroTrending(
                controller: c,
                onSeeAll: () => _seeAll('Trending now',
                    {CatalogueId.hindi: '/trending?window=week'}),
              )),
              // ---- The shelves from before the redesign. ----
              _box(const SizedBox(height: KiroTokens.gutterMd)),
              // Picked from the viewer's own list, so above what everyone else is
              // watching. Absent until there is a profile to build it from: an empty
              // "Recommended for you" row advertises a feature that isn't
              // working.
              _box(Obx(() {
                if (!Get.isRegistered<RecommendationService>()) {
                  return const SizedBox.shrink();
                }
                // With Hindi off, Hindi picks are left out here too.
                final recs = filterItems(
                    Get.find<RecommendationService>().recommendations,
                    switchFilter(showHindi: Get.find<HomeFilter>().hindiOn));
                return HomeRow(
                  title: 'Recommended for you',
                  cards: [for (final e in recs) MixedCard(e)],
                  showBadges: _badges,
                );
              })),
              // Community trending is Hindi-keyed on the shared backend.
              _box(Obx(() => c.showHindiShelves
                  ? HomeTop10Row(
                      items: c.bestWeek.toList(), showBadges: _badges)
                  : const SizedBox.shrink())),
              _box(Obx(() => HomeRow(
                    title: 'Recently Updated',
                    cards: c.recentlyUpdated,
                    showBadges: _badges,
                    // Both catalogues under All, one under a catalogue filter.
                    onSeeAll: () {
                      final f = Get.find<HomeFilter>().effective;
                      _seeAll('Recently Updated', {
                        for (final id in [
                          CatalogueId.anikoto,
                          CatalogueId.hindi
                        ])
                          if (f.allows(id))
                            id: _listing(id, HomeShelf.recentlyUpdated),
                      });
                    },
                  ))),
              _box(const HomePartyShelf()),
              // Comments are Hindi-keyed on the shared backend.
              _box(Obx(() => c.showHindiShelves
                  ? const CommunityCommentsShelf()
                  : const SizedBox.shrink())),
              _box(const DownloadsHomeSection()),
              _box(Obx(() => c.showHindiShelves
                  ? HomeRow(
                      title: 'Best this month',
                      cards: [for (final e in c.bestMonth) MixedCard(e)],
                      showBadges: _badges,
                      onSeeAll: () => _seeAll('Best this month',
                          {CatalogueId.hindi: '/trending?window=month'}),
                    )
                  : const SizedBox.shrink())),
              _box(Obx(() => HomeRow(
                    title: 'Recently Added',
                    cards: c.recentlyAdded,
                    showBadges: _badges,
                    onSeeAll: () => _seeAll('Recently Added', {
                      CatalogueId.anikoto:
                          _listing(CatalogueId.anikoto, HomeShelf.recentlyAdded)
                    }),
                  ))),
              _box(Obx(() => HomeRow(
                    title: 'Cartoon on $kAppName',
                    cards: c.cartoon,
                    showBadges: _badges,
                    onSeeAll: () => _seeAll('Cartoon on $kAppName', {
                      CatalogueId.hindi:
                          _listing(CatalogueId.hindi, HomeShelf.cartoon)
                    }),
                  ))),
              _box(Obx(() => HomeRow(
                    title: 'Latest Anime Movies',
                    cards: c.movies,
                    showBadges: _badges,
                    onSeeAll: () => _seeAll('Latest Anime Movies', {
                      CatalogueId.hindi:
                          _listing(CatalogueId.hindi, HomeShelf.movies)
                    }),
                  ))),
              // The scroll view runs behind the bottom bar (extendBody):
              // clear the bar and the safe-area inset, plus a little air.
              // Tablets get a side rail instead, so there is no bar to clear.
              SliverToBoxAdapter(
                child: SizedBox(
                  key: bottomSpacerKey,
                  height: context.isWideDevice
                      ? 24
                      : bottomNavClearance(context) + 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
