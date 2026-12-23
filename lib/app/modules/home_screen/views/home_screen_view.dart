import 'package:suraj_anime/app/modules/cast/cast_ui.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/hi_anime_home_view.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/manga_home/views/manga_home_view.dart';
import 'package:suraj_anime/app/modules/news/views/news_view.dart';
import 'package:suraj_anime/app/modules/settings/bindings/settings_binding.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/modules/settings/views/settings_view.dart';
import 'package:suraj_anime/app/modules/wallpapers/wallpaper_set_resume.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpapers_view.dart';
import 'package:suraj_anime/app/data/mugen_message_center.dart';
import 'package:suraj_anime/app/data/notification_service_provider.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/app_identity.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/utils/preferred_language.dart';
import 'package:suraj_anime/app/views/views/preferred_language_widgets.dart';
import 'package:suraj_anime/app/views/views/profile_avatar.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';

import '../controllers/home_screen_controller.dart';
import 'app_bottom_nav.dart';
import 'lazy_indexed_stack.dart';

/// Width of the rail with its labels under the icons (Material's own), and
/// of the column the icons keep when the labels move beside them.
const double _kRailWidth = 80;

/// Narrowest the rail is once it is extended.
const double _kRailExtendedWidth = 220;

/// What the rail leaves after a label that is beside its icon (Material's
/// own).
const double _kRailLabelEnd = 8;

/// Width of the mark at the head of the rail.
const double _kRailMarkWidth = 32;

/// The rail's labels. The selected one is the widest: it is the one the
/// extended rail is measured by.
const TextStyle _kRailSelectedLabel = TextStyle(
  color: AppColors.text,
  fontWeight: FontWeight.bold,
);
const TextStyle _kRailLabel = TextStyle(color: AppColors.textMuted);

/// "Kiro" beside the mark, as the phone's Home header writes it.
const TextStyle _kRailNameStyle = TextStyle(
  fontFamily: kDisplayFont,
  color: AppColors.text,
  fontSize: 18,
  fontWeight: FontWeight.w700,
);

/// What the profile button at the foot of the rail says and does.
const String _kRailProfileLabel = 'Settings';

class HomeScreenView extends StatefulWidget {
  const HomeScreenView({super.key});

  @override
  State<HomeScreenView> createState() => _HomeScreenViewState();
}

class _HomeScreenViewState extends State<HomeScreenView> {
  final HomeScreenController controller = Get.put(HomeScreenController());

  /// Tells a tab that it is on screen again.
  late final Worker _tabShown;

