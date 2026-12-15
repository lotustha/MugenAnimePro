import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/content/mugen_content_api.dart';
import 'package:suraj_anime/app/data/content/post.dart';
import 'package:suraj_anime/app/modules/news/bindings/news_binding.dart';
import 'package:suraj_anime/app/modules/news/controllers/news_controller.dart';

import 'content_test_support.dart';
import 'fake_content_api.dart';

void main() {
  var n = 0;
  late GetStorage box;
  late FakeContentApi fake;

  setUp(() async {
    Get.reset();
    box = await tempBox('news_controller_${n++}');
    fake = FakeContentApi();
  });
  tearDown(Get.reset);

  void seedCache(List<Post> posts) =>
      box.write(NewsController.cacheKey, [for (final p in posts) p.toJson()]);

  List<String> titles(NewsController c) =>
      [for (final p in c.feed.items) p.title];

  test('the cache key is news_feed_cache_v1', () {
    expect(NewsController.cacheKey, 'news_feed_cache_v1');
  });

  test('the cache is painted before a gated network call resolves', () async {
    seedCache([postFixture(1, title: 'Cached 1'), postFixture(2)]);
    final gate = Completer<void>();
    fake
      ..postsGate = gate
      ..postPages = {
        1: [postFixture(3, title: 'Fresh 3')]
      };
    final c = NewsController(api: fake, box: box);
    c.onInit();

    // Painted in the same turn, with the call still held.
    expect(titles(c), ['Cached 1', 'Post 2']);
    expect(fake.postCalls, [1]);
    expect(c.feed.showSkeleton, isFalse);

    gate.complete();
    await pumpEventQueue();
    expect(titles(c), ['Fresh 3']);
    c.onClose();
  });

  test('with no cache the first load shows the skeleton, then the posts',
      () async {
    final gate = Completer<void>();
    fake
      ..postsGate = gate
      ..postPages = {
        1: [postFixture(1), postFixture(2)]
      };
    final c = NewsController(api: fake, box: box);
    c.onInit();
    expect(c.feed.showSkeleton, isTrue);
    gate.complete();
    await pumpEventQueue();
    expect(c.feed.showSkeleton, isFalse);
    expect(titles(c), ['Post 1', 'Post 2']);
    c.onClose();
  });

  test('a failed reload over a cache keeps the posts and shows no error',
      () async {
    seedCache([postFixture(1), postFixture(2)]);
    fake.postsFail = true;
    final c = NewsController(api: fake, box: box);
    c.onInit();
    await pumpEventQueue();

    expect(fake.postCalls, [1]);
    expect(titles(c), ['Post 1', 'Post 2']);
    expect(c.feed.showError, isFalse);
    expect(c.feed.showEmpty, isFalse);
    expect(c.feed.showSkeleton, isFalse);
    // The cache is left alone too.
    expect((box.read(NewsController.cacheKey) as List).length, 2);
    c.onClose();
  });

  test('a failed first load with no cache is the error state', () async {
    fake.postsFail = true;
    final c = NewsController(api: fake, box: box);
    await c.reload();
    expect(c.feed.showError, isTrue);
    expect(c.feed.items, isEmpty);
    c.onClose();
  });

  test('a successful reload writes news_feed_cache_v1', () async {
    fake.postPages = {
      1: [
        postFixture(1, image: 'https://img.test/1.jpg'),
        postFixture(2),
      ]
    };
    final c = NewsController(api: fake, box: box);
    await c.reload();

    final raw = box.read('news_feed_cache_v1') as List;
    expect([for (final e in raw) (e as Map)['slug']], ['post-1', 'post-2']);
    // It reads back as posts, image included.
    final again = [for (final e in raw) Post.fromJson(e as Map)];
    expect(again.first.id, 'p1');
    expect(again.first.imageUrl, 'https://img.test/1.jpg');
    expect(again.last.imageUrl, '');
    c.onClose();

    // A new controller on the same box paints it without the network.
    final offline = FakeContentApi()..postsFail = true;
    final next = NewsController(api: offline, box: box);
    next.onInit();
    expect(titles(next), ['Post 1', 'Post 2']);
    await pumpEventQueue();
    next.onClose();
  });

  test('loadMore asks for page 2 and appends it', () async {
    fake
      ..postPagesTotal = 2
      ..postPages = {
        1: [postFixture(1), postFixture(2)],
        2: [postFixture(3)],
      };
    final c = NewsController(api: fake, box: box);
    await c.reload();
    await c.feed.loadMore();
    expect(fake.postCalls, [1, 2]);
    expect(titles(c), ['Post 1', 'Post 2', 'Post 3']);
    c.onClose();
  });

  test('posts are keyed by id: a repeated id is shown once', () async {
    fake
      ..postPagesTotal = 2
      ..postPages = {
        1: [postFixture(1), postFixture(2), postFixture(1, title: 'Again')],
        2: [postFixture(2, title: 'Drifted'), postFixture(3)],
      };
    final c = NewsController(api: fake, box: box);
    await c.reload();
    expect(titles(c), ['Post 1', 'Post 2']);
    await c.feed.loadMore();
    expect(titles(c), ['Post 1', 'Post 2', 'Post 3']);
    c.onClose();
  });

  test('posts that come with no id are keyed by slug, not dropped', () async {
    Post bare(int n, {String? title}) =>
        Post(id: '', title: title ?? 'Post $n', slug: 'post-$n');
    fake
      ..postPagesTotal = 2
      ..postPages = {
        1: [bare(1), bare(2), postFixture(3), bare(1, title: 'Again')],
        2: [bare(2, title: 'Drifted'), bare(4)],
      };
    final c = NewsController(api: fake, box: box);
    await c.reload();
    expect(titles(c), ['Post 1', 'Post 2', 'Post 3']);
    // Page 2 still adds what is new, so the list does not end at page 1.
    await c.feed.loadMore();
    expect(titles(c), ['Post 1', 'Post 2', 'Post 3', 'Post 4']);
    c.onClose();

    // The cached page reads back whole as well.
    final next =
        NewsController(api: FakeContentApi()..postsFail = true, box: box);
    next.onInit();
    expect(titles(next), ['Post 1', 'Post 2', 'Post 3']);
    await pumpEventQueue();
    next.onClose();
  });

  test('reload after an error loads the list', () async {
    fake.postsFail = true;
    final c = NewsController(api: fake, box: box);
    await c.reload();
    expect(c.feed.showError, isTrue);
    fake
      ..postsFail = false
      ..postPages = {
        1: [postFixture(1)]
      };
    await c.reload();
    expect(c.feed.showError, isFalse);
    expect(titles(c), ['Post 1']);
    expect(fake.postCalls, [1, 1]);
    c.onClose();
  });

  test('onClose disposes the feed: an answer that lands later changes nothing',
      () async {
    final gate = Completer<void>();
    fake
      ..postsGate = gate
      ..postPages = {
        1: [postFixture(1)]
      };
    final c = NewsController(api: fake, box: box);
    c.onInit();
    c.onClose();
    gate.complete();
    await pumpEventQueue();
    expect(c.feed.items, isEmpty);
    expect(box.read(NewsController.cacheKey), isNull);
  });

  // A process that stays alive for hours keeps showing the page 1 it loaded
  // first, and its page 2 has drifted into stories already on screen. The
  // shell asks for this when the tab is shown again, and so does a return to
  // the foreground.
  group('refreshIfStale', () {
    late DateTime clock;

    setUp(() => clock = DateTime(2026, 12, 6, 9));

    Future<NewsController> loaded() async {
      fake.postPages = {
        1: [postFixture(1)]
      };
      final c = NewsController(api: fake, box: box, now: () => clock);
      c.onInit();
      addTearDown(c.onClose);
      await pumpEventQueue();
      expect(fake.postCalls, [1]);
      return c;
    }

    test('within fifteen minutes of a good load it asks for nothing', () async {
      final c = await loaded();
      clock = clock.add(const Duration(minutes: 14, seconds: 59));
      await c.refreshIfStale();
      expect(fake.postCalls, [1]);
    });

    test('after fifteen minutes it loads page 1 again, once', () async {
      final c = await loaded();
      clock = clock.add(const Duration(minutes: 15));
      fake.postPages = {
        1: [postFixture(2, title: 'Fresh 2'), postFixture(1)]
      };
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1]);
      expect(titles(c), ['Fresh 2', 'Post 1']);
      // That load was a good one: the next quarter of an hour starts here.
      clock = clock.add(const Duration(minutes: 14));
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1]);
    });

    test('a stale refresh that fails keeps the list, and is tried again',
        () async {
      final c = await loaded();
      clock = clock.add(const Duration(minutes: 20));
      fake.postsFail = true;
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1]);
      expect(titles(c), ['Post 1']);
      expect(c.feed.showError, isFalse);

      fake.postsFail = false;
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1, 1]);
    });

    test('a first load that failed is stale at once', () async {
      fake.postsFail = true;
      final c = NewsController(api: fake, box: box, now: () => clock);
      c.onInit();
      addTearDown(c.onClose);
      await pumpEventQueue();
      expect(c.feed.showError, isTrue);

      fake
        ..postsFail = false
        ..postPages = {
          1: [postFixture(1)]
        };
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1]);
      expect(titles(c), ['Post 1']);
    });

    test('while a load is out it asks for nothing more', () async {
      final c = await loaded();
      clock = clock.add(const Duration(minutes: 20));
      final gate = Completer<void>();
      fake.postsGate = gate;
      final first = c.refreshIfStale();
      await c.refreshIfStale();
      expect(fake.postCalls, [1, 1]);
      gate.complete();
      await first;
      expect(fake.postCalls, [1, 1]);
    });

    test('the app coming back to the foreground refreshes a stale list',
        () async {
      final c = await loaded();
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(fake.postCalls, [1]);

      clock = clock.add(const Duration(hours: 3));
      c.didChangeAppLifecycleState(AppLifecycleState.paused);
      await pumpEventQueue();
      expect(fake.postCalls, [1]);
      c.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(fake.postCalls, [1, 1]);
    });
  });

  test('NewsBinding registers a controller that comes back after a delete',
      () async {
    Get.put<MugenContentApi>(fake);
    NewsBinding().dependencies();
    final first = Get.find<NewsController>();
    await pumpEventQueue();
    expect(fake.postCalls, [1]);
    await Get.delete<NewsController>();
    // fenix: the factory is still there for the next visit.
    final second = Get.find<NewsController>();
    expect(identical(first, second), isFalse);
    await pumpEventQueue();
    expect(fake.postCalls, [1, 1]);
  });
}
