import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// The results grid used to sit in the refresher's one-box body, which is laid
// out at 1,111,111 px first and at the real height second. A grid that takes
// all the height it is offered built every result on the first pass and threw
// most of them away on the second, on every rebuild and every frame of the
// keyboard sliding. It is now the refresher's own scrollable (posterGridView).
// These tests count how many results the grid asks for, and pin what the page
// does so neither layout changes any of it.

SmallAnimeDetail _a(String t) => SmallAnimeDetail(
    title: t, imageUrl: '', detailUrl: t, subCount: 1, source: 'anikoto');

/// Counts `list[i]`: the grid's item builder is the only reader on this page.
class _CountingList extends RxList<SmallAnimeDetail> {
  _CountingList() : super(<SmallAnimeDetail>[]);

  int reads = 0;

  @override
  SmallAnimeDetail operator [](int index) {
    reads++;
    return super[index];
  }
}

class _FakeSearch extends GetxController implements SearchViewController {
  @override
  final TextEditingController searchController = TextEditingController();
  @override
  final _CountingList animeList = _CountingList();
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
  RefreshController? _refresh;

  /// What each chip narrows the results to. As in the real controller, a
  /// switch is the chip and the new list in one go.
  final Map<LanguageFilter, List<SmallAnimeDetail>> byChip = {};

  @override
  Future<void> setChip(LanguageFilter f) async {
    chip.value = f;
    animeList.assignAll(byChip[f] ?? const <SmallAnimeDetail>[]);
  }

  @override
  void attachRefreshController(RefreshController c) => _refresh = c;
  @override
  void detachRefreshController(RefreshController c) => _refresh = null;
  @override
  Future<void> onRefresh() async {
    calls.add('refresh');
    _refresh?.refreshCompleted();
  }

