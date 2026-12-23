import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/small_anime_list_grid_view.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';

SmallAnimeDetail _a(String t) => SmallAnimeDetail(
    title: t, imageUrl: '', detailUrl: t, subCount: 1, source: 'anikoto');

class _FakeSearch extends GetxController implements SearchViewController {
  @override
  final TextEditingController searchController = TextEditingController();
  @override
  final RxList<SmallAnimeDetail> animeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<String> recentSearches = <String>[].obs;
  @override
  final RxString genre = ''.obs;
  @override
  final Rx<LanguageFilter> chip = LanguageFilter.all.obs;
  @override
  final RxString note = ''.obs;
  @override
  final RxBool isLoading = false.obs;
  @override
  bool get showBadges => chip.value == LanguageFilter.all;
  // Hindi on: the chip is what the results follow and what is drawn.
  @override
  bool get hindiOn => true;
  @override
  LanguageFilter get effectiveChip => chip.value;
  @override
  LanguageFilter get shownChipValue => chip.value;

  final calls = <String>[];

  @override
  void attachRefreshController(RefreshController c) {}
  @override
  void detachRefreshController(RefreshController c) {}
  @override
  void onSearchChanged(String v) => calls.add('changed:$v');
  @override
  void searchFromRecent(String t) => calls.add('recent:$t');
  @override
  void removeRecentSearch(String t) => calls.add('remove:$t');
  @override
  void clearAllRecentSearches() => calls.add('clear');
  @override
  Future<void> setChip(LanguageFilter f) async => calls.add('chip:${f.label}');
  @override
  Future<void> onRefresh() async {}
  @override
  Future<void> onLoading() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrap(Widget child) => GetMaterialApp(home: child);

bool _hasGradient(WidgetTester t) {
  for (final w in t.widgetList<DecoratedBox>(find.byType(DecoratedBox))) {
    final d = w.decoration;
    if (d is BoxDecoration && d.gradient != null) return true;
  }
  return false;
}

void main() {
  tearDown(() {
    openAnimeDetailOverride = null;
    Get.reset();
  });

  group('KiroSearchField', () {
    testWidgets('Mugen Pro field and clear button', (t) async {
      final c = TextEditingController();
      final changed = <String>[];
      await t.pumpWidget(_wrap(Scaffold(
          body: KiroSearchField(controller: c, onChanged: changed.add))));
      final field = t.widget<TextField>(find.byType(TextField));
      final deco = field.decoration!;
      expect(deco.fillColor, KiroTokens.surfaceContainer);
      final enabled = deco.enabledBorder as OutlineInputBorder;
      expect(enabled.borderRadius, KiroTokens.borderSm);
      expect(enabled.borderSide.color, KiroTokens.outlineVariant);
      expect((deco.focusedBorder as OutlineInputBorder).borderSide.color,
          KiroTokens.primary);
      expect(deco.hintStyle!.color, KiroTokens.onSurfaceVariant);
      expect(deco.hintStyle!.fontFamily, KiroTokens.bodyFont);
      expect(deco.hintText, 'Search anime');
      expect(t.getSize(find.byType(KiroSearchField)).height, 44);
      expect(find.byTooltip('Clear'), findsNothing);

      await t.enterText(find.byType(TextField), 'nar');
      await t.pump();
      expect(find.byTooltip('Clear'), findsOneWidget);
      await t.tap(find.byTooltip('Clear'));
      await t.pump();
      expect(c.text, '');
      expect(changed.last, '');
      expect(find.byTooltip('Clear'), findsNothing);
    });
  });

  group('SmallAnimeListGridView', () {
    testWidgets('draws a PosterGrid, badges only when asked', (t) async {
      Future<void> pump(bool badges) => t.pumpWidget(_wrap(Scaffold(
          body: SmallAnimeListGridView(
              animeList: [for (var i = 0; i < 4; i++) _a('t$i')],
              width: 400,
              height: 800,
              isManga: false,
              showBadges: badges))));
      await pump(false);
      expect(find.byType(PosterGrid), findsOneWidget);
      expect(find.byType(PosterCard), findsNWidgets(4));
      expect(find.byType(LanguageBadge), findsNothing);
      await pump(true);
      expect(find.byType(LanguageBadge), findsNWidgets(4));
    });
  });

  group('SearchViewPage', () {
    late _FakeSearch fake;
    setUp(() {
      fake = _FakeSearch();
      Get.put<SearchViewController>(fake);
    });

    testWidgets('recents render as list rows', (t) async {
      fake.recentSearches.add('naruto');
      await t.pumpWidget(_wrap(const SearchViewPage()));
      expect(find.widgetWithText(SectionHeader, 'Recent searches'),
          findsOneWidget);
      final clear = t.widget<Text>(find.text('Clear all'));
      expect(clear.style!.color, KiroTokens.primary);
      expect(find.widgetWithText(KiroListRow, 'naruto'), findsOneWidget);
      expect(_hasGradient(t), isFalse);

      await t.tap(find.text('naruto'));
      expect(fake.calls, contains('recent:naruto'));
      await t.tap(find.byIcon(Icons.close_rounded).last);
      expect(fake.calls, contains('remove:naruto'));
      await t.tap(find.text('Clear all'));
      expect(fake.calls, contains('clear'));
    });

    testWidgets('no recents shows the empty state', (t) async {
      await t.pumpWidget(_wrap(const SearchViewPage()));
      expect(find.byType(KiroEmptyState), findsOneWidget);
      expect(find.text('Start searching for your favorite anime!'),
          findsOneWidget);
    });

    testWidgets('no matches', (t) async {
      fake.searchController.text = 'zzz';
      await t.pumpWidget(_wrap(const SearchViewPage()));
      expect(find.text('No matches for "zzz"'), findsOneWidget);
      expect(
          find.text('Try another spelling or switch to All.'), findsOneWidget);
    });

    testWidgets('results are a poster grid in the SmartRefresher', (t) async {
      fake.searchController.text = 'one';
      fake.animeList.addAll([_a('One Piece'), _a('Onegai')]);
      SmallAnimeDetail? opened;
      openAnimeDetailOverride = (i) => opened = i;
      await t.pumpWidget(_wrap(const SearchViewPage()));
      // The grid is the refresher's own scrollable (posterGridView), not a
      // PosterGrid boxed inside it: a boxed grid takes every drag, so the
      // refresher never saw a pull or the end of the list.
      expect(t.widget<SmartRefresher>(find.byType(SmartRefresher)).child,
          isA<GridView>());
      expect(
          find.descendant(
              of: find.byType(SmartRefresher),
              matching: find.byType(SliverGrid)),
          findsOneWidget);
      expect(find.byType(PosterGrid), findsNothing);
      expect(find.byType(PosterCard), findsNWidgets(2));
      // The package's default header is a white disc whose spinner takes the
      // theme's primary colour: off-white on white, an empty circle.
      final header =
          t.widget<SmartRefresher>(find.byType(SmartRefresher)).header;
      expect(header, isA<WaterDropMaterialHeader>());
      expect((header as WaterDropMaterialHeader).backgroundColor,
          KiroTokens.primaryContainer);
      expect(header.color, KiroTokens.onPrimaryContainer);
      await t.tap(find.text('One Piece'));
      expect(opened?.title, 'One Piece');
      expect(_hasGradient(t), isFalse);
    });
  });

  group('SearchViewPage by size', () {
    late _FakeSearch fake;
    setUp(() {
      fake = _FakeSearch();
      Get.put<SearchViewController>(fake);
    });

    Future<void> pumpAt(WidgetTester t, Size size) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
          GetMaterialApp(theme: darkTheme, home: const SearchViewPage()));
      await t.pump();
    }

    /// How many posters sit in the first row of the results.
    int firstRow(WidgetTester t) {
      final cards = find.byType(PosterCard);
      final top = t.getTopLeft(cards.first).dy;
      var n = 0;
      for (var i = 0; i < cards.evaluate().length; i++) {
        if (t.getTopLeft(cards.at(i)).dy == top) n++;
      }
      return n;
    }

    testWidgets('a phone: the field runs from the back button to the gutter',
        (t) async {
      fake.recentSearches.add('naruto');
      await pumpAt(t, const Size(390, 844));
      final field = t.getRect(find.byType(KiroSearchField));
      expect(field.left, 12 + 44 + 4);
      expect(field.right, 390 - 16);
      final row = t.getRect(find.widgetWithText(KiroListRow, 'naruto'));
      expect(row.left, 0);
      expect(row.width, 390);
      expect(t.getTopLeft(find.text('Recent searches')).dx, 16);
    });

    // 832 x 384 is a medium window, and still a phone.
    testWidgets('a phone turned sideways: nothing is capped', (t) async {
      fake.recentSearches.add('naruto');
      await pumpAt(t, const Size(832, 384));
      final field = t.getRect(find.byType(KiroSearchField));
      expect(field.left, 12 + 44 + 4);
      expect(field.right, 832 - 16);
      expect(t.getRect(find.widgetWithText(KiroListRow, 'naruto')).width, 832);
      expect(t.getTopLeft(find.text('Recent searches')).dx, 16);
      expect(t.takeException(), isNull);
    });

    for (final size in const [Size(776, 1242), Size(1164, 776)]) {
      testWidgets(
          'a tablet $size: the field and the recents are one centred '
          'column, at most 640 wide', (t) async {
        fake.recentSearches.add('naruto');
        await pumpAt(t, size);
        final field = t.getRect(find.byType(KiroSearchField));
        expect(field.width, 640);
        expect(field.center.dx, size.width / 2);
        final row = t.getRect(find.widgetWithText(KiroListRow, 'naruto'));
        expect(row.width, 640);
        expect(row.center.dx, size.width / 2);
        final header = t.getRect(find.byType(SectionHeader));
        expect(header.left, greaterThanOrEqualTo(field.left));
        expect(header.right, lessThanOrEqualTo(field.right));
        // The back arrow stays at the edge of the page.
        expect(
            t.getRect(find.byTooltip('Back')).left, KiroTokens.pageMargin - 4);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets(
        'a tablet window too narrow for the column: the field takes '
        'what the back arrow leaves', (t) async {
      await pumpAt(t, const Size(620, 900));
      final field = t.getRect(find.byType(KiroSearchField));
      expect(field.left, 12 + 44 + 4);
      expect(field.right, 620 - 24);
      expect(t.takeException(), isNull);
    });

    testWidgets(
        'tablet results: chips and posters start at the 24 gutter, '
        'and the grid gains columns', (t) async {
      fake.searchController.text = 'one';
      fake.note.value = 'Only Hindi results match this filter';
      fake.animeList.addAll([for (var i = 0; i < 20; i++) _a('r$i')]);
      await pumpAt(t, const Size(776, 1242));
      expect(t.getRect(find.byType(KiroPill).first).left, 24);
      expect(t.getTopLeft(find.text(fake.note.value)).dx, 24);
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 24);
      // A pushed page is the window: 776 less the gutters fits five.
      expect(firstRow(t), 5);
      expect(first.width, lessThanOrEqualTo(kTabletPosterMaxTile));

      // Turned: the same page, eight across.
      t.view.physicalSize = const Size(1164, 776);
      await t.pump();
      expect(firstRow(t), 8);
      expect(t.getRect(find.byType(PosterCard).first).width,
          lessThanOrEqualTo(kTabletPosterMaxTile));
      expect(t.takeException(), isNull);
    });

    testWidgets('phone results: chips and posters start at 16, three across',
        (t) async {
      fake.searchController.text = 'one';
      fake.note.value = 'Only Hindi results match this filter';
      fake.animeList.addAll([for (var i = 0; i < 20; i++) _a('r$i')]);
      await pumpAt(t, const Size(390, 844));
      expect(t.getRect(find.byType(KiroPill).first).left, 16);
      expect(t.getTopLeft(find.text(fake.note.value)).dx, 16);
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 16);
      expect(first.width, closeTo((390 - 32 - 16) / 3, 0.01));
      expect(firstRow(t), 3);
    });

    for (final size in const [Size(360, 800), Size(800, 360)]) {
      testWidgets('no overflow at $size: recents, results and empty states',
          (t) async {
        fake.recentSearches.addAll(['naruto', 'one piece', 'bleach']);
        await pumpAt(t, size);
        expect(t.takeException(), isNull);
        fake.recentSearches.clear();
        await t.pump();
        expect(find.byType(KiroEmptyState), findsOneWidget);
        expect(t.takeException(), isNull);
        fake.searchController.text = 'one';
        fake.note.value = 'Only Hindi results match this filter';
        fake.animeList.addAll([for (var i = 0; i < 12; i++) _a('r$i')]);
        await t.pump();
        expect(t.takeException(), isNull);
        // Every chip and the back button are 44 dp targets.
        for (final e in find.byType(KiroPill).evaluate()) {
          expect(t.getSize(find.byWidget(e.widget)).height, 44);
        }
        expect(t.getSize(find.byTooltip('Back')), const Size(44, 44));
      });
    }

    testWidgets(
        'typed text and the keyboard survive turning the tablet, and '
        'a window resized down to phone width', (t) async {
      await pumpAt(t, const Size(776, 1242));
      await t.enterText(find.byType(TextField), 'frier');
      await t.pump();
      final field = t.state(find.byType(EditableText));
      expect(t.testTextInput.hasAnyClients, isTrue);
      // Turned, then split-screen under 600 wide, then back.
      for (final size in const [
        Size(1164, 776),
        Size(500, 776),
        Size(776, 1242)
      ]) {
        t.view.physicalSize = size;
        await t.pump();
        expect(fake.searchController.text, 'frier', reason: '$size');
        expect(find.text('frier'), findsOneWidget, reason: '$size');
        // The same field, not a new one: focus and the cursor are kept.
        expect(t.state(find.byType(EditableText)), same(field),
            reason: '$size');
        expect(t.testTextInput.hasAnyClients, isTrue, reason: '$size');
        expect(t.takeException(), isNull, reason: '$size');
      }
    });
  });
}
