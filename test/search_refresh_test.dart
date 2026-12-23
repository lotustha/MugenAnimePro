import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/search/controllers/search_controller.dart';
import 'package:suraj_anime/app/modules/search/views/search_view.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

// Search's pull to refresh and its next page never fired: the results were a
// grid boxed inside the refresher's scroll view, as tall as the page, so the
// grid took every drag and the refresher's own scroll view never moved. These
// tests pin that the refresher now sees both, on a phone and on a tablet.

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
  RefreshController? _refresh;

  /// What a next page appends; empty is the end of the results.
  List<SmallAnimeDetail> nextPage = const [];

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
    animeList.addAll(nextPage);
    _refresh?.loadComplete();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The scroll position the refresher drives: its header, the results and its
/// footer are in this one.
ScrollPosition _position(WidgetTester t) => t
    .state<ScrollableState>(find
        .descendant(
            of: find.byType(SmartRefresher), matching: find.byType(Scrollable))
        .first)
    .position;

Future<void> _frames(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

const _sizes = <String, Size>{
  'a phone': Size(390, 844),
  'a tablet upright': Size(776, 1242),
  'a tablet sideways': Size(1164, 776),
};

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

  Future<void> open(WidgetTester t, Size size, {int results = 120}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    fake.searchController.text = 'one';
    fake.animeList.addAll([for (var i = 0; i < results; i++) _a('r$i')]);
    await t.pumpWidget(
        GetMaterialApp(theme: darkTheme, home: const SearchViewPage()));
    await t.pump();
  }

  for (final MapEntry(key: name, value: size) in _sizes.entries) {
    group(name, () {
      testWidgets('the end of the results asks for the next page', (t) async {
        fake.nextPage = [for (var i = 120; i < 150; i++) _a('r$i')];
        await open(t, size);
        expect(fake.calls, isEmpty);

        final position = _position(t);
        final end = position.maxScrollExtent;
        // More than a screenful: the results scroll in the refresher's view.
        expect(end, greaterThan(size.height));
        position.jumpTo(end - 200);
        await t.pump();
        expect(fake.calls, isEmpty);
        await t.drag(find.byType(SmartRefresher), const Offset(0, -500));
        await t.pump();
        final atEnd = position.pixels;
        expect(find.text('r119'), findsOneWidget);
        await _frames(t);

        expect(fake.calls, ['loading']);
        expect(fake.animeList.length, 150);
        // The page landed under what was being looked at.
        expect(position.pixels, closeTo(atEnd, 1));
        expect(position.maxScrollExtent, greaterThan(end));
        expect(find.text('r119'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('a pull down refreshes', (t) async {
        await open(t, size);
        await t.drag(find.byType(SmartRefresher), const Offset(0, 300));
        await _frames(t);
        expect(fake.calls, ['refresh']);
        expect(find.text('r0'), findsOneWidget);
        expect(_position(t).pixels, closeTo(0, 1));
        expect(t.takeException(), isNull);
      });

      testWidgets('a short list is not asked for more until it is pulled',
          (t) async {
        await open(t, size, results: 3);
        await _frames(t, 5);
        expect(fake.calls, isEmpty);
        expect(find.text('r2'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('another chip starts from its first row', (t) async {
        await open(t, size);
        fake.byChip[LanguageFilter.hindi] = [
          for (var i = 0; i < 90; i++) _a('h$i')
        ];
        _position(t).jumpTo(900);
        await t.pump();
        expect(find.text('r0'), findsNothing);

        await t.tap(find.widgetWithText(KiroPill, 'Hindi'));
        await t.pump();
        expect(_position(t).pixels, 0);
        expect(find.text('h0'), findsOneWidget);
        // And the new list pages and refreshes like the first.
        await t.drag(find.byType(SmartRefresher), const Offset(0, 300));
        await _frames(t);
        expect(fake.calls, ['refresh']);
        expect(t.takeException(), isNull);
      });
    });
  }
}
