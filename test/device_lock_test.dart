import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/device_lock');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  DeviceLock lockAnswering(Future<Object?> Function(MethodCall) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
    return DeviceLock(channel: channel, supported: true);
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('the channel name is the one the Android side registers', () {
    expect(DeviceLock.channelName, 'app/device_lock');
  });

  test('each native word maps to its result, and title/subtitle are sent',
      () async {
    const words = {
      'success': DeviceLockResult.success,
      'cancelled': DeviceLockResult.cancelled,
      'failed': DeviceLockResult.failed,
      'no_lock': DeviceLockResult.noLock,
      'unavailable': DeviceLockResult.unavailable,
    };
    for (final entry in words.entries) {
      final lock = lockAnswering((_) async => entry.key);
      expect(await lock.authenticate(title: 'T', subtitle: 'S'), entry.value);
    }
    expect(calls.last.method, 'authenticate');
    expect(calls.last.arguments, {'title': 'T', 'subtitle': 'S'});
  });

  test('anything that is not the word success never unlocks', () async {
    for (final Object? answer in [null, 'SUCCESS', 'ok', true, 1, '']) {
      final lock = lockAnswering((_) async => answer);
      expect(await lock.authenticate(title: 'T'), DeviceLockResult.unavailable,
          reason: '$answer');
    }
    final thrower =
        lockAnswering((_) async => throw PlatformException(code: 'x'));
    expect(
        await thrower.authenticate(title: 'T'), DeviceLockResult.unavailable);
  });

  test('no handler on the native side is unavailable, not a crash', () async {
    final lock = DeviceLock(channel: channel, supported: true);
    expect(await lock.authenticate(title: 'T'), DeviceLockResult.unavailable);
    expect(await lock.isDeviceSecure(), isFalse);
    expect(await lock.openSecuritySettings(), isFalse);
  });

  test('off Android nothing is asked', () async {
    lockAnswering((_) async => 'success');
    final lock = DeviceLock(channel: channel, supported: false);
    expect(await lock.authenticate(title: 'T'), DeviceLockResult.unavailable);
    expect(await lock.isDeviceSecure(), isFalse);
    expect(await lock.openSecuritySettings(), isFalse);
    expect(calls, isEmpty);
  });

  test('authenticate does not look at isDeviceSecure first', () async {
    final lock = lockAnswering((call) async =>
        call.method == 'authenticate' ? 'no_lock' : throw StateError('no'));
    expect(await lock.authenticate(title: 'T'), DeviceLockResult.noLock);
    expect(calls.map((c) => c.method), ['authenticate']);
  });

  test('isDeviceSecure and openSecuritySettings read the native bool',
      () async {
    final lock = lockAnswering((call) async => call.method == 'isDeviceSecure');
    expect(await lock.isDeviceSecure(), isTrue);
    expect(await lock.openSecuritySettings(), isFalse);
  });

  test('the app-wide instance can be replaced and put back', () {
    final fake = DeviceLock(channel: channel, supported: false);
    DeviceLock.debugInstance = fake;
    expect(DeviceLock.instance, same(fake));
    DeviceLock.debugInstance = null;
    expect(DeviceLock.instance, isNot(same(fake)));
  });

  group('a call in flight', () {
    test('is shared by a second call, and the next one asks again', () async {
      final gate = Completer<Object?>();
      final lock = lockAnswering((_) => gate.future);
      final first = lock.authenticate(title: 'T');
      final second = lock.authenticate(title: 'T');
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(1));
      gate.complete('success');
      expect(await first, DeviceLockResult.success);
      expect(await second, DeviceLockResult.success);

      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return 'cancelled';
      });
      expect(await lock.authenticate(title: 'T'), DeviceLockResult.cancelled);
      expect(calls, hasLength(2));
    });

    testWidgets('stops being shared after 5 s on screen with no answer',
        (tester) async {
      final answers = <Completer<Object?>>[];
      final lock = lockAnswering((_) {
        final c = Completer<Object?>();
        answers.add(c);
        return c.future;
      });
      expect(lock.stuckAfter, const Duration(seconds: 5));

      final first = lock.authenticate(title: 'T');
      await tester.pump(const Duration(seconds: 4));
      final shared = lock.authenticate(title: 'T');
      expect(shared, same(first));
      expect(calls, hasLength(1));

      await tester.pump(const Duration(seconds: 2));
      final later = lock.authenticate(title: 'T');
      expect(later, isNot(same(first)));
      await tester.pump();
      expect(calls, hasLength(2), reason: 'the new tap reached the phone');

      answers[1].complete('success');
      expect(await later, DeviceLockResult.success);
    });

    testWidgets(
        'a call the phone never answers is told cancelled, so whoever '
        'waits on it is free again', (tester) async {
      final answers = <Completer<Object?>>[];
      final lock = lockAnswering((_) {
        final c = Completer<Object?>();
        answers.add(c);
        return c.future;
      });

      DeviceLockResult? first;
      DeviceLockResult? shared;
      unawaited(lock.authenticate(title: 'T').then((r) => first = r));
      unawaited(lock.authenticate(title: 'T').then((r) => shared = r));
      await tester.pump(const Duration(seconds: 4));
      expect(first, isNull, reason: 'still within the wait');

      await tester.pump(const Duration(seconds: 2));
      expect(first, DeviceLockResult.cancelled);
      expect(shared, DeviceLockResult.cancelled);

      // The phone answers the dropped call after all: nobody hears it.
      answers[0].complete('success');
      await tester.pump();
      expect(first, DeviceLockResult.cancelled);

      // And the next call is a new one, with its own answer.
      final next = lock.authenticate(title: 'T');
      await tester.pump();
      expect(calls, hasLength(2));
      answers[1].complete('failed');
      expect(await next, DeviceLockResult.failed);
    });

    testWidgets('time spent on the confirm sheet does not count',
        (tester) async {
      addTearDown(() => tester.binding
          .handleAppLifecycleStateChanged(AppLifecycleState.resumed));
      final gate = Completer<Object?>();
      final lock = lockAnswering((_) => gate.future);

      final first = lock.authenticate(title: 'T');
      await tester.pump(const Duration(seconds: 1));
      // The system sheet is up: the app is no longer `resumed`.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump(const Duration(minutes: 2));
      expect(lock.authenticate(title: 'T'), same(first));

      // Back on screen: the clock starts again from zero.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(seconds: 4));
      expect(lock.authenticate(title: 'T'), same(first));
      await tester.pump(const Duration(seconds: 2));
      expect(lock.authenticate(title: 'T'), isNot(same(first)));
      await tester.pump();
      expect(calls, hasLength(2));
      expect(await first, DeviceLockResult.cancelled);
      gate.complete('cancelled');
    });

    testWidgets('an answer in time leaves no timer behind', (tester) async {
      final lock = lockAnswering((_) async => 'success');
      expect(await lock.authenticate(title: 'T'), DeviceLockResult.success);
      // A pending timer here would fail the test when it ends.
    });
  });
}
