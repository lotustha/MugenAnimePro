import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/paged_feed.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/views/views/app_notice.dart';

/// The Wallpapers tab's grid: the last good page 1 of `All` from the cache at
/// once, then the network, then more pages as the grid is scrolled; one of
/// three filters; and the wallpapers this device has hidden.
///
/// The paging, the cache and the dropped late answers are [PagedFeed]'s. A
/// filter change clears the feed, which is what makes an answer for the old
/// filter land on nothing.
class WallpapersController extends GetxController {
  WallpapersController({MugenContentApi? api, GetStorage? box})
      : _injectedApi = api,
        _injectedBox = box;

  /// Key in the default GetStorage box holding the last good page 1 of `All`.
  static const cacheKey = 'wallpapers_feed_cache_v1';

  /// Key holding the ids hidden on this device, oldest first.
  static const hiddenKey = 'wallpapers_hidden_v1';

  /// The most hidden ids kept. Past it the oldest is let go.
  static const maxHidden = 500;

  final MugenContentApi? _injectedApi;
  MugenContentApi get _api => _injectedApi ?? Get.find<MugenContentApi>();

  final GetStorage? _injectedBox;
  GetStorage get _box => _injectedBox ?? GetStorage();

  final filter = WallpaperFilter.all.obs;

  late final PagedFeed<Wallpaper> feed = PagedFeed<Wallpaper>(
    // The filter is read when a page is asked for, so "load more" follows
    // the pill that is selected now.
    fetch: (page) => _api.wallpapers(page: page, kind: filter.value.kind),
    keyOf: (w) => w.id,
    cacheKey: cacheKey,
    fromJson: Wallpaper.fromJson,
    toJson: (w) => w.toJson(),
    box: _injectedBox,
    // Only `All` is kept: it is what the tab opens on.
    cacheable: () => filter.value == WallpaperFilter.all,
  );

  /// Ids hidden on this device, oldest first (a set that keeps its order).
  final hidden = <String>{}.obs;

  /// What the grid shows: the feed without the hidden ones.
  ///
  /// Reads both, also when one is empty, so an `Obx` that calls it is
  /// rebuilt by a change to either.
  List<Wallpaper> get visible {
    final nothingHidden = hidden.isEmpty;
    return [
      for (final w in feed.items)
        if (nothingHidden || !hidden.contains(w.id)) w,
    ];
  }

  @override
  void onInit() {
    super.onInit();
    _loadHidden();
    feed.paintCache();
    reload();
  }

  @override
  void onClose() {
    feed.dispose();
    super.onClose();
  }

  /// Chooses a filter: the grid is dropped and page 1 of the new one is
  /// asked for. `All` shows its cached page meanwhile; the others start from
  /// the skeleton. The filter already chosen does nothing.
  void setFilter(WallpaperFilter f) {
    if (f == filter.value) return;
    filter.value = f;
    feed.clear();
    if (f == WallpaperFilter.all) feed.paintCache();
    reload();
  }

  /// Fetches page 1 of the current filter again (first load, pull to
  /// refresh, Retry).
  ///
  /// With nothing on screen a failure is the page's own error state. With a
  /// grid on screen the grid stays, so the failure is said in a notice.
  Future<void> reload() async {
    final ok = await feed.reload();
    if (ok || visible.isEmpty) return;
    AppNotice.show(
      title: 'Couldn’t refresh',
      message: 'Showing the wallpapers you already have.',
      icon: Icons.wifi_off_rounded,
    );
  }

  /// Takes [w] out of the grid on this device, for good.
  void hide(Wallpaper w) {
    final id = w.id;
    if (id.isEmpty) return;
    // Hidden again: it moves to the newest end rather than being listed
    // twice.
    hidden.remove(id);
    hidden.add(id);
    while (hidden.length > maxHidden) {
      hidden.remove(hidden.first);
    }
    _saveHidden();
  }

  /// Brings a hidden wallpaper back (the notice's `Undo`).
  void unhide(String id) {
    if (hidden.remove(id)) _saveHidden();
  }

  void _loadHidden() {
    try {
      final raw = _box.read<dynamic>(hiddenKey);
      if (raw is! List) return;
      final ids = <String>{
        for (final entry in raw)
          if (entry is String && entry.isNotEmpty) entry,
      };
      final extra = ids.length - maxHidden;
      hidden.assignAll(extra > 0 ? ids.skip(extra) : ids);
    } catch (_) {
      // A list that cannot be read hides nothing.
    }
  }

  void _saveHidden() {
    try {
      _box.write(hiddenKey, hidden.toList(growable: false));
    } catch (_) {
      // It is hidden for this run either way.
    }
  }
}
