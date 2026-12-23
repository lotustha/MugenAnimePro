import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';
import 'package:suraj_anime/app/modules/manga_shared/manga_widgets.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// Infinite-scroll results for one search / browse query. A new [query]
/// starts a fresh pager; the old one's late responses are dropped.
class MangaSearchResults extends StatefulWidget {
  final MangaSearchQuery query;

  /// Space to keep clear at the end (a bottom nav bar drawn over the list).
  final double bottomInset;
  const MangaSearchResults(
      {super.key, required this.query, this.bottomInset = 0});

  @override
  State<MangaSearchResults> createState() => _MangaSearchResultsState();
}

class _MangaSearchResultsState extends State<MangaSearchResults> {
  late PagedController<MangaCard> _pager;

  @override
  void initState() {
    super.initState();
    _pager = _start(widget.query);
  }

  PagedController<MangaCard> _start(MangaSearchQuery q) {
    final api = Get.find<MangaApi>();
    return PagedController<MangaCard>(
      (page) => api.searchPage(q, page: page),
      keyOf: (c) => c.slug,
    )
      ..onStart()
      ..loadMore();
  }

  @override
  void didUpdateWidget(MangaSearchResults old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query) {
      _pager.onDelete();
      _pager = _start(widget.query);
    }
  }

  @override
  void dispose() {
    _pager.onDelete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pager = _pager;
    return Obx(() {
      if (!pager.loaded.value) return const MangaGridSkeleton();
      final items = pager.items.toList();
      if (items.isEmpty) {
        if (pager.error.value != null) {
          return MangaErrorRetry(
              message: 'Search failed.', onRetry: pager.reset);
        }
        final what = widget.query.q.trim();
        return MangaEmptyState(
          icon: Icons.search_off,
          title: 'No results',
          body: what.isEmpty
              ? 'Nothing matches these filters.'
              : 'Nothing matched “$what”.',
        );
      }
      return RefreshIndicator(
        color: AppColors.brand,
        backgroundColor: AppColors.surface,
        onRefresh: pager.reset,
        child: LoadMoreListener(
          onLoadMore: pager.loadMore,
          child: CustomScrollView(
            key: const ValueKey('manga-search-results'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.symmetric(
                    horizontal: mangaGridGutter(context), vertical: 16),
                sliver: SliverGrid.builder(
                  gridDelegate: mangaGridDelegate(context),
                  itemCount: items.length,
                  // The grid wraps each item in a repaint boundary itself.
                  itemBuilder: (_, i) => MangaCardTile(
                      key: ValueKey(items[i].slug), m: items[i]),
                ),
              ),
              // Its own Obx: a page starting to load changes only the
              // footer, so the grid is not built again for it.
              SliverToBoxAdapter(
                child: Obx(() => PagedFooter(
                    loading: pager.loading.value,
                    error: pager.error.value,
                    onRetry: pager.loadMore)),
              ),
              SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset)),
            ],
          ),
        ),
      );
    });
  }
}

// ---- filters ---------------------------------------------------------------

/// The type and status values `/manga/search` filters on, with labels. The
/// server takes a type only when no genre is set (mangabats lists a genre
/// or a type, not both) and one genre at most.
const mangaTypeOptions = {
  'manhwa': 'Manhwa',
  'manhua': 'Manhua',
  'webtoons': 'Webtoons',
};
const mangaStatusOptions = {
  'ongoing': 'Ongoing',
  'completed': 'Completed',
};

/// The genre list for the filter sheet: the home's copy when it has one,
/// else a fetch.
Future<List<String>> mangaGenreOptions() async {
  if (Get.isRegistered<MangaHomeController>()) {
    final known = Get.find<MangaHomeController>().genres;
    if (known.isNotEmpty) return known.toList();
  }
  return Get.find<MangaApi>().genres();
}

/// App-bar button opening the filter sheet, badged with the filter count.
class MangaFilterButton extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const MangaFilterButton(
      {super.key, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Filters',
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: count > 0,
        label: Text('$count'),
        backgroundColor: AppColors.action,
        textColor: AppColors.onAction,
        child: const Icon(Icons.tune),
      ),
    );
  }
}

