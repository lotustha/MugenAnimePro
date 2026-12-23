import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/hindi_switch_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import '../controllers/view_more_controller.dart';

class ViewMoreView extends StatefulWidget {
  const ViewMoreView({super.key});

  @override
  State<ViewMoreView> createState() => _ViewMoreViewState();
}

class _ViewMoreViewState extends State<ViewMoreView> {
  /// One per mount, disposed with this widget. Never a field on the GetX
  /// controller -- see [ViewMoreController.attachRefreshController].
  final RefreshController _refreshController =
      RefreshController(initialRefresh: true);

  ViewMoreController get controller => Get.find<ViewMoreController>();

  @override
  void initState() {
    super.initState();
    Get.find<ViewMoreController>().attachRefreshController(_refreshController);
  }

  @override
  void dispose() {
    // Detach before disposing: the controller must never be able to reach a
    // RefreshController whose ValueNotifiers are already gone.
    if (Get.isRegistered<ViewMoreController>()) {
      Get.find<ViewMoreController>()
          .detachRefreshController(_refreshController);
    }
    _refreshController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ViewMoreController controller = Get.find<ViewMoreController>();
    double height = MediaQuery.of(context).size.height;
    // The chips start where the posters under them do: 16 on a phone however
    // it is held, the page gutter on a tablet.
    final gutter = context.isTabletUi ? kPageGutterTablet : kPageGutter;

    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(title: controller.title),
        body: Column(
          children: [
            if (controller.isMixed)
              Obx(() {
                // Read first: the chip is what this Obx always follows.
                final shown = controller.shownChipValue;
                // Not drawn while Hindi is off: the list is Sub/Dub only.
                if (!controller.hindiOn) return const SizedBox.shrink();
                return SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    children: [
                      for (final f in LanguageFilter.values) ...[
                        KiroPill(
                          label: f.label,
                          selected: f == shown,
                          onTap: () => tapLanguageChip(context, f,
                              hindiOn: controller.hindiOn,
                              select: controller.setChip),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                );
              }),
            Expanded(
              // The Obx is above the refresher, not inside it, so that the grid
              // itself is the refresher's child: that is what makes it lazy
              // (see posterGridView). An Obx there was laid out as one box
              // 1,111,111 px tall, so every poster ever paged in stayed built
              // and decoded, and each new page rebuilt them all.
              //
              // The refresher is the same widget at the same place in all three
              // branches, so its state and the scroll offset survive a rebuild.
              child: Obx(() {
                final Widget child;
                if (controller.isLoading.value &&
                    controller.animeList.isEmpty) {
                  child = const KiroPosterGridSkeleton();
                } else if (controller.animeList.isEmpty &&
                    controller.loadFailed.value) {
                  child = SizedBox(
                    height: height * 0.6,
                    child: KiroErrorState(
                      title: "Couldn't load this list",
                      onRetry: controller.retry,
                    ),
                  );
                } else if (controller.animeList.isEmpty) {
                  child = SizedBox(
                    height: height * 0.6,
                    child: const KiroEmptyState(
                      icon: Icons.movie_filter_outlined,
                      title: 'No anime found',
                    ),
                  );
                } else {
                  child = posterGridView(
                    context,
                    items: controller.animeList,
                    showBadges: controller.showBadges,
                    onTap: (i) => Get.to(() => AnimeDetailView(),
                        binding: AnimeDetailBinding(), arguments: i),
                  );
                }
                return KiroPosterTextClamp(
                    child: SmartRefresher(
                  enablePullDown: true,
                  enablePullUp: true,
                  onLoading: controller.onLoading,
                  header: kKiroRefreshHeader,
                  controller: _refreshController,
                  onRefresh: controller.onRefresh,
                  child: child,
                ));
              }),
            ),
          ],
        ),
      ),
    );
  }
}
