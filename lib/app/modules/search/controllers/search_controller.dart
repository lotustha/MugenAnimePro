import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/model/genera.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/widget/language_badge.dart';

class SearchViewController extends GetxController {
  SearchViewController({
    CatalogueSource Function(CatalogueId id)? sourceById,
    LanguageFilter? initialChip,
    bool Function()? showHindi,
  })  : _sourceById =
            sourceById ?? ((id) => Get.find<Catalogue>().sourceById(id)),
        _showHindi = showHindi ??
            (() => Get.isRegistered<HomeFilter>()
                ? Get.find<HomeFilter>().hindiOn
                : true),
        chip = (initialChip ??
                (Get.isRegistered<HomeFilter>()
                    ? Get.find<HomeFilter>().shown
                    : LanguageFilter.all))
            .obs;

  // --- Dependencies ---
  final CatalogueSource Function(CatalogueId id) _sourceById;

  /// The Hindi switch. Off, results are Sub/Dub only whatever the chip.
  final bool Function() _showHindi;
  late final GetStorage _storageBox = GetStorage();

  // --- UI Controllers ---
  final TextEditingController searchController = TextEditingController();

  /// The pull-to-refresh controller, owned by the view rather than by this.
  ///
  /// It used to be a field here, disposed in [onClose]. GetX deletes the
  /// controller while the page's widgets can still rebuild, and
  /// `RefreshController.dispose` nulls the very ValueNotifier that
  /// `RefreshIndicatorState.build` reads back as non-null -- "type 'Null' is
  /// not a subtype of type 'RefreshStatus'". Flutter swaps in an ErrorWidget,
  /// the slot is a sliver, and inserting a RenderErrorBox throws again, this
  /// time fatally and unrecoverably. Crashlytics filed the two halves as
  /// separate issues; together they were 62 users in three days, all on this
  /// route. The view now creates one per mount and detaches it here on the way
  /// out, so a disposed controller is unreachable from a live widget.
  RefreshController? _refresh;

  void attachRefreshController(RefreshController controller) =>
      _refresh = controller;

  void detachRefreshController(RefreshController controller) {
    if (identical(_refresh, controller)) _refresh = null;
  }

  // --- State Variables ---
  /// What the grid shows: [_loaded] narrowed by [chip].
  final RxList<SmallAnimeDetail> animeList = <SmallAnimeDetail>[].obs;
  final RxList<String> recentSearches = <String>[].obs;
  final RxBool isLoading = false.obs;

  /// The selected genre (the name the genre chips carry), not a
  /// source-specific path; each catalogue maps it with `searchFilterFor`.
  final RxString genre = ''.obs;

  /// The results' own language chip. It starts from the Home filter but
  /// never writes it back.
  final Rx<LanguageFilter> chip;

  /// One line above the results when a genre only one catalogue can apply
  /// narrows the search; empty otherwise.
  final RxString note = ''.obs;

  Timer? _debounce;
  final List<SmallAnimeDetail> _loaded = [];
  final Map<CatalogueId, int> _page = {};
  final Set<CatalogueId> _done = {};
  int _generation = 0;

  /// Consecutive failed load-more pages per catalogue; two end it for this
  /// query.
  final Map<CatalogueId, int> _fails = {};

  /// Catalogues that have contributed items to this query's results.
  final Set<CatalogueId> _produced = {};

  /// A chip switch wanted a fetch while one was in flight.
  bool _recheckAfterLoad = false;

  // --- Constants ---
  static const String _recentSearchesKey = 'recent_searches';
  final Map<String, String> genresMap = Genres.globalGenresMap;

  /// Badges only where both catalogues can appear together.
  bool get showBadges => effectiveChip == LanguageFilter.all;

  /// Whether Hindi titles may be shown (the Hindi switch).
  bool get hindiOn => _showHindi();

  /// The chip narrowed by the Hindi switch: what the results follow.
  LanguageFilter get effectiveChip =>
      effectiveFilter(chip.value, showHindi: hindiOn);

