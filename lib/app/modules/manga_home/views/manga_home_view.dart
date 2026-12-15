import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_home_header.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/kiro/kiro_parts.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_sections.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_search_results.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/ui/kiro_scope.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// The Manga tab (and the `MANGA_HOME_PAGE` route) in the Kiro redesign: a
/// header that turns into a search box, over either the home feed or the
/// search results.
class MangaHomeView extends StatefulWidget {
  /// True inside the home shell, whose bottom bar is drawn over the page.
  final bool embedded;
  const MangaHomeView({super.key, this.embedded = false});

  @override
  State<MangaHomeView> createState() => _MangaHomeViewState();
}

class _MangaHomeViewState extends State<MangaHomeView> {
  final MangaHomeController controller = Get.find<MangaHomeController>();
  final _text = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _startSearch() {
    controller.startSearch();
    // Let the app bar rebuild with the TextField before focusing it.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _focusNode.requestFocus());
  }

  void _exitSearch() {
    _text.clear();
    controller.exitSearch();
  }

  Future<void> _openFilters() async {
    final next = await showMangaFilterSheet(context, controller.query.value);
    if (next != null && mounted) controller.applyFilters(next);
  }

  double _bottomInset(BuildContext context) =>
      widget.embedded ? bottomNavClearance(context) : 0;

  @override
  Widget build(BuildContext context) {
    final inset = _bottomInset(context);
    return Obx(() {
      final searching = controller.searching.value;
      final query = controller.query.value;
      return Scaffold(
        backgroundColor: KiroTokens.surface,
        appBar: _MangaHeader(
          searching: searching,
          filterCount: query.filterCount,
          searchField: _searchField(),
          onFilters: _openFilters,
          onCloseSearch: _exitSearch,
          onSearch: _startSearch,
        ),
        // The redesign's look for everything below, search results
        // included ([MangaCardTile], the grid, its skeleton and errors).
        body: KiroScope(
          child: searching && query.isRunnable
              ? MangaSearchResults(query: query, bottomInset: inset)
              : MangaHomeBody(
                  bottomInset: inset,
                  tab: widget.embedded ? HomeTab.manga : null),
        ),
      );
    });
  }

  Widget _searchField() {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _text,
      builder: (_, value, __) => TextField(
        controller: _text,
        focusNode: _focusNode,
        onChanged: controller.onQueryChanged,
        textInputAction: TextInputAction.search,
        cursorColor: KiroTokens.primary,
        style: KiroText.bodyMd,
        decoration: InputDecoration(
          hintText: 'Search manga…',
          hintStyle:
              KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
          border: InputBorder.none,
          isDense: true,
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close,
                      size: 20, color: KiroTokens.onSurfaceVariant),
                  onPressed: () {
                    _text.clear();
                    controller.clearQueryText();
                    _focusNode.requestFocus();
                  },
                ),
        ),
      ),
    );
  }
}

/// The redesign's header (the anime Home's bar): the Kiro mark, then
/// History and Search. Searching, the mark gives way to the search field
/// and the buttons to Filters and Close.
class _MangaHeader extends StatelessWidget implements PreferredSizeWidget {
  const _MangaHeader({
    required this.searching,
    required this.filterCount,
    required this.searchField,
    required this.onFilters,
    required this.onCloseSearch,
    required this.onSearch,
  });

  final bool searching;
  final int filterCount;
  final Widget searchField;
  final VoidCallback onFilters;
  final VoidCallback onCloseSearch;
  final VoidCallback onSearch;

  @override
  Size get preferredSize => const Size.fromHeight(KiroHomeHeader.height);

  @override
  Widget build(BuildContext context) {
    final tablet = context.isTabletUi;
    if (searching) {
      return KiroHeaderBar(
        leading: searchField,
        actions: [
          Badge(
            isLabelVisible: filterCount > 0,
            label: Text('$filterCount'),
            backgroundColor: AppColors.action,
            textColor: AppColors.onAction,
            offset: const Offset(-2, 2),
            child: KiroIconButton(
                icon: Icons.tune, tooltip: 'Filters', onPressed: onFilters),
          ),
          KiroIconButton(
              icon: Icons.close,
              tooltip: 'Close search',
              onPressed: onCloseSearch),
        ],
      );
    }
    return KiroHeaderBar(
      // On a tablet the mark is in the shell's rail, as on Home.
      leading: tablet
          ? const SizedBox.shrink()
          : const Row(
              children: [
                KiroLogo(),
                SizedBox(width: KiroTokens.gutterSm),
                Flexible(
                  child: Text(
                    kAppName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KiroText.headlineMd,
                  ),
                ),
              ],
            ),
      actions: [
        KiroIconButton(
            icon: Icons.history,
            tooltip: 'History',
            onPressed: () => Get.toNamed(Routes.MANGA_HISTORY)),
        KiroIconButton(
            icon: Icons.search,
            tooltip: 'Search manga and manhwa',
            onPressed: onSearch),
      ],
    );
  }
}

