import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/sources/mixed_feed.dart';
import 'package:suraj_anime/app/data/storage_service_provider.dart';
import 'package:suraj_anime/app/model/full_anime_detail.dart';
import 'package:suraj_anime/app/model/season.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_billboard.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_play.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/views/home_row.dart';

class _FakeStorage extends GetxService implements LocalStorageService {
  @override
  final RxList<SmallAnimeDetail> myAnimeList = <SmallAnimeDetail>[].obs;
  @override
  final RxList<SmallAnimeDetail> myWatchedHistoryList =
      <SmallAnimeDetail>[].obs;

  @override
  bool isAnimeInMyList(SmallAnimeDetail anime) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SmallAnimeDetail _item(String title,
        {String source = 'anikoto', String? url}) =>
    SmallAnimeDetail(
      title: title,
      imageUrl: '',
      detailUrl: url ?? '/$source/${title.toLowerCase().replaceAll(' ', '-')}',
      subCount: 0,
      type: 'TV',
      episodeCount: 12,
      source: source,
    );

Anime _anime({String watchUrl = '/watch/x', int total = 0}) => Anime(
      title: 'x',
      japaneseTitle: '',
      imageUrl: '',
      watchUrl: watchUrl,
      ageRating: '',
      quality: '',
      subbedEpisodes: 0,
      dubbedEpisodes: 0,
      totalEpisodes: total,
      type: '',
      duration: '',
      status: '',
      aired: '',
      premiered: '',
      malScore: 0,
      genres: const [],
      studio: '',
      producers: const [],
      synopsis: '',
      shareCount: 0,
      watch2getherUrl: '',
    );

Widget _host(Widget child) => GetMaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  late _FakeStorage storage;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_play').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() {
    Get.reset();
    storage = _FakeStorage();
    Get.put<LocalStorageService>(storage);
  });

  tearDown(() {
    openAnimeDetailOverride = null;
    openWatchDirectOverride = null;
    watchDirectFetchOverride = null;
    watchDirectNavigateOverride = null;
  });

  group('playLabel', () {
    test('Play when not in history', () {
      expect(playLabel(_item('Naruto')), 'Play');
    });

    test('Continue when the detailUrl is in history', () {
      storage.myWatchedHistoryList.add(_item('Naruto'));
      expect(playLabel(_item('Naruto')), 'Continue');
    });

    test('Continue when only the title matches', () {
      storage.myWatchedHistoryList.add(_item('NARUTO', url: ''));
      expect(playLabel(_item('Naruto')), 'Continue');
    });

    test('a different detailUrl is not a match even with the same title', () {
      storage.myWatchedHistoryList.add(_item('Naruto', url: '/other/path'));
      expect(playLabel(_item('Naruto')), 'Play');
    });

    test('suffix for the dual card', () {
      expect(playLabel(_item('Naruto'), suffix: ' in Hindi'), 'Play in Hindi');
      storage.myWatchedHistoryList.add(_item('Naruto'));
      expect(playLabel(_item('Naruto'), suffix: ' in Sub/Dub'),
          'Continue in Sub/Dub');
    });

    test('dual: only the watched side says Continue', () {
      final hindi = _item('Naruto', source: 'hindi');
      storage.myWatchedHistoryList.add(hindi);
      expect(playLabel(hindi, suffix: ' in Hindi'), 'Continue in Hindi');
      expect(playLabel(_item('Naruto'), suffix: ' in Sub/Dub'),
          'Play in Sub/Dub');
    });
  });

  group('preview sheet', () {
    testWidgets('Play opens the watch page directly, More info the detail',
        (tester) async {
      final detail = <SmallAnimeDetail>[];
      final direct = <SmallAnimeDetail>[];
      openAnimeDetailOverride = detail.add;
      openWatchDirectOverride = direct.add;
      final naruto = _item('Naruto');
      await tester.pumpWidget(_host(
          HomeRow(title: 'R', cards: [MixedCard(naruto)], showBadges: false)));
      await tester.tap(find.text('Naruto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();
      expect(direct, [naruto]);
      expect(detail, isEmpty);

      await tester.tap(find.text('Naruto'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More info'));
      await tester.pumpAndSettle();
      expect(detail, [naruto]);
      expect(direct, [naruto]);
    });

    testWidgets('Continue label and dual routing', (tester) async {
      final direct = <SmallAnimeDetail>[];
      openWatchDirectOverride = direct.add;
      final sub = _item('Naruto');
      final hindi = _item('Naruto', source: 'hindi');
      storage.myWatchedHistoryList.add(hindi);
      await tester.pumpWidget(_host(HomeRow(
          title: 'R', cards: [MixedCard(sub, hindi)], showBadges: false)));
      await tester.tap(find.text('Naruto').first);
      await tester.pumpAndSettle();
      // Only the Hindi history entry matches (by detailUrl).
      expect(find.text('Play in Sub/Dub'), findsOneWidget);
      expect(find.text('Continue in Hindi'), findsOneWidget);
      await tester.tap(find.text('Continue in Hindi'));
      await tester.pumpAndSettle();
      expect(direct, [hindi]);
    });
  });

  testWidgets('HomePlayAction goes direct and says Continue',
      (tester) async {
    final direct = <SmallAnimeDetail>[];
    openWatchDirectOverride = direct.add;
    final item = _item('Naruto');
    storage.myWatchedHistoryList.add(item);
    await tester.pumpWidget(_host(HomePlayAction(item: item)));
    expect(find.text('Continue'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    expect(direct, [item]);
  });

  group('openWatchDirect', () {
    late List<dynamic>? navigated;
    late List<SmallAnimeDetail> detail;

    Future<void> run(WidgetTester tester, SmallAnimeDetail item) async {
      navigated = null;
      detail = [];
      openAnimeDetailOverride = detail.add;
      watchDirectNavigateOverride = (args) => navigated = args;
      await tester.pumpWidget(_host(const SizedBox()));
      openWatchDirect(item);
      await tester.pumpAndSettle();
    }

    testWidgets('success navigates with [item, anime] and filtered seasons',
        (tester) async {
      final item = _item('Naruto', source: 'hindi');
      final anime = _anime(watchUrl: '/anime/naruto-s1');
      final keep = Season(link: '/anime/naruto-s2');
      final drop = Season(link: '/anime/naruto-s1');
      watchDirectFetchOverride = (_) async => [
            anime,
            [keep, drop],
            <SmallAnimeDetail>[],
          ];
      await run(tester, item);
      expect(detail, isEmpty);
      expect(navigated, isNotNull);
      expect(navigated![0], same(item));
      expect(navigated![1], same(anime));
      expect(anime.seasonList, [keep]);
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('fetch error falls back to the detail page', (tester) async {
      final item = _item('Naruto');
      watchDirectFetchOverride = (_) async => throw Exception('boom');
      await run(tester, item);
      expect(navigated, isNull);
      expect(detail, [item]);
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('empty watchUrl falls back', (tester) async {
      final item = _item('Naruto');
      watchDirectFetchOverride = (_) async => [
            _anime(watchUrl: '', total: 12),
            [Season(link: '/a')],
            <SmallAnimeDetail>[],
          ];
      await run(tester, item);
      expect(navigated, isNull);
      expect(detail, [item]);
    });

    testWidgets('no seasons and no episodes falls back', (tester) async {
      final item = _item('Naruto');
      watchDirectFetchOverride = (_) async =>
          [_anime(total: 0), <Season>[], <SmallAnimeDetail>[]];
      await run(tester, item);
      expect(navigated, isNull);
      expect(detail, [item]);
    });

    testWidgets('anikoto title: 0 seasons but episodes plays', (tester) async {
      final item = _item('Naruto');
      final anime = _anime(total: 12);
      watchDirectFetchOverride =
          (_) async => [anime, <Season>[], <SmallAnimeDetail>[]];
      await run(tester, item);
      expect(detail, isEmpty);
      expect(navigated, [item, anime]);
      expect(anime.seasonList, isEmpty);
    });

    testWidgets('malformed data falls back to the detail page', (tester) async {
      final item = _item('Naruto');
      watchDirectFetchOverride = (_) async => ['not an anime'];
      await run(tester, item);
      expect(navigated, isNull);
      expect(detail, [item]);
      expect(Get.isDialogOpen, isNot(true));
    });

    testWidgets('backing out of the spinner: late result does nothing',
        (tester) async {
      final item = _item('Naruto');
      final gate = Completer<List<dynamic>>();
      detail = [];
      navigated = null;
      openAnimeDetailOverride = detail.add;
      watchDirectNavigateOverride = (a) => navigated = a;
      watchDirectFetchOverride = (_) => gate.future;
      await tester.pumpWidget(_host(const SizedBox()));
      openWatchDirect(item);
      await tester.pump();
      Get.back<void>();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      gate.complete([_anime(total: 1), <Season>[], <SmallAnimeDetail>[]]);
      await tester.pumpAndSettle();
      expect(navigated, isNull);
      expect(detail, isEmpty);
      // The page underneath is still there (no extra pop).
      expect(find.byType(Scaffold), findsOneWidget);
    });

    testWidgets('backing out then a second open: the first result is stale',
        (tester) async {
      final a = _item('Naruto');
      final b = _item('Bleach');
      final gateA = Completer<List<dynamic>>();
      final gateB = Completer<List<dynamic>>();
      detail = [];
      final navs = <List<dynamic>>[];
      openAnimeDetailOverride = detail.add;
      watchDirectNavigateOverride = navs.add;
      watchDirectFetchOverride = (i) => i == a ? gateA.future : gateB.future;
      await tester.pumpWidget(_host(const SizedBox()));
      openWatchDirect(a);
      await tester.pump();
      Get.back<void>();
      await tester.pumpAndSettle();
      openWatchDirect(b);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      gateA.complete([_anime(total: 1), <Season>[], <SmallAnimeDetail>[]]);
      await tester.pump();
      expect(navs, isEmpty);
      expect(detail, isEmpty);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      final animeB = _anime(total: 2);
      gateB.complete([animeB, <Season>[], <SmallAnimeDetail>[]]);
      await tester.pumpAndSettle();
      expect(navs.single, [b, animeB]);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('spinner is a white ring while fetching', (tester) async {
      final item = _item('Naruto');
      final gate = Completer<List<dynamic>>();
      watchDirectNavigateOverride = (_) {};
      watchDirectFetchOverride = (_) => gate.future;
      await tester.pumpWidget(_host(const SizedBox()));
      openWatchDirect(item);
      await tester.pump();
      final ring = tester
          .widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
      expect(ring.color, const Color(0xFFF5F5F7));
      gate.complete([_anime(total: 1), <Season>[], <SmallAnimeDetail>[]]);
      await tester.pumpAndSettle();
    });
  });
}