  /// The chip drawn as selected.
  LanguageFilter get shownChipValue =>
      shownChip(chip.value, showHindi: hindiOn);

  /// Catalogues the chip allows that can apply the genre (or no genre set).
  Iterable<CatalogueId> get _allowed =>
      _order.where((id) => effectiveChip.allows(id) && _canApply(id));

  /// Whether [id] can honour the selected genre (trivially yes with none).
  /// Anikoto's `/search/<kw>` ignores genres, so with a keyword it cannot.
  bool _canApply(CatalogueId id) {
    if (genre.value.isEmpty) return true;
    if (_filterFor(id) == null) return false;
    return !(id == CatalogueId.anikoto &&
        searchController.text.trim().isNotEmpty);
  }

  // Sub/Dub leads each alternated pair, as on the Home shelves.
  static const _order = [CatalogueId.anikoto, CatalogueId.hindi];

  String? _filterFor(CatalogueId id) =>
      _sourceById(id).searchFilterFor(genre.value);

  /// Whether a catalogue the chip allows still has pages.
  bool get hasMore => _allowed.any((id) => !_done.contains(id));

  /// Selects a genre and refreshes the note. Call [onRefresh] to search.
  void setGenre(String slug) {
    genre.value = slug.trim();
    _updateNote();
  }

  void _updateNote() {
    if (genre.value.isEmpty) {
      note.value = '';
      return;
    }
    final able = [
      for (final id in _order)
        if (_canApply(id)) id
    ];
    note.value = able.length == 1
        ? 'Only ${LanguageBadge.labelOf(able.first)} results match this filter'
        : '';
  }

  @override
  void onInit() {
    super.onInit();
    _loadRecentSearches();
    _handleInitialArguments();
  }

  /// Use onReady for actions that should happen after the widget is rendered.
  @override
  void onReady() {
    super.onReady();
  }

  @override
  void onClose() {
    _debounce?.cancel();
    searchController.dispose();
    super.onClose();
  }

  /// Helper to process arguments passed to the route.
  ///
  /// Only a genre id means anything here, but the route is reachable from
  /// places that pass other things -- a `SmallAnimeDetail` among them, which
  /// made `as String?` throw on the way into search. Anything that is not a
  /// usable genre string just opens plain search.
  void _handleInitialArguments() {
    final args = Get.arguments;
    if (args is! String) return;
    final genreId = args.trim();
    if (genreId.isEmpty) return;
    setGenre(genreId);
    onRefresh();
  }

  Future<void> onRefresh() async {
    _generation++;
    _loaded.clear();
    _page.clear();
    _done.clear();
    _fails.clear();
    _produced.clear();
    _recheckAfterLoad = false;
    _busy = false;
    isLoading.value = false;
    _updateNote();
    animeList.clear();
    await loadMore();
    _refresh?.refreshCompleted();
  }

  /// Handles loading more data on scroll.
  Future<void> onLoading() async {
    await loadMore();
    _refresh?.loadComplete();
  }

  void _refilter() {
    animeList.assignAll(filterItems(_loaded, effectiveChip));
    if (!hasMore) {
      _refresh?.loadNoData();
    } else {
      _refresh?.resetNoData();
    }
  }

  /// Re-filters what is loaded; fetches only when that leaves nothing to
  /// show but the newly allowed catalogue still has pages.
  Future<void> setChip(LanguageFilter f) async {
    chip.value = f;
    _refilter();
    if (animeList.isEmpty && hasMore) {
      // A load in flight was asked for the old chip's catalogues: fetch for
      // this one once it lands, or the list stays empty.
      if (_busy) {
        _recheckAfterLoad = true;
      } else {
        await loadMore();
      }
    }
  }

