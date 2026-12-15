import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/startup_config.dart';

void main() {
  // Real-time waits in these tests are in single-digit milliseconds: the
  // timings are injected precisely so the retry chain can be driven to its end
  // without the 8-second production ceiling.
  const tiny = Duration(milliseconds: 1);
  const attemptTimeout = Duration(milliseconds: 20);

  Future<Map<String, dynamic>?> neverAnswers() =>
      Completer<Map<String, dynamic>?>().future;

  /// Lets the unawaited background refresh run to completion. The chain is at
  /// most three attempts plus 1ms + 2ms backoff, so this is generous.
  Future<void> drainBackground() =>
      Future<void>.delayed(attemptTimeout * 3 + const Duration(milliseconds: 20));

  group('shouldBlockOnConfigFetch', () {
    test('a cached config is enough to draw the app, so no waiting', () {
      expect(shouldBlockOnConfigFetch(hasCachedConfig: true), isFalse);
    });

    test('first launch has nothing to show without the read', () {
      expect(shouldBlockOnConfigFetch(hasCachedConfig: false), isTrue);
    });
  });

  group('loadServerConfig with a cache', () {
    test('resolves before the fetch answers, then saves the refresh', () async {
      final fetched = Completer<Map<String, dynamic>?>();
      final saved = <Map<String, dynamic>>[];

      final ready = loadServerConfig(
        hasCachedConfig: true,
        fetch: () => fetched.future,
        save: saved.add,
      );

      // The whole point: the answer does not depend on the network.
      expect(await ready, isTrue);
      expect(saved, isEmpty);

      fetched.complete({'hindiAnimeApi': 'https://api.example'});
      await Future<void>.delayed(Duration.zero);
      expect(saved, [
        {'hindiAnimeApi': 'https://api.example'}
      ]);
    });

    test('a refresh that fails every way leaves the cache untouched', () async {
      final saved = <Map<String, dynamic>>[];
      final errors = <Object>[];
      var calls = 0;

      final ready = loadServerConfig(
        hasCachedConfig: true,
        fetch: () {
          calls++;
          // Each attempt fails differently: a sync throw, an async throw, and
          // a read that never answers. None of them may reach save.
          switch (calls) {
            case 1:
              throw StateError('permission denied');
            case 2:
              return Future.error(const FormatException('garbage'));
            default:
              return neverAnswers();
          }
        },
        save: saved.add,
        onError: errors.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
      );

      expect(await ready, isTrue);
      await drainBackground();

      expect(saved, isEmpty);
      expect(calls, kServerConfigAttempts);
      expect(errors, hasLength(kServerConfigAttempts));
      expect(errors.last, isA<TimeoutException>());
    });

    test('an empty document does not overwrite a good cache', () async {
      final saved = <Map<String, dynamic>>[];

      await loadServerConfig(
        hasCachedConfig: true,
        fetch: () async => <String, dynamic>{},
        save: saved.add,
        backoffBase: tiny,
      );
      await drainBackground();

      expect(saved, isEmpty);
    });

    test('a read that answers after its timeout is still saved', () async {
      final late = Completer<Map<String, dynamic>?>();
      final saved = <Map<String, dynamic>>[];
      final errors = <Object>[];
      var calls = 0;

      await loadServerConfig(
        hasCachedConfig: true,
        fetch: () {
          calls++;
          // Only the first read ever answers, and only after it was timed
          // out; the retries hang. The late answer must not be thrown away.
          return calls == 1 ? late.future : neverAnswers();
        },
        save: saved.add,
        onError: errors.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
      );
      await drainBackground();
      expect(saved, isEmpty);
      expect(errors, everyElement(isA<TimeoutException>()));

      late.complete({'hindiAnimeApi': 'https://api.example'});
      await Future<void>.delayed(Duration.zero);
      expect(saved, [
        {'hindiAnimeApi': 'https://api.example'}
      ]);
    });

    test('a late read that then fails is contained, not an unhandled error',
        () async {
      final late = Completer<Map<String, dynamic>?>();
      final errors = <Object>[];

      await loadServerConfig(
        hasCachedConfig: true,
        fetch: () => late.future,
        save: (_) => fail('nothing to save'),
        onError: errors.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
        attempts: 1,
      );
      await drainBackground();
      expect(errors, [isA<TimeoutException>()]);

      late.completeError(StateError('client is offline'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, [isA<TimeoutException>(), isA<StateError>()]);
    });

    test('a save that rejects is contained, not an unhandled error', () async {
      final errors = <Object>[];

      final ready = loadServerConfig(
        hasCachedConfig: true,
        fetch: () async => {'hindiAnimeApi': 'https://api.example'},
        save: (_) => Future<void>.error(const FileSystemException()),
        onError: errors.add,
        backoffBase: tiny,
      );

      expect(await ready, isTrue);
      await drainBackground();
      expect(errors, everyElement(isA<FileSystemException>()));
      expect(errors, isNotEmpty);
    });
  });

  group('loadServerConfig without a cache', () {
    test('a read that never answers times out, retries, and does not throw',
        () async {
      final saved = <Map<String, dynamic>>[];
      final errors = <Object>[];
      var calls = 0;

      final result = await loadServerConfig(
        hasCachedConfig: false,
        fetch: () {
          calls++;
          return neverAnswers();
        },
        save: saved.add,
        onError: errors.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
      );

      expect(result, isFalse);
      expect(calls, kServerConfigAttempts);
      expect(errors, everyElement(isA<TimeoutException>()));
      expect(saved, isEmpty);
    });

    test('a read that answers after the last attempt gave up is still saved',
        () async {
      final late = Completer<Map<String, dynamic>?>();
      final saved = <Map<String, dynamic>>[];

      final result = await loadServerConfig(
        hasCachedConfig: false,
        fetch: () => late.future,
        save: saved.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
        attempts: 1,
      );
      // The splash has long since moved on with "no config"...
      expect(result, isFalse);
      expect(saved, isEmpty);

      // ...but the lazy readers re-check storage, so a late document still
      // turns this session into a working one.
      late.complete({'hindiAnimeApi': 'https://api.example'});
      await Future<void>.delayed(Duration.zero);
      expect(saved, [
        {'hindiAnimeApi': 'https://api.example'}
      ]);
    });

    test('a read that succeeds on a retry is saved and reported ready',
        () async {
      final saved = <Map<String, dynamic>>[];
      var calls = 0;

      final result = await loadServerConfig(
        hasCachedConfig: false,
        fetch: () async {
          calls++;
          if (calls == 1) throw StateError('unavailable');
          return {'hindiAnimeApi': 'https://api.example'};
        },
        save: saved.add,
        attemptTimeout: attemptTimeout,
        backoffBase: tiny,
      );

      expect(result, isTrue);
      expect(calls, 2);
      expect(saved, [
        {'hindiAnimeApi': 'https://api.example'}
      ]);
    });
  });
}
