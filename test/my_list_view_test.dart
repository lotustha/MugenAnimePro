import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:reorderable_grid_view/reorderable_grid_view.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/controllers/small_anime_list_grid_controller.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/my_list_downloads_entry.dart';
import 'package:suraj_anime/app/modules/SmallAnimeListGrid/views/small_anime_list_grid_view.dart';
import 'package:suraj_anime/app/modules/home_screen/controllers/home_screen_controller.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/settings/controllers/profile_controller.dart';
import 'package:suraj_anime/app/views/views/profile_avatar.dart';
import 'package:suraj_anime/app/views/views/profile_summary_card.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  final removed = <String>[];

  @override
  void removeAnimeFromList(SmallAnimeDetail anime) {
    removed.add(anime.title);
    myAnimeList.removeWhere((a) => a.title == anime.title);
  }

  @override
  void reArrangeAnimeList() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeProfile extends GetxController implements ProfileController {
  @override
  final profileRevision = 0.obs;
  @override
  User? get user => null;
  @override
  String get displayName => 'Guest';
  @override
  String? get uid => null;
  @override
  int get favouriteCount => 7;
  @override
  int get historyCount => 9;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title) => SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: '/anikoto/$title',
      subCount: 0,
      type: 'tv',
      episodeCount: 12,
      source: 'anikoto',
    );

late _FakeStorage storage;

Future<void> _pump(
  WidgetTester tester, {
  ViewMode mode = ViewMode.grid,
  List<String> titles = const [],
}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  storage.myAnimeList.assignAll(titles.map(_item));
  final c = Get.put(SmallAnimeListGridController());
  c.currentViewMode.value = mode;
  await tester.pumpWidget(GetMaterialApp(home: SmallAnimeListGridView()));
  await tester.pump();
}

