import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/api_transport.dart';

import 'support/storage_probe.dart';

void main() {
  group('apiDio', () {
    test("keeps idle connections for most of nginx's 60s window", () {
      final dio = apiDio(BaseOptions(baseUrl: 'https://example.test'));
      final adapter = dio.httpClientAdapter;
      expect(adapter, isA<IOHttpClientAdapter>());
      final client = (adapter as IOHttpClientAdapter).createHttpClient!();
      expect(client.idleTimeout, kApiIdleTimeout);
      expect(kApiIdleTimeout.inSeconds, greaterThan(15),
          reason: 'the Dart default is what every tap was paying for');
      expect(kApiIdleTimeout.inSeconds, lessThan(60),
          reason: 'the client must close before nginx does');
    });

    test('carries the options through', () {
      final dio = apiDio(BaseOptions(
        baseUrl: 'https://example.test',
        connectTimeout: const Duration(seconds: 8),
      ));
      expect(dio.options.baseUrl, 'https://example.test');
      expect(dio.options.connectTimeout, const Duration(seconds: 8));
    });
  });

  group('Coalescer', () {
    test('a burst of calls runs the action once, after the last one', () {
      fakeAsync((async) {
        final c = Coalescer(const Duration(milliseconds: 300));
        var runs = 0;
        c(() => runs++);
        async.elapse(const Duration(milliseconds: 100));
        c(() => runs++);
        async.elapse(const Duration(milliseconds: 100));
        c(() => runs++);
        expect(runs, 0, reason: 'nothing fires while the burst is live');
        expect(c.pending, isTrue);

        async.elapse(const Duration(milliseconds: 299));
        expect(runs, 0);
        async.elapse(const Duration(milliseconds: 1));
        expect(runs, 1);
        expect(c.pending, isFalse);
      });
    });

    test('the action that runs is the last one queued', () {
      fakeAsync((async) {
        final c = Coalescer(const Duration(milliseconds: 300));
        final ran = <String>[];
        c(() => ran.add('first'));
        c(() => ran.add('second'));
        async.elapse(const Duration(milliseconds: 300));
        expect(ran, ['second']);
      });
    });

    test('separate bursts each run', () {
      fakeAsync((async) {
        final c = Coalescer(const Duration(milliseconds: 300));
        var runs = 0;
        c(() => runs++);
        async.elapse(const Duration(milliseconds: 300));
        c(() => runs++);
        async.elapse(const Duration(milliseconds: 300));
        expect(runs, 2);
      });
    });

    test('cancel drops the pending action', () {
      fakeAsync((async) {
        final c = Coalescer(const Duration(milliseconds: 300));
        var runs = 0;
        c(() => runs++);
        c.cancel();
        async.elapse(const Duration(seconds: 1));
        expect(runs, 0);
        expect(c.pending, isFalse);
      });
    });
  });

  group('WriteBehind', () {
    late String dir;
    late String name;
    late GetStorage box;
    late FlushProbe disk;
    var n = 0;

    void lifecycle(AppLifecycleState state) =>
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);

    Future<GetStorage> open(String boxName) async {
      await GetStorage.init(boxName);
      return GetStorage(boxName);
    }

    setUpAll(() => dir = useTempStorageDir('gs_write_behind'));

    setUp(() async {
      name = 'write_behind_${n++}';
      box = await open(name);
      disk = probeFlushes(box);
      await disk.settled();
      disk.flushes = 0;
    });

    tearDown(() async {
      WriteBehind.instance.flush();
      await disk.settled();
      lifecycle(AppLifecycleState.resumed);
    });

    test('a put is readable at once and asks for no flush', () async {
      WriteBehind.instance.put(box, 'feed', ['a']);
      WriteBehind.instance.put(box, 'feed', ['a', 'b']);
      WriteBehind.instance.put(box, 'other', {'k': 1});
      await disk.settled();

      expect(box.read('feed'), ['a', 'b']);
      expect(box.read('other'), {'k': 1});
      expect(disk.flushes, 0);
      expect(boxOnDisk(dir, name), isNot(contains('feed')));
      expect(WriteBehind.instance.pending, isTrue);
    });

    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      test('${state.name}: every dirty box is written, once', () async {
        final second = await open('${name}_b');
        final disk2 = probeFlushes(second);
        await disk2.settled();
        disk2.flushes = 0;

        for (var i = 0; i < 10; i++) {
          WriteBehind.instance.put(box, 'feed', [i]);
          WriteBehind.instance.put(second, 'home', {'page': i});
        }
        lifecycle(state);
        await disk.settled();
        await disk2.settled();

        expect(disk.flushes, 1);
        expect(disk2.flushes, 1);
        expect(boxOnDisk(dir, name)['feed'], [9]);
        expect(boxOnDisk(dir, '${name}_b')['home'], {'page': 9});
        expect(WriteBehind.instance.pending, isFalse);

        // Nothing new since: going to the background again costs nothing.
        lifecycle(AppLifecycleState.resumed);
        lifecycle(state);
        await disk.settled();
        expect(disk.flushes, 1);
      });
    }

    // Also fires for the notification shade and a permission dialog, with
    // the app still on screen.
    test('inactive does not write', () async {
      WriteBehind.instance.put(box, 'feed', ['a']);
      lifecycle(AppLifecycleState.inactive);
      await disk.settled();
      expect(disk.flushes, 0);
      expect(WriteBehind.instance.pending, isTrue);
    });

    test('a put after a flush is written by the next one', () async {
      WriteBehind.instance.put(box, 'feed', ['a']);
      lifecycle(AppLifecycleState.paused);
      await disk.settled();
      lifecycle(AppLifecycleState.resumed);

      WriteBehind.instance.put(box, 'feed', ['b']);
      await disk.settled();
      expect(boxOnDisk(dir, name)['feed'], ['a']);
      lifecycle(AppLifecycleState.paused);
      await disk.settled();
      expect(boxOnDisk(dir, name)['feed'], ['b']);
      expect(disk.flushes, 2);
    });

    test('an ordinary write to the same box carries the put to disk',
        () async {
      WriteBehind.instance.put(box, 'feed', ['a']);
      await box.write('myAnimeList', ['x']);
      await disk.settled();
      final onDisk = boxOnDisk(dir, name);
      expect(onDisk['feed'], ['a']);
      expect(onDisk['myAnimeList'], ['x']);
      expect(disk.flushes, 1);
    });
  });

  group('sameJson', () {
    test('compares by content, deep', () {
      expect(sameJson({'a': [1, {'b': null}]}, {'a': [1, {'b': null}]}),
          isTrue);
      expect(sameJson({'a': [1, {'b': null}]}, {'a': [1, {'b': 2}]}),
          isFalse);
      expect(sameJson(const [], const []), isTrue);
      expect(sameJson(null, null), isTrue);
      expect(sameJson(null, const []), isFalse);
    });

    test('order counts', () {
      expect(sameJson([1, 2], [2, 1]), isFalse);
    });

    // "Different" only costs a write; "same" for something that cannot be
    // compared would skip one.
    test('a value that cannot be encoded is never the same', () {
      final odd = {'at': DateTime(2026)};
      expect(sameJson(odd, odd), isFalse);
    });
  });
}
