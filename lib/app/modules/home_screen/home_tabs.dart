import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/model/server_config.dart';

/// The tabs of the home shell, in the order they are shown.
///
/// This is the full set. Which of them an install has comes from the server
/// config ([homeTabsFromConfig]), so a tab's place in the bar is its place
/// in that list, `HomeScreenController.indexOf(tab)`, and never
/// `HomeTab.x.index`: with Wallpapers off, My List is the fourth item.
enum HomeTab { home, manga, news, wallpapers, myList }

/// What the bottom bar and the tablet rail show for a tab.
typedef HomeDestination = ({String label, IconData icon, IconData active});

/// The label and the two icons (at rest, selected) of [tab]. The bar and the
/// rail both read this, so they cannot drift apart.
///
/// The redesign's glyphs (Material Symbols home, menu_book, newspaper,
/// wallpaper, bookmark): outlined at rest, filled when selected. The
/// wallpaper glyph is a line drawing either way; the colour and the bar
/// under it say which tab is on.
HomeDestination homeDestinationOf(HomeTab tab) => switch (tab) {
      HomeTab.home => (
          label: 'Home',
          icon: Icons.home_outlined,
          active: Icons.home,
        ),
      HomeTab.manga => (
          label: 'Manga',
          icon: Icons.menu_book_outlined,
          active: Icons.menu_book,
        ),
      HomeTab.news => (
          label: 'News',
          icon: Icons.newspaper_outlined,
          active: Icons.newspaper,
        ),
      HomeTab.wallpapers => (
          label: 'Wallpapers',
          icon: Icons.wallpaper_outlined,
          active: Icons.wallpaper,
        ),
      HomeTab.myList => (
          label: 'My List',
          icon: Icons.bookmark_border,
          active: Icons.bookmark,
        ),
    };

/// [HomeTab.values] in order, without the tabs that are switched off.
List<HomeTab> enabledHomeTabs({required bool news, required bool wallpapers}) =>
    [
      for (final tab in HomeTab.values)
        if (switch (tab) {
          HomeTab.news => news,
          HomeTab.wallpapers => wallpapers,
          _ => true,
        })
          tab,
    ];

/// The tabs this install shows, from the cached server config (`newsEnabled`
/// and `wallpapersEnabled`).
///
/// With no cached config (a first launch), or one that cannot be read, both
/// tabs are on, as in [ServerConfig.empty].
List<HomeTab> homeTabsFromConfig() {
  var config = ServerConfig.empty();
  try {
    final raw = GetStorage().read('serverConfig');
    if (raw != null) {
      config = ServerConfig.fromJson(Map<String, dynamic>.from(raw));
    }
  } catch (_) {
    // A cache that is not a config is no reason to lose the home screen.
  }
  return enabledHomeTabs(
    news: config.newsEnabled,
    wallpapers: config.wallpapersEnabled,
  );
}
