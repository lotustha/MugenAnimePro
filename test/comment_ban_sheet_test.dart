import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:suraj_anime/app/data/comment_ban.dart';
import 'package:suraj_anime/app/data/community_rules.dart';
import 'package:suraj_anime/app/modules/settings/views/community_rules_view.dart';
import 'package:suraj_anime/app/views/views/comment_ban_sheet.dart';

/// A test-controlled "time since the server answered".
class _Clock {
  Duration elapsed = Duration.zero;
  Duration call() => elapsed;
}

CommentBan _ban(_Clock clock,
    {Duration? left = const Duration(days: 2, hours: 4, minutes: 13),
    List<BanEvidence>? evidence}) {
  final now = DateTime.utc(2026, 12, 16, 10);
  return CommentBan(
    rule: 'abuse',
    ruleTitle: 'Be respectful',
    ruleText: 'No insults, threats, bullying or gaali aimed at other viewers.',
    reason: 'Repeated abusive comments aimed at other viewers.',
    evidence: evidence ??
        [
          BanEvidence(
              body: 'first offending comment',
              title: 'One Piece',
              season: 2,
              episode: 7,
              createdAt: DateTime.utc(2026, 11, 2, 8)),
          BanEvidence(
              body: 'second offending comment',
              title: 'Naruto',
              episode: 12,
              createdAt: DateTime.utc(2026, 11, 3, 8)),
        ],
    createdAt: DateTime.utc(2026, 12, 15, 17),
    expiresAt: left == null ? null : now.add(left),
    serverNow: now,
    elapsedSinceReceipt: clock.call,
  );
}

