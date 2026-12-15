import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/manga/manga_models.dart';
import 'package:suraj_anime/app/data/manga/manga_api.dart';
import 'package:suraj_anime/app/modules/manga_home/controllers/manga_home_controller.dart';

import '../support/storage_probe.dart';
import 'fake_manga_api.dart';

/// The recommendation fetching that mugen_app ran as Riverpod providers
/// (see test/manga/manga_recommend_test.dart for the pure parts), re-covered
/// at the controller level.
void main() {
  var n = 0;
  late GetStorage box;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_manga').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
  });

  setUp(() async {
    final name = 'manga_home_${n++}';
    await GetStorage.init(name);
    box = GetStorage(name);
    await box.erase();
    Get.reset();
  });
  tearDown(Get.reset);

  MangaHomeController controllerFor(FakeMangaApi api) {
    Get.put<MangaApi>(api);
    // Not Get.put: onInit would start a load the test doesn't await.
    return MangaHomeController(box: box);
  }

  group('home cache', () {
    MangaHomeData data(String t, String r) => MangaHomeData(
        trending: [card(t, type: 'manhwa', latest: '12')],
        recent: [card(r)]);

    void prefill(MangaHomeData d) => box.write(
        MangaHomeController.homeCacheKey,
        {
          'trending': [for (final c in d.trending) c.toJson()],
          'recent': [for (final c in d.recent) c.toJson()],
        });

    test('paints the cached lists before the API answers', () async {
      prefill(data('cachedT', 'cachedR'));
      final gate = Completer<void>();
      final api = _GatedApi(gate.future)..homeData = data('freshT', 'freshR');
      final c = controllerFor(api);
      c.onInit();
      await Future<void>.delayed(Duration.zero);
      expect(c.home.value!.trending.single.slug, 'cachedT');
      expect(c.home.value!.trending.single.type, 'manhwa');
      expect(c.home.value!.recent.single.slug, 'cachedR');
      gate.complete();
      await c.refreshAll();
      expect(c.home.value!.trending.single.slug, 'freshT');
      expect(
          (box.read(MangaHomeController.homeCacheKey) as Map)['trending'],
          isNotEmpty);
    });

    test('an API failure keeps the cached lists', () async {
      prefill(data('cachedT', 'cachedR'));
      final api = FakeMangaApi()..homeFails = true;
      final c = controllerFor(api);
      c.onInit();
      await c.refreshAll();
      expect(c.home.value!.trending.single.slug, 'cachedT');
    });

    test('an empty API payload does not overwrite the cache', () async {
      prefill(data('cachedT', 'cachedR'));
      final api = FakeMangaApi()..homeData = const MangaHomeData();
      final c = controllerFor(api);
      await c.refreshAll();
      final stored = box.read(MangaHomeController.homeCacheKey) as Map;
      expect((stored['trending'] as List).length, 1);
      expect((stored['recent'] as List).length, 1);
    });

    test('a good payload is written to the cache', () async {
      final api = FakeMangaApi()..homeData = data('t1', 'r1');
      final c = controllerFor(api);
      await c.refreshAll();
      final back = MangaHomeData.fromJson(
          box.read(MangaHomeController.homeCacheKey));
      expect(back.trending.single.slug, 't1');
      expect(back.trending.single.latestChapter?.number, '12');
    });

    // The manga box also holds what the reader saved; a write flushes all
    // of it, on the frame the fresh rails paint.
    test('a good payload costs no flush; it is written in the background',
        () async {
      final disk = probeFlushes(box);
      addTearDown(() => stopProbing(box));
      await disk.settled();
      disk.flushes = 0;

      final api = FakeMangaApi()..homeData = data('t1', 'r1');
      await controllerFor(api).refreshAll();
      await disk.settled();
      expect(box.read(MangaHomeController.homeCacheKey), isNotNull);
      expect(disk.flushes, 0);

      final binding = TestWidgetsFlutterBinding.instance;
      addTearDown(() =>
          binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await disk.settled();
      expect(disk.flushes, 1);
    });
  });

  test('exclusion holds raw slugs, the canonical ids details resolved to, '
      'and titles', () async {
    final api = FakeMangaApi()
      ..continueEntries = [entry('frieren-old', title: 'Frieren')]
      ..historyEntries = [entry('naruto', title: 'Naruto')]
      ..readlistEntries = [
        readlistEntry('op-old', const [], 'One Piece'),
        readlistEntry('bleach', ['Action'], 'Bleach'),
      ]
      ..detailFor = (s) => switch (s) {
            'frieren-old' => detailWith(['Fantasy'], canonical: 'frieren'),
            'op-old' => detailWith(['Action'], canonical: 'one-piece'),
            _ => detailWith(['Action']),
          };
    final c = controllerFor(api);
    await c.refreshAll();
    await c.recommendationsLoaded;

    final ex = c.recExclude.value!;
    expect(
        ex.slugs,
        containsAll(
            ['frieren-old', 'frieren', 'op-old', 'one-piece', 'naruto', 'bleach']));
    final out = ex.apply([
      card('frieren'),
      card('one-piece'),
      card('dandadan'),
    ]);
    expect([for (final m in out) m.slug], ['dandadan']);
  });

  test('a failed detail is retried on refresh, successful ones are not',
      () async {
    var fail = true;
    final api = FakeMangaApi()
      ..continueEntries = [entry('frieren-old', title: 'Frieren')]
      ..historyEntries = [entry('naruto', title: 'Naruto')]
      ..detailFor = (s) {
        if (s == 'frieren-old' && fail) throw Exception('offline');
        return s == 'frieren-old'
            ? detailWith(['Fantasy', 'Adventure'], canonical: 'frieren')
            : detailWith(['Fantasy']);
      };
    final c = controllerFor(api);
    await c.refreshAll();
    await c.recommendationsLoaded;
    expect(c.recSeed.value, isNull);
    expect(c.recTopGenre.value, 'Fantasy'); // from naruto alone
    expect(api.detailCalls, unorderedEquals(['frieren-old', 'naruto']));

    fail = false;
    api.detailCalls.clear();
    await c.refreshAll();
    await c.recommendationsLoaded;
    // Only the failed detail is fetched again.
    expect(api.detailCalls, ['frieren-old']);
    final seed = c.recSeed.value!;
    expect(seed.title, 'Frieren');
    expect(seed.genres, ['Fantasy', 'Adventure']);
    expect(seed.slugs, {'frieren-old', 'frieren'});
    expect(c.recExclude.value!.slugs, contains('frieren'));
  });

  test('readlist titles with known genres skip the detail fetch', () async {
    final api = FakeMangaApi()
      ..readlistEntries = [
        readlistEntry('known', ['Romance'], 'A'),
        readlistEntry('unknown', const [], 'B'),
      ]
      ..detailFor = (_) => detailWith(['Comedy']);
    final c = controllerFor(api);
    await c.refreshAll();
    await c.recommendationsLoaded;
    expect(api.detailCalls, ['unknown']);
    // Romance 1, Comedy 1: the tie goes to the more recent title.
    expect(c.recTopGenre.value, 'Romance');
  });

  test('a failed genre search is retried on refresh, a good one is cached',
      () async {
    final api = FakeMangaApi()
      ..continueEntries = [entry('seed', title: 'Frieren')]
      ..detailFor = ((_) => detailWith(['Fantasy', 'Adventure']))
      ..failingSearches = {'Adventure,Fantasy'}
      ..searchByGenres = {
        'Adventure,Fantasy': [card('b1'), card('b2'), card('b3')],
        'Fantasy': [card('b1'), card('m1'), card('m2'), card('m3')],
      };
    final c = controllerFor(api);
    await c.refreshAll();
    await c.recommendationsLoaded;
    expect(c.becauseRow, isEmpty);
    expect([for (final m in c.moreRow) m.slug], ['b1', 'm1', 'm2', 'm3']);

    api.failingSearches = {};
    api.searchCalls.clear();
    await c.refreshAll();
    await c.recommendationsLoaded;
    expect(api.searchCalls, ['Adventure,Fantasy']);
    expect([for (final m in c.becauseRow) m.slug], ['b1', 'b2', 'b3']);
    // "More in" drops what "Because you read" already shows.
    expect([for (final m in c.moreRow) m.slug], ['m1', 'm2', 'm3']);
  });

  test('no recommendations are fetched while both feeds fail', () async {
    final api = FakeMangaApi()
      ..homeFails = true
      ..popularFails = true
      ..continueEntries = [entry('seed', title: 'Frieren')]
      ..detailFor = (_) => detailWith(['Fantasy']);
    final c = controllerFor(api);
    await c.refreshAll();
    await c.recommendationsLoaded;
    expect(c.homeError.value, isTrue);
    expect(c.popularError.value, isTrue);
    expect(api.detailCalls, isEmpty);
    expect(c.recExclude.value, isNull);
  });
}

class _GatedApi extends FakeMangaApi {
  _GatedApi(this.gate);
  final Future<void> gate;

  @override
  Future<MangaHomeData> home() async {
    await gate;
    return super.home();
  }
}
