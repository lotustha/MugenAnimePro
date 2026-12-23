import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/home_screen/home_tabs.dart';
import 'package:suraj_anime/app/modules/home_screen/views/app_bottom_nav.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

const _labels = ['Home', 'Manga', 'News', 'Wallpapers', 'My List'];
const _marker = ValueKey('navMarker');

Widget _host(
  Widget child, {
  double bottom = 0,
  Size size = const Size(400, 800),
  double textScale = 1.0,
  ThemeData? theme,
}) =>
    MediaQuery(
      data: MediaQueryData(
          size: size,
          padding: EdgeInsets.only(bottom: bottom),
          viewPadding: EdgeInsets.only(bottom: bottom),
          textScaler: TextScaler.linear(textScale)),
      child: MaterialApp(
          theme: theme, home: Scaffold(bottomNavigationBar: child)),
    );

TextStyle _label(WidgetTester t, String text) =>
    t.widget<Text>(find.text(text)).style!;

/// The tap target of the item labelled [label].
Finder _cell(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(InkResponse));

/// The box that fits [label] into its cell.
Finder _fitted(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(FittedBox));

/// A bar with [tabs] in a window [width] wide (the cells are laid out in the
/// window, so the window is what has to be narrow, not only the MediaQuery).
Future<void> _pumpBar(
  WidgetTester t, {
  required double width,
  double textScale = 1.0,
  int currentIndex = 0,
  List<HomeTab> tabs = HomeTab.values,
  ThemeData? theme,
}) async {
  t.view.physicalSize = Size(width, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_host(
    AppBottomNav(currentIndex: currentIndex, onTap: (_) {}, tabs: tabs),
    size: Size(width, 800),
    textScale: textScale,
    theme: theme,
  ));
}

