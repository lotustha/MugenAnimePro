import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/adblock/ad_env.dart';
import 'package:suraj_anime/app/data/adblock/adblock_service.dart';

/// Records requests and answers from a script.
class _Wire implements AdblockTransport {
  final gets = <(String, Map<String, String>, String?)>[];
  final posts = <(String, Map<String, Object?>)>[];
  AdblockReply Function(String path, Map<String, String> q)? onGet;
  AdblockReply Function(String path, Map<String, Object?> body)? onPost;

  @override
  Future<AdblockReply> get(String path,
      {Map<String, String> query = const {}, String? ifNoneMatch}) async {
    gets.add((path, query, ifNoneMatch));
    return onGet?.call(path, query) ?? const AdblockReply(200, {});
  }

  @override
  Future<AdblockReply> post(String path, Map<String, Object?> body) async {
    posts.add((path, body));
    return onPost?.call(path, body) ??
        const AdblockReply(200, {'success': true});
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_adblock').path,
    );
    await GetStorage.init();
  });

  setUp(() async {
    Get.reset();
    await GetStorage().erase();
    AdEnvChannel.debugRead = () async => const AdEnv(
        dnsMode: 'hostname', dnsProvider: 'nextdns', networkType: 'wifi');
  });

  tearDown(() => AdEnvChannel.debugRead = null);

  AdblockService svc(_Wire w) => AdblockService(
        app: 'com.mugenstream.pro',
        transport: w,
        debugUid: () => 'uid1',
        debugVersion: '1.0.12',
      );

  group('event body', () {
    test('a failure carries the error, the env and never the phone\'s host',
        () {
      final body = adEventBody(
        e: AdEventRecord(
            format: 'rewarded',
            result: 'failed',
            errorCode: 2,
            errorDomain: 'com.google.android.gms.ads',
            errorMessage: 'Network Error ' * 20),
        env: const AdEnv(
            dnsMode: 'hostname', dnsProvider: 'nextdns', networkType: 'wifi'),
        app: 'com.mugenstream.pro',
        appVersion: '1.0.12',
        uid: 'u',
      );
      expect(body['app'], 'com.mugenstream.pro');
      expect(body['appVersion'], '1.0.12');
      expect(body['uid'], 'u');
      expect(body['format'], 'rewarded');
      expect(body['result'], 'failed');
      expect(body['errorCode'], 2);
      expect(body['errorDomain'], 'com.google.android.gms.ads');
      expect((body['errorMessage'] as String).length, 120);
      expect(body['privateDnsMode'], 'hostname');
      expect(body['privateDnsHost'], 'dns.nextdns.io');
      expect(body['privateDnsProvider'], 'nextdns');
      expect(body['networkType'], 'wifi');
      expect(body['internetOk'], isTrue);
    });

    test('success has no error fields; signed out has no uid; unknown DNS '
        'sends no host', () {
      final body = adEventBody(
        e: AdEventRecord(format: 'interstitial', result: 'loaded'),
        env: const AdEnv(
            dnsMode: 'hostname', dnsProvider: 'other', networkType: 'none'),
        app: 'a',
        appVersion: 'v',
      );
      expect(body.containsKey('uid'), isFalse);
      expect(body.containsKey('errorCode'), isFalse);
      expect(body.containsKey('errorMessage'), isFalse);
      expect(body.containsKey('privateDnsHost'), isFalse);
      expect(body['privateDnsProvider'], 'other');
      expect(body['internetOk'], isFalse);
    });
  });

  group('telemetry queue', () {
    test('events wait for a quiet spell, then go to /unlock/event', () {
      fakeAsync((clock) {
        final w = _Wire();
        final s = svc(w);
        s.recordAdEvent(AdEventRecord(format: 'rewarded', result: 'loaded'));
        s.recordAdEvent(AdEventRecord(
            format: 'rewarded', result: 'failed', errorCode: 3));
        clock.flushMicrotasks();
        expect(w.posts, isEmpty, reason: 'never on the UI path');
        clock.elapse(const Duration(seconds: 3));
        expect(w.posts.map((p) => p.$1), ['/unlock/event', '/unlock/event']);
        expect(w.posts.last.$2['errorCode'], 3);
        expect(w.posts.last.$2['uid'], 'uid1');
      });
    });

    test('a 429 drops the rest; nothing is retried', () {
      fakeAsync((clock) {
        final w = _Wire()
          ..onPost = (_, __) => const AdblockReply(429, {'success': false});
        final s = svc(w);
        for (var i = 0; i < 4; i++) {
          s.recordAdEvent(AdEventRecord(format: 'rewarded', result: 'loaded'));
        }
        clock.elapse(const Duration(seconds: 3));
        expect(w.posts, hasLength(1));
        clock.elapse(const Duration(minutes: 5));
        expect(w.posts, hasLength(1));
        expect(s.queued, 0);
      });
    });

    test('the queue is bounded', () {
      fakeAsync((clock) {
        final w = _Wire();
        final s = svc(w);
        for (var i = 0; i < 50; i++) {
          s.recordAdEvent(AdEventRecord(format: 'rewarded', result: 'loaded'));
          clock.flushMicrotasks();
        }
        expect(s.queued, 30);
        clock.elapse(const Duration(seconds: 3));
        expect(w.posts, hasLength(30));
      });
    });
  });

  group('config', () {
    test('fetched with the app, stored with its ETag, then 304 keeps it',
        () async {
      final w = _Wire()
        ..onGet = (_, __) => const AdblockReply(
            200,
            {
              'success': true,
              'ttlSeconds': 60,
              'screen': {
                'en': {'title': 'Server title'}
              },
              'fallback': {'enabled': false, 'minSeconds': 9},
            },
            etag: '"abc"');
      final s = svc(w)..onInit();
      await s.refreshConfig();
      expect(w.gets.single.$1, '/unlock/config');
      expect(w.gets.single.$2, {'app': 'com.mugenstream.pro'});
      expect(w.gets.single.$3, isNull);
      expect(s.config.value.textsFor('en').title, 'Server title');
      expect(s.config.value.fallbackEnabled, isFalse);

      // Fresh: no request.
      await s.refreshConfig();
      expect(w.gets, hasLength(1));

      // Forced: asks with the ETag; a 304 keeps what we have.
      w.onGet = (_, __) => const AdblockReply(304, null);
      await s.refreshConfig(force: true);
      expect(w.gets.last.$3, '"abc"');
      expect(s.config.value.textsFor('en').title, 'Server title');

      // A new instance reads the cache.
      final again = svc(_Wire())..onInit();
      expect(again.config.value.minSeconds, 9);
    });

    test('a non-JSON answer (nginx 404) keeps the defaults', () async {
      final w = _Wire()..onGet = (_, __) => const AdblockReply(404, null);
      final s = svc(w)..onInit();
      await s.refreshConfig();
      expect(s.config.value.textsFor('en').title,
          'Ads are blocked on your phone');
    });
  });

  group('house creatives', () {
    test('fallback: one creative; disabled or empty is null', () async {
      final w = _Wire()
        ..onGet = (_, q) => AdblockReply(200, {
              'success': true,
              'enabled': true,
              'minSeconds': 7,
              'creative': {
                'id': 4,
                'slot': 'unlock_fallback',
                'imageUrl': 'https://x/a.jpg',
                'ctaAction': 'vip'
              },
            });
      final s = svc(w)..onInit();
      final c = await s.fallbackCreative();
      expect(c?.id, 4);
      expect(w.gets.last.$2,
          {'app': 'com.mugenstream.pro', 'slot': 'unlock_fallback'});
      expect(s.fallbackSeconds, 7);

      w.onGet = (_, __) => const AdblockReply(
          200, {'success': true, 'enabled': false, 'creative': null});
      expect(await s.fallbackCreative(), isNull);
      w.onGet = (_, __) =>
          const AdblockReply(200, {'success': true, 'creative': null});
      expect(await s.fallbackCreative(), isNull);
    });

    test('no request at all when the config turns the fallback off',
        () async {
      final w = _Wire()
        ..onGet = (p, __) => p == '/unlock/config'
            ? const AdblockReply(200, {
                'fallback': {'enabled': false}
              })
            : const AdblockReply(200, {});
      final s = svc(w)..onInit();
      await s.refreshConfig();
      w.gets.clear();
      expect(await s.fallbackCreative(), isNull);
      expect(w.gets, isEmpty);
    });

    test('home_top is cached for 30 minutes', () async {
      final w = _Wire()
        ..onGet = (_, __) => const AdblockReply(200, {
              'success': true,
              'creatives': [
                {'id': 5, 'slot': 'home_top', 'imageUrl': 'https://x/b.jpg'},
                {'id': 6, 'slot': 'home_top', 'imageUrl': 'https://x/c.jpg'},
              ],
            });
      final s = svc(w)..onInit();
      expect((await s.homeTop()).map((c) => c.id), [5, 6]);
      expect((await s.homeTop()).map((c) => c.id), [5, 6]);
      expect(w.gets, hasLength(1));
    });

    test('events post the creative and slot; 410 drops it from the cache',
        () async {
      final w = _Wire()
        ..onGet = (_, __) => const AdblockReply(200, {
              'creatives': [
                {'id': 5, 'slot': 'home_top', 'imageUrl': 'https://x/b.jpg'},
                {'id': 6, 'slot': 'home_top', 'imageUrl': 'https://x/c.jpg'},
              ],
            });
      w.onPost = (_, b) => b['creativeId'] == 5
            ? const AdblockReply(410, {'success': false})
            : const AdblockReply(200, {'success': true});
      final s = svc(w)..onInit();
      final list = await s.homeTop();
      s.houseEvent(list.first, 'impression');
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(w.posts.single.$1, '/house/event');
      expect(w.posts.single.$2, {
        'app': 'com.mugenstream.pro',
        'creativeId': 5,
        'slot': 'home_top',
        'type': 'impression',
        'uid': 'uid1',
      });
      expect((await s.homeTop()).map((c) => c.id), [6]);
    });

    test('a dismissal is remembered and sends dismiss', () async {
      final w = _Wire()
        ..onGet = (_, __) => const AdblockReply(200, {
              'creatives': [
                {'id': 5, 'slot': 'home_top', 'imageUrl': 'https://x/b.jpg'},
              ],
            });
      final s = svc(w)..onInit();
      final c = (await s.homeTop()).single;
      s.dismiss(c);
      await Future<void>.delayed(Duration.zero);
      expect(s.dismissals().keys, [5]);
      expect(w.posts.single.$2['type'], 'dismiss');
    });
  });
}
