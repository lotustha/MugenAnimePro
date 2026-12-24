import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/rewarded_ad_session.dart';

/// When a rewarded ad is reported as watched: once it is off the screen, or
/// the episode it unlocks starts playing behind it.
void main() {
  bool? answer;
  RewardedAdSession start() {
    answer = null;
    final s = RewardedAdSession();
    s.result.then((v) => answer = v);
    return s;
  }

  void go(WidgetTester tester, AppLifecycleState state) =>
      tester.binding.handleAppLifecycleStateChanged(state);

  testWidgets('earning the reward does not answer while the ad is up',
      (tester) async {
    final s = start();
    s.earned();
    await tester.pump(const Duration(minutes: 1));
    expect(answer, isNull);

    s.closed();
    await tester.pump();
    expect(answer, isTrue);
  });

  testWidgets('closed early: no reward', (tester) async {
    start().closed();
    await tester.pump();
    expect(answer, isFalse);
  });

  testWidgets('a reward earned is paid when "closed" never comes, once the '
      'app is back on screen', (tester) async {
    final s = start();
    go(tester, AppLifecycleState.inactive);
    s.earned();
    await tester.pump(const Duration(minutes: 1));
    expect(answer, isNull);

    go(tester, AppLifecycleState.resumed);
    await tester.pump(kRewardedCloseGrace);
    expect(answer, isTrue);
  });

  testWidgets('back on screen without a reward still waits for the ad',
      (tester) async {
    final s = start();
    go(tester, AppLifecycleState.inactive);
    go(tester, AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
    expect(answer, isNull);
    s.closed();
    await tester.pump();
    expect(answer, isFalse);
  });

  testWidgets('closing twice, or after the stand-in answered, is harmless',
      (tester) async {
    final s = start();
    s.earned();
    go(tester, AppLifecycleState.inactive);
    go(tester, AppLifecycleState.resumed);
    await tester.pump(kRewardedCloseGrace);
    s.closed();
    s.closed();
    await tester.pump();
    expect(answer, isTrue);
  });
}
