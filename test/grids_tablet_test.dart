import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/view-more/controllers/view_more_controller.dart';
import 'package:suraj_anime/app/modules/view-more/views/view_more_view.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/controllers/watch_anime_history_controller.dart';
import 'package:suraj_anime/app/modules/watch_anime_history/views/watch_anime_history_view.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';
import 'package:suraj_anime/widget/ui/poster_card.dart';

// View all and Watch history on a tablet: the grid gains columns instead of
// bigger posters, and what sits over it starts at the tablet gutter. A phone,
// turned sideways too, is as it was.

List<SmallAnimeDetail> _page(String prefix, CatalogueId id, int n) => [
      for (var i = 0; i < n; i++)
        SmallAnimeDetail(
          title: '$prefix$i',
          imageUrl: '',
          detailUrl:
              id == CatalogueId.hindi ? '/series/$prefix$i/' : '$prefix$i',
          subCount: 1,
          source: id.key,
        ),
    ];

class _Source implements CatalogueSource {
  _Source(this.id, this.items);

  @override
  final CatalogueId id;
  final List<SmallAnimeDetail> items;

  @override
  Future<List<SmallAnimeDetail>> browse(String api, int page) async =>
      page == 1 ? items : const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Storage extends GetxService implements LocalStorageService {
  @override
  RxList<SmallAnimeDetail> myWatchedHistoryList = <SmallAnimeDetail>[].obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _frames(WidgetTester t, [int n = 30]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void _size(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// How many posters sit in the grid's first row.
int _firstRow(WidgetTester t) {
  final cards = find.byType(PosterCard);
  final top = t.getTopLeft(cards.first).dy;
  var n = 0;
  for (var i = 0; i < cards.evaluate().length; i++) {
    if (t.getTopLeft(cards.at(i)).dy == top) n++;
  }
  return n;
}

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  group('View all', () {
    /// A mixed listing (it has the language chips) of twenty titles each.
    Future<void> open(WidgetTester t, Size size) async {
      _size(t, size);
      final ani =
          _Source(CatalogueId.anikoto, _page('a', CatalogueId.anikoto, 20));
      final hin = _Source(CatalogueId.hindi, _page('h', CatalogueId.hindi, 20));
      Get.put<ViewMoreController>(ViewMoreController(
        args: const ViewMoreArgs(title: 'Recently Updated', apis: {
          CatalogueId.anikoto: 'ani-recent',
          CatalogueId.hindi: 'hin-recent',
        }),
        sourceById: (id) => id == CatalogueId.anikoto ? ani : hin,
      ));
      await t.pumpWidget(
          GetMaterialApp(theme: darkTheme, home: const ViewMoreView()));
      await _frames(t);
    }

    testWidgets('a tablet upright: chips at the 24 gutter, five across',
        (t) async {
      await open(t, const Size(776, 1242));
      expect(t.getRect(find.byType(KiroPill).first).left, 24);
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 24);
      expect(first.width, closeTo((776 - 48 - 32) / 5, 0.01));
      expect(_firstRow(t), 5);
      expect(t.takeException(), isNull);
    });

    testWidgets('turned sideways: eight across, and the place is kept',
        (t) async {
      await open(t, const Size(776, 1242));
      final position = t
          .state<ScrollableState>(find
              .descendant(
                  of: find.byType(SmartRefresher),
                  matching: find.byType(Scrollable))
              .first)
          .position;
      position.jumpTo(120);
      await t.pump();
      t.view.physicalSize = const Size(1164, 776);
      await t.pump();
      expect(position.pixels, 120);
      position.jumpTo(0);
      await t.pump();
      expect(_firstRow(t), 8);
      expect(t.getRect(find.byType(PosterCard).first).width,
          lessThanOrEqualTo(kTabletPosterMaxTile));
      expect(t.getRect(find.byType(KiroPill).first).left, 24);
      expect(t.takeException(), isNull);
    });

    testWidgets('a phone: chips and posters at 16, three across', (t) async {
      await open(t, const Size(390, 844));
      expect(t.getRect(find.byType(KiroPill).first).left, 16);
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 16);
      expect(first.width, closeTo((390 - 32 - 16) / 3, 0.01));
      expect(_firstRow(t), 3);
    });

    // 832 x 384 is a medium window, and still a phone: four across, as a
    // phone's medium window always had, and the chips where they were.
    testWidgets('a phone turned sideways is still a phone', (t) async {
      await open(t, const Size(832, 384));
      expect(t.getRect(find.byType(KiroPill).first).left, 16);
      final first = t.getRect(find.byType(PosterCard).first);
      expect(first.left, 16);
      expect(first.width, closeTo((832 - 32 - 24) / 4, 0.01));
      expect(_firstRow(t), 4);
      expect(t.takeException(), isNull);
    });
  });

  group('Watch history', () {
    Future<void> open(WidgetTester t, Size size) async {
      _size(t, size);
      final storage = _Storage()
        ..myWatchedHistoryList.addAll(_page('w', CatalogueId.anikoto, 20));
      Get.put<LocalStorageService>(storage);
      Get.put(WatchAnimeHistoryController());
      await t.pumpWidget(GetMaterialApp(
          theme: darkTheme, home: const WatchAnimeHistoryView()));
      await t.pump();
    }

    testWidgets('a tablet: five across upright, eight sideways', (t) async {
      await open(t, const Size(776, 1242));
      expect(t.getRect(find.byType(PosterCard).first).left, 24);
      expect(_firstRow(t), 5);
      t.view.physicalSize = const Size(1164, 776);
      await t.pump();
      expect(_firstRow(t), 8);
      expect(t.takeException(), isNull);
    });

    testWidgets('a phone: three across from 16', (t) async {
      await open(t, const Size(390, 844));
      expect(t.getRect(find.byType(PosterCard).first).left, 16);
      expect(_firstRow(t), 3);
    });
  });
}
