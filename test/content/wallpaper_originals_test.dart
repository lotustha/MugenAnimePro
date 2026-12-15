import 'dart:async';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/content/wallpaper_originals.dart';

class _Response implements FileServiceResponse {
  _Response(this.content, this.statusCode, this.contentLength);

  @override
  final Stream<List<int>> content;
  @override
  final int statusCode;
  @override
  final int? contentLength;
  @override
  String? get eTag => null;
  @override
  String get fileExtension => '.jpg';
  @override
  DateTime get validTill => DateTime(2030);
}

/// One request the store made: the test answers it, sends its body in
/// pieces, and sees whether the store let go of the connection.
class _Call {
  _Call(this.url);

  final String url;
  final answer = Completer<FileServiceResponse>();
  bool listened = false;

  /// The store stopped reading before the body's end: the connection is
  /// closed.
  bool dropped = false;
  late final StreamController<List<int>> body = StreamController<List<int>>(
    onListen: () => listened = true,
    // Also called when a body that has ended is let go of.
    onCancel: () => dropped = !body.isClosed,
  );

  void respond({int status = 200, int? length}) =>
      answer.complete(_Response(body.stream, status, length));

  void send(List<int> bytes) => body.add(bytes);

  /// Answers, sends [bytes] and ends the body.
  void serve(List<int> bytes, {int? length}) {
    respond(length: length);
    send(bytes);
    unawaited(body.close());
  }
}

/// A host whose answers come when the test says.
class _Host extends FileService {
  final calls = <_Call>[];

  /// When set, a request is answered at once with these bytes.
  List<int>? auto;

  List<String> get asked => [for (final c in calls) c.url];

  /// The one request made for [url].
  _Call of(String url) => calls.singleWhere((c) => c.url == url);

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) {
    final call = _Call(url);
    calls.add(call);
    final bytes = auto;
    if (bytes != null) call.serve(bytes, length: bytes.length);
    return call.answer.future;
  }
}

Future<void> _until(bool Function() done, String what) async {
  for (var i = 0; i < 3000 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue, reason: 'timed out waiting for $what');
}