/// My List as the shell shows it on a tablet: in the pane beside a rail
/// [rail] wide, so the page is narrower than the window.
Future<void> _pumpInPane(
  WidgetTester tester, {
  required Size size,
  double rail = 0,
  ViewMode mode = ViewMode.grid,
  List<String> titles = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  storage.myAnimeList.assignAll(titles.map(_item));
  final c = Get.put(SmallAnimeListGridController());
  c.currentViewMode.value = mode;
  await tester.pumpWidget(GetMaterialApp(
    theme: darkTheme,
    home: Row(
      children: [
        SizedBox(width: rail),
        Expanded(child: SmallAnimeListGridView()),
      ],
    ),
  ));
  await tester.pump();
}

List<String> _titles(int n) => [for (var i = 0; i < n; i++) 'T$i'];

/// The Downloads entry's card and, under it, the profile card: the two
/// cards above the list.
final Finder _profileCard = find.descendant(
    of: find.byType(ProfileSummaryCard),
    matching: find.byType(KiroSurfaceCard));
final Finder _downloadsCard = find.descendant(
    of: find.byType(MyListDownloadsEntry),
    matching: find.byType(KiroSurfaceCard));

/// The columns the grid was told to have.
int _gridColumns(WidgetTester tester) => (tester
        .widget<ReorderableGridView>(find.byType(ReorderableGridView))
        .gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
    .crossAxisCount;

/// How many posters sit in the grid's first row.
int _firstRow(WidgetTester tester) {
  final cards = find.byType(PosterCard);
  final top = tester.getTopLeft(cards.first).dy;
  var n = 0;
  for (var i = 0; i < cards.evaluate().length; i++) {
    if (tester.getTopLeft(cards.at(i)).dy == top) n++;
  }
  return n;
}

/// Holds the poster titled [from] until it lifts, carries it to the poster
/// titled [to] and lets go.
Future<void> _dragPoster(WidgetTester tester, String from, String to) async {
  PosterCard card(String t) => tester.widget<PosterCard>(
      find.ancestor(of: find.text(t), matching: find.byType(PosterCard)));
  Offset centre(String t) => tester.getCenter(find.byWidget(card(t)));
  final start = centre(from);
  final end = centre(to);
  final gesture = await tester.startGesture(start);
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
  for (var i = 1; i <= 8; i++) {
    await gesture.moveTo(Offset.lerp(start, end, i / 8)!);
    await tester.pump(const Duration(milliseconds: 50));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_mylist').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    storage = _FakeStorage();
    Get.put<LocalStorageService>(storage);
    Get.put<ProfileController>(_FakeProfile());
    Get.put(HomeScreenController(tabs: HomeTab.values));
  });

  testWidgets('empty list shows the empty state; Browse Home goes to Home',
      (tester) async {
    await _pump(tester);
    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(
        find.text('Tap My List on any title to keep it here.'), findsOneWidget);
    final c = Get.find<HomeScreenController>();
    c.currentIndex.value = c.indexOf(HomeTab.myList);
    expect(c.currentIndex.value, 4);
    await tester.tap(find.text('Browse Home'));
    await tester.pump();
    expect(c.currentIndex.value, c.indexOf(HomeTab.home));
  });

  testWidgets('app bar: My List, left aligned, three actions', (tester) async {
    await _pump(tester, titles: ['A']);
    final title = find.text('My List');
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(title).dx, lessThan(100));
    expect(find.byTooltip('Change View'), findsOneWidget);
    expect(find.byTooltip('Downloads'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets(
      'the Downloads entry: first under the app bar, above the profile card '
      'and the list, in both views and when the list is empty; the app bar '
      'icon stays', (tester) async {
    for (final mode in ViewMode.values) {
      await _pump(tester, mode: mode, titles: ['A', 'B']);
      final entry = find.byType(MyListDownloadsEntry);
      expect(entry, findsOneWidget, reason: '$mode');
      expect(find.byTooltip('Downloads'), findsOneWidget);
      final bar = tester.getRect(find.byType(KiroPageAppBar));
      final row = tester.getRect(entry);
      final profile = tester.getRect(find.byType(ProfileSummaryCard));
      expect(row.top, bar.bottom);
      expect(row.width, 400);
      expect(profile.top, row.bottom);
      final list = mode == ViewMode.grid
          ? find.byType(ReorderableGridView)
          : find.byType(ReorderableListView);
      expect(tester.getRect(list).top, profile.bottom);
      // The same card as the profile's, edge for edge: 8 dp under the app
      // bar, and the profile card 8 dp under it.
      expect(find.byType(KiroSurfaceCard), findsNWidgets(2));
      final above = tester.getRect(_downloadsCard);
      final below = tester.getRect(_profileCard);
      expect(above.top, bar.bottom + 8);
      expect(below.left, above.left);
      expect(below.right, above.right);
      expect(below.top, above.bottom + 8);
      await tester.pumpWidget(const SizedBox());
    }
    await _pump(tester);
    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(find.byType(MyListDownloadsEntry), findsOneWidget);
    // The row ties the invitation's last two words with a no-break space.
    expect(find.text('Save episodes to watch without\u00A0internet'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no gradient decoration outside the avatar', (tester) async {
    await _pump(tester, titles: ['A', 'B']);
    bool gradient(Widget w) {
      final d = (w as DecoratedBox).decoration;
      return d is BoxDecoration && d.gradient != null;
    }

    final all = tester.widgetList(find.byType(DecoratedBox)).where(gradient);
    final inAvatar = tester
        .widgetList(find.descendant(
            of: find.byType(ProfileAvatar),
            matching: find.byType(DecoratedBox)))
        .where(gradient);
    expect(all.length - inAvatar.length, 0);
  });

  testWidgets('grid: poster cards in a reorderable grid, remove dialog',
      (tester) async {
    await _pump(tester, titles: ['Naruto', 'Bleach']);
    expect(find.byType(ReorderableGridView), findsOneWidget);
    expect(find.byType(PosterCard), findsNWidgets(2));
    await tester.tap(find.byTooltip('Remove from list').first);
    await tester.pumpAndSettle();
    final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
    expect(dialog.backgroundColor, KiroTokens.surfaceContainerHigh);
    final yes = tester.widget<Text>(find.text('Yes'));
    expect(yes.style!.color, KiroTokens.error);
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(storage.removed, ['Naruto']);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('list: AppListRows with 48x68 thumb and remove button',
      (tester) async {
    await _pump(tester, mode: ViewMode.list, titles: ['Naruto', 'Bleach']);
    expect(find.byType(KiroListRow), findsNWidgets(2));
    expect(find.byTooltip('Remove from list'), findsNWidgets(2));
    expect(find.text('TV'), findsNWidgets(2));
    final thumb = find.descendant(
        of: find.byType(KiroListRow).first,
        matching: find.byWidgetPredicate(
            (w) => w is SizedBox && w.width == 48 && w.height == 68));
    expect(thumb, findsOneWidget);
    await tester.tap(find.byTooltip('Remove from list').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes'));
    await tester.pumpAndSettle();
    expect(storage.removed, ['Bleach']);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });

  testWidgets('list: the thumb is the plain url, decoded 48 px wide in memory',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const url = 'https://x.test/naruto.jpg';
    storage.myAnimeList.assignAll([
      SmallAnimeDetail(
        title: 'Naruto',
        imageUrl: url,
        detailUrl: '/anikoto/Naruto',
        subCount: 0,
        type: 'tv',
        source: 'anikoto',
      ),
    ]);
    final c = Get.put(SmallAnimeListGridController());
    c.currentViewMode.value = ViewMode.list;
    await tester.pumpWidget(GetMaterialApp(home: SmallAnimeListGridView()));
    await tester.pump();
    final image = tester.widget<Image>(find.descendant(
        of: find.byType(KiroListRow), matching: find.byType(Image)));
    expect(image.fit, BoxFit.cover);
    // Not `CachedNetworkImageProvider(url, maxWidth: 48)`: that makes the
    // cache manager write a second, re-encoded file for this one row.
    expect(image.image, isA<ResizeImage>());
    final provider = image.image as ResizeImage;
    expect(provider.width, 48);
    expect(provider.height, isNull);
    expect(provider.policy, ResizeImagePolicy.fit);
    final inner = provider.imageProvider as CachedNetworkImageProvider;
    expect(inner.url, url);
    expect(inner.maxWidth, isNull);
    expect(inner.maxHeight, isNull);
  });

  testWidgets('inside the real shell the grid clears the bar exactly once',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.reset);
    storage.myAnimeList.assignAll(['A', 'B'].map(_item));
    Get.put(SmallAnimeListGridController());
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        extendBody: true,
        bottomNavigationBar:
            AppBottomNav(currentIndex: HomeTab.myList.index, onTap: (_) {}),
        body: SmallAnimeListGridView(),
      ),
    ));
    await tester.pump();
    final grid =
        tester.widget<ReorderableGridView>(find.byType(ReorderableGridView));
    expect(grid.padding!.resolve(TextDirection.ltr).bottom,
        kBottomNavHeight + 24 + 16);
  });

  // The empty list's message is centred in an area that runs under the
  // shell's bar. With the Downloads entry above the profile card, a short
  // phone had the "Browse Home" button behind the bar.
  for (final (size, inset) in [
    (const Size(360, 640), 48.0),
    (const Size(360, 640), 24.0),
    (const Size(360, 720), 48.0),
    (const Size(320, 568), 48.0),
  ]) {
    testWidgets(
        'inside the real shell the empty list\'s button clears the bar: '
        '${size.width.toInt()}x${size.height.toInt()}, inset ${inset.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = FakeViewPadding(top: 24, bottom: inset);
      tester.view.viewPadding = FakeViewPadding(top: 24, bottom: inset);
      addTearDown(tester.view.reset);
      Get.put(SmallAnimeListGridController());
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        home: Scaffold(
          extendBody: true,
          bottomNavigationBar:
              AppBottomNav(currentIndex: HomeTab.myList.index, onTap: (_) {}),
          body: SmallAnimeListGridView(),
        ),
      ));
      await tester.pump();
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(find.byType(MyListDownloadsEntry), findsOneWidget);

      final bar = tester.getRect(find.byType(AppBottomNav));
      expect(bar.height, kBottomNavHeight + inset);
      // The message's own area ends where the bar starts, and starts under
      // the two cards: the Downloads entry, then the profile card.
      final area = tester.getRect(find.byType(KiroEmptyState));
      expect(area.bottom, bar.top);
      expect(area.top, tester.getRect(_profileCard).bottom + 8);
      expect(tester.getRect(_profileCard).top,
          tester.getRect(_downloadsCard).bottom + 8);

      // Where the message is taller than what is left it scrolls, and the
      // button can be brought above the bar.
      final button = find.widgetWithText(KiroPrimaryButton, 'Browse Home');
      await tester.ensureVisible(button);
      await tester.pump();
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(bar.top));
      expect(tester.getRect(button).top, greaterThanOrEqualTo(area.top));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('scroll bottom padding clears the nav on a phone',
      (tester) async {
    await _pump(tester, titles: ['A', 'B']);
    final grid =
        tester.widget<ReorderableGridView>(find.byType(ReorderableGridView));
    expect(
        grid.padding!.resolve(TextDirection.ltr).bottom, kBottomNavHeight + 16);
    await tester.pumpWidget(const SizedBox());
    Get.find<SmallAnimeListGridController>().currentViewMode.value =
        ViewMode.list;
    await tester.pumpWidget(GetMaterialApp(home: SmallAnimeListGridView()));
    await tester.pump();
    final list =
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    expect(
        list.padding!.resolve(TextDirection.ltr).bottom, kBottomNavHeight + 16);
  });

  testWidgets('ProfileSummaryCard: Mugen Pro card, stats in the headline face',
      (tester) async {
    await tester.pumpWidget(
        const GetMaterialApp(home: Scaffold(body: ProfileSummaryCard())));
    await tester.pump();
    expect(find.byType(KiroSurfaceCard), findsOneWidget);
    for (final n in ['7', '9']) {
      final s = tester.widget<Text>(find.text(n)).style!;
      expect(s.color, KiroTokens.onSurface);
      expect(s.fontFamily, KiroTokens.displayFont);
      expect(s.fontSize, 18);
      expect(s.fontWeight, FontWeight.w600);
    }
  });

  group('tablet', () {
    const upright = Size(776, 1242);
    const sideways = Size(1164, 776);

    testWidgets('upright, in a 688-wide pane: five posters across',
        (tester) async {
      await _pumpInPane(tester, size: upright, rail: 88, titles: _titles(12));
      expect(_gridColumns(tester), 5);
      expect(_firstRow(tester), 5);
      // The pane's width, not the window's: 688 less the 24 gutters and
      // four 8 dp gaps.
      final first = tester.getRect(find.byType(PosterCard).first);
      expect(first.left, 88 + 24);
      expect(first.width, closeTo((688 - 48 - 32) / 5, 0.01));
      expect(first.width, lessThanOrEqualTo(kTabletPosterMaxTile));
      expect(first.height,
          closeTo(first.width / kPosterAspect + kPosterCaptionHeight, 0.01));
      expect(tester.getRect(find.byType(PosterCard).at(4)).right,
          closeTo(776 - 24, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('sideways, in a 944-wide pane: six across', (tester) async {
      await _pumpInPane(tester, size: sideways, rail: 220, titles: _titles(12));
      expect(_gridColumns(tester), 6);
      expect(_firstRow(tester), 6);
      final first = tester.getRect(find.byType(PosterCard).first);
      expect(first.left, 220 + 24);
      expect(first.width, closeTo((944 - 48 - 40) / 6, 0.01));
      expect(first.width, lessThanOrEqualTo(kTabletPosterMaxTile));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pane too narrow for four 150 dp posters still has four',
        (tester) async {
      await _pumpInPane(tester,
          size: const Size(700, 900), rail: 300, titles: _titles(8));
      expect(_gridColumns(tester), 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a poster is still dragged to a new place', (tester) async {
      await _pumpInPane(tester, size: upright, rail: 88, titles: _titles(12));
      await _dragPoster(tester, 'T0', 'T3');
      final order = [for (final a in storage.myAnimeList) a.title];
      expect(order.toSet(), _titles(12).toSet());
      expect(order.first, 'T1');
      expect(order.indexOf('T0'), 3, reason: 'lands where it was dropped');
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning the tablet keeps the place in the grid',
        (tester) async {
      await _pumpInPane(tester, size: upright, rail: 88, titles: _titles(40));
      ScrollPosition position() => tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(ReorderableGridView),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      position().jumpTo(300);
      await tester.pump();
      tester.view.physicalSize = sideways;
      await tester.pump();
      // The test's rail stays 88 wide, so the pane is 1076: seven across.
      expect(_gridColumns(tester), 7);
      expect(position().pixels, 300);
      expect(Get.find<SmallAnimeListGridController>().currentViewMode.value,
          ViewMode.grid);
      expect(tester.takeException(), isNull);
    });

    testWidgets('list mode: rows are a centred column at most 640 wide',
        (tester) async {
      await _pumpInPane(tester,
          size: upright, rail: 88, mode: ViewMode.list, titles: _titles(3));
      for (final row in find.byType(KiroListRow).evaluate()) {
        final r = tester.getRect(find.byWidget(row.widget));
        expect(r.width, 640);
        expect(r.center.dx, 88 + 688 / 2);
      }
      tester.view.physicalSize = sideways;
      await tester.pump();
      final r = tester.getRect(find.byType(KiroListRow).first);
      expect(r.width, 640);
      // The pane is the window less the 88 dp the test's rail takes.
      expect(r.center.dx, 88 + (1164 - 88) / 2);
      // The list itself still spans the pane, so it scrolls from the
      // margins beside the column too.
      expect(tester.getSize(find.byType(ReorderableListView)).width, 1164 - 88);
      expect(tester.takeException(), isNull);
    });

    testWidgets('list mode: a row is still dragged to a new place',
        (tester) async {
      await _pumpInPane(tester,
          size: upright, rail: 88, mode: ViewMode.list, titles: _titles(4));
      final start = tester.getCenter(find.text('T0'));
      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(start + Offset(0, 25.0 * i));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      final order = [for (final a in storage.myAnimeList) a.title];
      expect(order.toSet(), _titles(4).toSet());
      expect(order.first, 'T1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the profile card is at most 640 wide and centred',
        (tester) async {
      await _pumpInPane(tester, size: upright, rail: 88, titles: _titles(2));
      // The Downloads entry above it is the same column.
      for (final finder in [_profileCard, _downloadsCard]) {
        final card = tester.getRect(finder);
        expect(card.width, 640);
        expect(card.center.dx, 88 + 688 / 2);
      }
      tester.view.physicalSize = sideways;
      await tester.pump();
      for (final finder in [_profileCard, _downloadsCard]) {
        final card = tester.getRect(finder);
        expect(card.width, 640);
        expect(card.center.dx, 88 + (1164 - 88) / 2);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text: the card, the grid and the rows do not overflow',
        (tester) async {
      tester.view.physicalSize = upright;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      storage.myAnimeList.assignAll(_titles(3).map(_item));
      final c = Get.put(SmallAnimeListGridController());
      Widget at(double scale, Widget home) => GetMaterialApp(
            theme: darkTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: home,
          );
      for (final mode in [ViewMode.grid, ViewMode.list]) {
        c.currentViewMode.value = mode;
        await tester.pumpWidget(at(1.3, SmallAnimeListGridView()));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$mode');
        expect(tester.getSize(_profileCard).width, 640);
        expect(tester.getSize(_downloadsCard).width, 640);
      }
      // Twice the size is tried on the card alone: a poster's caption and a
      // shared list row have fixed heights (poster_card.dart,
      // app_list_row.dart) that text that large does not fit on any device.
      await tester
          .pumpWidget(at(2, const Scaffold(body: ProfileSummaryCard())));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(KiroSurfaceCard)).width, 640);
    });
  });

  group('a phone is as it was', () {
    testWidgets('390 wide: three across from 16, the card and rows full width',
        (tester) async {
      await _pumpInPane(tester, size: const Size(390, 844), titles: _titles(6));
      expect(_gridColumns(tester), 3);
      expect(_firstRow(tester), 3);
      final first = tester.getRect(find.byType(PosterCard).first);
      expect(first.left, 16);
      expect(first.width, closeTo((390 - 32 - 16) / 3, 0.01));
      for (final finder in [_profileCard, _downloadsCard]) {
        final card = tester.getRect(finder);
        expect(card.left, 16);
        expect(card.width, 390 - 32);
      }

      Get.find<SmallAnimeListGridController>().currentViewMode.value =
          ViewMode.list;
      await tester.pump();
      final row = tester.getRect(find.byType(KiroListRow).first);
      expect(row.left, 0);
      expect(row.width, 390);
      final list =
          tester.widget<ReorderableListView>(find.byType(ReorderableListView));
      expect(list.padding!.resolve(TextDirection.ltr).horizontal, 0);
    });

    // 832 x 384 is a medium window, and still a phone: no tablet columns,
    // no tablet gutter, no capped card.
    testWidgets('turned sideways it is still a phone', (tester) async {
      await _pumpInPane(tester, size: const Size(832, 384), titles: _titles(6));
      expect(_gridColumns(tester), 4);
      final first = tester.getRect(find.byType(PosterCard).first);
      expect(first.left, 20);
      expect(first.width, closeTo((832 - 40 - 24) / 4, 0.01));
      for (final finder in [_profileCard, _downloadsCard]) {
        final card = tester.getRect(finder);
        expect(card.left, 20);
        expect(card.width, 832 - 40);
      }

      Get.find<SmallAnimeListGridController>().currentViewMode.value =
          ViewMode.list;
      await tester.pump();
      expect(tester.getRect(find.byType(KiroListRow).first).width, 832);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a poster is dragged to a new place', (tester) async {
      await _pumpInPane(tester, size: const Size(390, 844), titles: _titles(6));
      await _dragPoster(tester, 'T0', 'T2');
      final order = [for (final a in storage.myAnimeList) a.title];
      expect(order.toSet(), _titles(6).toSet());
      expect(order.first, 'T1');
      expect(tester.takeException(), isNull);
    });
  });
}
