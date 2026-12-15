import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';

/// One page of a list endpoint.
class FeedPage<T> {
  final List<T> items;
  final int page, pages, total;

  const FeedPage({
    required this.items,
    required this.page,
    required this.pages,
    required this.total,
  });

  /// A page past the end comes back empty, so an empty page ends the list
  /// whatever `pages` says.
  bool get hasNext => items.isNotEmpty && page < pages;
}

/// A cache-first, refreshable, paged list: the state behind the News and
/// Wallpapers tabs.
///
/// - [paintCache] shows the last good page 1 before the network answers.
/// - [reload] fetches page 1 and replaces the list; a failure leaves the
///   list, the cache and the paging position alone.
/// - [loadMore] appends the next page, dropping ids already shown (new items
///   arrive every few hours, so page offsets drift).
/// - A generation counter drops any answer that was asked for before the
///   latest [reload], [clear] or [dispose].
///
/// Not a GetX controller: the screen's controller owns it and calls [dispose]
/// from its `onClose`. The Rx fields are for `Obx`.
class PagedFeed<T> {
  PagedFeed({
    required this.fetch,
    required this.keyOf,
    this.cacheKey,
    this.fromJson,
    this.toJson,
    GetStorage? box,
    this.cacheable,
  }) : _box = box;

  final Future<FeedPage<T>> Function(int page) fetch;
  final String Function(T) keyOf;

  /// Where page 1 is kept. Without it (or without [fromJson] / [toJson])
  /// nothing is read or written.
  final String? cacheKey;
  final T Function(Map<String, dynamic>)? fromJson;
  final Map<String, dynamic> Function(T)? toJson;

  /// Asked before each cache write; false skips it (a filtered list).
  final bool Function()? cacheable;

  final GetStorage? _box;
  GetStorage get _storage => _box ?? GetStorage();

  final items = <T>[].obs;

  /// A [reload] is in flight.
  final refreshing = false.obs;

  /// The last [reload] failed.
  final failed = false.obs;

  /// A [reload] has come back, with a page or with a failure.
  final loaded = false.obs;
  final loadingMore = false.obs;

  /// False until a reload succeeds: a list painted from the cache alone does
  /// not page.
  final hasNext = false.obs;

  /// The last [loadMore]'s failure. While it is set [loadMore] does nothing
  /// (it is called on every scroll tick); [retryMore] clears it.
  final moreError = Rxn<Object>();

  /// The number of successful reloads. Views pass it to
  /// `ContentImage.retryToken`, so a refresh retries the pictures that failed.
  /// [clear] does not reset it: a retry token must never repeat.
  final reloads = 0.obs;

  int _nextPage = 1;
  int _generation = 0;
  bool _disposed = false;

  bool get showSkeleton => items.isEmpty && !loaded.value;
  bool get showError => items.isEmpty && failed.value;
  bool get showEmpty => items.isEmpty && loaded.value && !failed.value;

  bool _stale(int generation) => _disposed || generation != _generation;

  List<T> _unique(Iterable<T> source, [Set<String>? seen]) {
    final keys = seen ?? <String>{};
    return [
      for (final item in source)
        if (keys.add(keyOf(item))) item,
    ];
  }

  /// Shows the cached page 1, if there is a readable one. Never throws, and
  /// does not touch [hasNext].
  void paintCache() {
    final key = cacheKey;
    final parse = fromJson;
    if (_disposed || key == null || parse == null) return;
    try {
      final raw = _storage.read<dynamic>(key);
      if (raw is! List) return;
      final parsed = <T>[
        for (final entry in raw)
          if (entry is Map) parse(Map<String, dynamic>.from(entry)),
      ];
      final unique = _unique(parsed);
      if (unique.isNotEmpty) items.assignAll(unique);
    } catch (_) {
      // A cache that cannot be read is no cache.
    }
  }

  void _writeCache(List<T> page) {
    final key = cacheKey;
    final encode = toJson;
    if (key == null || encode == null || page.isEmpty) return;
    try {
      if (!(cacheable?.call() ?? true)) return;
      // In memory now, on disk when the app leaves the screen: a write here
      // would encode the whole box on the frame the list paints.
      WriteBehind.instance
          .put(_storage, key, [for (final item in page) encode(item)]);
    } catch (_) {
      // The list is on screen either way.
    }
  }

  /// Fetches page 1 and replaces the list with it.
  ///
  /// False only when this call's own fetch failed. A call whose answer was
  /// dropped (a newer [reload] or [clear] started, or the feed was disposed)
  /// answers true: the newer call speaks for the screen, and there is nothing
  /// to tell the user about this one.
  Future<bool> reload() async {
    if (_disposed) return true;
    final generation = ++_generation;
    // A load-more in flight belongs to an older generation now and will be
    // dropped, so nothing else would ever release its flag: the footer would
    // spin for good and paging would be dead after a refresh that fails.
    loadingMore.value = false;
    refreshing.value = true;
    try {
      final page = await fetch(1);
      if (_stale(generation)) return true;
      final unique = _unique(page.items);
      items.assignAll(unique);
      _nextPage = 2;
      hasNext.value = page.hasNext;
      failed.value = false;
      moreError.value = null;
      reloads.value++;
      _writeCache(unique);
      return true;
    } catch (_) {
      if (_stale(generation)) return true;
      // The list, the cache, hasNext and the next page number stay as they
      // are: a failed refresh over a painted list changes nothing on screen.
      failed.value = true;
      return false;
    } finally {
      if (!_stale(generation)) {
        refreshing.value = false;
        loaded.value = true;
      }
    }
  }

  /// Appends the next page. Safe to call on every scroll tick.
  Future<void> loadMore() async {
    if (_disposed ||
        refreshing.value ||
        loadingMore.value ||
        !hasNext.value ||
        moreError.value != null) {
      return;
    }
    final generation = _generation;
    final number = _nextPage;
    loadingMore.value = true;
    try {
      final page = await fetch(number);
      if (_stale(generation)) return;
      final fresh = _unique(page.items, {for (final i in items) keyOf(i)});
      items.addAll(fresh);
      _nextPage = number + 1;
      // A page that adds nothing new (the server repeating itself) ends the
      // list rather than asking again for ever.
      hasNext.value = page.hasNext && fresh.isNotEmpty;
    } catch (e) {
      if (_stale(generation)) return;
      moreError.value = e;
    } finally {
      if (!_stale(generation)) loadingMore.value = false;
    }
  }

  /// Asks again for the page that failed.
  Future<void> retryMore() async {
    if (_disposed) return;
    moreError.value = null;
    await loadMore();
  }

  /// Back to before the first load, without loading (a filter change).
  /// Anything in flight is dropped when it lands.
  void clear() {
    _generation++;
    items.clear();
    _nextPage = 1;
    refreshing.value = false;
    failed.value = false;
    loaded.value = false;
    loadingMore.value = false;
    hasNext.value = false;
    moreError.value = null;
  }

  /// After this, later answers change nothing.
  void dispose() {
    _disposed = true;
    _generation++;
  }
}
