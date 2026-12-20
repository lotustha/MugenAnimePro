import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/watch_party_service.dart';
import 'package:suraj_anime/app/model/watch_party.dart';
import 'package:suraj_anime/app/modules/watch-party/controllers/watch_party_list_controller.dart';

/// Fails the first [failures] list calls, then answers with [answer].
class _FlakyFetch {
  int failures;
  final List<WatchParty> answer;
  int calls = 0;
  _FlakyFetch({required this.failures, required this.answer});

  Future<List<WatchParty>> call() async {
    calls++;
    if (failures-- > 0) throw WatchPartyException('Unknown account');
    return answer;
  }
}

const _party = WatchParty(
    id: 1,
    hostUid: 'h',
    title: 't',
    animeTitle: 'a',
    detailUrl: '/d',
    episodePath: '/e',
    posterUrl: '');

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.createTempSync('gs_party_list').path,
    );
    await GetStorage.init();
  });

  setUp(() async {
    Get.reset();
    await GetStorage().write('serverConfig', {'watchPartyEnabled': true});
  });

  // On a fake clock, not real timers. With a real 20 ms retry and a real
  // 60 ms wait, a stalled isolate (the full suite on a loaded machine) finds
  // both timers due in the same turn: the retry starts its fetch, the wait
  // ends before that fetch's answer is applied, and `parties` is still
  // empty. Here the retry has finished by the time `elapse` returns.
  test('first load that fails is retried once after the delay', () {
    fakeAsync((async) {
      final service = _FlakyFetch(failures: 1, answer: const [_party]);
      final controller = WatchPartyListController(fetch: service.call)
        ..firstLoadRetryDelay = const Duration(seconds: 4);

      controller.refreshParties();
      async.flushMicrotasks();
      expect(controller.parties, isEmpty);
      expect(service.calls, 1);

      async.elapse(const Duration(milliseconds: 3999));
      expect(service.calls, 1, reason: 'not before the delay is over');

      async.elapse(const Duration(milliseconds: 1));
      expect(service.calls, 2);
      expect(controller.parties.map((p) => p.id), [1]);
      expect(controller.loading.value, isFalse);
    });
  });

  test('only one retry: a second failure is left alone', () async {
    final service = _FlakyFetch(failures: 5, answer: const [_party]);
    final controller = WatchPartyListController(fetch: service.call)
      ..firstLoadRetryDelay = const Duration(milliseconds: 20);

    await controller.refreshParties();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(service.calls, 2);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(service.calls, 2, reason: 'no poll loop');
    expect(controller.parties, isEmpty);
  });

  test('a failed refresh with parties already on screen keeps them, no retry',
      () async {
    final service = _FlakyFetch(failures: 0, answer: const [_party]);
    final controller = WatchPartyListController(fetch: service.call)
      ..firstLoadRetryDelay = const Duration(milliseconds: 20);
    await controller.refreshParties();
    expect(controller.parties, hasLength(1));

    service.failures = 1;
    await controller.refreshParties();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(controller.parties, hasLength(1));
    expect(service.calls, 2);
  });

  test('loadedOnce: false until the first fetch ends, success or failure',
      () async {
    final ok = WatchPartyListController(
        fetch: _FlakyFetch(failures: 0, answer: const [_party]).call);
    expect(ok.loadedOnce, isFalse);
    await ok.refreshParties();
    expect(ok.loadedOnce, isTrue);

    final failing = WatchPartyListController(
        fetch: _FlakyFetch(failures: 5, answer: const []).call)
      ..firstLoadRetryDelay = const Duration(hours: 1);
    await failing.refreshParties();
    expect(failing.loadedOnce, isTrue,
        reason: 'a failed first fetch shows the empty card, not nothing');
  });
}