  @override
  Future<void> onLoading() async {
    calls.add('loading');
    _refresh?.loadComplete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The scroll position of the results: the refresher's own, which the grid
/// is part of.
ScrollPosition _grid(WidgetTester t) => t
    .state<ScrollableState>(find
        .descendant(
            of: find.byType(SmartRefresher), matching: find.byType(Scrollable))
        .first)
    .position;

/// The scroll view the results are laid out in.
Finder _results() => find.descendant(
    of: find.byType(SmartRefresher), matching: find.byType(CustomScrollView));

Future<void> _frames(WidgetTester t, [int n = 20]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late _FakeSearch fake;

  setUp(() {
    fake = _FakeSearch();
    Get.put<SearchViewController>(fake);
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    Get.reset();
  });

  Future<void> open(WidgetTester t, int results) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    fake.searchController.text = 'one';
    fake.animeList.addAll([for (var i = 0; i < results; i++) _a('r$i')]);
    fake.animeList.reads = 0;
    await t.pumpWidget(const GetMaterialApp(home: SearchViewPage()));
  }

  testWidgets('60 results: only the ones near the screen are built', (t) async {
    await open(t, 60);
    expect(find.text('r0'), findsOneWidget);
    // Three across, under four rows on screen plus the cache extent.
    expect(fake.animeList.reads, greaterThan(0));
    expect(fake.animeList.reads, lessThan(30));
    expect(t.takeException(), isNull);
  });

  testWidgets('the keyboard sliding over results builds a screenful a frame',
      (t) async {
    await open(t, 60);
    fake.animeList.reads = 0;
    const frames = 5;
    for (var i = 1; i <= frames; i++) {
      t.view.viewInsets = FakeViewPadding(bottom: 60.0 * i);
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(fake.animeList.reads, lessThan(30 * frames));
    expect(find.text('r0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('results scroll, and the far ones are built as they come',
      (t) async {
    await open(t, 60);
    expect(find.text('r24'), findsNothing);
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await t.pump();
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    expect(find.text('r0'), findsNothing);
    expect(find.text('r24'), findsOneWidget);
    SmallAnimeDetail? opened;
    openAnimeDetailOverride = (i) => opened = i;
    await t.tap(find.text('r24'));
    expect(opened?.title, 'r24');
    expect(t.takeException(), isNull);
  });

  // Both used to throw the viewer back to the first result: the 1,111,111 px
  // pass told the grid everything fitted, so it dropped its offset.
  testWidgets('the keyboard sliding keeps the place in the list', (t) async {
    await open(t, 60);
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    expect(find.text('r0'), findsNothing);
    final offset = _grid(t).pixels;
    expect(offset, greaterThan(600));
    for (final inset in [120.0, 240.0, 120.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump(const Duration(milliseconds: 16));
      expect(_grid(t).pixels, offset);
    }
    expect(find.text('r0'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('more results landing keeps the place in the list', (t) async {
    await open(t, 60);
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    final offset = _grid(t).pixels;
    expect(offset, greaterThan(600));
    fake.isLoading.value = true;
    await t.pump();
    fake.animeList.addAll([for (var i = 60; i < 90; i++) _a('r$i')]);
    fake.isLoading.value = false;
    await t.pump();
    expect(_grid(t).pixels, offset);
    expect(find.text('r0'), findsNothing);
    // The list is longer by the ten rows that landed.
    for (var i = 0; i < 8; i++) {
      await t.drag(find.byType(SmartRefresher), const Offset(0, -600));
      await t.pump();
    }
    await _frames(t, 5);
    expect(find.text('r89'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  // The one rebuild that must still start from the top: another chip is
  // another list, and the place held in the old one means nothing in it.
  testWidgets('switching the chip shows the new list from its first row',
      (t) async {
    await open(t, 60);
    fake.byChip[LanguageFilter.all] = fake.animeList.toList();
    fake.byChip[LanguageFilter.hindi] = [
      for (var i = 0; i < 45; i++) _a('h$i')
    ];
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    expect(find.text('r0'), findsNothing);
    expect(_grid(t).pixels, greaterThan(600));

    await t.tap(find.widgetWithText(KiroPill, 'Hindi'));
    await t.pump();
    expect(fake.chip.value, LanguageFilter.hindi);
    expect(_grid(t).pixels, 0);
    expect(find.text('h0'), findsOneWidget);
    expect(_results(), findsOneWidget);

    // And back: All starts from its first row too, not where it was left.
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    expect(find.text('h0'), findsNothing);
    await t.tap(find.widgetWithText(KiroPill, 'All'));
    await t.pump();
    expect(_grid(t).pixels, 0);
    expect(find.text('r0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a chip switch to a shorter list is not left at its last rows',
      (t) async {
    await open(t, 60);
    fake.byChip[LanguageFilter.subDub] = [
      for (var i = 0; i < 15; i++) _a('s$i')
    ];
    for (var i = 0; i < 6; i++) {
      await t.drag(find.byType(SmartRefresher), const Offset(0, -600));
      await t.pump();
    }
    await _frames(t, 5);
    expect(find.text('r59'), findsOneWidget);

    await t.tap(find.widgetWithText(KiroPill, 'Sub/Dub'));
    await t.pump();
    expect(_grid(t).pixels, 0);
    expect(find.text('s0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('results landing after a chip switch keep the place', (t) async {
    await open(t, 60);
    fake.byChip[LanguageFilter.hindi] = [
      for (var i = 0; i < 45; i++) _a('h$i')
    ];
    await t.tap(find.widgetWithText(KiroPill, 'Hindi'));
    await t.pump();
    await t.drag(find.byType(SmartRefresher), const Offset(0, -700));
    await _frames(t, 5);
    final offset = _grid(t).pixels;
    expect(offset, greaterThan(600));
    fake.isLoading.value = true;
    await t.pump();
    fake.animeList.addAll([for (var i = 45; i < 75; i++) _a('h$i')]);
    fake.isLoading.value = false;
    await t.pump();
    expect(_grid(t).pixels, offset);
    expect(find.text('h0'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a short list shows every result', (t) async {
    await open(t, 6);
    expect(find.byType(PosterCard), findsNWidgets(6));
    // The grid fills the space under the chips, as it always has.
    expect(t.getRect(_results()), t.getRect(find.byType(SmartRefresher)));
    expect(t.takeException(), isNull);
  });

  testWidgets('a new result list replaces the old one', (t) async {
    await open(t, 6);
    fake.animeList.assignAll([_a('x0'), _a('x1')]);
    await t.pump();
    expect(find.byType(PosterCard), findsNWidgets(2));
    expect(find.text('x1'), findsOneWidget);
    expect(find.text('r0'), findsNothing);
  });
}