  @override
  void initState() {
    super.initState();
    _tabShown = ever<int>(controller.currentIndex, _onTabShown);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.setOverlay(Overlay.of(context));
      // Replay a notification tap that cold-started the app. Must run here:
      // the splash clears the route stack, so anything pushed earlier is lost.
      NotificationService.flushLaunchRoute();
      // Android may have restarted the app because a wallpaper was set from
      // the preview: back to the Wallpapers tab, with the notice the preview
      // could not show. Also empties the wallpaper temp folders.
      resumeAfterWallpaperSet(box: GetStorage(), show: controller.show);
      _launchMessages = MugenMessageCenter.checkAndShow();
    });
    // Viewers from before the 18+ question get it once, a moment after home
    // appears. A timer, not a delayed future, so leaving home cancels it.
    // The language question (viewers signed in before it existed) takes
    // its turn after the 18+ one and the launch messages have closed, so
    // they never stack.
    if (!AdultMode.instance.asked || !PreferredLanguage.instance.answered) {
      _askAdultMode = Timer(kAdultModeAskDelay, _askOnce);
    }
  }

  /// The one-time questions, one after the other.
  Future<void> _askOnce() async {
    if (!mounted) return;
    if (!AdultMode.instance.asked) await maybeAskAdultModeOnce(context);
    if (!mounted) return;
    await maybeAskLanguageOnce(context, launchMessages: _launchMessages);
  }

  /// The message center's run this launch (fetch and dialogs), set once
  /// Home's first frame is up.
  Future<void>? _launchMessages;

  /// The pending one-time 18+ question; see [maybeAskAdultModeOnce].
  Timer? _askAdultMode;

  @override
  void dispose() {
    _askAdultMode?.cancel();
    _tabShown.dispose();
    super.dispose();
  }

  /// A page is built once and kept, so News would go on showing the stories
  /// it loaded hours ago: coming back to the tab loads them again when they
  /// are old. A News page that was never opened has nothing to refresh.
  void _onTabShown(int index) {
    if (index < 0 || index >= controller.tabs.length) return;
    if (controller.tabs[index] != HomeTab.news) return;
    if (!Get.isRegistered<NewsController>() ||
        Get.isPrepared<NewsController>()) {
      return;
    }
    Get.find<NewsController>().refreshIfStale();
  }

  /// The page behind [tab].
  WidgetBuilder _pageOf(HomeTab tab) => switch (tab) {
        HomeTab.home => (_) => HiAnimeHomeView(),
        HomeTab.manga => (_) => const MangaHomeView(embedded: true),
        HomeTab.news => (_) => const NewsView(embedded: true),
        HomeTab.wallpapers => (_) => const WallpapersView(embedded: true),
        HomeTab.myList => (_) => SmallAnimeListGridView(),
      };

  /// One page for each enabled tab, in bar order, then Settings. Settings is
  /// the last page, has no destination, and nothing selects it (it opens as
  /// a pushed route); it is kept in the stack only to avoid churn.
  late final List<WidgetBuilder> _builders = [
    for (final tab in controller.tabs) _pageOf(tab),
    (_) => const SettingsView(),
  ];

  /// The pages built the first time they are shown, not at launch: an
  /// IndexedStack builds every child, and the manga, news and wallpaper
  /// feeds are network work nobody asked for until then. Home, My List and
  /// Settings are built at launch.
  late final Set<int> _lazy = {
    for (final tab in const [HomeTab.manga, HomeTab.news, HomeTab.wallpapers])
      if (controller.tabs.contains(tab)) controller.indexOf(tab),
  };

  /// Keeps the pages when the shell around them changes shape.
  ///
  /// The rail shell holds them inside a Row and the bottom-bar shell holds
  /// them directly, so without this a tablet window dragged narrower than
  /// 600 dp in split screen (and back) would build every page again and
  /// lose each one's scroll position. A global key moves the same subtree
  /// from one shell to the other instead.
  final GlobalKey _pagesKey = GlobalKey(debugLabel: 'homeShellPages');

  @override
  Widget build(BuildContext context) {
    // Every page is built once and then kept (LazyIndexedStack), so a tab
    // switch rebuilds none of them.
    final body = KeyedSubtree(
      key: _pagesKey,
      child: Obx(() => LazyIndexedStack(
            index: controller.currentIndex.value,
            lazy: _lazy,
            builders: _builders,
          )),
    );

    // Material 3 puts navigation at the side once a window is medium or wider:
    // a bottom bar on a tablet wastes the short axis and leaves the controls a
    // long thumb-reach from the content.
    //
    // isWideDevice, NOT isTabletLayout: a phone held sideways is a medium
    // window, so it was being given the rail -- which then overflowed its own
    // 384dp-tall window by 8.8px, striping the last destination. It also meant
    // rotating the phone swapped the entire shell, rebuilding every tab and
    // losing their scroll positions. A device's shortest side does not change
    // when the screen turns.
    if (context.isWideDevice) {
      return Scaffold(
        body: Row(
          children: [
            // The read has to happen HERE, inside the reactive closure.
            // _buildNavRail returns a LayoutBuilder, and its builder runs later
            // and outside this scope -- so reading currentIndex down there
            // registered nothing, and an Obx that registers nothing throws
            // "improper use of a GetX". In debug that is a red screen; in
            // release it is a blank grey rectangle where the entire shell
            // should be, which is what tablet users were looking at.
            Obx(() => _buildNavRail(context, controller.currentIndex.value)),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: body,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Casting: the mini controller rides above the tabs.
          const MiniCastBar(),
          Obx(() => AppBottomNav(
                currentIndex: controller.currentIndex.value,
                onTap: controller.changePage,
                tabs: controller.tabs,
              )),
        ],
      ),
    );
  }

  Widget _buildNavRail(BuildContext context, int index) {
    // A rail is a Column of fixed-height destinations: in a window shorter
    // than they add up to -- a small tablet split-screen, say -- it overflows
    // rather than compressing. Scrolling inside a min-height box is the
    // documented way to let it shrink, and costs nothing when it fits.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: _rail(context, index),
          ),
        ),
      ),
    );
  }

  /// [index] is passed in rather than read here: this runs inside a
  /// LayoutBuilder callback, which is outside the Obx that wraps it.
  Widget _rail(BuildContext context, int index) {
    final destinations = controller.tabs.map(homeDestinationOf).toList();
    // Held upright the tablet keeps the thin rail, labels under the icons.
    // Sideways there is width to spare, so the same rail is extended: labels
    // beside the icons and the name beside the mark.
    //
    // The same NavigationRail either way, at the same place in the tree, so
    // turning the tablet rebuilds nothing beside it: the tab and its pages
    // stay as they were.
    final extended = context.layoutSize == WindowSize.expanded;
    final extendedWidth = extended
        ? _extendedRailWidth(context, [for (final d in destinations) d.label])
        : _kRailExtendedWidth;
    return NavigationRail(
      // Settings (the page past the last tab) has no rail destination, and
      // NavigationRail asserts on an out-of-range index — null correctly
      // means "nothing selected".
      selectedIndex: index < controller.tabs.length ? index : null,
      onDestinationSelected: controller.changePage,
      backgroundColor: AppColors.background,
      indicatorColor: AppColors.surface,
      extended: extended,
      // An extended rail writes its labels itself, beside the icons.
      labelType: extended
          ? NavigationRailLabelType.none
          : NavigationRailLabelType.all,
      minExtendedWidth: extendedWidth,
      selectedIconTheme: const IconThemeData(color: AppColors.text),
      unselectedIconTheme: const IconThemeData(color: AppColors.textMuted),
      selectedLabelTextStyle: _kRailSelectedLabel,
      unselectedLabelTextStyle: _kRailLabel,
      leading: _RailHeader(extended: extended, width: extendedWidth),
      trailing: _RailProfile(extended: extended, width: extendedWidth),
      trailingAtBottom: true,
      destinations: [
        // The same destinations as the bottom bar, from the same function.
        for (final d in destinations)
          NavigationRailDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.active),
            label: Text(d.label),
          ),
      ],
    );
  }
}

