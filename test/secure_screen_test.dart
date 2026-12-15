import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/secure_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(SecureScreen.channel, null);
    SecureScreen.enabled = false;
    SecureScreen.resetForTest();
  });

  test('the block is parked: nothing raises it as shipped', () {
    expect(SecureScreen.enabled, isFalse,
        reason: 'screen recording is allowed everywhere, player included');
  });

  test('disabled: a player page acquiring never touches the platform',
      () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SecureScreen.channel, (call) async {
      calls.add(call);
      return null;
    });
    SecureScreen.readConfiguredSecure = () => true; // config says block

    await SecureScreen.acquire();
    await SecureScreen.release();

    expect(calls, isEmpty);
    expect(SecureScreen.holders, 0);
  });

  test('apply sends setSecure with the given value', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(SecureScreen.channel, (call) async {
      calls.add(call);
      return null;
    });

    await SecureScreen.apply(false);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'setSecure');
    expect(calls.single.arguments, isFalse);
  });

  test('apply survives the platform side being absent', () async {
    // No handler registered: invokeMethod throws MissingPluginException, which
    // must never escape (iOS/web, or a hot restart racing the registration).
    await expectLater(SecureScreen.apply(true), completes);
  });

  group('acquire/release', () {
    late List<MethodCall> calls;
    setUp(() {
      calls = [];
      SecureScreen.resetForTest();
      SecureScreen.enabled = true;
      SecureScreen.readConfiguredSecure = () => true;
      messenger.setMockMethodCallHandler(SecureScreen.channel, (call) async {
        calls.add(call);
        return null;
      });
    });

    test('first acquire raises, last release clears', () async {
      await SecureScreen.acquire();
      expect(calls.map((c) => c.arguments), [true]);
      await SecureScreen.release();
      expect(calls.map((c) => c.arguments), [true, false]);
      expect(SecureScreen.holders, 0);
    });

    test('nested holders keep the flag up until the last one leaves', () async {
      await SecureScreen.acquire(); // watch page
      await SecureScreen.acquire(); // offline player pushed over it
      await SecureScreen.release(); // offline player closes
      expect(calls.map((c) => c.arguments), [true],
          reason: 'the page underneath is still a player');
      await SecureScreen.release();
      expect(calls.map((c) => c.arguments), [true, false]);
    });

    test('kill-switch off: acquire never raises, release still clears',
        () async {
      SecureScreen.readConfiguredSecure = () => false;
      await SecureScreen.acquire();
      expect(calls, isEmpty);
      await SecureScreen.release();
      expect(calls.map((c) => c.arguments), [false]);
    });

    test('release without a holder is a no-op', () async {
      await SecureScreen.release();
      expect(calls, isEmpty);
      expect(SecureScreen.holders, 0);
    });
  });
}