/// The manga home, as the owner's mock draws it: genre chips, the spotlight
/// hero, Latest updates and Trending; then what the tab had beyond the mock
/// in the same language -- Continue reading (above the hero, resume-first
/// like Home), the recommendations and the endless Popular grid.
class MangaHomeBody extends GetView<MangaHomeController> {
  final double bottomInset;

  /// The shell tab the page is on, for the spotlight's rotation.
  final HomeTab? tab;
  const MangaHomeBody({super.key, this.bottomInset = 0, this.tab});

  static Widget _box(Widget child) =>
      SliverToBoxAdapter(child: ContentWidthLimit(child: child));

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return RefreshIndicator(
      color: KiroTokens.primary,
      backgroundColor: KiroTokens.surfaceContainer,
      onRefresh: c.refreshAll,
      child: LoadMoreListener(
        onLoadMore: c.loadMorePopular,
        child: CustomScrollView(
          key: const ValueKey('manga-home'),
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          slivers: [
            _box(const MangaGenreChips()),
            // Both feeds down with nothing cached: say so where the hero
            // would be, Retry reloading everything.
            _box(Obx(() => c.allFailed
                ? Padding(
                    padding: EdgeInsets.fromLTRB(pageGutter(context),
                        KiroTokens.gutterXl, pageGutter(context), 0),
                    child: KiroHomeError(
                        key: const ValueKey('manga-home-error'),
                        title: 'Couldn’t load manga',
                        onRetry: c.refreshAll),
                  )
                : const SizedBox.shrink())),
            _box(const MangaContinueSection()),
            _box(MangaSpotlight(tab: tab)),
            _box(const MangaLatestShelf()),
            _box(const MangaTrendingShelf()),
            _box(const MangaRecommendSection()),
            const _PopularSlivers(),
            SliverToBoxAdapter(
                child: SizedBox(
                    key: const ValueKey('manga-bottom-spacer'),
                    height: bottomInset + KiroTokens.gutterLg)),
          ],
        ),
      ),
    );
  }
}

/// "Popular": its heading, then the endless grid of the redesign's tiles
/// (a skeleton, an error card with Retry, or an empty state in its place),
/// then the paging footer. Each in its own Obx, so a page starting to load
/// rebuilds the footer alone, and a page landing only the grid.
class _PopularSlivers extends GetView<MangaHomeController> {
  const _PopularSlivers();

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return SliverMainAxisGroup(
      slivers: [
        MangaHomeBody._box(Obx(() => c.allFailed
            ? const SizedBox.shrink()
            : Padding(
                padding: EdgeInsets.fromLTRB(pageGutter(context),
                    kKiroSectionGap, pageGutter(context), kKiroHeadingGap),
                child: const KiroSectionHeading(title: 'Popular'),
              ))),
        Obx(() {
          final page1 = c.popularFirst.value;
          if (c.allFailed) return const SliverToBoxAdapter();
          if (page1 == null && c.popularLoading.value) {
            return const SliverToBoxAdapter(
              child: ContentWidthLimit(
                child:
                    MangaGridSkeleton(key: ValueKey('manga-popular-skeleton')),
              ),
            );
          }
          if (page1 == null && c.popularError.value) {
            return MangaHomeBody._box(Padding(
              padding: EdgeInsets.symmetric(horizontal: pageGutter(context)),
              child: KiroHomeError(
                  key: const ValueKey('manga-popular-error'),
                  title: 'Couldn’t load popular manga',
                  onRetry: c.retryPopular),
            ));
          }
          final popular = c.popularItems;
          if (popular.isEmpty) {
            return const SliverToBoxAdapter(
              child: MangaEmptyState(
                  icon: Icons.menu_book_outlined, title: 'Nothing here yet'),
            );
          }
          return SliverLayoutBuilder(builder: (context, constraints) {
            // The width cap of the rows above (ContentWidthLimit), as padding.
            final extra = math.max(0.0,
                (constraints.crossAxisExtent - context.maxContentWidth) / 2);
            final side = pageGutter(context) + extra;
            return SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: SliverGrid.builder(
                gridDelegate: mangaGridDelegate(context),
                itemCount: popular.length,
                // Stable key: a reload with identical items never re-fades
                // or repaints a tile. (The grid wraps each item in a
                // repaint boundary itself.)
                itemBuilder: (_, i) => MangaCardTile(
                    key: ValueKey(popular[i].slug), m: popular[i]),
              ),
            );
          });
        }),
        SliverToBoxAdapter(
          child: Obx(() => c.allFailed || c.popularFirst.value == null
              ? const SizedBox.shrink()
              : PagedFooter(
                  loading: c.popularMore.loading.value,
                  error: c.popularMore.error.value,
                  onRetry: c.popularMore.loadMore)),
        ),
      ],
    );
  }
}
