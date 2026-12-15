import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_top10_row.dart';
import 'package:suraj_anime/widget/language_badge.dart';

/// Stands in for the real service, whose field initialisers reach Firebase.
class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) =>
      myAnimeList.any((a) => a.title == anime.title);

  @override
  void toggleFavorite(SmallAnimeDetail anime) {
    if (isAnimeInMyList(anime)) {
      myAnimeList.removeWhere((a) => a.title == anime.title);
    } else {
      myAnimeList.add(anime);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title, {String source = 'anikoto'}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '', // no network in tests
      detailUrl: '/$source/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: source,
    );

Widget _host(Widget child) => GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_rows').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    Get.reset();
    Get.put<LocalStorageService>(_FakeStorage());
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    openWatchDirectOverride = null;
  });

  group('HomeRow', () {
    testWidgets('renders nothing without cards', (tester) async {
      await tester.pumpWidget(_host(const HomeRow(
          title: 'Best this month', cards: [], showBadges: true)));
      expect(find.text('Best this month'), findsNothing);
      expect(find.byType(ListView), findsNothing);
    });

    testWidgets('shows titles; See all only with a callback', (tester) async {
      final cards = [MixedCard(_item('Naruto')), MixedCard(_item('Bleach'))];
      await tester.pumpWidget(_host(
          HomeRow(title: 'Recently Added', cards: cards, showBadges: false)));
      expect(find.text('Recently Added'), findsOneWidget);
      expect(find.text('Naruto'), findsOneWidget);
      expect(find.text('Bleach'), findsOneWidget);
      expect(find.text('See all'), findsNothing);

      var seen = 0;
      await tester.pumpWidget(_host(HomeRow(
        title: 'Recently Added',
        cards: cards,
        showBadges: false,
        onSeeAll: () => seen++,
      )));
      await tester.tap(find.text('See all'));
      expect(seen, 1);
    });

    testWidgets('badge only when showBadges', (tester) async {
      final cards = [MixedCard(_item('Naruto'))];
      await tester.pumpWidget(
          _host(HomeRow(title: 'R', cards: cards, showBadges: false)));
      expect(find.byType(LanguageBadge), findsNothing);
      await tester.pumpWidget(
          _host(HomeRow(title: 'R', cards: cards, showBadges: true)));
      expect(find.byType(LanguageBadge), findsOneWidget);
      expect(find.text('Sub/Dub'), findsOneWidget);
    });

    testWidgets('dual card shows both badges', (tester) async {
      final cards = [
        MixedCard(_item('Naruto'), _item('Naruto', source: 'hindi')),
      ];
      await tester.pumpWidget(
          _host(HomeRow(title: 'R', cards: cards, showBadges: true)));
      expect(find.byType(LanguageBadge), findsNWidgets(2));
    });

    testWidgets('single card preview: Play, My List, More info',
        (tester) async {
      final opened = <SmallAnimeDetail>[];
      openWatchDirectOverride = opened.add;
      final naruto = _item('Naruto');
      await tester.pumpWidget(_host(
          HomeRow(title: 'R', cards: [MixedCard(naruto)], showBadges: false)));
      await tester.tap(find.text('Naruto'));
      await tester.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('My List'), findsOneWidget);
      expect(find.text('More info'), findsOneWidget);
      expect(find.text('Watch in'), findsNothing);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(opened, [naruto]);
      expect(find.text('More info'), findsNothing);
    });

    testWidgets('My List toggles the favourite', (tester) async {
      await tester.pumpWidget(_host(HomeRow(
          title: 'R', cards: [MixedCard(_item('Naruto'))], showBadges: false)));
      await tester.tap(find.text('Naruto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My List'));
      await tester.pumpAndSettle();
      expect(find.text('In My List'), findsOneWidget);
    });

    testWidgets('dual card preview opens the chosen catalogue', (tester) async {
      final opened = <SmallAnimeDetail>[];
      openWatchDirectOverride = opened.add;
      final sub = _item('Naruto');
      final hindi = _item('Naruto', source: 'hindi');
      await tester.pumpWidget(_host(HomeRow(
          title: 'R', cards: [MixedCard(sub, hindi)], showBadges: false)));
      await tester.tap(find.text('Naruto').first);
      await tester.pumpAndSettle();
      expect(find.text('Watch in'), findsOneWidget);
      expect(find.text('Play in Sub/Dub'), findsOneWidget);
      expect(find.text('Play in Hindi'), findsOneWidget);

      await tester.tap(find.text('Play in Hindi'));
      await tester.pumpAndSettle();
      expect(opened, [hindi]);
    });

    testWidgets('dual card with Hindi primary still routes by catalogue',
        (tester) async {
      final opened = <SmallAnimeDetail>[];
      openWatchDirectOverride = opened.add;
      final sub = _item('Naruto');
      final hindi = _item('Naruto', source: 'hindi');
      await tester.pumpWidget(_host(HomeRow(
          title: 'R', cards: [MixedCard(hindi, sub)], showBadges: false)));
      await tester.tap(find.text('Naruto').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play in Sub/Dub'));
      await tester.pumpAndSettle();
      expect(opened, [sub]);
    });
  });

  group('HomeTop10Row', () {
    testWidgets('numerals 1..10 for 12 items', (tester) async {
      final items = [for (var i = 1; i <= 12; i++) _item('Show $i')];
      await tester
          .pumpWidget(_host(HomeTop10Row(items: items, showBadges: false)));
      // The list is lazy: scroll to build the tail.
      await tester.drag(find.byType(ListView), const Offset(-6000, 0));
      await tester.pumpAndSettle();
      expect(find.text('10'), findsOneWidget);
      expect(find.text('Show 11'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(6000, 0));
      await tester.pumpAndSettle();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Show 1'), findsOneWidget);
    });

    testWidgets('every numeral from 1 to 10 is built', (tester) async {
      final items = [for (var i = 1; i <= 12; i++) _item('Show $i')];
      tester.view.physicalSize = const Size(12000, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester
          .pumpWidget(_host(HomeTop10Row(items: items, showBadges: false)));
      await tester.pumpAndSettle();
      for (var r = 1; r <= 10; r++) {
        expect(find.text('$r'), findsOneWidget,
            reason: 'rank $r');
      }
      expect(find.text('11'), findsNothing);
      expect(find.text('Show 10'), findsOneWidget);
      expect(find.text('Show 11'), findsNothing);
    });

    testWidgets('renders nothing without items', (tester) async {
      await tester
          .pumpWidget(_host(const HomeTop10Row(items: [], showBadges: false)));
      expect(find.byType(ListView), findsNothing);
      expect(find.textContaining('Top 10'), findsNothing);
    });
  });

  // Where a shelf starts and how big its posters are, by window. A tablet
  // (a Xiaomi Pad 7, upright and sideways) has the 24 gutter and 132 x 188
  // posters; a phone keeps what it had, turned sideways too.
  group('shelf gutter and poster size', () {
    const windows = [
      (Size(390, 844), 16.0, Size(112, 160)),
      (Size(832, 384), 20.0, Size(140, 200)),
      (Size(776, 1242), 24.0, Size(132, 188)),
      (Size(1164, 776), 24.0, Size(132, 188)),
    ];

    void window(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    for (final (size, gutter, poster) in windows) {
      final name = '${size.width.toInt()}x${size.height.toInt()}';

      testWidgets('$name: a row starts ${gutter.toInt()} in', (tester) async {
        window(tester, size);
        await tester.pumpWidget(_host(HomeRow(
          title: 'Recently Added',
          cards: [for (var i = 0; i < 12; i++) MixedCard(_item('Show $i'))],
          showBadges: false,
          onSeeAll: () {},
        )));
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.text('Recently Added')).left, gutter);
        final first = tester.getRect(find.byType(HomePosterCard).first);
        expect(first.left, gutter);
        expect(first.width, poster.width);
        expect(
            tester.getSize(find.byType(ListView)).height, poster.height + 28);
        // "See all" ends at the same gutter on the other side.
        expect(tester.getRect(find.text('See all')).right,
            closeTo(size.width - gutter, 0.5));
      });

      testWidgets('$name: Top 10 starts ${gutter.toInt()} in', (tester) async {
        window(tester, size);
        await tester.pumpWidget(_host(HomeTop10Row(
          items: [for (var i = 1; i <= 10; i++) _item('Show $i')],
          showBadges: false,
        )));
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.text('Top 10 this week')).left, gutter);
        // The first poster starts at the gutter, its rank inside it.
        final first = tester.getRect(find.byType(HomePosterCard).first);
        expect(first.left, gutter);
        expect(first.width, poster.width);
        final rank = tester.getRect(find.text('1'));
        expect(rank.left, greaterThan(first.left));
        expect(rank.right, lessThan(first.right));
      });
    }
  });
}
