import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_history/controllers/manga_history_controller.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/adaptive.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The fewest rows the list tries to show before it waits for a scroll,
/// while the 18+ lock hides some of what is loaded: about a screenful.
const int _kFillRows = 12;

/// Every title opened in the reader, newest first, with delete. The titles
/// the 18+ lock hides are left out here, not in the fetch: the pager stops at
/// an empty page, and they are back at once when 18+ mode goes on.
class MangaHistoryView extends GetView<MangaHistoryController> {
  const MangaHistoryView({super.key});

  Future<void> _delete(BuildContext context, MangaContinueEntry e) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await controller.delete(e);
    messenger.showSnackBar(SnackBar(
        content: Text(ok
            ? 'Removed ${e.title} from history'
            : 'Couldn’t remove it. Try again.')));
  }

  Widget _list(BuildContext context, List<MangaContinueEntry> items) {
    final p = controller.paged;
    return LayoutBuilder(
      builder: (context, box) {
        // On a tablet the rows are a centred column. The list keeps the
        // page's width and pads itself instead (see columnInset), so it
        // scrolls from the margins too. A phone's rows span the screen and
        // bring their own gutter.
        final side = context.isTabletUi
            ? columnInset(context, box.maxWidth, maxWidth: kListColumnMaxWidth)
            : 0.0;
        return ListView.builder(
          key: const ValueKey('manga-history-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
              left: side,
              right: side,
              top: 8,
              bottom: 8 + MediaQuery.paddingOf(context).bottom),
          itemCount: items.length + 1,
          itemBuilder: (_, i) {
            if (i == items.length) {
              return PagedFooter(
                  loading: p.loading.value,
                  error: p.error.value,
                  onRetry: p.loadMore);
            }
            final e = items[i];
            return Dismissible(
              key: ValueKey('history-${e.slug}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.symmetric(horizontal: 24),
                color: KiroTokens.error.withValues(alpha: 0.2),
                child:
                    const Icon(Icons.delete_outline, color: KiroTokens.error),
              ),
              onDismissed: (_) => _delete(context, e),
              child: _HistoryTile(
                e: e,
                onTap: () => resumeMangaEntry(e),
                onDetail: () => openMangaDetail(e.slug,
                    title: e.title, thumbnail: e.thumbnail),
                onDelete: () => _delete(context, e),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = controller.paged;
    return KiroPage(
        child: Scaffold(
      backgroundColor: KiroTokens.background,
      appBar: const KiroPageAppBar(title: 'Reading history'),
      body: Obx(() {
        followMangaAdultLock();
        final items = mangaShown(p.items.toList(), (e) => e.slug);
        if (!p.loaded.value) return const MangaGridSkeleton();
        // The next page comes on a scroll, and a list with (nearly) all of
        // its rows hidden is too short to scroll: ask for it here instead.
        final hidden = p.items.length - items.length;
        final fill = hidden > 0 &&
            items.length < _kFillRows &&
            p.hasNext.value &&
            p.error.value == null;
        if (fill) {
          WidgetsBinding.instance.addPostFrameCallback((_) => p.loadMore());
        }
        if (p.unsupported.value) {
          return const KiroEmptyState(
              icon: Icons.history, title: 'History isn’t available right now');
        }
        if (items.isEmpty) {
          if (fill) return const MangaGridSkeleton();
          if (p.error.value != null) {
            return KiroErrorState(
                title: 'Couldn’t load your history.',
                // Pages of hidden rows may be in already: go on from there.
                onRetry:
                    p.items.isEmpty ? controller.refreshList : p.loadMore);
          }
          return const KiroEmptyState(
            icon: Icons.history,
            title: 'Nothing read yet',
            body: 'Chapters you open will show up here.',
          );
        }
        return RefreshIndicator(
          color: KiroTokens.onPrimaryContainer,
          backgroundColor: KiroTokens.primaryContainer,
          onRefresh: controller.refreshList,
          child: LoadMoreListener(
            onLoadMore: p.loadMore,
            child: _list(context, items),
          ),
        );
      }),
    ));
  }
}

class _HistoryTile extends StatelessWidget {
  final MangaContinueEntry e;
  final VoidCallback onTap;
  final VoidCallback onDetail;
  final VoidCallback onDelete;
  const _HistoryTile({
    required this.e,
    required this.onTap,
    required this.onDetail,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final when = e.updatedAt == null
        ? null
        : DateFormat('MMM d').format(e.updatedAt!.toLocal());
    return InkWell(
      onTap: onTap,
      onLongPress: onDetail,
      child: Padding(
        // On a tablet the row is already inside the centred column: 16, as
        // the shared list rows have, in place of the page gutter.
        padding: EdgeInsets.symmetric(
            horizontal: context.isTabletUi ? 16 : pageGutter(context),
            vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                  key: ValueKey('history-thumb-${e.slug}'),
                  width: 40,
                  height: 56,
                  child: MangaCover(url: e.thumbnail, memCacheWidth: 120)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: KiroText.titleMd),
                  const SizedBox(height: 2),
                  Text([e.positionLabel, if (when != null) when].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: kKiroRowSubtitle),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: e.fraction,
                      minHeight: 3,
                      color: KiroTokens.primary,
                      backgroundColor: KiroTokens.outlineVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Details',
              onPressed: onDetail,
              icon: const Icon(Icons.info_outline,
                  color: KiroTokens.onSurfaceVariant),
            ),
            IconButton(
              tooltip: 'Remove from history',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline,
                  color: KiroTokens.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
