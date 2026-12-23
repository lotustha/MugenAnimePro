import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/content_cache.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpaper_tile.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpapers_view.dart';
import 'package:suraj_anime/app/routes/app_pages.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/content_image.dart';
import 'package:suraj_anime/widget/ui/paged_list.dart';
import 'package:suraj_anime/widget/ui/poster_badge.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';
import 'package:video_player/video_player.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

const _retryMore = 'Couldn’t load more · Retry';
const _thumb1 = 'https://th.wallhaven.cc/lg/ab/ab0001.jpg';

final _grid = find.byKey(const ValueKey('wallpaper-grid'));
final _spacer = find.byKey(const ValueKey('wallpapers-bottom-spacer'));
final _filters = find.byKey(const ValueKey('wallpaper-filters'));

List<Wallpaper> _walls(int from, int to) =>
    [for (var i = from; i <= to; i++) wallpaperFixture(i)];

List<Wallpaper> _lives(int from, int to) =>
    [for (var i = from; i <= to; i++) wallpaperFixture(i, video: true)];

/// The five of the layout test: wallhaven, Pinterest, wallhaven, live,
/// wallhaven.
List<Wallpaper> _five() => [
      wallpaperFixture(1),
      wallpaperFixture(2, pinterest: true),
      wallpaperFixture(3),
      wallpaperFixture(4, video: true),
      wallpaperFixture(5),
    ];

Finder _in(Type host, Finder what) =>
    find.descendant(of: find.byType(host), matching: what);

/// The grid's slot for wallpaper `w<n>`: the keyed `AspectRatio`.
Finder _slot(int n) => find.byKey(ValueKey<String>('w$n'));

Finder _tile(int n) =>
    find.descendant(of: _slot(n), matching: find.byType(WallpaperTile));

ContentImage _image(WidgetTester tester, int n) => tester.widget<ContentImage>(
    find.descendant(of: _slot(n), matching: find.byType(ContentImage)));

Finder _pill(String label) => find.widgetWithText(KiroPill, label);

/// Where an element's box is on screen.
Rect _rectOf(Element e) {
  final box = e.renderObject! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

List<bool> _selected(WidgetTester tester) => [
      for (final p in tester.widgetList<KiroPill>(find.byType(KiroPill)))
        p.selected
    ];

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
        find.descendant(of: _grid, matching: find.byType(Scrollable)).first)
    .position;

/// Drags far past the end, a few times: every drag is a run of scroll ticks.
Future<void> _scrollToEnd(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.drag(_grid, const Offset(0, -3000));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pull(WidgetTester tester, Finder on) async {
  await tester.fling(on, const Offset(0, 300), 1000);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1)); // the scroll settles
  await tester.pump(const Duration(seconds: 1)); // the indicator arms
  await tester.pump(const Duration(seconds: 1)); // and leaves
}

/// Taps `Retry` and lets the refresher snap in, ask, and leave again.
Future<void> _tapRetry(WidgetTester tester) async {
  await tester.tap(find.text('Retry'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50)); // the spinner starts
  await tester.pump(const Duration(milliseconds: 200)); // the call goes out
  await tester.pump(); // its answer is drawn
  await tester.pump(const Duration(seconds: 1)); // the indicator leaves
}

/// Taps a filter pill and lets its answer land.
Future<void> _tapFilter(WidgetTester tester, String label) async {
  await tester.tap(_pill(label));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200)); // the pill's colour
}

/// Lets an [AppNotice] run its four seconds and remove itself.
Future<void> _letNoticeGo(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump();
}

