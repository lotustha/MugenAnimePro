import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_runner.dart';
import 'package:suraj_anime/theme/app_color.dart';

/// The rewarded-ad loading dialog, shared by the episode unlock and the
/// party join gate. AdMob can spend up to ~10 s initialising and polling for
/// inventory; without this dialog the screen is a dead spot for that long.
void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
  }

  testWidgets('shows the loading copy while the ad is pending, then closes',
      (tester) async {
    await pumpApp(tester);
    final ad = Completer<bool?>();
    var runs = 0;

    RewardedAdOutcome? outcome;
    unawaited(runRewardedAdWithLoading(
      show: () {
        runs++;
        return ad.future;
      },
      loadingText: 'Loading ad to join the party...',
    ).then((o) => outcome = o));
    await tester.pump();

    expect(find.text('Loading ad to join the party...'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.text('Loading ad to join the party...'))
            .style!
            .color,
        AppColors.textMuted);
    expect(runs, 1);
    expect(outcome, isNull);

    ad.complete(true);
    await tester.pumpAndSettle();

    expect(outcome, RewardedAdOutcome.earned);
    expect(find.text('Loading ad to join the party...'), findsNothing);
  });

  testWidgets('maps false to skipped and null to unavailable', (tester) async {
    await pumpApp(tester);

    RewardedAdOutcome? outcome;
    unawaited(runRewardedAdWithLoading(
      show: () async => false,
      loadingText: 'Loading...',
    ).then((o) => outcome = o));
    await tester.pumpAndSettle();
    expect(outcome, RewardedAdOutcome.skipped);

    outcome = null;
    unawaited(runRewardedAdWithLoading(
      show: () async => null,
      loadingText: 'Loading...',
    ).then((o) => outcome = o));
    await tester.pumpAndSettle();
    expect(outcome, RewardedAdOutcome.unavailable);
    expect(find.text('Loading...'), findsNothing);
  });

  testWidgets('back while loading cancels without waiting for the ad',
      (tester) async {
    // Both callers run the dialog on top of a pushed page (the watch page,
    // the party list), so the cancel path must leave that page alone.
    await tester.pumpWidget(GetMaterialApp(
      home: const Scaffold(body: Text('HOME')),
      getPages: [
        GetPage(
          name: '/second',
          page: () => const Scaffold(body: Text('SECOND')),
        ),
      ],
    ));
    unawaited(Get.toNamed('/second'));
    await tester.pumpAndSettle();
    expect(find.text('SECOND'), findsOneWidget);

    final ad = Completer<bool?>(); // never completes

    RewardedAdOutcome? outcome;
    unawaited(runRewardedAdWithLoading(
      show: () => ad.future,
      loadingText: 'Loading...',
    ).then((o) => outcome = o));
    await tester.pump();
    expect(find.text('Loading...'), findsOneWidget);

    // System back: the dialog route pops and the runner must give up on the
    // ad instead of hanging on `await show()`.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(outcome, RewardedAdOutcome.cancelled);
    expect(find.text('Loading...'), findsNothing);
    // The dialog was already gone when back fired; the runner must not pop
    // a second time and close the page underneath.
    expect(find.text('SECOND'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
  });
}