/// How wide the extended rail is: [_kRailExtendedWidth], or as much more as
/// its longest word needs at the system text size.
///
/// The rail gives every destination this width and no more thought: one
/// whose label is longer is simply wider than the others, and the rail
/// centres each on its own, so the icons stop lining up. Measured here, the
/// longest label fits and every row is the same width.
double _extendedRailWidth(BuildContext context, List<String> labels) {
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);
  double widthOf(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      // The same scaling the rail's own Text gets.
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var label = widthOf(_kRailProfileLabel, _kRailLabel);
  for (final l in labels) {
    label = math.max(label, widthOf(l, _kRailSelectedLabel));
  }
  final byLabels = _kRailWidth + label + _kRailLabelEnd;
  final byName = _RailHeader.nameStart +
      widthOf(kAppName, _kRailNameStyle) +
      _kRailLabelEnd;
  return math.max(
    _kRailExtendedWidth,
    math.max(byLabels, byName).ceilToDouble(),
  );
}

/// A part of the extended rail that is not a destination: as wide as the
/// rail, growing with it while it opens out, its content held to the
/// leading edge.
class _RailExtension extends StatelessWidget {
  const _RailExtension({required this.width, required this.child});

  /// Width of the rail once extended.
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = NavigationRail.extendedAnimation(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) => SizedBox(
        width: lerpDouble(_kRailWidth, width, animation.value),
        child: child,
      ),
    );
  }
}

/// The head of the rail: the mark, over the icons. The one logo of the
/// tablet shell (Home's header drops its own there). Extended, the name is
/// written beside it.
class _RailHeader extends StatelessWidget {
  const _RailHeader({required this.extended, required this.width});

  final bool extended;

  /// Width of the rail once extended.
  final double width;

  /// The mark is centred over the icons' column.
  static const double _markStart = (_kRailWidth - _kRailMarkWidth) / 2;

  /// Where the name starts: 8 after the mark, as in the phone's header.
  static const double nameStart = _markStart + _kRailMarkWidth + 8;

  @override
  Widget build(BuildContext context) {
    if (!extended) {
      // The mark keeps its label here: nothing in the rail spells the name.
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: KiroMark(width: _kRailMarkWidth),
      );
    }
    return _RailExtension(
      width: width,
      child: const Padding(
        padding: EdgeInsetsDirectional.only(
            start: _markStart, top: 16, bottom: 16),
        child: Row(
          children: [
            // No label of its own: the name is written beside it.
            KiroMark(width: _kRailMarkWidth, semanticLabel: null),
            SizedBox(width: 8),
            // Flexible and clipped: while the rail opens out there is not
            // yet room for the whole name.
            Flexible(
              child: Text(
                kAppName,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
                style: _kRailNameStyle,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The foot of the rail: the account's avatar, which opens Settings as the
/// profile card on My List does. Extended, it says so beside the avatar.
///
/// A tablet has no Settings destination, and the card is two taps away on
/// another tab; this is the way in from every tab.
class _RailProfile extends StatelessWidget {
  const _RailProfile({required this.extended, required this.width});

  final bool extended;

  /// Width of the rail once extended.
  final double width;

  /// The same controller the profile card uses, made the same way: on first
  /// use, so its request for the account's counts is not on the startup
  /// path of a phone, which has no rail.
  ProfileController get _profile => Get.isRegistered<ProfileController>()
      ? Get.find<ProfileController>()
      : Get.put(ProfileController(), permanent: true);

  void _open() => Get.to(() => SettingsView(), binding: SettingsBinding());

  @override
  Widget build(BuildContext context) {
    final c = _profile;
    final Widget avatar = SizedBox(
      width: _kRailWidth,
      child: Center(
        child: Obx(() {
          // Read so a rename or a new picture repaints here too: Firebase's
          // currentUser is not itself reactive.
          c.profileRevision.value;
          return ProfileAvatar(
            photoUrl: c.photoUrl,
            displayName: c.displayName,
            uid: c.uid,
            size: 36,
          );
        }),
      ),
    );
    final Widget content = !extended
        ? avatar
        : _RailExtension(
            width: width,
            child: Row(
              children: [
                avatar,
                const Flexible(
                  child: Text(
                    _kRailProfileLabel,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    style: _kRailLabel,
                  ),
                ),
              ],
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      // Upright the avatar has no word beside it, so a long press says what
      // it is. Out of the semantics: the button already says it, once.
      child: Tooltip(
        message: _kRailProfileLabel,
        excludeFromSemantics: true,
        child: Semantics(
          container: true,
          button: true,
          label: _kRailProfileLabel,
          excludeSemantics: true,
          onTap: _open,
          child: InkWell(
            onTap: _open,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}
