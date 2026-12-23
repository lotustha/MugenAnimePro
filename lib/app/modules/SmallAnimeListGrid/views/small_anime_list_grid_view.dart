import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:reorderable_grid_view/reorderable_grid_view.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/bindings/anime_detail_binding.dart';
import 'package:suraj_anime/app/modules/AnimeDetail/views/anime_detail_view.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/controllers/small_anime_list_grid_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/app/utils/adult_hidden.dart';
import 'package:suraj_anime/app/utils/adult_lock.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/views/views/profile_summary_card.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import '../../settings/bindings/settings_binding.dart';
import '../../settings/views/settings_view.dart';
import 'my_list_downloads_entry.dart';

/// Fewest columns the grid has on a tablet, however narrow its pane (the
/// poster grids' own floor).
const int _kTabletMinColumns = 4;

class SmallAnimeListGridView extends StatelessWidget {
  SmallAnimeListGridView({super.key});

  final LocalStorageService localStorageService =
      Get.find<LocalStorageService>();
  final SmallAnimeListGridController controller =
      Get.find<SmallAnimeListGridController>();

  /// Moves a title to [newIndex], the place it lands on once taken out of
  /// [oldIndex] (what the reorderable grid reports).
  void reorderList(int oldIndex, int newIndex) {
    // The positions are those of the list on screen, which leaves out the
    // titles hidden by the 18+ lock; the saved list still holds them.
    final saved = localStorageService.myAnimeList.toList();
    final moved = reorderShown<SmallAnimeDetail>(
      saved,
      (anime) => adultTitleLocked(path: anime.detailUrl),
      oldIndex,
      newIndex,
    );
    if (!moved) return;
    localStorageService.myAnimeList.assignAll(saved);
    localStorageService.reArrangeAnimeList();
  }

  void _open(SmallAnimeDetail item) => Get.to(() => AnimeDetailView(),
      binding: AnimeDetailBinding(), arguments: item);

