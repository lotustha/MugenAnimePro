import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';
import 'package:suraj_anime/app/data/sources/catalogue.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';

/// What a "View all" listing shows: one api per catalogue it pages. Two
/// entries make a mixed listing (language chips, alternating pages).
class ViewMoreArgs {
  const ViewMoreArgs({
    required this.title,
    required this.apis,
    this.isManga = false,
  });

  final String title;
  final Map<CatalogueId, String> apis;
  final bool isManga;

  /// Accepts [ViewMoreArgs] or the legacy `[title, api, isManga]` list, whose
  /// single api belongs to the Hindi source (the only one those callers had).
  factory ViewMoreArgs.from(Object? raw) {
    if (raw is ViewMoreArgs) return raw;
    final l = raw as List;
    return ViewMoreArgs(
      title: l[0] as String,
      apis: {CatalogueId.hindi: l[1] as String},
      isManga: l.length > 2 && l[2] == true,
    );
  }
}

class ViewMoreController extends GetxController {
  ViewMoreController({
    ViewMoreArgs? args,
    CatalogueSource Function(CatalogueId id)? sourceById,
  })  : args = args ?? ViewMoreArgs.from(Get.arguments),
        _sourceById =
            sourceById ?? ((id) => Get.find<Catalogue>().sourceById(id));

  final ViewMoreArgs args;
  final CatalogueSource Function(CatalogueId id) _sourceById;

  String get title => args.title;
  bool get isManga => args.isManga;
  bool get isMixed => args.apis.length > 1;

  /// What the grid shows: [_loaded] narrowed by the listing chip.
  final RxList<SmallAnimeDetail> animeList = <SmallAnimeDetail>[].obs;
  final isLoading = false.obs;

  /// Nothing to show because the load failed, as opposed to a listing that
  /// is genuinely empty: the page then says so and offers [retry] instead of
  /// "No anime found".
  final loadFailed = false.obs;

  /// The listing's own chip; local, never written to the global [HomeFilter].
  final Rx<LanguageFilter> chip = LanguageFilter.all.obs;

  /// Badges only where both catalogues can appear together.
  bool get showBadges => isMixed && effectiveChip == LanguageFilter.all;

  /// Whether Hindi titles may be shown (the Hindi switch).
  bool get hindiOn =>
      Get.isRegistered<HomeFilter>() ? Get.find<HomeFilter>().hindiOn : true;

  /// The chip, narrowed to Sub/Dub while Hindi is off. Only a mixed listing
  /// is narrowed: a Hindi-only listing was opened on purpose.
  LanguageFilter get effectiveChip =>
      isMixed ? effectiveFilter(chip.value, showHindi: hindiOn) : chip.value;

  /// The chip drawn as selected.
  LanguageFilter get shownChipValue =>
      shownChip(chip.value, showHindi: hindiOn);

  final List<SmallAnimeDetail> _loaded = [];
  final Map<CatalogueId, int> _page = {};
  final Set<CatalogueId> _done = {};

  /// Consecutive failed load-more pages per catalogue; two end it.
  final Map<CatalogueId, int> _fails = {};

  /// Catalogues that have contributed items to this listing.
  final Set<CatalogueId> _produced = {};

  Iterable<CatalogueId> get _allowed =>
      args.apis.keys.where((id) => effectiveChip.allows(id));

  /// Whether a catalogue the chip allows still has pages.
  bool get hasMore => _allowed.any((id) => !_done.contains(id));

  /// The pull-to-refresh controller, owned by the view rather than by this.
  ///
  /// A `RefreshController` on a GetX controller outlives the widget that uses
  /// it and is disposed on a schedule of its own. `RefreshController.dispose`
  /// nulls the ValueNotifier that `RefreshIndicatorState.build` reads back as
  /// non-null, and the resulting ErrorWidget lands in a sliver slot, where
  /// inserting its RenderErrorBox throws again -- fatally. See
  /// `SearchViewController` for the Crashlytics trail.
  RefreshController? _refresh;

  void attachRefreshController(RefreshController controller) =>
      _refresh = controller;

  void detachRefreshController(RefreshController controller) {
    if (identical(_refresh, controller)) _refresh = null;
  }

  void _refilter() {
    animeList.assignAll(filterItems(_loaded, effectiveChip));
    if (!hasMore) {
      _refresh?.loadNoData();
    } else {
      _refresh?.resetNoData();
    }
  }

  /// Re-filters what is already loaded. It only fetches when that leaves
  /// nothing to show but the newly allowed catalogue still has pages, so an
  /// empty list is never a dead end.
  Future<void> setChip(LanguageFilter f) async {
    if (!isMixed) return;
    chip.value = f;
    _refilter();
    if (animeList.isEmpty && hasMore) await loadMore();
  }

  Future<void> onRefresh() async {
    _loaded.clear();
    _page.clear();
    _done.clear();
    _fails.clear();
    _produced.clear();
    animeList.clear();
    await loadMore();
    _refresh?.refreshCompleted();
  }

  /// The error page's Retry: the first page again, from where it failed (a
  /// failed first page never advanced a catalogue).
  Future<void> retry() async {
    loadFailed.value = false;
    await loadMore();
  }

  Future<void> onLoading() async {
    await loadMore();
    _refresh?.loadComplete();
  }

  bool _busy = false;

  /// Fetches the next page of every allowed, unfinished catalogue in
  /// parallel and appends their results alternated. An empty page finishes a
  /// catalogue; a failed one stays in play and is retried next time, except
  /// that a load-more page (page > 1) failing twice in a row finishes it too.
  Future<void> loadMore() async {
    if (_busy) return;
    final ids = _allowed.where((id) => !_done.contains(id)).toList();
    if (ids.isEmpty) return;
    _busy = true;
    isLoading.value = true;
    try {
      final failed = <CatalogueId>{};
      final batches = await Future.wait(ids.map((id) async {
        final next = (_page[id] ?? 0) + 1;
        try {
          final items = await _sourceById(id).browse(args.apis[id]!, next);
          _page[id] = next;
          _fails.remove(id);
          if (items.isEmpty) _done.add(id);
          if (items.isNotEmpty) _produced.add(id);
          return items;
        } catch (_) {
          failed.add(id);
          if (next > 1 && (_fails[id] = (_fails[id] ?? 0) + 1) >= 2) {
            _done.add(id);
          }
          return <SmallAnimeDetail>[];
        }
      }));
      _loaded.addAll(batches.length == 1
          ? batches.first
          : alternate(batches[0], batches[1]));
      _refilter();
      final allFailed = failed.length == ids.length;
      // Nothing on screen after a failure is the error page's to explain,
      // with its Retry; a notice is for a failure under cards already shown,
      // and is quiet when another catalogue is already filling the list.
      loadFailed.value = allFailed && animeList.isEmpty;
      if (allFailed &&
          animeList.isNotEmpty &&
          !_produced.any((id) => !failed.contains(id))) {
        notifyLoadFailed();
      }
    } finally {
      isLoading.value = false;
      _busy = false;
    }
  }

  @visibleForTesting
  void notifyLoadFailed() =>
      AppNotice.show(title: 'Error', message: 'Failed to load anime');
}
