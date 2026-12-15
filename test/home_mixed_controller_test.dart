import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/data/sources/home_filter.dart';
import 'package:suraj_anime/app/model/small_anime_detail.dart';
import 'package:suraj_anime/app/modules/HiAnimeHome/controllers/hi_anime_home_controller.dart';

import 'support/storage_probe.dart';

SmallAnimeDetail _c(String title, CatalogueId id) => SmallAnimeDetail(
    title: title,
    imageUrl: '',
    detailUrl: id == CatalogueId.hindi ? '/series/$title/' : title,
    subCount: 1,
    source: id.key);

List<SmallAnimeDetail> _row(String prefix, CatalogueId id, int n) =>
    [for (var i = 0; i < n; i++) _c('$prefix$i', id)];

class _FakeSource implements CatalogueSource {
  _FakeSource(this.id, this.feed);

  @override
  final CatalogueId id;
  Future<HomeFeed> Function() feed;
  int calls = 0;

  @override
  Future<HomeFeed> home() {
    calls++;
    return feed();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  var n = 0;
  late GetStorage box;
  late HomeFilter filter;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_test').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    final name = 'home_mixed_${n++}';
    await GetStorage.init(name);
    box = GetStorage(name);
    await box.erase();
    filter = HomeFilter(box: box);
    Get.reset();
  });

  var bestCalls = 0;
  HiAnimeHomeController make(_FakeSource sub, _FakeSource hin) =>
      HiAnimeHomeController(
        bestFetcher: (w) async {
          bestCalls++;
          return [_c('best-$w', CatalogueId.hindi)];
        },
        sourceOf: (id) => id == CatalogueId.anikoto ? sub : hin,
        filter: filter,
        box: box,
      );

  HomeFeed subFeed() => [
        _row('spot', CatalogueId.anikoto, 8),
        _row('srec', CatalogueId.anikoto, 4),
        _row('sadd', CatalogueId.anikoto, 3),
        [],
      ];
  HomeFeed hinFeed() => [
        _row('trend', CatalogueId.hindi, 8),
        _row('hrec', CatalogueId.hindi, 4),
        _row('cart', CatalogueId.hindi, 3),
        _row('mov', CatalogueId.hindi, 3),
      ];

  test('both succeed: getters follow the filter with no new home() call',
      () async {
    final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    final c = make(sub, hin);
    await c.refreshHome();

    expect(c.heroItems.length, lessThanOrEqualTo(10));
    expect(c.heroItems.take(4).map((e) => e.title),
        ['spot0', 'trend0', 'spot1', 'trend1']);
    filter.set(LanguageFilter.hindi);
    expect(c.heroItems.map((e) => e.title), hinFeed()[0].map((e) => e.title));
    expect(c.showHindiShelves, isTrue);
    expect(c.cartoon.length, 3);
    expect(c.movies.length, 3);
    expect(c.recentlyAdded, isEmpty);
    filter.set(LanguageFilter.subDub);
    expect(c.heroItems.map((e) => e.title), subFeed()[0].map((e) => e.title));
    expect(c.showHindiShelves, isFalse);
    expect(c.cartoon, isEmpty);
    expect(c.movies, isEmpty);
    expect(c.recentlyAdded.length, 3);
    expect(c.recentlyUpdated.every((m) => !m.isDual), isTrue);
    expect(c.recentlyUpdated.length, 4);
    expect(sub.calls, 1);
    expect(hin.calls, 1);
  });

  test('anikoto down: hindi shelves render, no throw', () async {
    final sub = _FakeSource(CatalogueId.anikoto, () async => throw 'down');
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    final c = make(sub, hin);
    await c.refreshHome();
    expect(c.subHero, isEmpty);
    expect(c.hinHero.length, 8);
    expect(c.heroItems.length, 8);
    expect(c.recentlyUpdated.length, 4);
  });

  test('hindi down: anikoto shelves render, no throw', () async {
    final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
    final hin = _FakeSource(CatalogueId.hindi, () async => throw 'down');
    final c = make(sub, hin);
    await c.refreshHome();
    expect(c.hinHero, isEmpty);
    expect(c.heroItems.length, 8);
    expect(c.recentlyAdded.length, 3);
    expect(c.cartoon, isEmpty);
  });

  test('late second catalogue re-merges recentlyUpdated', () async {
    final late = Completer<HomeFeed>();
    final sub = _FakeSource(CatalogueId.anikoto, () => late.future);
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    final c = make(sub, hin);
    final done = c.refreshHome();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.recentlyUpdated.map((m) => m.primary.title),
        ['hrec0', 'hrec1', 'hrec2', 'hrec3']);
    late.complete(subFeed());
    await done;
    expect(c.recentlyUpdated.map((m) => m.primary.title).take(4),
        ['srec0', 'hrec0', 'srec1', 'hrec1']);
    expect(c.recentlyUpdated.length, 8);
  });

  test('cache populates getters before any home() completes', () async {
    List<List<dynamic>> json(HomeFeed f) => [
          for (final r in f) [for (final e in r) e.toJson()]
        ];
    await box.write('homeFeed_anikoto', json(subFeed()));
    await box.write('homeFeed_hindi', json(hinFeed()));
    final never = Completer<HomeFeed>();
    final sub = _FakeSource(CatalogueId.anikoto, () => never.future);
    final hin = _FakeSource(CatalogueId.hindi, () => never.future);
    final c = make(sub, hin);
    c.onInit();
    expect(c.heroItems.length, 10);
    expect(c.subRecent.length, 4);
    expect(c.hinMovies.length, 3);
    c.onClose();
  });

  test('success is written back to the per-catalogue cache', () async {
    final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    await make(sub, hin).refreshHome();
    expect((box.read<List>('homeFeed_anikoto'))!.length, 4);
    expect((box.read<List>('homeFeed_hindi'))!.length, 4);
  });

  test('cross-catalogue duplicate collapses into one dual card', () async {
    final sub = _FakeSource(
        CatalogueId.anikoto,
        () async => [
              [],
              [
                _c('Solo Leveling', CatalogueId.anikoto),
                _c('Only Sub', CatalogueId.anikoto)
              ],
              [],
              []
            ]);
    final hin = _FakeSource(
        CatalogueId.hindi,
        () async => [
              [],
              [_c('solo leveling', CatalogueId.hindi)],
              [],
              []
            ]);
    final c = make(sub, hin);
    await c.refreshHome();
    final cards = c.recentlyUpdated;
    expect(cards.length, 2);
    expect(cards.first.isDual, isTrue);
    expect(cards.first.languages, {CatalogueId.anikoto, CatalogueId.hindi});
  });

  test('Best shelves survive a filter switch from Sub/Dub', () async {
    bestCalls = 0;
    filter.set(LanguageFilter.subDub);
    final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    final c = make(sub, hin);
    await c.refreshHome();
    expect(bestCalls, 2);
    expect(c.bestWeek, isNotEmpty);
    filter.set(LanguageFilter.all);
    expect(c.bestWeek, isNotEmpty);
    expect(c.bestMonth, isNotEmpty);
    expect(bestCalls, 2);
  });

  test('both down with nothing cached: homeFailed, and Retry clears it',
      () async {
    var down = true;
    final sub = _FakeSource(CatalogueId.anikoto,
        () async => down ? throw 'down' : subFeed());
    final hin = _FakeSource(CatalogueId.hindi, () async => throw 'down');
    final c = make(sub, hin);
    await c.refreshHome();
    expect(c.homeFailed.value, isTrue);

    down = false;
    await c.refreshHome();
    expect(c.homeFailed.value, isFalse);
    expect(c.subHero, isNotEmpty);
  });

  test('one catalogue down is not a home failure', () async {
    final sub = _FakeSource(CatalogueId.anikoto, () async => throw 'down');
    final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
    final c = make(sub, hin);
    await c.refreshHome();
    expect(c.homeFailed.value, isFalse);
  });

  test('both down but cache painted: no failure state', () async {
    await box.write('homeFeed_hindi', [
      for (final r in hinFeed()) [for (final e in r) e.toJson()]
    ]);
    final sub = _FakeSource(CatalogueId.anikoto, () async => throw 'down');
    final hin = _FakeSource(CatalogueId.hindi, () async => throw 'down');
    final c = make(sub, hin);
    c.onInit();
    await c.refreshHome();
    expect(c.homeFailed.value, isFalse);
    c.onClose();
  });

  group('landings', () {
    List<List<dynamic>> json(HomeFeed f) => [
          for (final r in f) [for (final e in r) e.toJson()]
        ];

    /// How many times each shelf was reassigned from here on.
    Map<String, int> watch(HiAnimeHomeController c) {
      final hits = <String, int>{};
      for (final e in {
        'subHero': c.subHero,
        'subRecent': c.subRecent,
        'subAdded': c.subAdded,
        'hinHero': c.hinHero,
        'hinRecent': c.hinRecent,
        'hinCartoon': c.hinCartoon,
        'hinMovies': c.hinMovies,
        'bestWeek': c.bestWeek,
        'bestMonth': c.bestMonth,
      }.entries) {
        final worker = ever(e.value, (_) => hits[e.key] = (hits[e.key] ?? 0) + 1);
        addTearDown(worker.dispose);
      }
      return hits;
    }

    test('an identical second landing reassigns no shelf', () async {
      final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
      final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
      final c = make(sub, hin);
      await c.refreshHome();
      final hits = watch(c);

      await c.refreshHome();
      await pumpEventQueue();
      expect(hits, isEmpty);
      expect(sub.calls, 2);
      expect(c.subHero.length, 8);
      expect(c.homeFailed.value, isFalse);
    });

    test('a landing equal to the painted cache reassigns no shelf', () async {
      await box.write('homeFeed_anikoto', json(subFeed()));
      await box.write('homeFeed_hindi', json(hinFeed()));
      await box.write(
          'bestWeekList', [_c('best-week', CatalogueId.hindi).toJson()]);
      await box.write(
          'bestMonthList', [_c('best-month', CatalogueId.hindi).toJson()]);
      final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
      final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
      final c = make(sub, hin);
      c.onInit();
      final hits = watch(c);

      await c.refreshHome();
      await pumpEventQueue();
      expect(hits, isEmpty);
      expect(c.hinMovies.length, 3);
      expect(c.bestWeek.single.title, 'best-week');
      c.onClose();
    });

    test('a changed landing updates the shelves and the cache', () async {
      var feed = subFeed();
      final sub = _FakeSource(CatalogueId.anikoto, () async => feed);
      final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
      final c = make(sub, hin);
      await c.refreshHome();
      final hits = watch(c);

      feed = [
        _row('new', CatalogueId.anikoto, 5),
        _row('srec', CatalogueId.anikoto, 4),
        _row('sadd', CatalogueId.anikoto, 3),
        [],
      ];
      await c.refreshHome();
      await pumpEventQueue();
      expect(c.subHero.map((e) => e.title),
          ['new0', 'new1', 'new2', 'new3', 'new4']);
      expect(hits['subHero'], greaterThan(0));
      expect(hits.containsKey('hinHero'), isFalse,
          reason: 'the Hindi catalogue answered with what was on screen');
      final stored = box.read<List>('homeFeed_anikoto')!;
      expect(((stored[0] as List).first as Map)['title'], 'new0');
      expect((stored[0] as List).length, 5);
    });

    test('one changed field in one card is a change', () async {
      var count = 1;
      final sub = _FakeSource(
          CatalogueId.anikoto,
          () async => [
                [
                  SmallAnimeDetail(
                      title: 'A',
                      imageUrl: '',
                      detailUrl: 'a',
                      subCount: count,
                      source: 'anikoto')
                ],
                [],
                [],
                []
              ]);
      final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
      final c = make(sub, hin);
      await c.refreshHome();
      count = 2;
      await c.refreshHome();
      expect(c.subHero.single.subCount, 2);
      expect(
          ((box.read<List>('homeFeed_anikoto')![0] as List).single
              as Map)['subCount'],
          2);
    });

    // The cache is not always what is on screen: an all-empty landing blanks
    // the shelves but leaves the cache alone.
    test('cache, then an empty landing, then the cached rows again: repaints',
        () async {
      await box.write('homeFeed_anikoto', json(subFeed()));
      var feed = <List<SmallAnimeDetail>>[[], [], [], []];
      final sub = _FakeSource(CatalogueId.anikoto, () async => feed);
      final hin = _FakeSource(CatalogueId.hindi, () async => throw 'down');
      final c = make(sub, hin);
      c.onInit();
      expect(c.subHero.length, 8);

      await c.refreshHome();
      expect(c.subHero, isEmpty);
      expect(box.read<List>('homeFeed_anikoto'), isNotNull,
          reason: 'an empty landing never clobbers a good cache');
      expect(((box.read<List>('homeFeed_anikoto'))![0] as List).length, 8);

      feed = subFeed();
      await c.refreshHome();
      expect(c.subHero.length, 8);
      expect(c.subRecent.length, 4);
      c.onClose();
    });

    test('best-of: an equal list reassigns nothing, a new one does',
        () async {
      var week = 'w1';
      final c = HiAnimeHomeController(
        bestFetcher: (w) async =>
            [_c(w == 'week' ? week : 'm1', CatalogueId.hindi)],
        sourceOf: (id) => _FakeSource(id, () async => hinFeed()),
        filter: filter,
        box: box,
      );
      await c.refreshHome();
      final hits = watch(c);

      await c.refreshHome();
      await pumpEventQueue();
      expect(hits.containsKey('bestWeek'), isFalse);
      expect(hits.containsKey('bestMonth'), isFalse);

      week = 'w2';
      await c.refreshHome();
      await pumpEventQueue();
      expect(c.bestWeek.single.title, 'w2');
      expect(hits['bestWeek'], greaterThan(0));
      expect(hits.containsKey('bestMonth'), isFalse);
      expect((box.read<List>('bestWeekList')!.single as Map)['title'], 'w2');
    });

    // Four network answers used to be four flushes of the whole default box
    // while Home paints its fresh shelves.
    test('a refresh costs no disk flush; the feeds are written in the '
        'background', () async {
      final disk = probeFlushes(box);
      addTearDown(() => stopProbing(box));
      await disk.settled();
      disk.flushes = 0;

      final sub = _FakeSource(CatalogueId.anikoto, () async => subFeed());
      final hin = _FakeSource(CatalogueId.hindi, () async => hinFeed());
      final c = make(sub, hin);
      await c.refreshHome();
      await disk.settled();
      expect(box.read<List>('homeFeed_anikoto'), isNotNull);
      expect(box.read<List>('bestMonthList'), isNotNull);
      expect(disk.flushes, 0);

      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(() =>
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await disk.settled();
      expect(disk.flushes, 1);

      // An unchanged refresh leaves nothing to write.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await c.refreshHome();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await disk.settled();
      expect(disk.flushes, 1);
    });
  });
}