  /// Called when the search text field value changes.
  void onSearchChanged(String query) {
    if (_debounce?.isActive ?? false) _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      // No need to clear the list here, fetchAnime will handle it.
      if (query.isNotEmpty) {
        _saveSearchQuery(query);
        // A new search should always start from page 1 and replace old data.
        onRefresh();
      } else {
        // If query is empty, clear the list to show recent searches.
        animeList.clear();
      }
      // Trigger UI update if needed, though GetX handles this for .obs variables.
      update();
    });
  }

  /// Executes a search using a term from the recent searches list.
  void searchFromRecent(String query) {
    searchController.text = query;
    onSearchChanged(query);
  }

  /// Removes a specific term from the recent searches list.
  void removeRecentSearch(String term) {
    recentSearches.remove(term);
    _storageBox.write(_recentSearchesKey, recentSearches.toList());
  }

  /// Clears all recent search history.
  void clearAllRecentSearches() {
    recentSearches.clear();
    _storageBox.remove(_recentSearchesKey);
  }

  bool _busy = false;

  /// Fetches the next page of every allowed, unfinished catalogue in
  /// parallel and appends their results alternated. An empty page finishes a
  /// catalogue; a failed one stays in play and is retried next time, except
  /// that a load-more page (page > 1) failing twice in a row finishes it too.
  Future<void> loadMore() async {
    if (_busy) return;
    final query = searchController.text;
    final ids = _allowed.where((id) => !_done.contains(id)).toList();
    if (ids.isEmpty) {
      isLoading.value = false;
      _refilter();
      return;
    }
    _busy = true;
    isLoading.value = true;
    final gen = _generation;
    try {
      final failed = <CatalogueId>{};
      final batches = await Future.wait(ids.map((id) async {
        final next = (_page[id] ?? 0) + 1;
        try {
          final items = await _sourceById(id).search(query,
              filterList: genre.value.isEmpty ? '' : (_filterFor(id) ?? ''),
              page: next);
          if (gen != _generation) return <SmallAnimeDetail>[];
          _page[id] = next;
          _fails.remove(id);
          if (items.isEmpty) _done.add(id);
          if (items.isNotEmpty) _produced.add(id);
          return items;
        } catch (_) {
          if (gen != _generation) return <SmallAnimeDetail>[];
          failed.add(id);
          if (next > 1 && (_fails[id] = (_fails[id] ?? 0) + 1) >= 2) {
            _done.add(id);
          }
          return <SmallAnimeDetail>[];
        }
      }));
      if (gen != _generation) return;
      _loaded.addAll(batches.length == 1
          ? batches.first
          : alternate(batches[0], batches[1]));
      // Quiet when another catalogue is already filling the list.
      if (failed.length == ids.length &&
          !_produced.any((id) => !failed.contains(id))) {
        notifyLoadFailed();
      }
      _refilter();
    } finally {
      if (gen == _generation) {
        isLoading.value = false;
        _busy = false;
      }
    }
    if (gen == _generation && _recheckAfterLoad) {
      _recheckAfterLoad = false;
      if (animeList.isEmpty && hasMore) await loadMore();
    }
  }

  @visibleForTesting
  void notifyLoadFailed() => AppNotice.show(
        title: 'Error',
        message: 'Failed to load anime. Please try again.',
      );

  // --- Private Helper Methods ---

  /// Loads the list of recent searches from local storage.
  void _loadRecentSearches() {
    final List<dynamic>? storedSearches =
        _storageBox.read<List<dynamic>>(_recentSearchesKey);
    if (storedSearches != null) {
      recentSearches.value = storedSearches.map((e) => e.toString()).toList();
    }
  }

  /// Saves a new search query to the top of the recent searches list.
  void _saveSearchQuery(String query) {
    final String trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty) return;

    recentSearches.remove(trimmedQuery);
    recentSearches.insert(0, trimmedQuery);

    if (recentSearches.length > 10) {
      recentSearches.removeLast();
    }

    _storageBox.write(_recentSearchesKey, recentSearches.toList());
  }
}