void main() {
  testWidgets('index 0: one marker, Home selected, Manga muted', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    expect(find.byKey(_marker), findsOneWidget);
    // The redesign: primary when selected, on-surface-variant at rest, one
    // weight for both.
    expect(_label(t, 'Home').color, KiroTokens.primary);
    expect(_label(t, 'Home').fontWeight, FontWeight.w400);
    expect(_label(t, 'Manga').color, KiroTokens.onSurfaceVariant);
    expect(_label(t, 'Manga').fontWeight, FontWeight.w400);
    expect(find.text('My List'), findsOneWidget);
    final marker = t.widget<Container>(find.byKey(_marker));
    expect(t.getSize(find.byKey(_marker)), const Size(20, 2));
    expect((marker.decoration as BoxDecoration).color,
        KiroTokens.primaryContainer);
    expect(find.byIcon(Icons.home), findsOneWidget);
    expect(find.byIcon(Icons.menu_book_outlined), findsOneWidget);
  });

  testWidgets('all five labels, left to right, one style apart from the '
      'selected one', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    final xs = [for (final l in _labels) t.getCenter(find.text(l)).dx];
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1]), reason: '${_labels[i]} order');
    }
    for (final l in _labels) {
      expect(_label(t, l).fontFamily, 'Instrument Sans');
      expect(_label(t, l).fontSize, 11);
      expect(t.widget<Icon>(find.descendant(
              of: _cell(l), matching: find.byType(Icon))).size,
          22);
    }
    expect(find.byType(InkResponse), findsNWidgets(5));
  });

  testWidgets('marker sits under the selected item', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 1, onTap: (_) {})));
    final m = t.getCenter(find.byKey(_marker)).dx;
    expect(m, closeTo(t.getCenter(find.text('Manga')).dx, 1));
  });

  testWidgets('News: outlined at rest, filled and marked when selected',
      (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    expect(find.byIcon(Icons.newspaper_outlined), findsOneWidget);
    expect(find.byIcon(Icons.newspaper), findsNothing);
    expect(find.byIcon(Icons.wallpaper_outlined), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);

    await t.pumpWidget(_host(AppBottomNav(currentIndex: 2, onTap: (_) {})));
    expect(find.byIcon(Icons.newspaper), findsOneWidget);
    expect(find.byIcon(Icons.newspaper_outlined), findsNothing);
    expect(find.byKey(_marker), findsOneWidget);
    expect(t.getCenter(find.byKey(_marker)).dx,
        closeTo(t.getCenter(find.text('News')).dx, 1));
    expect(_label(t, 'News').color, KiroTokens.primary);
    expect(_label(t, 'Home').color, KiroTokens.onSurfaceVariant);
  });

  testWidgets('Wallpapers at 3 and My List at 4 take the filled icon and the '
      'marker', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 3, onTap: (_) {})));
    expect(find.byIcon(Icons.wallpaper), findsOneWidget);
    expect(find.byIcon(Icons.wallpaper_outlined), findsNothing);
    expect(t.getCenter(find.byKey(_marker)).dx,
        closeTo(t.getCenter(find.text('Wallpapers')).dx, 1));

    await t.pumpWidget(_host(AppBottomNav(currentIndex: 4, onTap: (_) {})));
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.byIcon(Icons.wallpaper_outlined), findsOneWidget);
    expect(find.byKey(_marker), findsOneWidget);
    expect(t.getCenter(find.byKey(_marker)).dx,
        closeTo(t.getCenter(find.text('My List')).dx, 1));
  });

  testWidgets('tap Manga calls onTap(1); items are >= 48 wide', (t) async {
    int? tapped;
    await t.pumpWidget(
        _host(AppBottomNav(currentIndex: 0, onTap: (i) => tapped = i)));
    await t.tap(find.text('Manga'));
    expect(tapped, 1);
    for (final l in _labels) {
      expect(t.getSize(_cell(l).first).width, greaterThanOrEqualTo(48));
      expect(t.getSize(_cell(l).first).height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('tap Wallpapers calls onTap(3), My List onTap(4)', (t) async {
    final taps = <int>[];
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: taps.add)));
    await t.tap(find.text('Wallpapers'));
    await t.tap(find.text('My List'));
    await t.tap(find.text('News'));
    expect(taps, [3, 4, 2]);
  });

  testWidgets('with Wallpapers off: four items and My List is the fourth',
      (t) async {
    final taps = <int>[];
    await t.pumpWidget(_host(AppBottomNav(
      currentIndex: 3,
      onTap: taps.add,
      tabs: const [HomeTab.home, HomeTab.manga, HomeTab.news, HomeTab.myList],
    )));
    expect(find.byType(InkResponse), findsNWidgets(4));
    expect(find.text('Wallpapers'), findsNothing);
    expect(find.byIcon(Icons.wallpaper_outlined), findsNothing);
    expect(find.byIcon(Icons.wallpaper), findsNothing);
    for (final l in ['Home', 'Manga', 'News', 'My List']) {
      expect(find.text(l), findsOneWidget);
    }
    // The fourth item is My List, so index 3 selects it.
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(t.getCenter(find.byKey(_marker)).dx,
        closeTo(t.getCenter(find.text('My List')).dx, 1));
    await t.tap(find.text('My List'));
    expect(taps, [3]);
  });

  testWidgets('with both off: Home, Manga, My List', (t) async {
    final taps = <int>[];
    await t.pumpWidget(_host(AppBottomNav(
      currentIndex: 0,
      onTap: taps.add,
      tabs: const [HomeTab.home, HomeTab.manga, HomeTab.myList],
    )));
    expect(find.byType(InkResponse), findsNWidgets(3));
    expect(find.text('News'), findsNothing);
    expect(find.text('Wallpapers'), findsNothing);
    await t.tap(find.text('My List'));
    expect(taps, [2]);
  });

  testWidgets('index 5 (Settings): nothing selected', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 5, onTap: (_) {})));
    expect(find.byKey(_marker), findsNothing);
    for (final l in _labels) {
      expect(_label(t, l).color, KiroTokens.onSurfaceVariant);
    }
    for (final i in [
      Icons.home,
      Icons.menu_book,
      Icons.newspaper,
      Icons.wallpaper,
      Icons.bookmark,
    ]) {
      expect(find.byIcon(i), findsNothing);
    }
  });

  testWidgets('opaque, square, top border', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    expect(find.byType(ClipRRect), findsNothing);
    final m = t.widget<Material>(find.descendant(
        of: find.byType(AppBottomNav), matching: find.byType(Material)).first);
    expect(m.color, KiroTokens.surfaceContainerLowest);
    expect(m.color!.a, 1.0);
    final border = m.shape as Border;
    expect(border.top.color, KiroTokens.outlineVariant);
    expect(border.top.width, 1);
    expect(border.bottom, BorderSide.none);
  });

  testWidgets('height is 70 plus the bottom inset', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    expect(t.getSize(find.byType(AppBottomNav)).height, 70);
    await t.pumpWidget(
        _host(AppBottomNav(currentIndex: 0, onTap: (_) {}), bottom: 24));
    expect(t.getSize(find.byType(AppBottomNav)).height, 70 + 24);
  });

  testWidgets('the mock item: 4 + 22 icon + 4 + label + 4 + 2 bar, inside '
      '8 of padding', (t) async {
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: (_) {})));
    final bar = t.getRect(find.byType(AppBottomNav));
    final icon = t.getRect(find.byIcon(Icons.home));
    final marker = t.getRect(find.byKey(_marker));
    expect(icon.top - bar.top, 8 + 4);
    expect(marker.bottom, bar.bottom - 8 - 4);
    expect(t.getRect(_cell('Home')).left, 8);
  });

  testWidgets('each item says its label to a screen reader once, and has a '
      'tooltip with it', (t) async {
    final handle = t.ensureSemantics();
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 2, onTap: (_) {})));
    for (final l in _labels) {
      expect(find.byTooltip(l), findsOneWidget, reason: '$l tooltip');
      expect(find.bySemanticsLabel(l), findsOneWidget, reason: '$l label');
    }
    final news = t.getSemantics(find.bySemanticsLabel('News'));
    expect(news, isSemantics(label: 'News', isButton: true, isSelected: true));
    // The tooltip is the label again; it is not read out a second time.
    expect(news.tooltip, isEmpty);
    expect(t.getSemantics(find.bySemanticsLabel('Home')),
        isNot(isSemantics(isSelected: true)));
    handle.dispose();
  });

  testWidgets('a long press shows the label as a tooltip and selects nothing',
      (t) async {
    final taps = <int>[];
    await t.pumpWidget(_host(AppBottomNav(currentIndex: 0, onTap: taps.add)));
    await t.longPress(find.text('Wallpapers'));
    await t.pump(const Duration(milliseconds: 100));
    // The label in the bar, and the same word in the tooltip above it.
    expect(find.text('Wallpapers'), findsNWidgets(2));
    expect(taps, isEmpty);
    // Let the tooltip go, so no timer outlives the test.
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
  });

  Future<double> clearance(
      WidgetTester t, Size size, double padding, double view) async {
    late double v;
    await t.pumpWidget(MediaQuery(
      data: MediaQueryData(
          size: size,
          padding: EdgeInsets.only(bottom: padding),
          viewPadding: EdgeInsets.only(bottom: view)),
      child: Builder(builder: (c) {
        v = bottomNavClearance(c);
        return const SizedBox();
      }),
    ));
    return v;
  }

  testWidgets('bottomNavClearance counts the bar once, shell or not',
      (t) async {
    const phone = Size(400, 800);
    // No shell, no inset / with an inset.
    expect(await clearance(t, phone, 0, 0), kBottomNavHeight);
    expect(await clearance(t, phone, 24, 24), kBottomNavHeight + 24);
    // Inside the extendBody shell: padding already holds the bar.
    expect(await clearance(t, phone, kBottomNavHeight + 24, 0), kBottomNavHeight + 24);
    // Wide devices use a rail.
    expect(await clearance(t, const Size(1000, 800), 24, 24), 0);
  });

  // The test font draws every glyph one em wide, so "Wallpapers" is 120 wide
  // here: far too wide for a cell. What these can see is the structure that
  // makes a label fit; the real widths are in the next group.
  group('five items on a narrow phone', () {
    /// What every label is built from, whatever the font.
    void expectFittedLabels(WidgetTester t, {required double cell}) {
      for (final l in _labels) {
        expect(t.getSize(_cell(l)).width, cell, reason: '$l cell');
        final text = t.widget<Text>(find.text(l));
        // Never cut to "Wallpap…".
        expect(text.overflow, isNull, reason: '$l overflow');
        expect(text.maxLines, 1);
        expect(text.softWrap, isFalse);
        expect(_fitted(l), findsOneWidget, reason: '$l FittedBox');
        expect(t.widget<FittedBox>(_fitted(l)).fit, BoxFit.scaleDown);
        // The label has the whole cell: nothing pads it at the sides.
        final between = find.descendant(
          of: _cell(l),
          matching: find.ancestor(
              of: _fitted(l), matching: find.byType(Padding)),
        );
        expect(between, findsNothing, reason: '$l side padding');
        // The label does not grow with the system text size.
        final scaler = MediaQuery.textScalerOf(t.element(find.text(l)));
        expect(scaler.scale(11), 11, reason: '$l text scale');
        // And it is drawn inside its cell.
        expect(t.getSize(_fitted(l)).width, lessThanOrEqualTo(cell));
        final box = t.getRect(_fitted(l));
        final ink = t.getRect(_cell(l));
        expect(box.left, greaterThanOrEqualTo(ink.left));
        expect(box.right, lessThanOrEqualTo(ink.right));
      }
    }

    for (final scale in [1.0, 1.3]) {
      // The bar keeps 8 at each side: (360 - 16) / 5 and (320 - 16) / 5.
      testWidgets('360 wide at text scale $scale: 68.8 dp cells, fitted '
          'labels', (t) async {
        await _pumpBar(t, width: 360, textScale: scale);
        expect(t.takeException(), isNull);
        expectFittedLabels(t, cell: 68.8);
      });

      testWidgets('320 wide at text scale $scale: 60.8 dp cells, fitted '
          'labels', (t) async {
        await _pumpBar(t, width: 320, textScale: scale);
        expect(t.takeException(), isNull);
        expectFittedLabels(t, cell: 60.8);
      });
    }

    testWidgets('the bar keeps its height at text scale 1.3', (t) async {
      await _pumpBar(t, width: 360, textScale: 1.3);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(AppBottomNav)).height, 70);
    });

    testWidgets('four items at 360 wide are 86 dp cells', (t) async {
      await _pumpBar(t,
          width: 360,
          textScale: 1.3,
          tabs: const [
            HomeTab.home,
            HomeTab.manga,
            HomeTab.news,
            HomeTab.myList,
          ]);
      expect(t.takeException(), isNull);
      for (final l in ['Home', 'Manga', 'News', 'My List']) {
        expect(t.getSize(_cell(l)).width, 86);
      }
    });
  });

  // The real widths, in the redesign's label face (Instrument Sans 400 at
  // 11 px with 0.3 of letter spacing): every label fits its cell unshrunk,
  // even "Wallpapers" in a 60.8 dp cell on a 320 dp phone.
  group('five items in the real font', () {
    setUpAll(() async {
      final loader = FontLoader('Instrument Sans')
        ..addFont(rootBundle
            .load('assets/fonts/InstrumentSans/InstrumentSans-Regular.ttf'));
      await loader.load();
    });

    Future<void> pumpReal(
      WidgetTester t, {
      required double width,
      double textScale = 1.0,
      int currentIndex = 0,
    }) =>
        _pumpBar(t,
            width: width,
            textScale: textScale,
            currentIndex: currentIndex,
            theme: darkTheme);

    /// The size a label is drawn at: its fitted box, after any shrinking.
    Size drawn(WidgetTester t, String label) => t.getSize(_fitted(label));

    /// The size the label's text wants, before any shrinking.
    Size natural(WidgetTester t, String label) => t.getSize(find.text(label));

    for (final (width, cell) in const [(360.0, 68.8), (320.0, 60.8)]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets(
            '${width.toInt()} wide at text scale $scale: every label fits '
            'its ${cell}dp cell unshrunk, one size', (t) async {
          await pumpReal(t, width: width, textScale: scale);
          expect(t.takeException(), isNull);
          for (final l in _labels) {
            final p = t.renderObject<RenderParagraph>(find.text(l));
            expect(p.didExceedMaxLines, isFalse, reason: '$l cut');
            expect(p.text.style!.fontFamily, 'Instrument Sans');
            expect(drawn(t, l), natural(t, l), reason: '$l shrunk');
            expect(drawn(t, l).height, drawn(t, 'Home').height,
                reason: '$l height');
            expect(t.getSize(_cell(l)).width, closeTo(cell, 0.01));
            final box = t.getRect(_fitted(l));
            final c = t.getRect(_cell(l));
            expect(box.left, greaterThanOrEqualTo(c.left), reason: l);
            expect(box.right, lessThanOrEqualTo(c.right), reason: l);
          }
          expect(t.getSize(find.byType(AppBottomNav)).height, 70);
        });
      }
    }

    testWidgets('selected or not, a label is the same width', (t) async {
      await pumpReal(t, width: 360, currentIndex: 3);
      final selected = drawn(t, 'Wallpapers');
      await pumpReal(t, width: 360, currentIndex: 0);
      expect(drawn(t, 'Wallpapers'), selected);
    });
  });
}
