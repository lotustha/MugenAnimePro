import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/controllers/ads_service.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/app/views/views/rewarded_optin_dialog.dart';

/// Regression tests for the rewarded opt-in dialog.
///
/// Bug: the dialog used `Get.back(result: true)`. When a GetX snackbar is open,
/// `GetNavigation.back` closes the snackbar and RETURNS without popping the
/// route (get-4.7.2 extension_navigation.dart:821), and additionally throws
/// `LateInitializationError` for a snackbar whose AnimationController hasn't
/// been created yet. Either way the dialog never closes, its future never
/// completes, and the awaiting caller hangs — so no rewarded ad is ever
/// requested. On the episode-unlock path this reproduced as "the first ad
/// loads, but after backing out (which shows the 'Episode Locked' snackbar)
/// no ad ever loads again".
void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  }

  testWidgets('returns true when Watch is tapped', (tester) async {
    await pumpApp(tester);

    bool? result;
    var completed = false;
    AdsService().showRewardedOptIn().then((v) {
      result = v;
      completed = true;
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();

    expect(completed, isTrue, reason: 'dialog future must complete');
    expect(result, isTrue);
  });

  testWidgets('returns false when the decline action is tapped',
      (tester) async {
    await pumpApp(tester);

    bool? result;
    var completed = false;
    AdsService().showRewardedOptIn().then((v) {
      result = v;
      completed = true;
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(completed, isTrue, reason: 'dialog future must complete');
    expect(result, isFalse);
  });

  testWidgets('completes with true even while a snackbar is open',
      (tester) async {
    await pumpApp(tester);

    // Reproduce the device state: a snackbar registers as "open" but fails to
    // mount, so SnackbarController._configureSnackBarDisplay never runs and
    // its AnimationController is never created. Every later Get.back() then
    // hits `isSnackbarOpen -> closeCurrentSnackbar()` and throws instead of
    // popping. This is what the "Episode Locked" snackbar leaves behind after
    // the user backs out of an ad without earning the reward.
    // GetQueue only catches `Exception`, and this failure is a FlutterError,
    // so it escapes to the ambient zone — hence runZonedGuarded.
    runZonedGuarded(() {
      Get.showSnackbar(
        const GetSnackBar(
          title: 'Episode Locked',
          message: 'Watch a short video to unlock.',
          duration: Duration(seconds: 3),
        ),
      );
    }, (_, __) {});
    await tester.pump();
    expect(Get.isSnackbarOpen, isTrue,
        reason: 'precondition: GetX must consider a snackbar open');

    bool? result;
    var completed = false;
    AdsService().showRewardedOptIn().then((v) {
      result = v;
      completed = true;
    });
    await tester.pumpAndSettle();

    await tester.tap(find.text('Watch'));
    await tester.pumpAndSettle();

    expect(completed, isTrue,
        reason: 'dialog must still close while a snackbar is open');
    expect(result, isTrue);
  });

  testWidgets('shows anime title, episode label and message when supplied',
      (tester) async {
    await pumpApp(tester);

    AdsService().showRewardedOptIn(
      title: 'Unlock this episode',
      message: 'Watch a short video to unlock this episode for free.',
      animeTitle: 'Kuroko no Basket',
      episodeLabel: 'Episode 12',
    );
    await tester.pumpAndSettle();

    expect(find.text('Unlock this episode'), findsOneWidget);
    expect(find.text('Kuroko no Basket'), findsOneWidget);
    expect(find.text('Episode 12'), findsOneWidget);
    expect(
      find.text('Watch a short video to unlock this episode for free.'),
      findsOneWidget,
    );
  });

  // ---------------------------------------------------------------------
  // Three-way unlock choice: watch a rewarded ad, go VIP, or dismiss.
  // ---------------------------------------------------------------------

  group('showUnlockChoice', () {
    testWidgets('returns watchAd when the ad action is tapped', (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService().showUnlockChoice(vipAvailable: true).then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Watch ad'));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.watchAd);
    });

    testWidgets('returns goVip when the VIP action is tapped', (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService().showUnlockChoice(vipAvailable: true).then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go VIP'));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.goVip);
    });

    testWidgets('returns dismissed when the decline action is tapped',
        (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService().showUnlockChoice(vipAvailable: true).then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.dismissed);
    });

    testWidgets('returns dismissed when the barrier is tapped', (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService().showUnlockChoice(vipAvailable: true).then((v) => result = v);
      await tester.pumpAndSettle();

      // Tap well outside the dialog card.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.dismissed);
    });

    testWidgets('offers the VIP action alongside the ad action',
        (tester) async {
      await pumpApp(tester);

      AdsService().showUnlockChoice(
        vipAvailable: true,
        title: 'Unlock this episode',
        animeTitle: 'Kuroko no Basket',
        episodeLabel: 'Episode 12',
      );
      await tester.pumpAndSettle();

      expect(find.text('Watch ad'), findsOneWidget);
      expect(find.text('Go VIP'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      expect(find.text('Episode 12'), findsOneWidget);
      // The primary action is the kit's off-white pill, not an accent fill.
      expect(find.widgetWithText(PrimaryButton, 'Watch ad'), findsOneWidget);
      // Depth is the tonal step and the hairline, never a drop shadow.
      final shadows = tester
          .widgetList<Container>(find.byType(Container))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.boxShadow != null && d.boxShadow!.isNotEmpty);
      expect(shadows, isEmpty);
    });

    testWidgets('two-button opt-in mode still has no VIP action',
        (tester) async {
      await pumpApp(tester);

      AdsService().showRewardedOptIn();
      await tester.pumpAndSettle();

      expect(find.text('Watch'), findsOneWidget);
      expect(find.text('Go VIP'), findsNothing);
    });
  });

  // ---------------------------------------------------------------------
  // No ad could be fetched — ad blocker, private DNS, or no fill. The user
  // gets a retry or the VIP path; the episode is NOT unlocked for free.
  // ---------------------------------------------------------------------

  group('when Play cannot sell on this device', () {
    // A custom ROM, a disabled or out-of-date Play Store, a device with no Play
    // certification. The ad path needs nothing from Play and keeps working; the
    // purchase path dead-ends in Play's own "Something went wrong. Check that
    // Google Play is enabled on your device" and must not be offered at all.
    testWidgets('the unlock prompt offers the ad and no VIP route',
        (tester) async {
      await pumpApp(tester);
      AdsService().showUnlockChoice(vipAvailable: false);
      await tester.pumpAndSettle();

      expect(find.text('Go VIP'), findsNothing);
      expect(find.textContaining('VIP'), findsNothing);
      // Still unlockable, just the one way.
      expect(find.text('Watch ad'), findsOneWidget);
    });

    testWidgets('the ad-failure prompt still offers retry, without VIP',
        (tester) async {
      await pumpApp(tester);
      AdsService().showAdUnavailable(vipAvailable: false);
      await tester.pumpAndSettle();

      expect(find.text('Go VIP'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('showAdUnavailable', () {
    testWidgets('explains the failure and offers retry and VIP',
        (tester) async {
      await pumpApp(tester);

      AdsService().showAdUnavailable(vipAvailable: true);
      await tester.pumpAndSettle();

      expect(find.text('Unable to load ads'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Go VIP'), findsOneWidget);
    });

    testWidgets('returns retry when the retry action is tapped',
        (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService()
          .showAdUnavailable(vipAvailable: true)
          .then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.retry);
    });

    testWidgets('returns goVip when the VIP action is tapped', (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService()
          .showAdUnavailable(vipAvailable: true)
          .then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go VIP'));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.goVip);
    });

    testWidgets('returns dismissed when the barrier is tapped', (tester) async {
      await pumpApp(tester);

      UnlockChoice? result;
      AdsService()
          .showAdUnavailable(vipAvailable: true)
          .then((v) => result = v);
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(result, UnlockChoice.dismissed);
    });
  });

  // Crashlytics 8860ec49 (14.11.10): a tap reached the dialog after its route
  // had stopped being the current one, and `pop` closed what was beneath it;
  // with nothing left in the navigator that is "Bad state: No element".
  for (final choice in [true, false]) {
    testWidgets(
        'a tap on a dialog that is no longer current closes nothing else '
        '(${choice ? 'choice' : 'opt-in'} layout)', (tester) async {
      await pumpApp(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final results = <Object?>[];
      navigator
          .push(DialogRoute<Object?>(
            context: navigator.context,
            builder: (_) => RewardedOptInDialog(
              title: 'Unlock',
              message: 'Watch an ad',
              showVipOption: choice,
              primaryLabel: 'Watch',
            ),
          ))
          .then(results.add);
      await tester.pumpAndSettle();
      final watch = tester.widget<ButtonStyleButton>(find.ancestor(
          of: find.text('Watch'),
          matching: find.bySubtype<ButtonStyleButton>()));

      // Something else is put on top before the tap is handled.
      navigator.push(MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('on top'))));
      await tester.pumpAndSettle();
      watch.onPressed!();
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('on top'), findsOneWidget,
          reason: 'the route above the dialog must not be closed by its tap');
      expect(results, isEmpty);
    });
  }
}