void main() {
  late Directory temp;
  late _Host host;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('wallpaper_originals');
    host = _Host();
  });
  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Directory folder() => Directory('${temp.path}/wallpaper_originals');

  /// The names of what is in the store's folder.
  List<String> onDisk() => folder().existsSync()
      ? [
          for (final e in folder().listSync())
            e.uri.pathSegments.lastWhere((s) => s.isNotEmpty)
        ]
      : const <String>[];

  WallpaperOriginals store({int keep = 3}) => WallpaperOriginals(
      service: host, tempDir: () async => temp, keep: keep);

  /// The [n]th request, once the store has made it.
  Future<_Call> call(int n) async {
    await _until(() => host.calls.length > n, 'request $n');
    return host.calls[n];
  }

  /// Downloads [url] and says the caller is done with it, as a page that
  /// was opened and closed does.
  Future<File> visit(WallpaperOriginals s, String url) async {
    final file = await s.fetch(url, (_) {});
    s.release(url);
    return file;
  }

  group('a download', () {
    test('lands in the folder, whole, with its progress', () async {
      final s = store();
      final seen = <double?>[];
      final pending = s.fetch('https://x.test/a.jpg', seen.add);
      final c = await call(0);
      c.respond(length: 4);
      c.send([1, 2]);
      await _until(() => seen.length == 1, 'the first half');
      // Until it is whole it is not under its own name.
      expect(onDisk().single, endsWith('.part'));
      c.send([3, 4]);
      await c.body.close();

      final file = await pending;
      expect(host.asked, ['https://x.test/a.jpg']);
      expect(file.parent.path, folder().path);
      expect(file.readAsBytesSync(), [1, 2, 3, 4]);
      expect(seen, [0.5, 1.0]);
      expect(onDisk(), hasLength(1));
      expect(onDisk().single, isNot(endsWith('.part')));
    });

    test('a size the host did not give is progress unknown', () async {
      final s = store();
      final seen = <double?>[];
      final pending = s.fetch('u', seen.add);
      (await call(0)).serve([1, 2, 3]);
      await pending;
      expect(seen, [null]);
    });

    test('asked again when it is there: the same file, no request', () async {
      host.auto = [1, 2, 3];
      final s = store();
      final first = await s.fetch('u', (_) {});
      final again = await s.fetch('u', (_) {});
      expect(again.path, first.path);
      expect(host.asked, ['u']);
    });

    test('two callers while it runs share one request and its progress',
        () async {
      final s = store();
      final a = <double?>[];
      final b = <double?>[];
      final first = s.fetch('u', a.add);
      final second = s.fetch('u', b.add);
      (await call(0)).serve([1, 2], length: 2);
      expect((await first).path, (await second).path);
      expect(host.asked, ['u']);
      expect(a, [1.0]);
      expect(b, [1.0]);
    });

    test('a status that is not 200 fails, closes the answer and leaves nothing',
        () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(status: 404);
      await expectLater(pending, throwsA(isA<HttpException>()));
      await _until(() => c.dropped, 'the answer to be closed');
      expect(onDisk(), isEmpty);
    });

    test('a body that breaks fails and leaves no half file; the next asks again',
        () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(length: 4);
      c.send([1, 2]);
      c.body.addError(const SocketException('test: the line dropped'));
      await expectLater(pending, throwsA(isA<SocketException>()));
      await _until(() => onDisk().isEmpty, 'the half file to go');

      host.auto = [9];
      final file = await s.fetch('u', (_) {});
      expect(host.asked, ['u', 'u']);
      expect(file.readAsBytesSync(), [9]);
    });

    test('an empty body is not a picture', () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(length: 0);
      unawaited(c.body.close());
      await expectLater(pending, throwsA(isA<HttpException>()));
      await _until(() => onDisk().isEmpty, 'the empty file to go');
    });

    test('a host that cannot be reached is the caller’s to handle', () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      (await call(0))
          .answer
          .completeError(const SocketException('test: offline'));
      await expectLater(pending, throwsA(isA<SocketException>()));
      expect(onDisk(), isEmpty);
    });

    test('three at once: none waits for another', () async {
      final s = store();
      final all = [
        s.fetch('a', (_) {}),
        s.fetch('b', (_) {}),
        s.fetch('c', (_) {}),
      ];
      // All three are sent with none of them answered.
      await call(2);
      expect(host.asked, unorderedEquals(['a', 'b', 'c']));
      // The last one asked for is not held up by the two before it.
      host.of('c').serve([3]);
      expect((await all[2]).readAsBytesSync(), [3]);
      host.of('a').serve([1]);
      host.of('b').serve([2]);
      await Future.wait(all);
    });

    test('a file the system cleared away is downloaded again', () async {
      host.auto = [1, 2, 3];
      final s = store();
      final first = await s.fetch('u', (_) {});
      first.deleteSync();
      final again = await s.fetch('u', (_) {});
      expect(host.asked, ['u', 'u']);
      expect(again.existsSync(), isTrue);
    });

    test('a folder the system cleared away is made again', () async {
      host.auto = [1];
      final s = store();
      await s.fetch('a', (_) {});
      folder().deleteSync(recursive: true);
      final file = await s.fetch('b', (_) {});
      expect(file.existsSync(), isTrue);
    });
  });

  // flutter_cache_manager only drops a file it has not touched for a day,
  // whatever its file limit says: every preview of a day stayed on disk.
  group('no more than three files', () {
    test('a fourth pushes out the oldest that nobody holds', () async {
      host.auto = [7];
      final s = store();
      final a = await visit(s, 'a');
      final b = await visit(s, 'b');
      final c = await visit(s, 'c');
      expect(onDisk(), hasLength(3));

      final d = await visit(s, 'd');
      await _until(() => !a.existsSync(), 'the oldest to go');
      expect(onDisk(), hasLength(3));
      expect(b.existsSync(), isTrue);
      expect(c.existsSync(), isTrue);
      expect(d.existsSync(), isTrue);

      // It is gone from the cache too: asked for again, it is downloaded.
      await visit(s, 'a');
      expect(host.asked, ['a', 'b', 'c', 'd', 'a']);
      await _until(() => !b.existsSync(), 'the next oldest to go');
      expect(onDisk(), hasLength(3));
    });

    test('a file an open page holds is never the one dropped', () async {
      host.auto = [7];
      final s = store();
      // An open page: fetched, and not released yet.
      final held = await s.fetch('held', (_) {});
      final b = await visit(s, 'b');
      final c = await visit(s, 'c');
      await visit(s, 'd');
      await visit(s, 'e');
      await _until(() => !b.existsSync() && !c.existsSync(),
          'the oldest two that nobody holds to go');
      expect(held.existsSync(), isTrue);
      expect(onDisk(), hasLength(3));

      // The page closes: now it is only the oldest file, the next to go.
      s.release('held');
      await visit(s, 'f');
      await _until(() => !held.existsSync(), 'the released file to go');
      expect(onDisk(), hasLength(3));
    });

    test('a file used again counts as new', () async {
      host.auto = [7];
      final s = store();
      final a = await visit(s, 'a');
      final b = await visit(s, 'b');
      await visit(s, 'c');
      await visit(s, 'a');
      await visit(s, 'd');
      await _until(() => !b.existsSync(), 'the least recently used to go');
      expect(a.existsSync(), isTrue);
      expect(host.asked, ['a', 'b', 'c', 'd']);
    });

    test('two pages on one file: it stays until both have left', () async {
      host.auto = [7];
      final s = store(keep: 1);
      final a = await s.fetch('a', (_) {});
      await s.fetch('a', (_) {});
      s.release('a');
      await visit(s, 'b');
      await visit(s, 'c');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(a.existsSync(), isTrue);
      s.release('a');
      await visit(s, 'd');
      await _until(() => !a.existsSync(), 'the file to go');
    });

    test('a release nobody is owed changes nothing', () async {
      host.auto = [7];
      final s = store();
      s.release('never asked for');
      final a = await visit(s, 'a');
      s.release('a');
      s.release('a');
      expect(a.existsSync(), isTrue);
    });

    test('the app’s own keeps three', () {
      expect(WallpaperOriginals(service: host).keep, 3);
    });
  });

  // The cache manager went on downloading for pages that had closed, two at
  // a time, and the page on screen waited behind them.
  group('a download nobody waits for', () {
    test('is stopped: the connection closed, the half file deleted', () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(length: 100);
      c.send([1, 2, 3]);
      await _until(() => onDisk().isNotEmpty, 'the half file');

      s.release('u');

      await expectLater(pending, throwsA(isA<OriginalCancelled>()));
      await _until(() => c.dropped, 'the connection to close');
      await _until(() => onDisk().isEmpty, 'the half file to go');
    });

    test('is stopped before the host has answered, and a late answer is closed',
        () async {
      final s = store();
      final pending = s.fetch('u', (_) {});
      final c = await call(0);

      s.release('u');
      await expectLater(pending, throwsA(isA<OriginalCancelled>()));

      c.respond(length: 3);
      await _until(() => c.dropped, 'the late answer to be closed');
      expect(onDisk(), isEmpty);
    });

    test('goes on while somebody else still waits for it', () async {
      final s = store();
      final gone = s.fetch('u', (_) {});
      final here = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(length: 2);

      s.release('u');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(c.dropped, isFalse);

      c.send([1, 2]);
      unawaited(c.body.close());
      expect((await here).readAsBytesSync(), [1, 2]);
      // The one who left gets it too, and holds nothing.
      await gone;
      expect(host.asked, ['u']);
    });

    test('asked for again after it was stopped: a request of its own',
        () async {
      final s = store();
      final first = s.fetch('u', (_) {});
      final c = await call(0);
      c.respond(length: 100);
      c.send([1]);
      s.release('u');
      await expectLater(first, throwsA(isA<OriginalCancelled>()));

      final second = s.fetch('u', (_) {});
      (await call(1)).serve([5, 6], length: 2);
      expect((await second).readAsBytesSync(), [5, 6]);
      await _until(() => onDisk().length == 1, 'only the whole file');
    });

    test('stopping one leaves the other downloads alone', () async {
      final s = store();
      final a = s.fetch('a', (_) {});
      final b = s.fetch('b', (_) {});
      await call(1);
      s.release('a');
      await expectLater(a, throwsA(isA<OriginalCancelled>()));
      host.of('b').serve([2]);
      expect((await b).readAsBytesSync(), [2]);
      expect(host.of('b').dropped, isFalse);
    });
  });

  group('forget', () {
    test('deletes the file, and the next fetch downloads it again', () async {
      host.auto = [1];
      final s = store();
      final first = await s.fetch('u', (_) {});
      await s.forget('u');
      expect(first.existsSync(), isFalse);

      host.auto = [2];
      final again = await s.fetch('u', (_) {});
      expect(host.asked, ['u', 'u']);
      expect(again.readAsBytesSync(), [2]);
    });

    test('of a url it does not have does nothing', () async {
      await store().forget('nothing');
      expect(onDisk(), isEmpty);
    });
  });

  // The store only knows the files of this run: whatever an earlier run
  // left in the folder would stay there for good.
  group('what an earlier run left', () {
    void leave() {
      folder().createSync(recursive: true);
      File('${folder().path}/original_old_0').writeAsBytesSync([1]);
      File('${folder().path}/original_old_1.part').writeAsBytesSync([2]);
      Directory('${folder().path}/stray').createSync();
    }

    test('is deleted before the first download', () async {
      leave();
      host.auto = [7];
      final s = store();
      final file = await s.fetch('u', (_) {});
      expect(onDisk(), [file.uri.pathSegments.last]);
    });

    test('is deleted by sweep, which keeps this run’s files', () async {
      host.auto = [7];
      final s = store();
      final file = await s.fetch('u', (_) {});
      leave();
      // Something next to the folder is not ours to delete.
      final other = File('${temp.path}/other.txt')..writeAsBytesSync([3]);

      await s.sweep();

      expect(onDisk(), [file.uri.pathSegments.last]);
      expect(other.existsSync(), isTrue);
    });

    test('sweep with no folder, or no temp folder at all, does not throw',
        () async {
      await store().sweep();
      await WallpaperOriginals(
          service: host,
          tempDir: () => throw StateError('no path provider')).sweep();
    });

    test('a temp folder that cannot be found fails that fetch, not the next',
        () async {
      host.auto = [7];
      var broken = true;
      final s = WallpaperOriginals(
          service: host,
          tempDir: () async =>
              broken ? throw StateError('no path provider') : temp);
      await expectLater(s.fetch('u', (_) {}), throwsA(isA<StateError>()));
      broken = false;
      expect((await s.fetch('u', (_) {})).existsSync(), isTrue);
    });
  });
}