/// A phone-sized screen (400x800 logical), so layout limits are real.
Future<void> _pump(WidgetTester tester, Widget sheet,
    {double textScale = 1}) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Align(alignment: Alignment.bottomCenter, child: sheet),
        ),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('permanent: says so, shows rule, reason, and no countdown',
      (tester) async {
    final clock = _Clock();
    await _pump(tester,
        CommentBanSheet(ban: _ban(clock, left: null), onOpenRules: () {}));

    expect(find.text("You can't comment right now"), findsOneWidget);
    expect(find.text('Permanent'), findsOneWidget);
    expect(find.text('Be respectful'), findsOneWidget);
    expect(find.text('Repeated abusive comments aimed at other viewers.'),
        findsOneWidget);
    expect(find.textContaining('Ends in'), findsNothing);
    expect(find.textContaining('Watching is not affected'), findsOneWidget);
    expect(find.text('Community rules'), findsOneWidget);

    // Time passing changes nothing for a permanent ban.
    clock.elapsed = const Duration(days: 400);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Permanent'), findsOneWidget);
    expect(find.text('You can comment again'), findsNothing);
  });

  testWidgets('timed: live countdown ticks against the server clock',
      (tester) async {
    final clock = _Clock();
    await _pump(tester, CommentBanSheet(ban: _ban(clock), onOpenRules: () {}));
    expect(find.text('Ends in 2d 4h 13m'), findsOneWidget);

    clock.elapsed = const Duration(days: 2, hours: 4, minutes: 12, seconds: 30);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ends in 30s'), findsOneWidget);

    clock.elapsed += const Duration(seconds: 1);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ends in 29s'), findsOneWidget);
  });

  testWidgets('evidence is collapsed, then expands with context and dates',
      (tester) async {
    final clock = _Clock();
    await _pump(tester, CommentBanSheet(ban: _ban(clock), onOpenRules: () {}));

    expect(find.text('The 2 comments involved'), findsOneWidget);
    expect(find.text('first offending comment'), findsNothing);

    await tester.ensureVisible(find.text('The 2 comments involved'));
    await tester.tap(find.text('The 2 comments involved'));
    await tester.pumpAndSettle();
    expect(find.text('first offending comment'), findsOneWidget);
    expect(find.text('second offending comment'), findsOneWidget);
    expect(find.textContaining('One Piece · S2 E7'), findsOneWidget);
    expect(find.textContaining('Naruto · Episode 12'), findsOneWidget);
    expect(find.textContaining('Nov 2026'), findsNWidgets(2));
  });

  testWidgets('expiry crossing zero: the sheet says so and reports it once',
      (tester) async {
    final clock = _Clock();
    var ended = 0;
    await _pump(
        tester,
        CommentBanSheet(
          ban: _ban(clock, left: const Duration(seconds: 3)),
          onEnded: () => ended++,
          onOpenRules: () {},
        ));
    expect(find.text('Ends in 3s'), findsOneWidget);

    clock.elapsed = const Duration(seconds: 2);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ends in 1s'), findsOneWidget);
    expect(ended, 0);

    clock.elapsed = const Duration(seconds: 3);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('You can comment again'), findsOneWidget);
    expect(find.text('Ban ended'), findsOneWidget);
    expect(find.text('Comment again'), findsOneWidget);
    expect(find.text('Be respectful'), findsNothing,
        reason: 'the rule card goes');
    expect(ended, 1);

    // No further ticks or callbacks after the end.
    clock.elapsed = const Duration(minutes: 5);
    await tester.pump(const Duration(seconds: 5));
    expect(ended, 1);
  });

  testWidgets('large text: no overflow, everything still reachable',
      (tester) async {
    final clock = _Clock();
    final long =
        List.filled(12, 'a long offending comment that wraps').join(' ');
    await _pump(
      tester,
      CommentBanSheet(
        ban: _ban(clock, evidence: [
          for (var i = 0; i < 6; i++)
            BanEvidence(
                body: '$long $i',
                title: 'A Very Long Anime Title Indeed',
                episode: i + 1),
        ]),
        onOpenRules: () {},
      ),
      textScale: 2.0,
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.textContaining('comments involved'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('comments involved'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The buttons stay pinned and visible; the content scrolls.
    expect(find.text('Got it').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Watching is not affected'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Watching is not affected').hitTestable(),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Community rules button uses the callback', (tester) async {
    final clock = _Clock();
    var opened = 0;
    await _pump(
        tester, CommentBanSheet(ban: _ban(clock), onOpenRules: () => opened++));
    await tester.tap(find.text('Community rules'));
    expect(opened, 1);
  });

  testWidgets('banner and locked composer count down and report the end',
      (tester) async {
    final clock = _Clock();
    final ban = _ban(clock, left: const Duration(seconds: 2));
    var taps = 0, ended = 0;
    await _pump(
      tester,
      Column(mainAxisSize: MainAxisSize.min, children: [
        CommentBanBanner(ban: ban, onTap: () => taps++, onEnded: () => ended++),
        BannedComposerBar(ban: ban, onTap: () => taps++),
      ]),
    );
    expect(find.textContaining('Ends in 2s'), findsOneWidget);
    expect(find.text('Commenting is paused · 2s left'), findsOneWidget);
    await tester.tap(find.byType(BannedComposerBar));
    await tester.tap(find.byType(CommentBanBanner));
    expect(taps, 2);
    expect(find.byType(TextField), findsNothing,
        reason: 'nothing to type into');

    clock.elapsed = const Duration(seconds: 2);
    await tester.pump(const Duration(seconds: 1));
    expect(ended, 1);
  });

  group('Settings -> Community', () {
    setUp(Get.reset);

    testWidgets('the section offers the rules page, which shows the rules',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: CommunitySettingsSection()),
      ));
      expect(find.text('Community'), findsOneWidget);
      expect(find.text('Commenting paused'), findsNothing,
          reason: 'no ban row unless banned');
      await tester.tap(find.text('Community rules'));
      await tester.pumpAndSettle();
      expect(find.byType(CommunityRulesView), findsOneWidget);
      final first = CommunityRules.fallback.rules.first;
      expect(find.text('1. ${first.title}'), findsOneWidget);
      // Lower down the lazily built list.
      await tester.scrollUntilVisible(
          find.text('Watching is never affected'), 300);
      expect(find.text('Watching is never affected'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the status card counts down and opens the sheet',
        (tester) async {
      final clock = _Clock();
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: BanStatusCard(ban: _ban(clock))),
      ));
      expect(find.text('Be respectful · Ends in 2d 4h 13m'), findsOneWidget);
      await tester.tap(find.byType(BanStatusCard));
      await tester.pumpAndSettle();
      expect(find.byType(CommentBanSheet), findsOneWidget);
    });
  });
}