/// Type + status + one genre. Returns the new query, or null when dismissed.
Future<MangaSearchQuery?> showMangaFilterSheet(
    BuildContext context, MangaSearchQuery current) {
  return showModalBottomSheet<MangaSearchQuery>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.surfaceElevated,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => _FilterSheet(initial: current),
  );
}

class _FilterSheet extends StatefulWidget {
  final MangaSearchQuery initial;
  const _FilterSheet({required this.initial});

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? _type = widget.initial.type;
  late String? _status = widget.initial.status;
  late String? _genre = widget.initial.genres.firstOrNull;
  late final Future<List<String>> _genres = mangaGenreOptions();

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 8),
        child: Text(t,
            style: const TextStyle(
                color: AppColors.text, fontWeight: FontWeight.w800)),
      );

  // The picked chip is the off-white action pill with dark text and tick, as
  // FilterPill is; the accent is never a chip's fill or outline.
  Widget _choice(String label, bool selected, VoidCallback? onTap) =>
      ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: onTap == null ? null : (_) => onTap(),
        selectedColor: AppColors.action,
        checkmarkColor: AppColors.onAction,
        backgroundColor: AppColors.surface,
        side: BorderSide(
            color: selected ? AppColors.action : AppColors.border),
        labelStyle: TextStyle(
            color: selected ? AppColors.onAction : AppColors.textMuted,
            fontWeight: FontWeight.w700),
      );

  @override
  Widget build(BuildContext context) {
    // A genre wins over a type on the server, so the type row is inert
    // while a genre is picked.
    final typeEnabled = _genre == null;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (_, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Filters',
                          style: TextStyle(
                              color: AppColors.text,
                              fontWeight: FontWeight.w800,
                              fontSize: 17)),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _type = null;
                        _status = null;
                        _genre = null;
                      }),
                      child: const Text('Reset',
                          style: TextStyle(color: AppColors.text)),
                    ),
                  ],
                ),
                _label('Type'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _choice('Any', _type == null,
                      typeEnabled ? () => setState(() => _type = null) : null),
                  for (final e in mangaTypeOptions.entries)
                    _choice(
                        e.value,
                        _type == e.key,
                        typeEnabled
                            ? () => setState(() => _type = e.key)
                            : null),
                ]),
                if (!typeEnabled)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('Type applies when no genre is picked.',
                        style: TextStyle(
                            color: AppColors.textFaint, fontSize: 12)),
                  ),
                _label('Status'),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _choice('Any', _status == null,
                      () => setState(() => _status = null)),
                  for (final e in mangaStatusOptions.entries)
                    _choice(e.value, _status == e.key,
                        () => setState(() => _status = e.key)),
                ]),
                _label('Genre'),
                FutureBuilder<List<String>>(
                  future: _genres,
                  builder: (_, snap) {
                    if (snap.connectionState != ConnectionState.done) {
                      return const Padding(
                        padding: EdgeInsets.all(12),
                        child: Center(
                            child: CircularProgressIndicator(
                                color: AppColors.brand)),
                      );
                    }
                    final list = snap.data ?? const <String>[];
                    if (list.isEmpty) {
                      return const Text('Genres unavailable',
                          style: TextStyle(color: AppColors.textMuted));
                    }
                    return Wrap(spacing: 8, runSpacing: 8, children: [
                      _choice('Any', _genre == null,
                          () => setState(() => _genre = null)),
                      for (final g in list)
                        _choice(g, _genre == g,
                            () => setState(() => _genre = g)),
                    ]);
                  },
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('manga-filter-apply'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.action,
                      foregroundColor: AppColors.onAction),
                  onPressed: () => Navigator.of(context).pop(
                    widget.initial.copyWith(
                      type: () => _genre == null ? _type : null,
                      status: () => _status,
                      genres: [if (_genre != null) _genre!],
                    ),
                  ),
                  child: const Text('Apply'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
