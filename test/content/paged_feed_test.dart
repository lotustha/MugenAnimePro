import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';
import 'package:suraj_anime/app/data/content/paged_feed.dart';

import '../support/storage_probe.dart';
import 'content_test_support.dart';

class _It {
  final String id;
  final String v;
  const _It(this.id, [this.v = '']);
  factory _It.fromJson(Map<String, dynamic> j) =>
      _It('${j['id']}', '${j['v'] ?? ''}');
  Map<String, dynamic> toJson() => {'id': id, 'v': v};
}

List<_It> _its(Iterable<String> ids, [String v = '']) =>
    [for (final id in ids) _It(id, v)];

/// A scripted page source: what each page holds, how many pages there are,
/// whether it fails, and a gate that holds the calls made while it is set.
class _Source {
  Map<int, List<_It>> pages = {};
  int totalPages = 1;
  bool fails = false;
  Completer<void>? gate;
  final calls = <int>[];

  Future<FeedPage<_It>> fetch(int page) async {
    calls.add(page);
    final held = gate;
    if (held != null) await held.future;
    if (fails) throw StateError('offline');
    final items = pages[page] ?? const <_It>[];
    return FeedPage<_It>(
        items: items, page: page, pages: totalPages, total: items.length);
  }
}

const _key = 'feed_cache_test';

