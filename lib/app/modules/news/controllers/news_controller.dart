import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/paged_feed.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/news_format.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The News tab's list: the last good page 1 from the cache at once, then
/// the network, then more pages as the list is scrolled.
///
/// The paging, the cache and the dropped late answers are [PagedFeed]'s; this
/// only wires the posts endpoint in and tells the user when a refresh over a
/// list that is already showing did not get through.
///
/// A list that has been on screen for hours is old news, and its later pages
/// have drifted into stories it already shows. [refreshIfStale] loads page 1
/// again once the last good load is [staleAfter] old; the shell calls it when
/// the tab is shown again, and this calls it when the app comes back to the
/// foreground.
class NewsController extends GetxController with WidgetsBindingObserver {
  NewsController({
    MugenContentApi? api,
    GetStorage? box,
    DateTime Function()? now,
  })  : _injectedApi = api,
        _injectedBox = box,
        _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// How old the last good load may be before the list is loaded again
  /// without being asked.
  static const staleAfter = Duration(minutes: 15);

  /// When page 1 last came back from the network. Null until it has.
  DateTime? _lastGood;

  /// Key in the default GetStorage box holding the last good page 1.
  static const cacheKey = 'news_feed_cache_v1';

  /// What makes a post the same post, for the feed's de-duplication and for
  /// the cards' keys: its id, or its slug when the list sends no id.
  ///
  /// A post is valid without an id (`Post.isValid` asks for a slug and a
  /// title). Keyed by id alone, a list whose posts all came without one would
  /// be one story long, since every post would share the key `''`.
  static String keyOf(Post post) => post.id.isNotEmpty ? post.id : post.slug;

  final MugenContentApi? _injectedApi;
  MugenContentApi get _api => _injectedApi ?? Get.find<MugenContentApi>();

  final GetStorage? _injectedBox;

  late final PagedFeed<Post> feed = PagedFeed<Post>(
    fetch: (page) => _api.posts(page: page),
    keyOf: keyOf,
    cacheKey: cacheKey,
    fromJson: Post.fromJson,
    toJson: (post) => post.toJson(),
    box: _injectedBox,
  );

  /// The chip picked, by the category's name; null is All.
  final filter = RxnString();

  /// The chips after All: the categories the loaded posts carry
  /// ([newsFilters]). Empty today, as the API sends none.
  List<String> get filters => newsFilters(feed.items);

  /// [filter] as one of [filters], or null (All) when it is not one: a
  /// refresh whose posts no longer carry it falls back to All.
  String? get activeFilter {
    final f = filter.value?.toLowerCase();
    if (f == null) return null;
    for (final name in filters) {
      if (name.toLowerCase() == f) return name;
    }
    return null;
  }

  /// The posts the page lists: all of them, or the [activeFilter]'s.
  List<Post> get visible {
    final f = activeFilter;
    final all = feed.items;
    return f == null
        ? all.toList(growable: false)
        : all.where((p) => newsMatches(p, f)).toList(growable: false);
  }

  /// Picks a chip (null is All).
  void setFilter(String? name) => filter.value = name;

  /// A category that is rare in the loaded pages leaves a list too short
  /// to scroll, so scrolling cannot ask for the next page. Asks for it here
  /// while the filtered list is shorter than [fewerThan] and there is a next
  /// page and nothing is out or has failed.
  void fillFilter({int fewerThan = 6}) {
    if (activeFilter == null) return;
    if (!feed.hasNext.value ||
        feed.loadingMore.value ||
        feed.refreshing.value ||
        feed.moreError.value != null) {
      return;
    }
    if (visible.length < fewerThan) feed.loadMore();
  }

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    feed.paintCache();
    reload();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    feed.dispose();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshIfStale();
  }

  /// Fetches page 1 again (first load, pull to refresh, Retry).
  ///
  /// With nothing on screen a failure is the page's own error state. With a
  /// list on screen the list stays, so the failure is said in a notice.
  Future<void> reload() async {
    final ok = await _load();
    if (ok || feed.items.isEmpty) return;
    AppNotice.show(
      title: 'Couldn’t refresh',
      message: 'Showing the news you already have.',
      icon: Icons.wifi_off_rounded,
    );
  }

  /// Loads page 1 again when the last good load is [staleAfter] old, or
  /// there has not been one. Nobody asked for this load, so a failure says
  /// nothing: the list stays, and the next call tries again. Does nothing
  /// while a load is already out.
  Future<void> refreshIfStale() async {
    if (feed.refreshing.value) return;
    final last = _lastGood;
    if (last != null && _now().difference(last) < staleAfter) return;
    await _load();
  }

  Future<bool> _load() async {
    final ok = await feed.reload();
    if (ok) _lastGood = _now();
    return ok;
  }
}
