import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/hindi_switch_widgets.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The back button's 44 dp box, its 12 dp margin and the 4 dp after it: where
/// the search field starts
/// on a phone.
const double _kFieldLead = KiroTokens.pageMargin - 4 + 44 + 4;

class SearchViewPage extends StatefulWidget {
  const SearchViewPage({super.key});

  @override
  State<SearchViewPage> createState() => _SearchViewPageState();
}

class _SearchViewPageState extends State<SearchViewPage> {
  /// One per mount, disposed with this widget.
  ///
  /// Never a field on the GetX controller: that outlives the widget under
  /// `fenix: true` and is deleted on a schedule of its own, which is how a
  /// disposed RefreshController ended up being read by a live SmartRefresher.
  /// See [SearchViewController.attachRefreshController].
  final RefreshController _refreshController = RefreshController();

  @override
  void initState() {
    super.initState();
    Get.find<SearchViewController>()
        .attachRefreshController(_refreshController);
  }

  @override
  void dispose() {
    // Detach before disposing: the controller must never be able to reach a
    // RefreshController whose ValueNotifiers are already gone.
    if (Get.isRegistered<SearchViewController>()) {
      Get.find<SearchViewController>()
          .detachRefreshController(_refreshController);
    }
    _refreshController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final SearchViewController controller = Get.find<SearchViewController>();

    return KiroPage(
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          backgroundColor: KiroTokens.background,
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                _buildTopRow(context, controller),
                Expanded(
                  child: Obx(() {
                    if (controller.searchController.text.isEmpty &&
                        controller.animeList.isEmpty) {
                      return _buildRecentSearches(controller);
                    }
                    return _buildSearchResults(controller);
                  }),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The side padding of what sits over the results: 16 on a phone however
  /// it is held, the page gutter on a tablet, where the grid starts there.
  double _gutter(BuildContext context) =>
      context.isTabletUi ? kPageGutterTablet : kPageGutter;

  Widget _buildTopRow(BuildContext context, SearchViewController controller) {
    final back = KiroPageIconButton(
      icon: Icons.arrow_back_rounded,
      tooltip: 'Back',
      onPressed: Get.back,
    );
    final field = KiroSearchField(
      controller: controller.searchController,
      autofocus: Get.arguments == null,
      enabled: Get.arguments == null,
      onChanged: controller.onSearchChanged,
      hint: Get.arguments == null && controller.searchController.text.isEmpty
          ? 'Search anime'
          : '${Get.arguments ?? ''}',
    );
    // On a tablet the field is the top of the page's centred column, over
    // the recents, and the back arrow stays at the edge. In a window too
    // narrow for that the field takes what the arrow leaves, as on a phone.
    //
    // One row for both, with only its paddings moving: the field is the same
    // widget when a tablet is turned or its window is resized, so the
    // keyboard and the cursor stay where they were.
    return LayoutBuilder(
      builder: (context, box) {
        final tablet = context.isTabletUi;
        final side = tablet ? columnInset(context, box.maxWidth) : 16.0;
        // The home header's bar: `surface-container-lowest/95` with a
        // hairline under it, the 36 dp back button 16 from the edge.
        return DecoratedBox(
          decoration: const BoxDecoration(
            color: KiroTokens.surfaceContainerLowest95,
            border:
                Border(bottom: BorderSide(color: KiroTokens.outlineVariant)),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(KiroTokens.pageMargin - 4,
                MediaQuery.paddingOf(context).top + 8, side, 8),
            child: Row(
              children: [
                back,
                // What the arrow has not already pushed the field in by; on a
                // phone, nothing.
                SizedBox(width: tablet ? math.max(0.0, side - _kFieldLead) : 0),
                const SizedBox(width: KiroTokens.gutterSm - 4),
                Expanded(child: field),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The list of recent search terms.
  Widget _buildRecentSearches(SearchViewController controller) {
    return Obx(() {
      if (controller.genre.value.isNotEmpty) {
        return KiroLoading(label: 'Searching for ${Get.arguments} anime');
      }
      if (controller.recentSearches.isEmpty) {
        return const KiroEmptyState(
          icon: Icons.search_rounded,
          title: 'Search anime',
          body: 'Start searching for your favorite anime!',
        );
      }
      final header = Padding(
        padding: const EdgeInsets.only(left: 16, right: 4, top: 8),
        child: SectionHeader(
          title: 'Recent searches',
          trailing: KiroTextAction(
            label: 'Clear all',
            onPressed: controller.clearAllRecentSearches,
          ),
        ),
      );
      // Read here, inside the Obx: the LayoutBuilder below builds during
      // layout, where an Obx no longer sees what is read.
      final terms = controller.recentSearches.toList();
      return LayoutBuilder(
        builder: (context, box) {
          // The terms are the page's centred column on a tablet, under the
          // field. The list keeps the page's width and pads itself instead
          // (see columnInset), so it scrolls from the margins too. A phone
          // has no side padding here: its rows bring their own.
          final side =
              context.isTabletUi ? columnInset(context, box.maxWidth) : 0.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: side),
                child: header,
              ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  itemCount: terms.length,
                  itemBuilder: (context, index) {
                    final term = terms[index];
                    return KiroListRow(
                      icon: Icons.history_rounded,
                      title: term,
                      onTap: () => controller.searchFromRecent(term),
                      trailing: IconButton(
                        icon: const Icon(Icons.close_rounded,
                            size: 20, color: KiroTokens.onSurfaceVariant),
                        tooltip: 'Remove',
                        onPressed: () => controller.removeRecentSearch(term),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      );
    });
  }

  /// Chips, the optional note and the results.
  Widget _buildSearchResults(SearchViewController controller) {
    return Column(
      children: [
        _buildChipRow(context, controller),
        if (controller.note.value.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(
                left: _gutter(context), right: _gutter(context), bottom: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(controller.note.value,
                  style: KiroText.bodySm
                      .copyWith(color: KiroTokens.onSurfaceVariant)),
            ),
          ),
        Expanded(child: _buildResultsBody(controller)),
      ],
    );
  }

  /// `All | Sub/Dub | Hindi`, local to this page: it starts from the Home
  /// filter but never writes it back. Not drawn while Hindi is off, when
  /// results are Sub/Dub only.
  Widget _buildChipRow(BuildContext context, SearchViewController controller) {
    if (!controller.hindiOn) return const SizedBox.shrink();
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: _gutter(context)),
        children: [
          for (final f in LanguageFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: KiroPill(
                label: f.label,
                selected: controller.shownChipValue == f,
                onTap: () => tapLanguageChip(context, f,
                    hindiOn: controller.hindiOn, select: controller.setChip),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResultsBody(SearchViewController controller) {
    if (controller.isLoading.value && controller.animeList.isEmpty) {
      return const KiroPosterGridSkeleton();
    }

    if (!controller.isLoading.value && controller.animeList.isEmpty) {
      return KiroEmptyState(
        icon: Icons.search_off_rounded,
        title: 'No matches for "${controller.searchController.text}"',
        body: controller.hindiOn
            ? 'Try another spelling or switch to All.'
            : 'Try another spelling.',
      );
    }

    final grid = posterGridView(
      context,
      items: controller.animeList,
      showBadges: controller.showBadges,
      onTap: openAnimeDetail,
    );
    // The grid is the refresher's own scrollable, as on the view-all page:
    // header, tiles and footer in one viewport, tiles built as they come
    // near the screen. It used to be a grid boxed inside the refresher's
    // scroll view, as tall as the page: the grid took every drag, so the
    // refresher never saw a pull or the end of the list, and neither a
    // refresh nor a second page of results ever happened.
    return KiroPosterTextClamp(
        child: SmartRefresher(
      enablePullDown: true,
      enablePullUp: true,
      // Named, as on the view-all page: the package's default is a white
      // disc with a spinner in the theme's primary colour, which is
      // off-white.
      header: kKiroRefreshHeader,
      controller: _refreshController,
      onRefresh: controller.onRefresh,
      onLoading: controller.onLoading,
      // The refresher gives its scroll view the key of its child. Another
      // chip is another list, which starts from its first row; the list
      // keeps its place through every other rebuild (results landing, the
      // keyboard, the tablet turning), so only the chip may replace it.
      // posterGridView takes no key, so its parts are handed on under one.
      child: GridView.custom(
        key: ValueKey(controller.effectiveChip),
        padding: grid.padding,
        gridDelegate: grid.gridDelegate,
        childrenDelegate: grid.childrenDelegate,
      ),
    ));
  }
}