void main() {
  var n = 0;
  late GetStorage box;
  late _Source src;

  setUp(() async {
    box = await tempBox('paged_feed_${n++}');
    src = _Source();
  });

  PagedFeed<_It> feedOf(_Source s,
          {bool cached = true, bool Function()? cacheable}) =>
      PagedFeed<_It>(
        fetch: s.fetch,
        keyOf: (i) => i.id,
        cacheKey: cached ? _key : null,
        fromJson: _It.fromJson,
        toJson: (i) => i.toJson(),
        box: box,
        cacheable: cacheable,
      );

  List<String> ids(PagedFeed<_It> f) => [for (final i in f.items) i.id];
  List<Map<String, dynamic>> stored(Iterable<String> ids, [String v = '']) =>
      [for (final i in _its(ids, v)) i.toJson()];

  test('FeedPage.hasNext needs items and a later page', () {
    FeedPage<_It> page(List<_It> items, int page, int pages) =>
        FeedPage<_It>(items: items, page: page, pages: pages, total: 9);
    expect(page(_its(['a']), 1, 2).hasNext, isTrue);
    expect(page(_its(['a']), 2, 2).hasNext, isFalse);
    expect(page(const [], 1, 2).hasNext, isFalse);
    expect(page(_its(['a']), 1, 0).hasNext, isFalse);
  });

  test('1 before any load: the skeleton, every flag false, no next page', () {
    final feed = feedOf(src);
    expect(feed.items, isEmpty);
    expect(feed.showSkeleton, isTrue);
    expect(feed.showError, isFalse);
    expect(feed.showEmpty, isFalse);
    expect(feed.refreshing.value, isFalse);
    expect(feed.failed.value, isFalse);
    expect(feed.loaded.value, isFalse);
    expect(feed.loadingMore.value, isFalse);
    expect(feed.hasNext.value, isFalse);
    expect(feed.moreError.value, isNull);
    expect(feed.reloads.value, 0);
    expect(src.calls, isEmpty);
  });

  group('2 paintCache', () {
    test('two stored maps paint two items', () async {
      await box.write(_key, stored(['a', 'b']));
      final feed = feedOf(src)..paintCache();
      expect(ids(feed), ['a', 'b']);
      expect(feed.showSkeleton, isFalse);
      expect(feed.showEmpty, isFalse);
      expect(feed.showError, isFalse);
      // Painted from the cache alone: it does not page.
      expect(feed.hasNext.value, isFalse);
      expect(feed.loaded.value, isFalse);
      expect(src.calls, isEmpty);
    });

    test('a stored string paints nothing and does not throw', () async {
      await box.write(_key, 'not a list');
      final feed = feedOf(src);
      expect(feed.paintCache, returnsNormally);
      expect(feed.items, isEmpty);
      expect(feed.showSkeleton, isTrue);
    });

    test('a list of ints paints nothing and does not throw', () async {
      await box.write(_key, [1, 2, 3]);
      final feed = feedOf(src);
      expect(feed.paintCache, returnsNormally);
      expect(feed.items, isEmpty);
    });

    test('a parser that throws paints nothing and does not throw', () async {
      await box.write(_key, stored(['a']));
      final feed = PagedFeed<_It>(
        fetch: src.fetch,
        keyOf: (i) => i.id,
        cacheKey: _key,
        fromJson: (_) => throw const FormatException('bad'),
        toJson: (i) => i.toJson(),
        box: box,
      );
      expect(feed.paintCache, returnsNormally);
      expect(feed.items, isEmpty);
    });

    test('nothing stored, or no cache key: nothing painted', () async {
      final feed = feedOf(src)..paintCache();
      expect(feed.items, isEmpty);
      await box.write(_key, stored(['a']));
      final keyless = feedOf(src, cached: false)..paintCache();
      expect(keyless.items, isEmpty);
    });
  });

  test('3 cache first: the cached list shows while page 1 is on its way',
      () async {
    await box.write(_key, stored(['c1', 'c2'], 'cached'));
    src
      ..pages = {1: _its(['n1', 'n2', 'n3'], 'net')}
      ..totalPages = 4
      ..gate = Completer<void>();
    final feed = feedOf(src)..paintCache();
    final f = feed.reload();
    expect(ids(feed), ['c1', 'c2']);
    expect(feed.refreshing.value, isTrue);
    expect(feed.showSkeleton, isFalse);

    src.gate!.complete();
    expect(await f, isTrue);
    expect(ids(feed), ['n1', 'n2', 'n3']);
    expect(feed.refreshing.value, isFalse);
    expect(feed.loaded.value, isTrue);
    expect(feed.hasNext.value, isTrue);
    final written = box.read(_key) as List;
    expect(written, hasLength(3));
    expect((written.first as Map)['id'], 'n1');
    expect((written.first as Map)['v'], 'net');
  });

  test('4 a reload that fails over cached items leaves them and the cache',
      () async {
    await box.write(_key, stored(['c1', 'c2']));
    src.fails = true;
    final feed = feedOf(src)..paintCache();
    expect(await feed.reload(), isFalse);
    expect(ids(feed), ['c1', 'c2']);
    expect(feed.failed.value, isTrue);
    expect(feed.loaded.value, isTrue);
    expect(feed.refreshing.value, isFalse);
    expect(feed.showError, isFalse);
    expect(feed.showSkeleton, isFalse);
    expect(feed.showEmpty, isFalse);
    expect((box.read(_key) as List).map((e) => (e as Map)['id']), ['c1', 'c2']);
  });

  test('5 a reload that fails with nothing shows the error; a later success '
      'clears it', () async {
    src.fails = true;
    final feed = feedOf(src);
    expect(await feed.reload(), isFalse);
    expect(feed.showError, isTrue);
    expect(feed.showSkeleton, isFalse);
    expect(feed.showEmpty, isFalse);
    expect(feed.hasNext.value, isFalse);

    src
      ..fails = false
      ..pages = {1: _its(['a'])};
    expect(await feed.reload(), isTrue);
    expect(feed.showError, isFalse);
    expect(feed.failed.value, isFalse);
    expect(ids(feed), ['a']);
  });

  test('6 zero items is the empty state, and a good cache is not overwritten',
      () async {
    await box.write(_key, stored(['c1', 'c2']));
    src.pages = {1: const []};
    final feed = feedOf(src);
    expect(await feed.reload(), isTrue);
    expect(feed.items, isEmpty);
    expect(feed.showEmpty, isTrue);
    expect(feed.showSkeleton, isFalse);
    expect(feed.showError, isFalse);
    expect(feed.hasNext.value, isFalse);
    expect(box.read(_key), hasLength(2));
  });

  test('reload keeps one item per key', () async {
    src.pages = {1: _its(['a', 'b', 'a', 'c', 'b'])};
    final feed = feedOf(src);
    await feed.reload();
    expect(ids(feed), ['a', 'b', 'c']);
    expect(box.read(_key), hasLength(3));
  });

  group('7 loadMore', () {
    test('appends page 2 and drops an id already there; stops at the last page',
        () async {
      src
        ..pages = {
          1: _its(['a', 'b']),
          2: _its(['b', 'c', 'd']),
        }
        ..totalPages = 2;
      final feed = feedOf(src);
      await feed.reload();
      expect(feed.hasNext.value, isTrue);
      await feed.loadMore();
      expect(src.calls, [1, 2]);
      expect(ids(feed), ['a', 'b', 'c', 'd']);
      expect(feed.hasNext.value, isFalse);
      expect(feed.loadingMore.value, isFalse);
      // Later pages are memory only.
      expect(box.read(_key), hasLength(2));

      await feed.loadMore();
      expect(src.calls, [1, 2]);
    });

    test('pages one after the other', () async {
      src
        ..pages = {
          1: _its(['a']),
          2: _its(['b']),
          3: _its(['c']),
        }
        ..totalPages = 3;
      final feed = feedOf(src);
      await feed.reload();
      await feed.loadMore();
      expect(feed.hasNext.value, isTrue);
      await feed.loadMore();
      expect(src.calls, [1, 2, 3]);
      expect(ids(feed), ['a', 'b', 'c']);
      expect(feed.hasNext.value, isFalse);
    });

    test('a page of only duplicates ends the list', () async {
      src
        ..pages = {
          1: _its(['a', 'b']),
          2: _its(['a', 'b']),
        }
        ..totalPages = 9;
      final feed = feedOf(src);
      await feed.reload();
      await feed.loadMore();
      expect(ids(feed), ['a', 'b']);
      expect(feed.hasNext.value, isFalse);
    });
  });

  test('8 a failed next page waits for Retry, which asks for the same page',
      () async {
    src
      ..pages = {
        1: _its(['a']),
        2: _its(['b']),
      }
      ..totalPages = 3;
    final feed = feedOf(src);
    await feed.reload();
    src.fails = true;
    await feed.loadMore();
    expect(src.calls, [1, 2]);
    expect(feed.moreError.value, isNotNull);
    expect(feed.hasNext.value, isTrue);
    expect(feed.loadingMore.value, isFalse);
    expect(ids(feed), ['a']);

    // Every scroll tick calls loadMore: it must not hammer a failing page.
    await feed.loadMore();
    await feed.loadMore();
    expect(src.calls, [1, 2]);

    src.fails = false;
    await feed.retryMore();
    expect(src.calls, [1, 2, 2]);
    expect(ids(feed), ['a', 'b']);
    expect(feed.moreError.value, isNull);
    expect(feed.hasNext.value, isTrue);
  });

  group('9 loadMore is a no-op', () {
    test('while refreshing', () async {
      src
        ..pages = {
          1: _its(['a']),
          2: _its(['b']),
        }
        ..totalPages = 2;
      final feed = feedOf(src);
      await feed.reload();
      src.gate = Completer<void>();
      final f = feed.reload();
      expect(feed.refreshing.value, isTrue);
      await feed.loadMore();
      expect(src.calls, [1, 1]);
      expect(feed.loadingMore.value, isFalse);
      src.gate!.complete();
      await f;
    });

    test('while a load-more is in flight', () async {
      src
        ..pages = {
          1: _its(['a']),
          2: _its(['b']),
        }
        ..totalPages = 3;
      final feed = feedOf(src);
      await feed.reload();
      src.gate = Completer<void>();
      final first = feed.loadMore();
      expect(feed.loadingMore.value, isTrue);
      await feed.loadMore();
      expect(src.calls, [1, 2]);
      src.gate!.complete();
      await first;
      expect(ids(feed), ['a', 'b']);
      expect(feed.loadingMore.value, isFalse);
    });

    test('before the first load', () async {
      src.pages = {1: _its(['a'])};
      final feed = feedOf(src);
      await feed.loadMore();
      expect(src.calls, isEmpty);
    });
  });

  group('10 stale answers', () {
    test('a load-more that lands after clear() changes nothing', () async {
      src
        ..pages = {
          1: _its(['a']),
          2: _its(['b']),
        }
        ..totalPages = 2;
      final feed = feedOf(src);
      await feed.reload();
      src.gate = Completer<void>();
      final more = feed.loadMore();
      expect(feed.loadingMore.value, isTrue);

      feed.clear();
      expect(feed.items, isEmpty);
      expect(feed.loadingMore.value, isFalse);
      expect(feed.loaded.value, isFalse);
      expect(feed.hasNext.value, isFalse);
      expect(feed.failed.value, isFalse);
      expect(feed.refreshing.value, isFalse);
      expect(feed.moreError.value, isNull);
      expect(feed.showSkeleton, isTrue);

      src.gate!.complete();
      await more;
      expect(feed.items, isEmpty);
      expect(feed.loadingMore.value, isFalse);
      expect(feed.hasNext.value, isFalse);
    });

    test('clear() starts again from page 1', () async {
      src
        ..pages = {
          1: _its(['a']),
          2: _its(['b']),
        }
        ..totalPages = 2;
      final feed = feedOf(src);
      await feed.reload();
      await feed.loadMore();
      feed.clear();
      await feed.reload();
      await feed.loadMore();
      expect(src.calls, [1, 2, 1, 2]);
      expect(ids(feed), ['a', 'b']);
    });

    test('an older reload that lands after a newer one is dropped', () async {
      final gateA = Completer<FeedPage<_It>>();
      var calls = 0;
      final feed = PagedFeed<_It>(
        fetch: (page) {
          calls++;
          return calls == 1
              ? gateA.future
              : Future.value(FeedPage<_It>(
                  items: _its(['b1', 'b2']), page: 1, pages: 5, total: 2));
        },
        keyOf: (i) => i.id,
        cacheKey: _key,
        fromJson: _It.fromJson,
        toJson: (i) => i.toJson(),
        box: box,
      );
      final a = feed.reload();
      final b = feed.reload();
      expect(await b, isTrue);
      expect(ids(feed), ['b1', 'b2']);
      expect(feed.refreshing.value, isFalse);

      gateA.complete(
          FeedPage<_It>(items: _its(['a1']), page: 1, pages: 1, total: 1));
      await a;
      expect(ids(feed), ['b1', 'b2']);
      expect(feed.hasNext.value, isTrue);
      expect(feed.reloads.value, 1);
      expect(feed.refreshing.value, isFalse);
      expect((box.read(_key) as List).map((e) => (e as Map)['id']),
          ['b1', 'b2']);
    });

    test('an older reload that fails after a newer one is not a failure',
        () async {
      final gateA = Completer<FeedPage<_It>>();
      var calls = 0;
      final feed = PagedFeed<_It>(
        fetch: (page) {
          calls++;
          return calls == 1
              ? gateA.future
              : Future.value(FeedPage<_It>(
                  items: _its(['b1']), page: 1, pages: 1, total: 1));
        },
        keyOf: (i) => i.id,
        box: box,
      );
      final a = feed.reload();
      await feed.reload();
      gateA.completeError(StateError('offline'));
      // Nothing to tell the user: the newer reload answered for the screen.
      expect(await a, isTrue);
      expect(feed.failed.value, isFalse);
      expect(ids(feed), ['b1']);
    });
  });

  test('11 cacheable false: a successful reload writes nothing', () async {
    src.pages = {1: _its(['a', 'b'])};
    var cacheable = false;
    final feed = feedOf(src, cacheable: () => cacheable);
    expect(await feed.reload(), isTrue);
    expect(ids(feed), ['a', 'b']);
    expect(box.read(_key), isNull);

    cacheable = true;
    await feed.reload();
    expect(box.read(_key), hasLength(2));
  });

  test('12 after dispose a completing fetch changes nothing', () async {
    src
      ..pages = {
        1: _its(['a']),
        2: _its(['b']),
      }
      ..totalPages = 2;
    final feed = feedOf(src);
    await feed.reload();
    await box.write(_key, stored(['kept']));

    src
      ..gate = Completer<void>()
      ..pages = {
        1: _its(['x', 'y']),
        2: _its(['z']),
      };
    final more = feed.loadMore();
    feed.dispose();
    src.gate!.complete();
    await more;
    expect(ids(feed), ['a']);

    src.gate = Completer<void>();
    final again = feed.reload();
    src.gate!.complete();
    await again;
    await feed.loadMore();
    await feed.retryMore();
    expect(ids(feed), ['a']);
    expect(feed.reloads.value, 1);
    expect((box.read(_key) as List).map((e) => (e as Map)['id']), ['kept']);
  });

  test('12b a reload in flight when the feed is disposed changes nothing',
      () async {
    src
      ..pages = {1: _its(['a'])}
      ..gate = Completer<void>();
    final feed = feedOf(src);
    final f = feed.reload();
    feed.dispose();
    src.gate!.complete();
    await f;
    expect(feed.items, isEmpty);
    expect(feed.reloads.value, 0);
    expect(box.read(_key), isNull);
  });

  test('13 paging survives a refresh that fails while a load-more is in flight',
      () async {
    src
      ..pages = {
        1: _its(['a', 'b']),
        2: _its(['c', 'd']),
      }
      ..totalPages = 2;
    final feed = feedOf(src);
    await feed.reload();

    final moreGate = Completer<void>();
    src.gate = moreGate;
    final more = feed.loadMore();
    expect(feed.loadingMore.value, isTrue);

    src
      ..gate = null
      ..fails = true;
    final reloading = feed.reload();
    // Released in the same step: the load-more in flight is stale now and
    // nothing else would ever lower the flag.
    expect(feed.loadingMore.value, isFalse);
    expect(await reloading, isFalse);

    src.fails = false;
    moreGate.complete();
    await more;
    expect(feed.loadingMore.value, isFalse);
    expect(ids(feed), ['a', 'b']);
    expect(feed.hasNext.value, isTrue);
    expect(feed.failed.value, isTrue);

    await feed.loadMore();
    expect(src.calls, [1, 2, 1, 2]);
    expect(ids(feed), ['a', 'b', 'c', 'd']);
    expect(feed.hasNext.value, isFalse);
  });

  test('14 a list painted from the cache alone does not page', () async {
    await box.write(_key, stored(['c1', 'c2']));
    src
      ..fails = true
      ..totalPages = 3;
    final feed = feedOf(src)..paintCache();
    expect(await feed.reload(), isFalse);
    await feed.loadMore();
    expect(src.calls, [1]);
    expect(feed.hasNext.value, isFalse);

    src
      ..fails = false
      ..pages = {
        1: _its(['a']),
        2: _its(['b']),
      };
    expect(await feed.reload(), isTrue);
    expect(feed.hasNext.value, isTrue);
    await feed.loadMore();
    expect(src.calls, [1, 1, 2]);
    expect(ids(feed), ['a', 'b']);
  });

  test('15 reloads counts the successful reloads only', () async {
    src.pages = {1: _its(['a'])};
    final feed = feedOf(src);
    expect(feed.reloads.value, 0);
    await feed.reload();
    expect(feed.reloads.value, 1);
    src.fails = true;
    await feed.reload();
    expect(feed.reloads.value, 1);
    src.fails = false;
    await feed.reload();
    expect(feed.reloads.value, 2);
  });

  test('a successful reload clears a load-more error', () async {
    src
      ..pages = {
        1: _its(['a']),
        2: _its(['b']),
      }
      ..totalPages = 2;
    final feed = feedOf(src);
    await feed.reload();
    src.fails = true;
    await feed.loadMore();
    expect(feed.moreError.value, isNotNull);
    src.fails = false;
    await feed.reload();
    expect(feed.moreError.value, isNull);
    await feed.loadMore();
    expect(ids(feed), ['a', 'b']);
  });

  test('a box that cannot be written does not fail the reload', () async {
    src.pages = {1: _its(['a'])};
    final feed = PagedFeed<_It>(
      fetch: src.fetch,
      keyOf: (i) => i.id,
      cacheKey: _key,
      fromJson: _It.fromJson,
      toJson: (_) => throw StateError('cannot encode'),
      box: box,
    );
    expect(await feed.reload(), isTrue);
    expect(ids(feed), ['a']);
    expect(feed.failed.value, isFalse);
  });

  // The page is a cache that refills, and a write is a flush of the whole
  // box on the frame that swaps the skeleton for the list.
  test('a reload costs no disk flush; the page is written in the background',
      () async {
    final disk = probeFlushes(box);
    addTearDown(() => stopProbing(box));
    await disk.settled();
    disk.flushes = 0;

    src.pages = {1: _its(['a', 'b'])};
    final feed = feedOf(src);
    expect(await feed.reload(), isTrue);
    await disk.settled();
    expect(box.read(_key), hasLength(2), reason: 'the next paint reads this');
    expect(disk.flushes, 0);

    final binding = TestWidgetsFlutterBinding.instance;
    addTearDown(() =>
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await disk.settled();
    expect(disk.flushes, 1);
    expect(WriteBehind.instance.pending, isFalse);
  });
}
