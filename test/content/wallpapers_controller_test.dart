import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/wallpaper.dart';
import 'package:suraj_anime/app/data/content/wallpaper_rules.dart';
import 'package:suraj_anime/app/modules/wallpapers/bindings/wallpapers_binding.dart';
import 'package:suraj_anime/app/modules/wallpapers/controllers/wallpapers_controller.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

List<Wallpaper> _walls(int from, int to) =>
    [for (var i = from; i <= to; i++) wallpaperFixture(i)];

List<Wallpaper> _lives(int from, int to) =>
    [for (var i = from; i <= to; i++) wallpaperFixture(i, video: true)];

List<Wallpaper> _pins(int from, int to) =>
    [for (var i = from; i <= to; i++) wallpaperFixture(i, pinterest: true)];

void main() {
  var n = 0;
  late GetStorage box;
  late FakeContentApi fake;

  setUp(() async {
    Get.reset();
    box = await tempBox('wallpapers_controller_${n++}');
    fake = FakeContentApi();
  });
  tearDown(Get.reset);

  void seedCache(List<Wallpaper> items) => box.write(
      WallpapersController.cacheKey, [for (final w in items) w.toJson()]);

  List<String> ids(Iterable<Wallpaper> items) => [for (final w in items) w.id];

  /// A controller that has been through `onInit` and its first answer.
  Future<WallpapersController> started() async {
    final c = WallpapersController(api: fake, box: box);
    c.onInit();
    await pumpEventQueue();
    return c;
  }

  test('the storage keys', () {
    expect(WallpapersController.cacheKey, 'wallpapers_feed_cache_v1');
    expect(WallpapersController.hiddenKey, 'wallpapers_hidden_v1');
  });

  group('loading', () {
    test('the first load asks for page 1 of everything', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)}
      };
      final c = await started();
      expect(c.filter.value, WallpaperFilter.all);
      expect(fake.wallpaperCalls, [(null, 1)]);
      expect(ids(c.visible), ['w1', 'w2', 'w3']);
      c.onClose();
    });

    test('a page of today’s items, none with a thumbUrl, is listed in full',
        () async {
      // The API's shape today: wallhaven and Pinterest pictures and live
      // ones, and no thumbUrl on any of them.
      final page = [
        for (var i = 1; i <= 36; i++)
          wallpaperFixture(i, pinterest: i % 3 == 1, video: i % 3 == 2),
      ];
      expect(page.every((w) => w.thumbUrl.isEmpty), isTrue);
      fake.wallpaperPages = {
        null: {1: page}
      };
      final c = await started();
      expect(c.visible.length, page.length);
      expect(c.feed.items.length, 36);
      c.onClose();
    });

    test('the cache is painted before a gated network call resolves', () async {
      seedCache(_walls(1, 2));
      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpaperPages = {
          null: {1: _walls(7, 8)}
        };
      final c = WallpapersController(api: fake, box: box);
      c.onInit();
      expect(ids(c.visible), ['w1', 'w2']);
      expect(fake.wallpaperCalls, [(null, 1)]);
      expect(c.feed.showSkeleton, isFalse);
      gate.complete();
      await pumpEventQueue();
      expect(ids(c.visible), ['w7', 'w8']);
      c.onClose();
    });

    test('a cached page reads back whole: kind, poster and source', () async {
      fake.wallpaperPages = {
        null: {
          1: [wallpaperFixture(1), wallpaperFixture(2, video: true)]
        }
      };
      final c = await started();
      c.onClose();

      final next = WallpapersController(
          api: FakeContentApi()..wallpapersFail = true, box: box);
      next.onInit();
      expect(ids(next.visible), ['w1', 'w2']);
      final live = next.visible.last;
      expect(live.isVideo, isTrue);
      expect(live.posterUrl,
          'https://mugenstream.fun/uploads/wallpapers/w2/poster.jpg');
      expect(live.hlsReady, isTrue);
      expect(next.visible.first.sourceId, 'wh_ab0001');
      await pumpEventQueue();
      // The refresh failed over a painted grid: it stays.
      expect(ids(next.visible), ['w1', 'w2']);
      expect(next.feed.showError, isFalse);
      next.onClose();
    });

    test('a failed first load with no cache is the error state', () async {
      fake.wallpapersFail = true;
      final c = await started();
      expect(c.feed.showError, isTrue);
      expect(c.visible, isEmpty);
      c.onClose();
    });

    test('loadMore asks for the next page of the same kind', () async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {1: _walls(1, 2), 2: _walls(3, 4)},
          WallpaperKind.video: {1: _lives(11, 12), 2: _lives(13, 14)},
        };
      final c = await started();
      await c.feed.loadMore();
      expect(fake.wallpaperCalls, [(null, 1), (null, 2)]);
      expect(ids(c.visible), ['w1', 'w2', 'w3', 'w4']);

      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      await c.feed.loadMore();
      expect(fake.wallpaperCalls.sublist(2),
          [(WallpaperKind.video, 1), (WallpaperKind.video, 2)]);
      expect(ids(c.visible), ['w11', 'w12', 'w13', 'w14']);
      c.onClose();
    });

    test('a drifted page: an id that comes round again is shown once',
        () async {
      fake
        ..wallpaperPagesTotal = 2
        ..wallpaperPages = {
          null: {
            1: _walls(1, 3),
            2: [wallpaperFixture(2), wallpaperFixture(4)],
          }
        };
      final c = await started();
      await c.feed.loadMore();
      expect(ids(c.visible), ['w1', 'w2', 'w3', 'w4']);
      c.onClose();
    });

    test('onClose disposes the feed: a late answer changes nothing', () async {
      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpaperPages = {
          null: {1: _walls(1, 2)}
        };
      final c = WallpapersController(api: fake, box: box);
      c.onInit();
      expect(fake.wallpaperCalls, [(null, 1)]);
      c.onClose();
      gate.complete();
      await pumpEventQueue();
      expect(c.feed.items, isEmpty);
      expect(box.read(WallpapersController.cacheKey), isNull);
    });
  });

  group('the filter', () {
    test('Live asks for page 1 of the videos and shows them', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.video: {1: _lives(11, 12)},
      };
      final c = await started();
      c.setFilter(WallpaperFilter.live);
      // Dropped at once: the skeleton, not the old list under a new pill.
      expect(c.filter.value, WallpaperFilter.live);
      expect(c.visible, isEmpty);
      expect(c.feed.showSkeleton, isTrue);
      await pumpEventQueue();

      expect(fake.wallpaperCalls.last, (WallpaperKind.video, 1));
      expect(ids(c.visible), ['w11', 'w12']);
      expect(c.visible.every((w) => w.isVideo), isTrue);
      c.onClose();
    });

    test('Images asks for type image', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.image: {1: _pins(21, 22)},
      };
      final c = await started();
      c.setFilter(WallpaperFilter.images);
      await pumpEventQueue();
      expect(fake.wallpaperCalls, [(null, 1), (WallpaperKind.image, 1)]);
      expect(ids(c.visible), ['w21', 'w22']);
      c.onClose();
    });

    test('the same filter again asks for nothing', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.video: {1: _lives(11, 12)},
      };
      final c = await started();
      c.setFilter(WallpaperFilter.all);
      await pumpEventQueue();
      expect(fake.wallpaperCalls, [(null, 1)]);
      expect(ids(c.visible), ['w1', 'w2', 'w3']);

      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      expect(fake.wallpaperCalls, [(null, 1), (WallpaperKind.video, 1)]);
      expect(ids(c.visible), ['w11', 'w12']);
      c.onClose();
    });

    test('an All answer that lands after Images was chosen is ignored',
        () async {
      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpaperPages = {
          null: {1: _walls(1, 3)},
          WallpaperKind.image: {1: _pins(21, 22)},
        };
      final c = WallpapersController(api: fake, box: box);
      c.onInit();
      expect(fake.wallpaperCalls, [(null, 1)]);

      // The Images call is not held and completes first.
      fake.wallpapersGate = null;
      c.setFilter(WallpaperFilter.images);
      await pumpEventQueue();
      expect(ids(c.visible), ['w21', 'w22']);

      gate.complete();
      await pumpEventQueue();
      expect(ids(c.visible), ['w21', 'w22']);
      expect(c.filter.value, WallpaperFilter.images);
      // Nor did the late All page reach the cache under the Images filter.
      expect(box.read(WallpapersController.cacheKey), isNull);
      c.onClose();
    });

    test('the cache is written after an All reload and not after an Images one',
        () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.image: {1: _pins(21, 22)},
      };
      final c = await started();
      List<Object?> cachedIds() => [
            for (final e in box.read(WallpapersController.cacheKey) as List)
              (e as Map)['id']
          ];
      expect(cachedIds(), ['w1', 'w2', 'w3']);

      c.setFilter(WallpaperFilter.images);
      await pumpEventQueue();
      expect(ids(c.visible), ['w21', 'w22']);
      expect(cachedIds(), ['w1', 'w2', 'w3']);
      // A pull to refresh under Images does not write it either.
      await c.reload();
      expect(fake.wallpaperCalls.last, (WallpaperKind.image, 1));
      expect(cachedIds(), ['w1', 'w2', 'w3']);
      c.onClose();
    });

    test('back to All: the cached page shows before the held call resolves',
        () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.video: {1: _lives(11, 12)},
      };
      final c = await started();
      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      expect(ids(c.visible), ['w11', 'w12']);

      final gate = Completer<void>();
      fake
        ..wallpapersGate = gate
        ..wallpaperPages = {
          null: {1: _walls(5, 6)}
        };
      c.setFilter(WallpaperFilter.all);
      // In the same turn, with the call still out.
      expect(ids(c.visible), ['w1', 'w2', 'w3']);
      expect(c.feed.showSkeleton, isFalse);
      expect(fake.wallpaperCalls.last, (null, 1));
      await pumpEventQueue();
      expect(ids(c.visible), ['w1', 'w2', 'w3']);

      gate.complete();
      await pumpEventQueue();
      expect(ids(c.visible), ['w5', 'w6']);
      c.onClose();
    });

    test('a filter with no cache starts from the skeleton, not the old grid',
        () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.image: {1: _pins(21, 22)},
      };
      final c = await started();
      final gate = Completer<void>();
      fake.wallpapersGate = gate;
      c.setFilter(WallpaperFilter.images);
      expect(c.visible, isEmpty);
      expect(c.feed.showSkeleton, isTrue);
      gate.complete();
      await pumpEventQueue();
      expect(c.feed.showSkeleton, isFalse);
      c.onClose();
    });

    test('a filter whose load fails is the error state, and reload recovers',
        () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)},
        WallpaperKind.video: {1: _lives(11, 12)},
      };
      final c = await started();
      fake.wallpapersFail = true;
      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      expect(c.feed.showError, isTrue);
      expect(c.visible, isEmpty);

      fake.wallpapersFail = false;
      await c.reload();
      expect(fake.wallpaperCalls.last, (WallpaperKind.video, 1));
      expect(ids(c.visible), ['w11', 'w12']);
      c.onClose();
    });
  });

  group('hidden', () {
    test('hide takes it out of visible and writes its id', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)}
      };
      final c = await started();
      c.hide(wallpaperFixture(2));
      expect(ids(c.visible), ['w1', 'w3']);
      expect(c.hidden, contains('w2'));
      expect(box.read(WallpapersController.hiddenKey), ['w2']);
      // The feed itself still has it: hiding is a view of the list.
      expect(c.feed.items.length, 3);
      c.onClose();
    });

    test('a new controller on the same box still omits it', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)}
      };
      final c = await started();
      c.hide(wallpaperFixture(2));
      c.onClose();

      final next = WallpapersController(api: fake, box: box);
      next.onInit();
      // Already from the painted cache, before the network answers.
      expect(ids(next.visible), ['w1', 'w3']);
      await pumpEventQueue();
      expect(ids(next.visible), ['w1', 'w3']);
      expect(next.hidden, {'w2'});
      next.onClose();
    });

    test('unhide brings it back and takes the id out of the box', () async {
      fake.wallpaperPages = {
        null: {1: _walls(1, 3)}
      };
      final c = await started();
      c.hide(wallpaperFixture(2));
      c.hide(wallpaperFixture(3));
      c.unhide('w2');
      expect(ids(c.visible), ['w1', 'w2']);
      expect(box.read(WallpapersController.hiddenKey), ['w3']);
      // An id that is not hidden: nothing happens.
      c.unhide('nope');
      expect(box.read(WallpapersController.hiddenKey), ['w3']);
      c.onClose();
    });

    test('hiding stays across a filter change and a refresh', () async {
      fake.wallpaperPages = {
        null: {
          1: [wallpaperFixture(1), wallpaperFixture(2, video: true)]
        },
        WallpaperKind.video: {
          1: [
            wallpaperFixture(2, video: true),
            wallpaperFixture(3, video: true)
          ]
        },
      };
      final c = await started();
      c.hide(wallpaperFixture(2, video: true));
      c.setFilter(WallpaperFilter.live);
      await pumpEventQueue();
      expect(ids(c.visible), ['w3']);
      await c.reload();
      expect(ids(c.visible), ['w3']);
      c.onClose();
    });

    test('newest last, the same id once, and no more than 500', () async {
      final c = await started();
      for (var i = 1; i <= 500; i++) {
        c.hide(wallpaperFixture(i));
      }
      // Hidden again: it is not listed twice.
      c.hide(wallpaperFixture(500));
      var stored = box.read(WallpapersController.hiddenKey) as List;
      expect(stored.length, 500);
      expect(stored.first, 'w1');
      expect(stored.last, 'w500');

      c.hide(wallpaperFixture(501));
      stored = box.read(WallpapersController.hiddenKey) as List;
      expect(stored.length, 500);
      expect(stored.first, 'w2');
      expect(stored.last, 'w501');
      expect(stored, isNot(contains('w1')));
      expect(c.hidden.length, 500);
      expect(c.hidden, isNot(contains('w1')));
      c.onClose();
    });

    test('a hidden list that cannot be read is no list', () async {
      await box.write(WallpapersController.hiddenKey, 'not a list');
      fake.wallpaperPages = {
        null: {1: _walls(1, 2)}
      };
      final c = await started();
      expect(c.hidden, isEmpty);
      expect(ids(c.visible), ['w1', 'w2']);
      c.onClose();

      await box
          .write(WallpapersController.hiddenKey, ['w1', 7, null, '', 'w1']);
      final next = await started();
      expect(next.hidden, {'w1'});
      expect(ids(next.visible), ['w2']);
      next.onClose();
    });

    test('a wallpaper with no id cannot be hidden', () async {
      final c = await started();
      c.hide(const Wallpaper(id: '', title: 't', fileUrl: 'https://x.test/a'));
      expect(c.hidden, isEmpty);
      expect(box.read(WallpapersController.hiddenKey), isNull);
      // One with an id can.
      c.hide(const Wallpaper(id: 'x', title: 't', fileUrl: 'https://x.test/a'));
      expect(c.hidden, {'x'});
      c.onClose();
    });
  });

  test(
      'WallpapersBinding registers a controller that comes back after a delete',
      () async {
    Get.put<MugenContentApi>(fake);
    WallpapersBinding().dependencies();
    final first = Get.find<WallpapersController>();
    await pumpEventQueue();
    expect(fake.wallpaperCalls, [(null, 1)]);
    await Get.delete<WallpapersController>();
    // fenix: the factory is still there for the next visit.
    final second = Get.find<WallpapersController>();
    expect(identical(first, second), isFalse);
    await pumpEventQueue();
    expect(fake.wallpaperCalls, [(null, 1), (null, 1)]);
  });
}
