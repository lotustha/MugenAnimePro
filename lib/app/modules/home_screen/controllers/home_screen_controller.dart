import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';

class HomeScreenController extends GetxController {
  /// [tabs] is for tests. The app leaves it out and gets the tabs the cached
  /// server config leaves on.
  HomeScreenController({List<HomeTab>? tabs})
      : tabs = List.unmodifiable(tabs ?? homeTabsFromConfig());

  /// The enabled tabs, in bar order. Read once, when the shell is created:
  /// the bar and the page stack are built from this list, so a flag that
  /// changes in Firestore applies from the next launch.
  final List<HomeTab> tabs;

  /// The page on screen: a position in [tabs], or `tabs.length` for the
  /// Settings page, which has no tab.
  var currentIndex = 0.obs;

  /// Shows the page at [index]. This is the bar's own callback; everything
  /// else names the tab it wants with [show].
  void changePage(int index) {
    currentIndex.value = index;
  }

  /// Where [tab] is in the bar, or -1 when it is switched off. Never
  /// `tab.index`: with Wallpapers off, My List is the fourth item.
  int indexOf(HomeTab tab) => tabs.indexOf(tab);

  /// Switches to [tab]. Returns false, and stays where it is, when the tab
  /// is switched off.
  bool show(HomeTab tab) {
    final index = indexOf(tab);
    if (index < 0) return false;
    changePage(index);
    return true;
  }
}