  void _removeFavorite(SmallAnimeDetail anime) {
    Get.dialog(
      AlertDialog(
        backgroundColor: KiroTokens.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: kKiroDialogShape,
        title: const Text('Confirm Deletion', style: KiroText.headlineMd),
        content: Text(
          'Remove "${anime.title}" from your favorites?',
          style: KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant),
        ),
        actions: <Widget>[
          TextButton(
            child: Text('No',
                style: KiroText.labelLg
                    .copyWith(color: KiroTokens.onSurfaceVariant)),
            onPressed: () => Get.back(),
          ),
          TextButton(
            child: Text('Yes',
                style: KiroText.labelLg.copyWith(color: KiroTokens.error)),
            onPressed: () {
              localStorageService.removeAnimeFromList(anime);
              Get.back();
              AppNotice.show(
                title: 'Removed',
                message: '${anime.title} has been removed.',
                icon: Icons.error_outline_rounded,
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return KiroPage(
      child: Scaffold(
        backgroundColor: KiroTokens.background,
        appBar: KiroPageAppBar(
          title: controller.title,
          showBack: false,
          actions: [
            Obx(() => KiroPageIconButton(
                  icon: controller.currentViewMode.value == ViewMode.grid
                      ? Icons.view_list_rounded
                      : Icons.grid_view_rounded,
                  tooltip: 'Change View',
                  onPressed: () => controller.toggleViewMode(),
                )),
            KiroPageIconButton(
                onPressed: () => Get.toNamed(Routes.DOWNLOADS),
                tooltip: 'Downloads',
                icon: Icons.download_rounded),
            KiroPageIconButton(
                onPressed: () {
                  Get.to(
                    () => SettingsView(),
                    binding: SettingsBinding(),
                  );
                },
                tooltip: 'Settings',
                icon: Icons.settings_rounded),
          ],
        ),
        body: Column(
          children: [
            // The way to the Downloads page, online or not, first under the
            // app bar: the icon in that bar alone went unseen.
            const MyListDownloadsEntry(),
            // Above the list, not inside it: the list is a reorderable grid,
            // and a non-draggable header among draggable tiles is a drag
            // target that rejects every drop.
            const ProfileSummaryCard(),
            Expanded(
              child: Obx(() {
                final animeList = localStorageService.shownAnimeList;

                final hidden = localStorageService.myAnimeList.length;
                if (animeList.isEmpty && hidden > 0) {
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                        KiroTokens.gutterMd,
                        0,
                        KiroTokens.gutterMd,
                        bottomNavClearance(context)),
                    child: Center(
                      child: AdultHiddenNote(
                          count: hidden, line: kAdultHiddenTitlesLine),
                    ),
                  );
                }

                if (animeList.isEmpty) {
                  // Centred in what is seen, as the lists below end above
                  // the bar: this area runs under the shell's bottom bar,
                  // and on a short phone the two cards above leave the
                  // button behind it otherwise.
                  return Padding(
                    padding:
                        EdgeInsets.only(bottom: bottomNavClearance(context)),
                    child: KiroEmptyState(
                      icon: Icons.bookmark_border_rounded,
                      title: 'Nothing saved yet',
                      body: 'Tap My List on any title to keep it here.',
                      actionLabel: 'Browse Home',
                      actionIcon: Icons.home_rounded,
                      primaryAction: true,
                      onAction: () =>
                          Get.find<HomeScreenController>().show(HomeTab.home),
                    ),
                  );
                }

                return Obx(() {
                  final bottom = bottomNavClearance(context) + 16;
                  final gutter = pageGutter(context);
                  if (controller.currentViewMode.value == ViewMode.grid) {
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final content = constraints.maxWidth - gutter * 2;
                        // On a tablet the count comes from the width this grid
                        // is given, not the window: in the shell the page is
                        // narrower by the rail. A wider pane gains columns
                        // instead of bigger posters, as the other poster grids
                        // do. A phone counts by its window, as before.
                        final cols = context.isTabletUi
                            ? columnsForWidth(
                                content,
                                maxTile: kTabletPosterMaxTile,
                                gap: kPosterGap,
                                min: _kTabletMinColumns,
                              )
                            : posterGridColumns(context);
                        final tile = (content - kPosterGap * (cols - 1)) / cols;
                        return KiroPosterTextClamp(
                            child: ReorderableGridView.builder(
                          padding:
                              EdgeInsets.fromLTRB(gutter, 8, gutter, bottom),
                          itemCount: animeList.length,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: cols,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 16,
                            mainAxisExtent:
                                tile / kPosterAspect + kPosterCaptionHeight,
                          ),
                          onReorder: reorderList,
                          itemBuilder: (context, index) {
                            final item = animeList[index];
                            return PosterCard(
                              key: ValueKey(item.title),
                              imageUrl: item.imageUrl,
                              title: item.title,
                              onTap: () => _open(item),
                              overlay: Align(
                                alignment: Alignment.topRight,
                                child: _RemoveButton(
                                    onTap: () => _removeFavorite(item)),
                              ),
                            );
                          },
                        ));
                      },
                    );
                  }
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      // On a tablet the rows are a centred column. The list
                      // keeps the pane's width and pads itself instead (see
                      // columnInset), so it scrolls, and a row is dragged,
                      // from the margins too. A phone's rows span the screen.
                      final side = context.isTabletUi
                          ? columnInset(context, constraints.maxWidth)
                          : 0.0;
                      return ReorderableListView.builder(
                        padding: EdgeInsets.fromLTRB(side, 8, side, bottom),
                        itemCount: animeList.length,
                        // A ReorderableListView reports the place before the
                        // entry is taken out; the grid, the place it lands.
                        onReorder: (from, to) =>
                            reorderList(from, from < to ? to - 1 : to),
                        itemBuilder: (context, index) {
                          final item = animeList[index];
                          return _ListTile(
                            key: ValueKey(item.title),
                            item: item,
                            onOpen: () => _open(item),
                            onRemove: () => _removeFavorite(item),
                          );
                        },
                      );
                    },
                  );
                });
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// The remove button over a poster: a 24 dp
/// `surface-container-lowest/90` square with a hairline at the corner, in
/// a 44 dp touch target.
class _RemoveButton extends StatelessWidget {
  const _RemoveButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Remove from list',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: 'Remove from list',
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: EdgeInsets.all(KiroTokens.gutterXs),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: KiroTokens.surfaceContainerLowest90,
                    borderRadius: KiroTokens.borderXs,
                    border: Border.fromBorderSide(
                        BorderSide(color: KiroTokens.outlineVariant)),
                  ),
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(Icons.close_rounded,
                        color: KiroTokens.onSurface, size: 16),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListTile extends StatelessWidget {
  const _ListTile({
    required Key key,
    required this.item,
    required this.onOpen,
    required this.onRemove,
  }) : super(key: key);

  final SmallAnimeDetail item;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KiroTokens.background,
      child: SizedBox(
        height: 84,
        child: Center(
          child: KiroListRow(
            onTap: onOpen,
            leading: KiroThumb(imageUrl: item.imageUrl),
            title: item.title,
            subtitle: capitaliseType(item.type ?? ''),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline_rounded,
                  color: KiroTokens.onSurfaceVariant),
              tooltip: 'Remove from list',
              onPressed: onRemove,
            ),
          ),
        ),
      ),
    );
  }
}