void main() {
  var n = 0;
  late GetStorage box;
  late FakeContentApi fake;

  setUp(Get.reset);
  setUp(() async {
    box = await tempBox('wallpapers_view_${n++}');
    fake = FakeContentApi();
  });
  tearDown(Get.reset);

  void seedCache(List<Wallpaper> items) => box.write(
      WallpapersController.cacheKey, [for (final w in items) w.toJson()]);

  /// Every widget test here draws tiles, so each starts by choosing its
  /// images: [broken] ones, or the 1×1 picture from memory.
  Future<WallpapersController> pumpWallpapers(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    double pixelRatio = 1,
    double textScale = 1,
    bool broken = false,
    void Function(Wallpaper w)? onOpen,
    Widget Function(Widget page)? wrap,
    bool embedded = false,
  }) async {
    if (broken) {
      useBrokenImages();
    } else {
      useFakeImages();
    }
    tester.view.physicalSize = size * pixelRatio;
    tester.view.devicePixelRatio = pixelRatio;
    addTearDown(tester.view.reset);
    final controller = Get.put(WallpapersController(api: fake, box: box));
    final page = WallpapersView(embedded: embedded, onOpen: onOpen ?? (_) {});
    await tester.pumpWidget(GetMaterialApp(
      theme: darkTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: wrap == null ? page : wrap(page),
    ));
    await tester.pump();
    await tester.pump();
    return controller;
  }

  /// The page as a tablet's shell shows it: beside a rail [rail] wide.
  Widget pane(double rail, Widget page) => Row(
        children: [SizedBox(width: rail), Expanded(child: page)],
      );

  Widget shell(Widget page) => Scaffold(
        extendBody: true,
        bottomNavigationBar:
            AppBottomNav(currentIndex: HomeTab.wallpapers.index, onTap: (_) {}),
        body: page,
      );

  test('WALLPAPER_PREVIEW is /wallpaper-preview', () {
    expect(Routes.WALLPAPER_PREVIEW, '/wallpaper-preview');
  });

  group('the page', () {
    testWidgets('title, no back arrow, three filled pills with All selected',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);

      final scaffold =
          tester.widget<Scaffold>(_in(WallpapersView, find.byType(Scaffold)));
      expect(scaffold.backgroundColor, KiroTokens.background);
      expect(_in(KiroPageAppBar, find.text('Wallpapers')), findsOneWidget);
      expect(find.byTooltip('Back'), findsNothing);

      final pills = tester.widgetList<KiroPill>(find.byType(KiroPill)).toList();
      expect([for (final p in pills) p.label], ['All', 'Images', 'Live']);
      expect(pills.every((p) => p.filled), isTrue);
      expect(_selected(tester), [true, false, false]);

      // A 52-tall row right under the app bar, gutter at the side, 8 between.
      final row = tester.getRect(_filters);
      expect(row.height, 52);
      expect(row.top, tester.getRect(find.byType(KiroPageAppBar)).bottom);
      final all = tester.getRect(_pill('All'));
      final images = tester.getRect(_pill('Images'));
      final live = tester.getRect(_pill('Live'));
      expect(all.left, 16);
      expect(images.left - all.right, 8);
      expect(live.left - images.right, 8);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the grid is one lazy masonry in a keyed scroll view',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);

      final scroll = tester.widget<CustomScrollView>(_grid);
      expect(scroll.physics, isA<AlwaysScrollableScrollPhysics>());
      final masonry =
          tester.widget<SliverMasonryGrid>(find.byType(SliverMasonryGrid));
      expect(masonry.mainAxisSpacing, 8);
      expect(masonry.crossAxisSpacing, 8);
      expect(masonry.delegate, isA<SliverChildBuilderDelegate>());
      expect((masonry.delegate as SliverChildBuilderDelegate).childCount, 5);
      expect(
          (masonry.gridDelegate
                  as SliverSimpleGridDelegateWithFixedCrossAxisCount)
              .crossAxisCount,
          2);
      final padding = tester.widget<SliverPadding>(find.ancestor(
          of: find.byType(SliverMasonryGrid),
          matching: find.byType(SliverPadding)));
      expect(padding.padding, const EdgeInsets.symmetric(horizontal: 16));
      // It sits inside the refresher and the load-more listener.
      expect(find.ancestor(of: _grid, matching: find.byType(RefreshIndicator)),
          findsOneWidget);
      expect(find.ancestor(of: _grid, matching: find.byType(LoadMoreListener)),
          findsOneWidget);
      // Each tile paints by itself.
      expect(
          find.descendant(
              of: _slot(1),
              matching: find.byWidgetPredicate(
                  (w) => w is RepaintBoundary && w.child is WallpaperTile)),
          findsOneWidget);
    });

    testWidgets('five tiles: each goes into the shorter column',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);

      Rect at(int n) => tester.getRect(_slot(n));
      void expectTile(int n,
          {required double left, required double top, required double height}) {
        final r = at(n);
        expect(r.width, closeTo(180, 0.5), reason: 'tile $n width');
        expect(r.height, closeTo(height, 0.5), reason: 'tile $n height');
        expect(r.left, closeTo(left, 0.5), reason: 'tile $n left');
        expect(r.top, closeTo(top, 0.5), reason: 'tile $n top');
        // The tile fills its slot.
        expect(tester.getRect(_tile(n)), r, reason: 'tile $n fills its slot');
      }

      final top = at(1).top;
      // Right under the filter row.
      expect(top, tester.getRect(_filters).bottom);
      expectTile(1, left: 16, top: top, height: 101.25);
      expectTile(2, left: 204, top: top, height: 320);
      // Under tile 1: the left column is the shorter one.
      expectTile(3, left: 16, top: top + 109.25, height: 101.25);
      // The left column is still the shorter one.
      expectTile(4, left: 16, top: top + 218.5, height: 320);
      // Under tile 2.
      expectTile(5, left: 204, top: top + 328, height: 101.25);

      for (var i = 1; i <= 5; i++) {
        expect(tester.widget<AspectRatio>(_slot(i)).aspectRatio,
            wallpaperTileAspect(_five()[i - 1]));
      }
    });

    // A tablet counts its columns from the width the grid is given, with
    // tiles at most 200 dp wide. (These two pinned three and four columns,
    // the rule by the window's width that a phone still has.)
    testWidgets('a tablet 700 wide: four columns', (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester, size: const Size(700, 800));
      final first = tester.getRect(_slot(1));
      // The tablet gutter is 24 a side.
      expect(first.width, closeTo((700 - 48 - 24) / 4, 0.01));
      expect(first.width, lessThanOrEqualTo(200));
      expect(first.left, 24);
      // Four in the first row, the fifth under one of them.
      expect(tester.getRect(_slot(4)).top, first.top);
      expect(tester.getRect(_slot(4)).right, closeTo(700 - 24, 0.01));
      expect(tester.getRect(_slot(5)).top, greaterThan(first.top));
    });

    testWidgets('a tablet 1000 wide: five columns', (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester, size: const Size(1000, 800));
      final first = tester.getRect(_slot(1));
      expect(first.width, closeTo((1000 - 48 - 32) / 5, 0.01));
      expect(first.width, lessThanOrEqualTo(200));
      expect(first.left, 24);
      expect(tester.getRect(_slot(5)).top, first.top);
      expect(tester.getRect(_slot(5)).right, closeTo(1000 - 24, 0.01));
      expect(tester.getRect(_slot(6)).top, greaterThan(first.top));
    });

    // Inside the shell the page is narrower than the window by the rail:
    // the columns are the pane's, not the window's.
    testWidgets('in a 688-wide pane of a tablet upright: four columns',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester,
          size: const Size(776, 1242), wrap: (page) => pane(88, page));
      final first = tester.getRect(_slot(1));
      expect(first.left, 88 + 24);
      expect(first.width, closeTo((688 - 48 - 24) / 4, 0.01));
      expect(tester.getRect(_slot(4)).top, first.top);
      expect(tester.getRect(_slot(4)).right, closeTo(776 - 24, 0.01));
      expect(tester.getRect(_slot(5)).top, greaterThan(first.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('in a 944-wide pane of a tablet sideways: five columns',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester,
          size: const Size(1164, 776), wrap: (page) => pane(220, page));
      final first = tester.getRect(_slot(1));
      expect(first.left, 220 + 24);
      expect(first.width, closeTo((944 - 48 - 32) / 5, 0.01));
      expect(first.width, lessThanOrEqualTo(200));
      expect(tester.getRect(_slot(5)).top, first.top);
      expect(tester.getRect(_slot(5)).right, closeTo(1164 - 24, 0.01));
      expect(tester.getRect(_slot(6)).top, greaterThan(first.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning the tablet keeps the place in the grid',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 120)}
      };
      await pumpWallpapers(tester,
          size: const Size(776, 1242), wrap: (page) => pane(88, page));
      _position(tester).jumpTo(240);
      await tester.pump();
      tester.view.physicalSize = const Size(1164, 776);
      await tester.pump();
      expect(_position(tester).pixels, 240);
      expect(tester.takeException(), isNull);
    });

    // The columns are counted from the page's width, which a scroll does not
    // change. Counted inside the scroll view (from the sliver's constraints,
    // which carry the scroll offset) every tile already on screen was built
    // again on every frame of a scroll.
    for (final (name, size, rail) in [
      ('a phone', const Size(390, 844), 0.0),
      ('a tablet upright, beside its rail', const Size(776, 1242), 88.0),
    ]) {
      testWidgets('$name: a scroll builds no tile a second time',
          (tester) async {
        fake.wallpaperPages = {
          null: {1: _walls(1, 120)}
        };
        await pumpWallpapers(tester,
            size: size, wrap: rail == 0 ? null : (page) => pane(rail, page));
        expect(_tile(1), findsOneWidget);
        // The tiles that exist, by element: the hook's own `builtOnce` is
        // only kept up to date while `debugPrintRebuildDirtyWidgets` is on.
        final built = Set<Element>.identity()
          ..addAll(find.byType(WallpaperTile).evaluate());
        final builtBefore = built.length;

        var again = 0;
        var fresh = 0;
        debugOnRebuildDirtyWidget = (element, _) {
          if (element.widget is! WallpaperTile) return;
          if (built.add(element)) {
            fresh++;
          } else {
            again++;
          }
        };
        try {
          // A drag in steps, each its own frame, then a jump.
          final gesture = await tester.startGesture(tester.getCenter(_grid));
          for (var i = 0; i < 12; i++) {
            await gesture.moveBy(const Offset(0, -40));
            await tester.pump();
          }
          await gesture.up();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 50));
          _position(tester).jumpTo(_position(tester).pixels + 300);
          await tester.pump();
        } finally {
          debugOnRebuildDirtyWidget = null;
        }
        // It did scroll, and far enough to bring new tiles in.
        expect(_position(tester).pixels, greaterThan(600));
        expect(fresh, greaterThan(0));
        expect(builtBefore, greaterThan(0));
        expect(again, 0);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a phone 390 wide: two columns, as before', (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester, size: const Size(390, 844));
      final first = tester.getRect(_slot(1));
      expect(first.left, 16);
      expect(first.width, closeTo((390 - 32 - 8) / 2, 0.01));
      expect(tester.getRect(_slot(2)).top, first.top);
      expect(tester.getRect(_slot(2)).right, closeTo(390 - 16, 0.01));
      expect(tester.getRect(_slot(3)).top, greaterThan(first.top));
    });

    // 832 x 384 is a medium window, and still a phone: the window's rule
    // (three from 600) and the 20 gutter it always had there.
    testWidgets('a phone turned sideways: three columns, as before',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 8)}
      };
      await pumpWallpapers(tester, size: const Size(832, 384));
      final first = tester.getRect(_slot(1));
      expect(first.left, 20);
      expect(first.width, closeTo((832 - 40 - 16) / 3, 0.01));
      expect(tester.getRect(_slot(3)).top, first.top);
      expect(tester.getRect(_slot(3)).right, closeTo(832 - 20, 0.01));
      expect(tester.takeException(), isNull);
    });
  });

  group('what a tile loads', () {
    testWidgets('a wallhaven tile loads the thumbnail, bounded to its slot',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);

      final w = _five().first;
      final image = _image(tester, 1);
      expect(image.url, _thumb1);
      expect(image.url, isNot(w.fileUrl));
      expect(image.url, isNot(contains('/_next/image')));
      expect(image.cache, ContentCache.wallpapers);
      expect(image.cacheWidth, 180);
      expect(image.cacheHeight, isNull);
      expect(image.fit, BoxFit.cover);
      // One picture a tile.
      expect(_in(WallpaperTile, find.byType(ContentImage)), findsNWidgets(5));
      expect(_in(WallpaperTile, find.byType(Image)), findsNWidgets(5));
    });

    testWidgets('a Pinterest tile loads the 474x file', (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);
      expect(
          _image(tester, 2).url, 'https://i.pinimg.com/474x/aa/bb/cc/pin2.jpg');
      expect(_image(tester, 2).cacheWidth, 180);
    });

    testWidgets('a live tile loads its poster and shows Live; pictures do not',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);

      final live = _five()[3];
      expect(_image(tester, 4).url, live.posterUrl);
      expect(_image(tester, 4).url, isNot(live.fileUrl));
      expect(_image(tester, 4).url, isNot(live.hlsUrl));
      final badge =
          find.descendant(of: _slot(4), matching: find.byType(PosterBadge));
      expect(badge, findsOneWidget);
      expect(tester.widget<PosterBadge>(badge).label, 'Live');
      expect(tester.widget<PosterBadge>(badge).icon, Icons.play_arrow_rounded);
      // The Kiro poster's place for a badge: left 4, top 4.
      final tile = tester.getRect(_slot(4));
      final at = tester.getRect(badge);
      expect(at.left, tile.left + 4);
      expect(at.top, tile.top + 4);

      expect(find.byType(PosterBadge), findsOneWidget);
      for (final i in [1, 2, 3, 5]) {
        expect(
            find.descendant(of: _slot(i), matching: find.byType(PosterBadge)),
            findsNothing);
      }
    });

    testWidgets('a live one with no poster is listed: the box, Live, a tap',
        (tester) async {
      final bare = wallpaperFixture(6, video: true, poster: false);
      fake.wallpaperPages = {
        null: {
          1: [wallpaperFixture(1), bare]
        }
      };
      final opened = <Wallpaper>[];
      await pumpWallpapers(tester, onOpen: opened.add);

      expect(_tile(6), findsOneWidget);
      expect(_image(tester, 6).url, '');
      // No picture at all: only the surface box.
      expect(find.descendant(of: _slot(6), matching: find.byType(Image)),
          findsNothing);
      expect(find.descendant(of: _slot(6), matching: find.byType(PosterBadge)),
          findsOneWidget);
      // Kiro badges are in capitals.
      expect(find.descendant(of: _slot(6), matching: find.text('LIVE')),
          findsOneWidget);
      expect(tester.getSize(_slot(6)), const Size(180, 320));

      await tester.tap(_slot(6));
      expect(opened, [bare]);
      // The badge does not swallow the tap either.
      await tester.tap(
          find.descendant(of: _slot(6), matching: find.byType(PosterBadge)));
      expect(opened, [bare, bare]);
    });

    testWidgets('a thumbUrl from the server wins, in a 9:16 tile',
        (tester) async {
      const thumb = 'https://mugenstream.fun/uploads/wallpapers/w7/thumb.jpg';
      fake.wallpaperPages = {
        null: {
          1: [wallpaperFixture(7, thumbUrl: thumb)]
        }
      };
      await pumpWallpapers(tester);
      expect(_image(tester, 7).url, thumb);
      expect(tester.getSize(_slot(7)), const Size(180, 320));
    });

    testWidgets('a file on a host the app does not know is loaded bounded',
        (tester) async {
      // Rule 5 of wallpaperTileUrl: the only way an original reaches a tile.
      const other = Wallpaper(
        id: 'w8',
        title: 'Elsewhere',
        fileUrl: 'https://cdn.example.org/art/big.png',
      );
      fake.wallpaperPages = {
        null: {
          1: [other]
        }
      };
      await pumpWallpapers(tester);
      final image = _image(tester, 8);
      expect(image.url, other.fileUrl);
      expect(image.cache, ContentCache.wallpapers);
      expect(image.cacheWidth, 180);
      expect(tester.getSize(_slot(8)), const Size(180, 320));
    });

    testWidgets('the decode bound follows the pixel ratio, up to 480',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      // 360 dp: a tile is 160 wide.
      await pumpWallpapers(tester, size: const Size(360, 800), pixelRatio: 2);
      expect(tester.getSize(_slot(1)).width, 160);
      expect(_image(tester, 1).cacheWidth, 320);
      expect(_image(tester, 4).cacheWidth, 320);

      tester.view.physicalSize = const Size(360, 800) * 3;
      tester.view.devicePixelRatio = 3;
      await tester.pump();
      expect(tester.getSize(_slot(1)).width, 160);
      expect(_image(tester, 1).cacheWidth, 480);
    });

    testWidgets('no player, no titles', (tester) async {
      fake.wallpaperPages = {
        null: {
          1: [..._five(), wallpaperFixture(6, video: true, poster: false)]
        }
      };
      await pumpWallpapers(tester);
      expect(find.byType(WallpaperTile), findsNWidgets(6));
      expect(find.byType(VideoPlayer), findsNothing);
      for (final w in fake.wallpaperPages[null]![1]!) {
        expect(find.text(w.title), findsNothing, reason: w.title);
      }
    });

    testWidgets('only the tiles near the screen are built', (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 72)}
      };
      final controller = await pumpWallpapers(tester);
      expect(controller.visible.length, 72);
      final built = find.byType(WallpaperTile).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThan(72));
      expect(_slot(72), findsNothing);
    });

    testWidgets('a tile: radius 6, a button for the screen reader',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);
      final clip = tester.widget<ClipRRect>(
          find.descendant(of: _tile(1), matching: find.byType(ClipRRect)));
      expect(clip.borderRadius, BorderRadius.circular(6));
      expect(find.bySemanticsLabel('Wallpaper'), findsNWidgets(4));
      expect(find.bySemanticsLabel('Live wallpaper'), findsOneWidget);
      final semantics = tester.widget<Semantics>(find
          .descendant(of: _tile(4), matching: find.byType(Semantics))
          .first);
      expect(semantics.properties.button, isTrue);
      expect(semantics.properties.label, 'Live wallpaper');
    });
  });

  group('taps', () {
    testWidgets('a tile opens its wallpaper', (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      final opened = <Wallpaper>[];
      await pumpWallpapers(tester, onOpen: opened.add);
      await tester.tap(_slot(3));
      await tester.tap(_slot(4));
      expect([for (final w in opened) w.id], ['w3', 'w4']);
      expect(opened.last.isVideo, isTrue);
    });

    testWidgets('by default a tile opens the preview route with the wallpaper',
        (tester) async {
      useFakeImages();
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Get.put(WallpapersController(api: fake, box: box));
      Object? arguments;
      await tester.pumpWidget(GetMaterialApp(
        theme: darkTheme,
        initialRoute: '/',
        getPages: [
          GetPage(name: '/', page: () => const WallpapersView()),
          GetPage(
              name: Routes.WALLPAPER_PREVIEW,
              page: () {
                arguments = Get.arguments;
                return const Scaffold(body: Text('the preview'));
              }),
        ],
      ));
      await tester.pump();
      await tester.pump();
      await tester.tap(_slot(2));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('the preview'), findsOneWidget);
      expect(arguments, isA<Wallpaper>());
      expect((arguments as Wallpaper).id, 'w2');
    });

    testWidgets('Live asks for the videos and is the selected pill',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()},
        WallpaperKind.video: {1: _lives(11, 13)},
      };
      await pumpWallpapers(tester);
      await _tapFilter(tester, 'Live');

      expect(fake.wallpaperCalls, [(null, 1), (WallpaperKind.video, 1)]);
      expect(_selected(tester), [false, false, true]);
      expect(_slot(1), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(3));
      expect(find.byType(PosterBadge), findsNWidgets(3));

      // The same pill again asks for nothing.
      await _tapFilter(tester, 'Live');
      expect(fake.wallpaperCalls.length, 2);

      await _tapFilter(tester, 'Images');
      expect(fake.wallpaperCalls.last, (WallpaperKind.image, 1));
      expect(_selected(tester), [false, true, false]);
    });

    testWidgets('a pill is tapped over the whole height of the row',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()},
        WallpaperKind.video: {1: _lives(11, 13)},
      };
      await pumpWallpapers(tester);
      final row = tester.getRect(_filters);
      final live = tester.getRect(_pill('Live'));
      // The pill draws 34 tall; its target is the row's 52, so at least 48.
      expect(live.width, greaterThanOrEqualTo(48));
      await tester.tapAt(Offset(live.center.dx, row.top + 1));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_selected(tester), [false, false, true]);
      expect(fake.wallpaperCalls, [(null, 1), (WallpaperKind.video, 1)]);

      final all = tester.getRect(_pill('All'));
      await tester.tapAt(Offset(all.center.dx, row.bottom - 1));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_selected(tester), [true, false, false]);
      // One tap is one call, also in the middle where the pill itself is.
      await tester.tapAt(live.center);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.wallpaperCalls.length, 4);
      // Between two pills is nobody's.
      final images = tester.getRect(_pill('Images'));
      await tester.tapAt(Offset((images.right + live.left) / 2, row.center.dy));
      await tester.pump();
      expect(fake.wallpaperCalls.length, 4);
      expect(_selected(tester), [false, false, true]);
    });

    testWidgets('a new filter is the skeleton until its answer lands',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()},
        WallpaperKind.video: {1: _lives(11, 13)},
      };
      await pumpWallpapers(tester);
      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      await tester.tap(_pill('Live'));
      await tester.pump();
      expect(find.byType(WallpaperGridSkeleton), findsOneWidget);
      expect(find.byType(WallpaperTile), findsNothing);
      // The pills stay, and the new one is selected already.
      expect(_selected(tester), [false, false, true]);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(WallpaperGridSkeleton), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(3));
    });

    testWidgets('back on All the cached grid is up at once, from its top',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 36)},
        WallpaperKind.video: {1: _lives(41, 60)},
      };
      await pumpWallpapers(tester);
      await _tapFilter(tester, 'Live');
      _position(tester).jumpTo(600);
      await tester.pump();

      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      await tester.tap(_pill('All'));
      await tester.pump();
      expect(find.byType(WallpaperGridSkeleton), findsNothing);
      expect(_slot(1), findsOneWidget);
      // A new list starts at its top, not where the last one was left.
      expect(_position(tester).pixels, 0);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(_slot(1), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a filter chosen during a pull to refresh: no error, new list',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()},
        WallpaperKind.video: {1: _lives(11, 13)},
      };
      await pumpWallpapers(tester);
      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      await tester.fling(_grid, const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);

      await tester.tap(_pill('Live'));
      await tester.pump();
      expect(find.byType(WallpaperGridSkeleton), findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(fake.wallpaperCalls.last, (WallpaperKind.video, 1));
      expect(find.byType(WallpaperTile), findsNWidgets(3));
      expect(_slot(1), findsNothing);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('loading, empty and failed', () {
    testWidgets('a held first load with no cache is the skeleton',
        (tester) async {
      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpaperPages = {
          null: {1: _five()}
        };
      await pumpWallpapers(tester);
      expect(find.byType(WallpaperGridSkeleton), findsOneWidget);
      expect(find.byType(KiroEmptyState), findsNothing);
      expect(find.byType(WallpaperTile), findsNothing);
      // The title and the pills are there from the start.
      expect(_in(KiroPageAppBar, find.text('Wallpapers')), findsOneWidget);
      expect(find.byType(KiroPill), findsNWidgets(3));
      // Still: nothing in it animates, and no picture is asked for.
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ContentImage), findsNothing);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(WallpaperGridSkeleton), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
    });

    testWidgets('the skeleton: twelve surface boxes laid out as the grid is',
        (tester) async {
      fake.wallpapersGate = Completer<void>();
      await pumpWallpapers(tester);
      final blocks = _in(WallpaperGridSkeleton, find.byType(DecoratedBox));
      expect(blocks, findsNWidgets(12));
      for (final box in tester.widgetList<DecoratedBox>(blocks)) {
        final decoration = box.decoration as BoxDecoration;
        expect(decoration.color, KiroTokens.surfaceContainer);
        expect(decoration.gradient, isNull);
        expect(decoration.borderRadius, BorderRadius.circular(6));
      }
      // It cannot be dragged.
      for (final s in tester.widgetList<Scrollable>(
          _in(WallpaperGridSkeleton, find.byType(Scrollable)))) {
        expect(s.physics, isA<NeverScrollableScrollPhysics>());
      }

      // The shapes repeat 16:9, 9:16, 16:9, 16:9, 9:16, 16:9. Sorted by
      // where they are, the first three are where a grid's tiles would be.
      final rects = [for (final e in blocks.evaluate()) _rectOf(e)];
      expect(rects.every((r) => (r.width - 180).abs() < 0.01), isTrue);
      expect(rects.where((r) => (r.height - 101.25).abs() < 0.01).length, 8);
      expect(rects.where((r) => (r.height - 320).abs() < 0.01).length, 4);
      final top = tester.getRect(_filters).bottom;
      final left = rects.where((r) => r.left == 16).toList()
        ..sort((a, b) => a.top.compareTo(b.top));
      final right = rects.where((r) => r.left == 204).toList()
        ..sort((a, b) => a.top.compareTo(b.top));
      expect(left.length + right.length, 12);
      expect(left[0].top, top);
      expect(left[0].height, closeTo(101.25, 0.01));
      expect(right[0].top, top);
      expect(right[0].height, closeTo(320, 0.01));
      // The third went under the first: the shorter column, 8 below.
      expect(left[1].top, closeTo(top + 109.25, 0.01));
      // Every box is 8 under the one above it.
      for (final column in [left, right]) {
        for (var i = 1; i < column.length; i++) {
          expect(column[i].top - column[i - 1].bottom, closeTo(8, 0.01));
        }
      }
      // The columns end level, as a masonry's do: within one tall tile.
      expect((left.last.bottom - right.last.bottom).abs(), lessThan(328));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the skeleton has the grid’s columns and fits a short window',
        (tester) async {
      fake.wallpapersGate = Completer<void>();
      await pumpWallpapers(tester, size: const Size(700, 360));
      expect(find.byType(WallpaperGridSkeleton), findsOneWidget);
      final blocks = _in(WallpaperGridSkeleton, find.byType(DecoratedBox));
      final lefts = {
        for (final e in blocks.evaluate()) _rectOf(e).left.round()
      };
      expect(lefts.length, 3);
      expect(lefts, contains(20));
      expect(tester.getSize(blocks.first).width,
          closeTo((700 - 40 - 16) / 3, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the skeleton has the columns of a tablet’s pane',
        (tester) async {
      fake.wallpapersGate = Completer<void>();
      await pumpWallpapers(tester,
          size: const Size(776, 1242), wrap: (page) => pane(88, page));
      expect(find.byType(WallpaperGridSkeleton), findsOneWidget);
      var blocks = _in(WallpaperGridSkeleton, find.byType(DecoratedBox));
      var lefts = {for (final e in blocks.evaluate()) _rectOf(e).left.round()};
      expect(lefts.length, 4);
      expect(lefts, contains(88 + 24));
      expect(tester.getSize(blocks.first).width,
          closeTo((688 - 48 - 24) / 4, 0.01));

      // Turned, with the rail the test gave it: the pane is 1076 wide.
      tester.view.physicalSize = const Size(1164, 776);
      await tester.pump();
      blocks = _in(WallpaperGridSkeleton, find.byType(DecoratedBox));
      lefts = {for (final e in blocks.evaluate()) _rectOf(e).left.round()};
      expect(lefts.length, 5);
      expect(tester.getSize(blocks.first).width,
          closeTo((1076 - 48 - 32) / 5, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first load: the message, and Retry loads the grid',
        (tester) async {
      fake
        ..wallpapersFail = true
        ..wallpaperPages = {
          null: {1: _five()}
        };
      await pumpWallpapers(tester);

      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);
      expect(find.text('Check your connection and try again.'), findsOneWidget);
      expect(tester.widget<KiroEmptyState>(find.byType(KiroEmptyState)).icon,
          Icons.wifi_off_rounded);
      expect(find.byType(WallpaperGridSkeleton), findsNothing);
      expect(find.text('Couldn’t refresh'), findsNothing);
      // The pills are still there to try another filter.
      expect(find.byType(KiroPill), findsNWidgets(3));
      // It sits inside the refresher, in a scroll view that always drags.
      expect(
          find.ancestor(
              of: find.byType(KiroEmptyState),
              matching: find.byType(RefreshIndicator)),
          findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(KiroEmptyState),
              matching: find.byType(SliverFillRemaining)),
          findsOneWidget);

      // Retry while it still fails: no list behind it, so no notice.
      await _tapRetry(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);

      fake.wallpapersFail = false;
      await _tapRetry(tester);
      expect(fake.wallpaperCalls.length, 3);
      expect(find.byType(KiroEmptyState), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
    });

    testWidgets('Retry shows the refresher while it asks, and asks once',
        (tester) async {
      fake.wallpapersFail = true;
      await pumpWallpapers(tester);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);
      expect(find.byType(RefreshProgressIndicator), findsNothing);

      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpapersFail = false
        ..wallpaperPages = {
          null: {1: _five()}
        };
      // Two quick taps.
      await tester.tap(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.wallpaperCalls.length, 2);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);

      // A tap while the call is out asks for nothing more.
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.wallpaperCalls.length, 2);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(WallpaperTile), findsNWidgets(5));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(fake.wallpaperCalls.length, 2);
    });

    testWidgets('Retry right after a failed Retry still asks, under a spinner',
        (tester) async {
      fake.wallpapersFail = true;
      await pumpWallpapers(tester);

      var gate = Completer<void>();
      fake.wallpapersGate = gate;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.wallpaperCalls.length, 2);
      gate.complete();
      await tester.pump(); // the failure lands and the spinner starts to go
      await tester.pump(const Duration(milliseconds: 100));

      // Tapped while the last spinner is still leaving.
      gate = Completer<void>();
      fake.wallpapersGate = gate;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 400));
      expect(fake.wallpaperCalls.length, 3);
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(tester.getRect(find.byType(RefreshProgressIndicator)).width,
          greaterThan(30));
      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed first load can be pulled too', (tester) async {
      fake
        ..wallpapersFail = true
        ..wallpaperPages = {
          null: {1: _five()}
        };
      await pumpWallpapers(tester);
      await _pull(tester, find.byType(KiroEmptyState));
      expect(fake.wallpaperCalls.length, 2);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);

      fake.wallpapersFail = false;
      await _pull(tester, find.byType(KiroEmptyState));
      expect(fake.wallpaperCalls.length, 3);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
    });

    testWidgets('nothing on All: the empty message, and Retry asks again',
        (tester) async {
      await pumpWallpapers(tester);
      expect(find.text('No wallpapers yet'), findsOneWidget);
      expect(find.text('New wallpapers show up here as they are added.'),
          findsOneWidget);
      expect(tester.widget<KiroEmptyState>(find.byType(KiroEmptyState)).icon,
          Icons.image_outlined);
      expect(find.text('Retry'), findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(KiroEmptyState),
              matching: find.byType(SliverFillRemaining)),
          findsOneWidget);
      expect(fake.wallpaperCalls, [(null, 1)]);

      await _tapRetry(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);
      expect(find.text('No wallpapers yet'), findsOneWidget);

      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await _pull(tester, find.byType(KiroEmptyState));
      expect(fake.wallpaperCalls.length, 3);
      expect(find.byType(KiroEmptyState), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
    });

    testWidgets('nothing on Live: No live wallpapers yet; on Images: the usual',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);
      await _tapFilter(tester, 'Live');
      expect(find.text('No live wallpapers yet'), findsOneWidget);
      expect(find.text('No wallpapers yet'), findsNothing);
      expect(find.text('New wallpapers show up here as they are added.'),
          findsOneWidget);
      expect(tester.widget<KiroEmptyState>(find.byType(KiroEmptyState)).icon,
          Icons.image_outlined);
      await _tapRetry(tester);
      expect(fake.wallpaperCalls.sublist(1),
          [(WallpaperKind.video, 1), (WallpaperKind.video, 1)]);

      await _tapFilter(tester, 'Images');
      expect(find.text('No wallpapers yet'), findsOneWidget);
      expect(find.text('No live wallpapers yet'), findsNothing);
    });

    testWidgets('a cache, then a failing network: the grid stays, and says so',
        (tester) async {
      seedCache(_five());
      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpapersFail = true;
      await pumpWallpapers(tester);
      // Painted from the cache while the call is still out.
      expect(find.byType(WallpaperGridSkeleton), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
      expect(find.text('Couldn’t refresh'), findsNothing);
      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(find.byType(WallpaperTile), findsNWidgets(5));
      expect(find.byType(KiroEmptyState), findsNothing);
      expect(find.text('Couldn’t refresh'), findsOneWidget);
      expect(find.text('Showing the wallpapers you already have.'),
          findsOneWidget);
      await _letNoticeGo(tester);
      expect(find.text('Couldn’t refresh'), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
    });

    testWidgets('a refresh that fails over a grid keeps it and says so',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);
      fake.wallpapersFail = true;
      await _pull(tester, _grid);
      expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);
      expect(find.byType(WallpaperTile), findsNWidgets(5));
      expect(find.byType(KiroEmptyState), findsNothing);
      expect(find.text('Couldn’t refresh'), findsOneWidget);
      expect(find.text('Showing the wallpapers you already have.'),
          findsOneWidget);
      await _letNoticeGo(tester);
    });
  });

  group('hidden', () {
    testWidgets('a hidden id has no tile, and the rest close up',
        (tester) async {
      await box.write(WallpapersController.hiddenKey, ['w2']);
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester);
      expect(_slot(2), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(4));
      // Tile 3 takes the place tile 2 had.
      expect(tester.getRect(_slot(3)).left, 204);
      expect(tester.getRect(_slot(3)).top, tester.getRect(_slot(1)).top);
    });

    testWidgets('hiding and unhiding redraw the grid', (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      final controller = await pumpWallpapers(tester);
      controller.hide(_five()[3]);
      await tester.pump();
      expect(_slot(4), findsNothing);
      expect(find.byType(PosterBadge), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(4));

      controller.unhide('w4');
      await tester.pump();
      expect(_slot(4), findsOneWidget);
      expect(tester.getRect(_slot(4)).left, 16);
    });

    testWidgets('with every wallpaper hidden the page is not left blank',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      final controller = await pumpWallpapers(tester);
      controller
        ..hide(wallpaperFixture(1))
        ..hide(wallpaperFixture(2));
      await tester.pump();
      expect(find.byType(WallpaperTile), findsNothing);
      expect(find.text('No wallpapers yet'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('paging', () {
    testWidgets('scrolling to the end asks for page 2 of the same kind',
        (tester) async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 36), 2: _walls(37, 40)},
          WallpaperKind.video: {
            1: _lives(101, 136),
            // Page offsets drift: 105 comes round again.
            2: [wallpaperFixture(105, video: true), ..._lives(137, 140)],
          },
        };
      final controller = await pumpWallpapers(tester);
      expect(fake.wallpaperCalls, [(null, 1)]);
      await _tapFilter(tester, 'Live');
      expect(fake.wallpaperCalls, [(null, 1), (WallpaperKind.video, 1)]);

      // A masonry of tall tiles finds its real length during layout, and
      // the scroll position starts to settle from there: this run is also
      // the one where "load more" is asked from inside a frame, which must
      // not throw (see WallpapersView._loadMore).
      await _scrollToEnd(tester);
      expect(tester.takeException(), isNull);
      expect(fake.wallpaperCalls,
          [(null, 1), (WallpaperKind.video, 1), (WallpaperKind.video, 2)]);
      expect(controller.visible.length, 40);
      expect(controller.visible.where((w) => w.id == 'w105').length, 1);
      expect(_slot(140), findsOneWidget);
      // The end of the list: no spinner, no retry.
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
      expect(find.text(_retryMore), findsNothing);
    });

    testWidgets('on All, page 2 is asked with no kind', (tester) async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 36), 2: _walls(37, 40)},
        };
      await pumpWallpapers(tester);
      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);
      expect(_slot(40), findsOneWidget);
    });

    testWidgets('a held page 2 shows the spinner in the footer',
        (tester) async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 36), 2: _walls(37, 40)},
        };
      await pumpWallpapers(tester);
      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsOneWidget);
      expect(
          find.ancestor(
              of: find.byType(PagedFooter),
              matching: find.byType(SliverToBoxAdapter)),
          findsOneWidget);
      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
    });

    // A page being asked for changes the footer and nothing else. The flag
    // used to be read by the whole page, so every tile on screen was built
    // again when the request went out and once more when it came back.
    testWidgets('the footer’s spinner and Retry come and go without the tiles',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      final controller = await pumpWallpapers(tester);
      final feed = controller.feed;
      expect(find.byType(PagedFooter), findsOneWidget);

      var tiles = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is WallpaperTile) tiles++;
      };
      try {
        feed.loadingMore.value = true;
        await tester.pump();
        expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
            findsOneWidget);

        feed.moreError.value = Exception('offline');
        feed.loadingMore.value = false;
        await tester.pump();
        expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
            findsNothing);
        expect(find.text(_retryMore), findsOneWidget);

        feed.moreError.value = null;
        await tester.pump();
        expect(find.text(_retryMore), findsNothing);
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(tiles, 0);
      expect(_tile(5), findsOneWidget);
    });

    testWidgets('a failed page 2: Retry in the footer, no call per scroll tick',
        (tester) async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 36), 2: _walls(37, 40)},
        };
      await pumpWallpapers(tester);
      fake.wallpapersFail = true;

      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);
      expect(find.text(_retryMore), findsOneWidget);
      expect(find.byType(KiroEmptyState), findsNothing);

      // More scrolling, up and down, asks for nothing.
      await tester.drag(_grid, const Offset(0, 500));
      await tester.pump();
      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);

      fake.wallpapersFail = false;
      await tester.tap(find.text(_retryMore));
      await tester.pump();
      await tester.pump();
      expect(fake.wallpaperCalls, [(null, 1), (null, 2), (null, 2)]);
      expect(find.text(_retryMore), findsNothing);
      await _scrollToEnd(tester);
      expect(_slot(40), findsOneWidget);
    });

    testWidgets('a refresh that fails mid-page does not kill paging',
        (tester) async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 36), 2: _walls(37, 40)},
        };
      final controller = await pumpWallpapers(tester);

      // Page 2 is asked for and held.
      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);
      expect(controller.feed.loadingMore.value, isTrue);

      // Back at the top, a pull to refresh that will fail.
      _position(tester).jumpTo(0);
      await tester.pump();
      fake.wallpapersFail = true;
      await _pull(tester, _grid);
      expect(fake.wallpaperCalls.last, (null, 1));

      gate.complete();
      await tester.pump();
      await tester.pump();
      fake
        ..wallpapersGate = null
        ..wallpapersFail = false;
      await _letNoticeGo(tester);

      expect(controller.visible.length, 36);
      expect(controller.feed.loadingMore.value, isFalse);
      await _scrollToEnd(tester);
      expect(fake.wallpaperCalls.last, (null, 2));
      expect(controller.visible.length, 40);
      expect(_in(PagedFooter, find.byType(CircularProgressIndicator)),
          findsNothing);
    });
  });

  group('pictures that fail', () {
    testWidgets('a failed tile is the broken-image glyph; a pull retries it',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      final controller = await pumpWallpapers(tester, broken: true);
      expect(controller.feed.reloads.value, 1);
      expect(tester.widget<WallpaperTile>(_tile(1)).retryToken, 1);
      expect(_image(tester, 1).retryToken, 1);
      expect(find.byIcon(Icons.broken_image_outlined), findsNWidgets(2));
      final glyph =
          tester.widget<Icon>(find.byIcon(Icons.broken_image_outlined).first);
      // The shared ContentImage's own glyph colour.
      expect(glyph.color, AppColors.textFaint);

      // The host is back.
      useFakeImages();
      await _pull(tester, _grid);
      expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);
      expect(tester.widget<WallpaperTile>(_tile(1)).retryToken, 2);
      expect(_image(tester, 1).retryToken, 2);
      expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
      expect(find.byType(WallpaperTile), findsNWidgets(2));
    });

    testWidgets('a rebuild alone does not ask a failed picture again',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      final controller = await pumpWallpapers(tester, broken: true);
      expect(find.byIcon(Icons.broken_image_outlined), findsNWidgets(2));
      useFakeImages();
      // Hiding one rebuilds the grid; the other tile keeps its failure
      // until a refresh or until it is scrolled away and back.
      controller.hide(wallpaperFixture(2));
      await tester.pump();
      expect(find.byType(WallpaperTile), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });
  });

  group('layout', () {
    testWidgets('360 dp at 1.3× text: no overflow, the pills still read',
        (tester) async {
      fake.wallpaperPages = {
        null: {1: _five()}
      };
      await pumpWallpapers(tester, size: const Size(360, 720), textScale: 1.3);
      expect(tester.takeException(), isNull);
      expect(find.byType(KiroPill), findsNWidgets(3));
      expect(tester.getSize(_slot(1)).width, 160);
      expect(tester.getSize(_slot(1)).height, 90);
      expect(tester.getSize(_slot(2)).height, closeTo(284.4, 0.1));
    });

    testWidgets('inside the real shell the grid clears the bar exactly once',
        (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      await pumpWallpapers(tester, embedded: true, wrap: shell);
      expect(tester.getSize(_spacer).height, kBottomNavHeight + 24 + 16);
      expect(
          find.ancestor(of: _spacer, matching: find.byType(SliverToBoxAdapter)),
          findsOneWidget);
      // A tab root has no back arrow even where one could pop.
      expect(
          tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar)).showBack,
          isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('not embedded: 16 under the grid', (tester) async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      await pumpWallpapers(tester);
      expect(tester.getSize(_spacer).height, 16);
      expect(
          tester.widget<KiroPageAppBar>(find.byType(KiroPageAppBar)).showBack,
          isNull);
    });

    testWidgets(
        'inside the real shell a message and its Retry stay above the bar',
        (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(bottom: 24);
      fake.wallpapersFail = true;
      // A phone on its side: the message is taller than the page.
      await pumpWallpapers(tester,
          size: const Size(800, 360), embedded: true, wrap: shell);
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byType(AppBottomNav));
      expect(bar.height, kBottomNavHeight + 24);
      final scroll = tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byKey(const ValueKey('wallpapers-error')),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.text('Retry')).bottom,
          lessThanOrEqualTo(bar.top));

      fake.wallpapersFail = false;
      await _tapRetry(tester);
      expect(find.text('No wallpapers yet'), findsOneWidget);
      final empty = tester
          .state<ScrollableState>(find
              .descendant(
                  of: find.byKey(const ValueKey('wallpapers-empty')),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      empty.jumpTo(empty.maxScrollExtent);
      await tester.pump();
      expect(tester.getRect(find.text('Retry')).bottom,
          lessThanOrEqualTo(bar.top));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a message taller than a short window scrolls, no overflow',
        (tester) async {
      fake.wallpapersFail = true;
      await pumpWallpapers(tester, size: const Size(700, 260), textScale: 1.3);
      expect(find.text('Couldn’t load wallpapers'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
