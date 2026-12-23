import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/data/adult_mode_actions.dart';
import 'package:suraj_anime/app/data/manga/manga_adult.dart';
import 'package:suraj_anime/app/modules/onboarding/controllers/onboarding_controller.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/utils/device_lock.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';

import 'support/fake_device_lock.dart';
import 'support/storage_probe.dart';

AdultMode memoryMode(Map<String, Object?> box) => AdultMode(
      read: (k) => box[k],
      write: (k, v) => box[k] = v,
    );

/// What each answer of the phone's lock must come out as.
const Map<DeviceLockResult, AdultUnlockOutcome> _outcomes = {
  DeviceLockResult.success: AdultUnlockOutcome.unlocked,
  DeviceLockResult.cancelled: AdultUnlockOutcome.cancelled,
  DeviceLockResult.failed: AdultUnlockOutcome.failed,
  DeviceLockResult.noLock: AdultUnlockOutcome.noLock,
  DeviceLockResult.unavailable: AdultUnlockOutcome.unavailable,
};

void main() {
  setUpAll(() async {
    useTempStorageDir('gs_adult_unlock');
    await GetStorage.init();
  });

  group('turning 18+ mode on asks the phone first', () {
    late GetStorage box;
    late Map<String, Object?> flags;
    late AdultMode mode;

    setUp(() async {
      box = GetStorage();
      await box.erase();
      flags = {};
      mode = memoryMode(flags);
      for (final key in kAdultFilteredCacheKeys) {
        await box.write(key, ['old']);
      }
    });

    for (final entry in _outcomes.entries) {
      final result = entry.key;
      final unlocked = result == DeviceLockResult.success;

      for (final answered in [false, true]) {
        test('the phone says ${result.name}, answered: $answered', () async {
          var prompts = 0;
          final outcome = await unlockAdultMode(
            answered: answered,
            mode: mode,
            box: box,
            home: () => null,
            unlock: () async {
              prompts++;
              return result;
            },
          );
          expect(outcome, entry.value);
          expect(prompts, 1);
          expect(mode.isOn, unlocked);
          expect(flags[kAdultModeKey], unlocked ? true : isNot(true),
              reason: 'only success is ever stored as ON');
          expect(flags[kAdultModeAskedKey], answered ? true : isNull,
              reason: 'an answered question never comes back, '
                  'whatever the phone said');
          for (final key in kAdultFilteredCacheKeys) {
            expect(box.hasData(key), !unlocked,
                reason: 'the old lists go only when the mode changed: $key');
          }
        });

        test('applyAdultMode(true): ${result.name}, answered: $answered',
            () async {
          final changed = await applyAdultMode(
            true,
            answered: answered,
            mode: mode,
            box: box,
            home: () => null,
            unlock: () async => result,
          );
          expect(changed, unlocked);
          expect(mode.isOn, unlocked);
          expect(flags[kAdultModeAskedKey], answered ? true : isNull);
        });
      }
    }

    test('already on: no prompt, the answer is still recorded', () async {
      flags[kAdultModeKey] = true;
      mode = memoryMode(flags);
      var prompts = 0;
      Future<DeviceLockResult> unlock() async {
        prompts++;
        return DeviceLockResult.cancelled;
      }

      expect(
          await unlockAdultMode(
              answered: true, mode: mode, box: box, unlock: unlock),
          AdultUnlockOutcome.alreadyOn);
      expect(
          await applyAdultMode(true, mode: mode, box: box, unlock: unlock),
          isFalse,
          reason: 'nothing changed');
      expect(prompts, 0);
      expect(mode.isOn, isTrue);
      expect(flags[kAdultModeAskedKey], true);
      for (final key in kAdultFilteredCacheKeys) {
        expect(box.read(key), ['old'], reason: key);
      }
    });

    test('a prompt that throws leaves the mode off', () async {
      final outcome = await unlockAdultMode(
        answered: true,
        mode: mode,
        box: box,
        home: () => null,
        unlock: () async => throw StateError('no channel'),
      );
      expect(outcome, AdultUnlockOutcome.unavailable);
      expect(mode.isOn, isFalse);
      expect(flags[kAdultModeAskedKey], true);
    });

    test('the flag is stored the moment the phone confirms', () async {
      final confirmed = Completer<DeviceLockResult>();
      final listsDropped = Completer<void>();
      final pending = unlockAdultMode(
        mode: mode,
        box: box,
        home: () {
          // Reached only after the cached lists are gone: later than the
          // flag, which a page waiting on the mode must not wait for.
          if (!listsDropped.isCompleted) listsDropped.complete();
          return null;
        },
        unlock: () => confirmed.future,
      );
      await pumpEventQueue();
      expect(mode.isOn, isFalse, reason: 'not before the phone answers');
      confirmed.complete(DeviceLockResult.success);
      await Future<void>.delayed(Duration.zero);
      expect(flags[kAdultModeKey], true);
      expect(mode.enabled.value, isTrue);
      await pending;
      expect(listsDropped.isCompleted, isTrue);
    });

    test('with no seam the phone is asked through DeviceLock, in words',
        () async {
      final lock = FakeDeviceLock(DeviceLockResult.cancelled);
      DeviceLock.debugInstance = lock;
      addTearDown(() => DeviceLock.debugInstance = null);
      expect(await unlockAdultMode(mode: mode, box: box),
          AdultUnlockOutcome.cancelled);
      expect(lock.prompts, 1);
      expect(lock.lastTitle, 'Unlock 18+ mode');
      expect(lock.lastSubtitle, "Confirm it's you to show 18+ titles");
    });

    test('turning OFF never asks the phone', () async {
      flags[kAdultModeKey] = true;
      mode = memoryMode(flags);
      var prompts = 0;
      final changed = await applyAdultMode(
        false,
        answered: true,
        mode: mode,
        box: box,
        home: () => null,
        unlock: () async {
          prompts++;
          return DeviceLockResult.failed;
        },
      );
      expect(changed, isTrue);
      expect(prompts, 0);
      expect(mode.isOn, isFalse);
      expect(flags[kAdultModeKey], false);
      expect(flags[kAdultModeAskedKey], true);
    });
  });

  group('AdultMode itself cannot be switched on without the phone', () {
    test('turnOnWith stores ON for success and for nothing else', () async {
      for (final result in DeviceLockResult.values) {
        final flags = <String, Object?>{};
        final mode = memoryMode(flags);
        expect(await mode.turnOnWith(() async => result), result);
        expect(mode.isOn, result == DeviceLockResult.success);
        expect(flags.containsKey(kAdultModeKey),
            result == DeviceLockResult.success);
      }
    });

    test('turnOff and markAsked are the only other writes', () {
      final flags = <String, Object?>{kAdultModeKey: true};
      final mode = memoryMode(flags);
      mode.turnOff();
      expect(flags[kAdultModeKey], false);
      expect(flags.containsKey(kAdultModeAskedKey), isFalse);
      mode.markAsked();
      expect(mode.asked, isTrue);
      expect(mode.isOn, isFalse);
    });

    // The raw setters stay for tests only; the analyzer rejects them in lib/
    // (invalid_use_of_visible_for_testing_member). This reads the sources so
    // a slip also fails here, where it names the file.
    test('no app code writes the flag ON by another road', () {
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(files.length, greaterThan(100), reason: 'run from the repo root');

      String rel(File f) => f.path.replaceAll('\\', '/');
      const flagFile = 'lib/app/utils/adult_mode.dart';
      const actionsFile = 'lib/app/data/adult_mode_actions.dart';

      final rawSetter = RegExp(r'\.(setEnabled|answer)\(');
      // Every spelling of a write to an Rx: an assignment (plain or
      // compound), a call with the new value, toggle, trigger, update.
      final rxWrite = RegExp(r'\benabled\s*(\(|\.\s*(value\s*[|^&]?=(?!=)|'
          r'(toggle|trigger|call|update|refresh|firstRebuild)\b))');
      final keyWrite = RegExp('write\\(\\s*(kAdultModeKey|[\'"]adultModeEnabled)');
      final offenders = <String>[];
      for (final file in files) {
        final path = rel(file);
        final text = file.readAsStringSync();
        if (path != flagFile && keyWrite.hasMatch(text)) {
          offenders.add('$path writes the storage key itself');
        }
        if (!text.contains('AdultMode')) continue;
        if (path != flagFile && path != actionsFile) {
          if (text.contains('turnOnWith(')) {
            offenders.add('$path calls turnOnWith');
          }
        }
        if (path != flagFile) {
          if (rawSetter.hasMatch(text)) {
            offenders.add('$path calls a test-only setter');
          }
          if (rxWrite.hasMatch(text)) {
            offenders.add('$path writes the flag itself');
          }
        }
      }
      expect(offenders, isEmpty);

      // The scan itself catches each spelling.
      for (final write in [
        'AdultMode.instance.enabled.value = true',
        'mode.enabled.value |= true',
        'mode.enabled(true)',
        'mode.enabled.toggle()',
        'mode.enabled.trigger(true)',
        'mode.enabled.call(true)',
      ]) {
        expect(rxWrite.hasMatch(write), isTrue, reason: write);
      }
      for (final read in [
        'final on = mode.enabled.value;',
        'if (mode.enabled.value == true) {}',
        'ever<bool>(mode.enabled, (on) {})',
      ]) {
        expect(rxWrite.hasMatch(read), isFalse, reason: read);
      }

      final flagSource = File(flagFile).readAsStringSync();
      // Outside its own file the flag is a view with no setter: the Rx that
      // can be written is private to the file.
      expect(flagSource, contains('final RxBool _enabled = false.obs;'));
      expect(flagSource,
          contains('late final AdultModeFlag enabled = AdultModeFlag._('));
      expect(flagSource, isNot(contains('RxBool get enabled')));
      for (final setter in ['void setEnabled(bool on)', 'void answer(bool on)']) {
        final at = flagSource.indexOf(setter);
        expect(at, greaterThan(0), reason: setter);
        expect(
            flagSource.substring(0, at).trimRight().endsWith('@visibleForTesting'),
            isTrue,
            reason: '$setter must stay test-only');
      }
    });
  });

  group('requestAdultModeOn', () {
    late Map<String, Object?> flags;
    late FakeDeviceLock lock;

    setUp(() {
      flags = {};
      AdultMode.debugInstance = memoryMode(flags);
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
    });
    tearDown(() {
      AdultMode.debugInstance = null;
      DeviceLock.debugInstance = null;
      Get.reset();
    });

    Future<BuildContext> pumpHost(WidgetTester tester,
        {Size size = const Size(360, 800), double textScale = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(GetMaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('page'));
        }),
      ));
      return ctx;
    }

    Future<void> letNoticesGo(WidgetTester tester) =>
        tester.pumpAndSettle(const Duration(seconds: 7));

    testWidgets('success: the mode is on, the notice says so', (tester) async {
      final ctx = await pumpHost(tester);
      final asking = requestAdultModeOn(ctx);
      await tester.pump();
      await tester.pump();
      expect(await asking, isTrue);
      expect(flags[kAdultModeKey], true);
      expect(flags[kAdultModeAskedKey], true);
      expect(find.text('18+ mode on'), findsOneWidget);
      expect(lock.prompts, 1);
      expect(lock.lastTitle, kAdultUnlockPromptTitle);
      expect(lock.lastSubtitle, kAdultUnlockPromptSubtitle);
      await letNoticesGo(tester);
    });

    testWidgets('cancelled: nothing is said and nothing changes',
        (tester) async {
      lock.answer = DeviceLockResult.cancelled;
      final ctx = await pumpHost(tester);
      final asking = requestAdultModeOn(ctx);
      await tester.pump();
      await tester.pump();
      expect(await asking, isFalse);
      expect(AdultMode.instance.isOn, isFalse);
      expect(flags[kAdultModeAskedKey], true,
          reason: 'the question was answered; it must not come back');
      expect(find.text('18+ mode on'), findsNothing);
      expect(find.text(kAdultNoLockTitle), findsNothing);
      expect(find.text(kAdultUnlockFailedTitle), findsNothing);
      expect(find.text(kAdultUnlockUnavailableTitle), findsNothing);
      await letNoticesGo(tester);
    });

    testWidgets('failed: a notice says the mode stays off', (tester) async {
      lock.answer = DeviceLockResult.failed;
      final ctx = await pumpHost(tester);
      final asking = requestAdultModeOn(ctx);
      await tester.pump();
      await tester.pump();
      expect(await asking, isFalse);
      expect(AdultMode.instance.isOn, isFalse);
      expect(
          '$kAdultUnlockFailedTitle. $kAdultUnlockFailedMessage',
          "Could not confirm it's you. 18+ mode stays off.");
      expect(find.text(kAdultUnlockFailedTitle), findsOneWidget);
      expect(find.text(kAdultUnlockFailedMessage), findsOneWidget);
      expect(find.text('18+ mode on'), findsNothing);
      await letNoticesGo(tester);
    });

    testWidgets('unavailable: a notice asks to try again', (tester) async {
      lock.answer = DeviceLockResult.unavailable;
      final ctx = await pumpHost(tester);
      final asking = requestAdultModeOn(ctx);
      await tester.pump();
      await tester.pump();
      expect(await asking, isFalse);
      expect(AdultMode.instance.isOn, isFalse);
      expect(
          '$kAdultUnlockUnavailableTitle. $kAdultUnlockUnavailableMessage',
          "Could not check this phone's lock. Try again.");
      expect(find.text(kAdultUnlockUnavailableTitle), findsOneWidget);
      expect(find.text(kAdultUnlockUnavailableMessage), findsOneWidget);
      await letNoticesGo(tester);
    });

    testWidgets('already on: true at once, no prompt, no notice',
        (tester) async {
      flags[kAdultModeKey] = true;
      AdultMode.debugInstance = memoryMode(flags);
      final ctx = await pumpHost(tester);
      expect(await requestAdultModeOn(ctx), isTrue);
      await tester.pump();
      expect(lock.prompts, 0);
      expect(find.text('18+ mode on'), findsNothing);
    });

    testWidgets('answered: false leaves the one-time question for later',
        (tester) async {
      lock.answer = DeviceLockResult.cancelled;
      final ctx = await pumpHost(tester);
      final asking = requestAdultModeOn(ctx, answered: false);
      await tester.pump();
      expect(await asking, isFalse);
      expect(flags.containsKey(kAdultModeAskedKey), isFalse);
    });

    testWidgets('with no page to draw on it still answers', (tester) async {
      lock.answer = DeviceLockResult.noLock;
      expect(await requestAdultModeOn(null), isFalse);
      lock.answer = DeviceLockResult.failed;
      expect(await requestAdultModeOn(null), isFalse);
      lock.answer = DeviceLockResult.success;
      expect(await requestAdultModeOn(null), isTrue);
      expect(AdultMode.instance.isOn, isTrue);
    });

    group('no screen lock on the phone', () {
      setUp(() => lock.answer = DeviceLockResult.noLock);

      testWidgets('explains, and Not now closes with the mode off',
          (tester) async {
        final ctx = await pumpHost(tester);
        final asking = requestAdultModeOn(ctx);
        await tester.pumpAndSettle();
        expect(find.text('Set a screen lock first'), findsOneWidget);
        expect(
            find.text("18+ mode is unlocked with this phone's fingerprint, "
                'face, PIN, pattern or password. Set one in your phone\'s '
                'security settings, then turn 18+ mode on again.'),
            findsOneWidget);
        expect(find.text('Open security settings'), findsOneWidget);
        expect(find.text('Not now'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(await asking, isFalse);
        expect(find.text(kAdultNoLockTitle), findsNothing);
        expect(lock.settingsOpened, 0);
        expect(AdultMode.instance.isOn, isFalse);
        expect(flags[kAdultModeAskedKey], true);
        expect(find.text('18+ mode on'), findsNothing);
      });

      testWidgets('Open security settings opens them and closes the sheet',
          (tester) async {
        final ctx = await pumpHost(tester);
        final asking = requestAdultModeOn(ctx);
        await tester.pumpAndSettle();
        await tester.tap(find.text(kAdultNoLockSettingsLabel));
        await tester.pumpAndSettle();
        expect(await asking, isFalse);
        expect(lock.settingsOpened, 1);
        expect(find.text(kAdultNoLockTitle), findsNothing);
        expect(AdultMode.instance.isOn, isFalse,
            reason: 'setting a lock does not turn the mode on by itself');
        expect(lock.prompts, 1);
      });

      testWidgets('a swipe or a tap outside is Not now', (tester) async {
        final ctx = await pumpHost(tester);
        final asking = requestAdultModeOn(ctx);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(180, 20));
        await tester.pumpAndSettle();
        expect(await asking, isFalse);
        expect(lock.settingsOpened, 0);
      });

      testWidgets('is drawn on the app when the caller\'s page is gone',
          (tester) async {
        await pumpHost(tester);
        final asking = requestAdultModeOn(null);
        await tester.pumpAndSettle();
        expect(find.text(kAdultNoLockTitle), findsOneWidget);
        await tester.tap(find.text(kAdultNoLockLaterLabel));
        await tester.pumpAndSettle();
        expect(await asking, isFalse);
      });

      testWidgets('both buttons are 44 px targets with spoken labels',
          (tester) async {
        final handle = tester.ensureSemantics();
        final ctx = await pumpHost(tester);
        unawaited(requestAdultModeOn(ctx));
        await tester.pumpAndSettle();
        for (final key in [
          AdultLockedSheet.primaryKey,
          AdultLockedSheet.secondaryKey,
        ]) {
          expect(tester.getSize(find.byKey(key)).height,
              greaterThanOrEqualTo(44));
        }
        expect(find.bySemanticsLabel(kAdultNoLockSettingsLabel), findsOneWidget);
        expect(find.bySemanticsLabel(kAdultNoLockLaterLabel), findsOneWidget);
        expect(
            tester.getSemantics(find.text(kAdultNoLockTitle)),
            matchesSemantics(label: kAdultNoLockTitle, isHeader: true));
        handle.dispose();
      });

      testWidgets('small screen, large text: nothing overflows',
          (tester) async {
        final ctx = await pumpHost(tester,
            size: const Size(320, 480), textScale: 2);
        unawaited(requestAdultModeOn(ctx));
        await tester.pumpAndSettle();
        expect(find.text(kAdultNoLockTitle), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  });

  group('the locked sheet', () {
    tearDown(Get.reset);

    testWidgets('answers true for its button, false for Not now',
        (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ));
      Future<bool> open() => showAdultLockedSheet(
            ctx,
            title: 'This title is 18+',
            body: 'Turn on 18+ mode to watch it.',
            primaryLabel: 'Unlock 18+',
            primaryIcon: Icons.lock_open_rounded,
          );

      var answer = open();
      await tester.pumpAndSettle();
      expect(find.text('This title is 18+'), findsOneWidget);
      expect(find.text('Turn on 18+ mode to watch it.'), findsOneWidget);
      await tester.tap(find.byKey(AdultLockedSheet.primaryKey));
      await tester.pumpAndSettle();
      expect(await answer, isTrue);

      answer = open();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AdultLockedSheet.secondaryKey));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });
  });

  group('the Settings switch', () {
    late Map<String, Object?> flags;
    late FakeDeviceLock lock;

    setUp(() {
      flags = {};
      AdultMode.debugInstance = memoryMode(flags);
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
    });
    tearDown(() {
      AdultMode.debugInstance = null;
      DeviceLock.debugInstance = null;
      Get.reset();
    });

    Future<void> pumpRow(WidgetTester tester) => tester.pumpWidget(
        const GetMaterialApp(home: Scaffold(body: AdultModeRow())));

    bool switchOn(WidgetTester tester) =>
        tester.widget<Switch>(find.byType(Switch)).value;

    testWidgets('stays off and says nothing while the phone is asking',
        (tester) async {
      lock.hold = Completer<void>();
      await pumpRow(tester);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(lock.prompts, 1);
      expect(switchOn(tester), isFalse);
      expect(flags[kAdultModeKey], isNot(true));
      expect(find.text('18+ mode on'), findsNothing);

      // A second tap while the prompt is up does not ask twice.
      await tester.tap(find.text('18+ mode'));
      await tester.pump();
      expect(lock.prompts, 1);

      lock.hold!.complete();
      await tester.pump();
      await tester.pump();
      expect(switchOn(tester), isTrue);
      expect(flags[kAdultModeKey], true);
      expect(flags[kAdultModeAskedKey], true);
      expect(find.text('18+ mode on'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    for (final refusal in [
      DeviceLockResult.cancelled,
      DeviceLockResult.failed,
      DeviceLockResult.unavailable,
      DeviceLockResult.noLock,
    ]) {
      testWidgets('does not flip when the phone says ${refusal.name}',
          (tester) async {
        lock.answer = refusal;
        await pumpRow(tester);
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(lock.prompts, 1);
        expect(switchOn(tester), isFalse);
        expect(flags[kAdultModeKey], isNot(true));
        expect(find.text('18+ mode on'), findsNothing);
        expect(find.text(kAdultNoLockTitle),
            refusal == DeviceLockResult.noLock ? findsOneWidget : findsNothing);
        if (refusal == DeviceLockResult.noLock) {
          await tester.tap(find.text(kAdultNoLockLaterLabel));
        }
        await tester.pumpAndSettle(const Duration(seconds: 7));

        // And it can be tried again.
        lock.answer = DeviceLockResult.success;
        await tester.tap(find.byType(Switch));
        await tester.pump();
        await tester.pump();
        expect(lock.prompts, 2);
        expect(switchOn(tester), isTrue);
        await tester.pumpAndSettle(const Duration(seconds: 3));
      });
    }

    testWidgets('turning off needs no prompt', (tester) async {
      flags[kAdultModeKey] = true;
      AdultMode.debugInstance = memoryMode(flags);
      await pumpRow(tester);
      expect(switchOn(tester), isTrue);
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(lock.prompts, 0);
      expect(switchOn(tester), isFalse);
      expect(flags[kAdultModeKey], false);
      expect(find.text('18+ mode off'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });
  });

  // The phone's lock over a channel that takes each call and never answers
  // it: an OEM prompt that does not call back. The real DeviceLock answers
  // such a call "cancelled" after 5 s on screen, which is what frees the
  // control that started it.
  group('a prompt the phone never answers', () {
    const channel = MethodChannel('test/device_lock_stuck');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map<String, Object?> flags;
    late List<Completer<Object?>> prompts;

    setUp(() {
      flags = {};
      AdultMode.debugInstance = memoryMode(flags);
      prompts = [];
      messenger.setMockMethodCallHandler(channel, (call) {
        final answer = Completer<Object?>();
        prompts.add(answer);
        return answer.future;
      });
      DeviceLock.debugInstance = DeviceLock(channel: channel, supported: true);
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      AdultMode.debugInstance = null;
      DeviceLock.debugInstance = null;
      Get.reset();
    });

    testWidgets('the Settings switch can be tapped again, and reaches the phone',
        (tester) async {
      await tester.pumpWidget(
          const GetMaterialApp(home: Scaffold(body: AdultModeRow())));
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(prompts, hasLength(1));
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(prompts, hasLength(1), reason: 'still the same prompt');

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(prompts, hasLength(2), reason: 'the switch is not stuck');
      expect(flags[kAdultModeKey], isNot(true));

      // The dropped prompt answering late unlocks nothing; the new one does.
      prompts[0].complete('success');
      await tester.pump();
      expect(flags[kAdultModeKey], isNot(true));
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
      prompts[1].complete('success');
      await tester.pump();
      await tester.pump();
      expect(flags[kAdultModeKey], true);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      await tester.pumpAndSettle(const Duration(seconds: 7));
    });

    testWidgets('the locked panel\'s button comes out of "busy" and asks again',
        (tester) async {
      await tester.pumpWidget(const GetMaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: AdultLockedPanel()))));
      final button = find.byKey(AdultLockedPanel.unlockKey);
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(prompts, hasLength(1));
      await tester.tap(button, warnIfMissed: false);
      await tester.pump();
      expect(prompts, hasLength(1));

      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.tap(button);
      await tester.pump();
      expect(prompts, hasLength(2));
      expect(flags[kAdultModeKey], isNot(true));

      prompts[1].complete('cancelled');
      await tester.pump();
      await tester.pump();
    });
  });

  group('the one-time question on home', () {
    late Map<String, Object?> flags;
    late FakeDeviceLock lock;

    setUp(() {
      flags = {};
      AdultMode.debugInstance = memoryMode(flags);
      lock = FakeDeviceLock(DeviceLockResult.success);
      DeviceLock.debugInstance = lock;
    });
    tearDown(() {
      AdultMode.debugInstance = null;
      DeviceLock.debugInstance = null;
      Get.reset();
    });

    Future<BuildContext> pumpHome(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext ctx;
      await tester.pumpWidget(GetMaterialApp(
        home: Builder(builder: (c) {
          ctx = c;
          return const Scaffold();
        }),
      ));
      return ctx;
    }

    Future<void> answerYes(WidgetTester tester) async {
      await tester.tap(find.text(kAdultModeYesLabel));
      await tester.pump();
      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
    }

    testWidgets('says that turning it on asks for the screen lock',
        (tester) async {
      final ctx = await pumpHome(tester);
      unawaited(maybeAskAdultModeOnce(ctx));
      await tester.pumpAndSettle();
      expect(kAdultModeExplainer,
          endsWith("Turning it on asks for this phone's screen lock."));
      expect(find.text(kAdultModeExplainer), findsOneWidget);
    });

    testWidgets('Yes, and the phone confirms: the mode is on', (tester) async {
      final ctx = await pumpHome(tester);
      final asking = maybeAskAdultModeOnce(ctx);
      await tester.pumpAndSettle();
      expect(lock.prompts, 0, reason: 'not before Yes');
      await answerYes(tester);
      await asking;
      expect(lock.prompts, 1);
      expect(flags[kAdultModeKey], true);
      expect(flags[kAdultModeAskedKey], true);
      expect(find.text('18+ mode on'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    for (final refusal in [
      DeviceLockResult.cancelled,
      DeviceLockResult.failed,
      DeviceLockResult.unavailable,
      DeviceLockResult.noLock,
    ]) {
      testWidgets(
          'Yes, but the phone says ${refusal.name}: off, and never asked again',
          (tester) async {
        lock.answer = refusal;
        final ctx = await pumpHome(tester);
        final asking = maybeAskAdultModeOnce(ctx);
        await tester.pumpAndSettle();
        await answerYes(tester);
        if (refusal == DeviceLockResult.noLock) {
          expect(find.text(kAdultNoLockTitle), findsOneWidget);
          await tester.tap(find.text(kAdultNoLockLaterLabel));
          await tester.pumpAndSettle();
        }
        await asking;
        expect(lock.prompts, 1);
        expect(flags[kAdultModeKey], isNot(true));
        expect(AdultMode.instance.isOn, isFalse);
        expect(flags[kAdultModeAskedKey], true);
        expect(find.text('18+ mode on'), findsNothing);
        await tester.pumpAndSettle(const Duration(seconds: 7));

        final again = maybeAskAdultModeOnce(ctx);
        await tester.pumpAndSettle();
        await again;
        expect(find.text(kAdultModeQuestion), findsNothing);
        expect(lock.prompts, 1);
      });
    }

    testWidgets('No never reaches the phone', (tester) async {
      final ctx = await pumpHome(tester);
      final asking = maybeAskAdultModeOnce(ctx);
      await tester.pumpAndSettle();
      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
      await asking;
      expect(lock.prompts, 0);
      expect(flags[kAdultModeKey], false);
      expect(flags[kAdultModeAskedKey], true);
    });
  });

  group('onboarding', () {
    tearDown(Get.reset);

    OnboardingController controller(
      Map<String, Object?> flags, {
      required bool? answer,
      DeviceLockResult? phone,
    }) =>
        OnboardingController(
          adultMode: memoryMode(flags),
          askAdultMode: () async => answer,
          unlock: phone == null ? null : () async => phone,
        );

    test('Yes and the phone confirms: on, and marked asked', () async {
      final flags = <String, Object?>{};
      final c =
          controller(flags, answer: true, phone: DeviceLockResult.success);
      await c.askAdultModeIfNeeded();
      expect(flags[kAdultModeKey], true);
      expect(flags[kAdultModeAskedKey], true);
      c.pageController.dispose();
    });

    for (final refusal in [
      DeviceLockResult.cancelled,
      DeviceLockResult.failed,
      DeviceLockResult.unavailable,
      DeviceLockResult.noLock,
    ]) {
      test('Yes but the phone says ${refusal.name}: off, and marked asked',
          () async {
        final flags = <String, Object?>{};
        final c = controller(flags, answer: true, phone: refusal);
        await c.askAdultModeIfNeeded();
        expect(flags[kAdultModeKey], isNot(true));
        expect(flags[kAdultModeAskedKey], true);
        c.pageController.dispose();
      });
    }

    test('Yes with no phone lock to ask (no seam): stays off', () async {
      // The real DeviceLock has no handler behind it here: unavailable.
      final flags = <String, Object?>{};
      final c = controller(flags, answer: true);
      await c.askAdultModeIfNeeded();
      expect(flags[kAdultModeKey], isNot(true));
      expect(flags[kAdultModeAskedKey], true);
      c.pageController.dispose();
    });

    test('No never asks the phone', () async {
      final flags = <String, Object?>{};
      var prompts = 0;
      final c = OnboardingController(
        adultMode: memoryMode(flags),
        askAdultMode: () async => false,
        unlock: () async {
          prompts++;
          return DeviceLockResult.success;
        },
      );
      await c.askAdultModeIfNeeded();
      expect(prompts, 0);
      expect(flags[kAdultModeKey], false);
      expect(flags[kAdultModeAskedKey], true);
      c.pageController.dispose();
    });

    Future<void> pumpOnboarding(
        WidgetTester tester, OnboardingController c) async {
      Get.put<OnboardingController>(c);
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/onboarding',
        getPages: [
          GetPage(
            name: '/onboarding',
            page: () => Scaffold(
              body: TextButton(
                onPressed: c.completeOnboarding,
                child: const Text('Get started'),
              ),
            ),
          ),
          GetPage(
            name: '/login',
            page: () => const Scaffold(body: Text('sign-in page')),
          ),
        ],
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('a refused unlock still goes on to sign-in, mode off',
        (tester) async {
      unawaited(GetStorage().remove('onboardingCompleted'));
      final flags = <String, Object?>{};
      final c =
          controller(flags, answer: true, phone: DeviceLockResult.cancelled);
      await pumpOnboarding(tester, c);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(find.text('sign-in page'), findsOneWidget);
      expect(GetStorage().read('onboardingCompleted'), true);
      expect(flags[kAdultModeKey], isNot(true));
      expect(flags[kAdultModeAskedKey], true);
    });

    testWidgets('Yes and a confirmed unlock: sign-in opens with the mode on',
        (tester) async {
      unawaited(GetStorage().remove('onboardingCompleted'));
      final flags = <String, Object?>{};
      final c =
          controller(flags, answer: true, phone: DeviceLockResult.success);
      await pumpOnboarding(tester, c);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(find.text('sign-in page'), findsOneWidget);
      expect(flags[kAdultModeKey], true);
      await tester.pumpAndSettle(const Duration(seconds: 3));
    });

    testWidgets('a second tap while the phone is asking does not ask twice',
        (tester) async {
      unawaited(GetStorage().remove('onboardingCompleted'));
      final flags = <String, Object?>{};
      final phone = Completer<DeviceLockResult>();
      var prompts = 0;
      final c = OnboardingController(
        adultMode: memoryMode(flags),
        askAdultMode: () async => true,
        unlock: () {
          prompts++;
          return phone.future;
        },
      );
      await pumpOnboarding(tester, c);
      await tester.tap(find.text('Get started'));
      await tester.pump();
      await tester.tap(find.text('Get started'));
      await tester.pump();
      expect(prompts, 1);
      expect(find.text('sign-in page'), findsNothing);
      phone.complete(DeviceLockResult.cancelled);
      await tester.pumpAndSettle();
      expect(find.text('sign-in page'), findsOneWidget);
    });

    testWidgets('a question that breaks does not strand the viewer',
        (tester) async {
      unawaited(GetStorage().remove('onboardingCompleted'));
      final flags = <String, Object?>{};
      var asks = 0;
      final c = OnboardingController(
        adultMode: memoryMode(flags),
        askAdultMode: () async {
          asks++;
          throw StateError('no sheet');
        },
      );
      await pumpOnboarding(tester, c);
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(asks, 1);
      expect(find.text('sign-in page'), findsOneWidget);
      expect(GetStorage().read('onboardingCompleted'), true);
      expect(flags[kAdultModeKey], isNot(true));
      expect(flags.containsKey(kAdultModeAskedKey), isFalse,
          reason: 'home asks once instead');
    });
  });

  group('the manga gate turns the mode on through the phone too', () {
    late Map<String, Object?> flags;
    late AdultMode mode;

    setUp(() {
      flags = {};
      mode = memoryMode(flags);
    });

    MangaAdultGate gate({required bool yes, DeviceLockResult? phone}) =>
        MangaAdultGate.memory(ask: () async => yes)
          ..mode = mode
          ..unlock = (phone == null ? null : () async => phone)
          ..mark('h', adult: true);

    test('Yes and the phone confirms: allowed, mode on', () async {
      final g = gate(yes: true, phone: DeviceLockResult.success);
      expect(await g.allow('h'), isTrue);
      expect(mode.isOn, isTrue);
      expect(flags[kAdultModeAskedKey], true);
      expect(g.blocks('h'), isFalse);
    });

    for (final refusal in [
      DeviceLockResult.cancelled,
      DeviceLockResult.failed,
      DeviceLockResult.unavailable,
      DeviceLockResult.noLock,
    ]) {
      test('Yes but the phone says ${refusal.name}: still closed', () async {
        final g = gate(yes: true, phone: refusal);
        expect(await g.allow('h'), isFalse);
        expect(mode.isOn, isFalse);
        expect(g.blocks('h'), isTrue);
      });
    }

    test('Yes alone is not enough: with no phone to ask it stays closed',
        () async {
      final g = gate(yes: true);
      expect(await g.allow('h'), isFalse);
      expect(mode.isOn, isFalse);
    });

    test('No never asks the phone', () async {
      var prompts = 0;
      final g = MangaAdultGate.memory(ask: () async => false)
        ..mode = mode
        ..unlock = () async {
          prompts++;
          return DeviceLockResult.success;
        }
        ..mark('h', adult: true);
      expect(await g.allow('h'), isFalse);
      expect(prompts, 0);
    });
  });
}
