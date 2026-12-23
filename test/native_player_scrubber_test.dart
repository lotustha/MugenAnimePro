import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/model/episode_info.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/native_player_scrubber.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_format.dart';

void main() {
  group('formatting', () {
    test('formatPlayerTime', () {
      expect(formatPlayerTime(const Duration(seconds: 192)), '03:12');
      expect(formatPlayerTime(const Duration(seconds: 3723)), '1:02:03');
    });
    test('formatSeekDelta', () {
      expect(formatSeekDelta(80), '+1:20');
      expect(formatSeekDelta(-15), '-0:15');
      expect(formatSeekDelta(0), '+0:00');
    });
    test('formatSpeed', () {
      expect(formatSpeed(1.0), '1×');
      expect(formatSpeed(1.25), '1.25×');
      expect(formatSpeed(0.5), '0.5×');
      expect(formatSpeed(2.0), '2×');
    });
  });

  group('scrubberMarks', () {
    const d = Duration(seconds: 1400);
    test('intro and outro as fractions, clamped', () {
      expect(
        scrubberMarks(
            intro: const SkipRange(89, 176),
            outro: const SkipRange(1324, 1413),
            duration: d),
        [(89 / 1400, 176 / 1400), (1324 / 1400, 1.0)],
      );
    });
    test('inverted, past the end and zero duration yield nothing', () {
      expect(scrubberMarks(intro: const SkipRange(200, 100), duration: d),
          isEmpty);
      expect(scrubberMarks(outro: const SkipRange(1400, 1500), duration: d),
          isEmpty);
      expect(
          scrubberMarks(intro: const SkipRange(1, 10), duration: Duration.zero),
          isEmpty);
    });
  });

  group('PlayerScrubber', () {
    Widget host(
      List<Duration> seeks, {
      Duration duration = const Duration(seconds: 400),
      VoidCallback? onInteract,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                child: PlayerScrubber(
                  position: const Duration(seconds: 10),
                  duration: duration,
                  buffered: const Duration(seconds: 50),
                  onSeek: seeks.add,
                  onInteract: onInteract,
                ),
              ),
            ),
          ),
        );

    testWidgets('drag shows a bubble and seeks once on release',
        (tester) async {
      final seeks = <Duration>[];
      var interacts = 0;
      await tester.pumpWidget(host(seeks, onInteract: () => interacts++));
      final top = tester.getTopLeft(find.byType(PlayerScrubber));
      final g = await tester.startGesture(top + const Offset(100, 16));
      await g.moveTo(top + const Offset(150, 16));
      await g.moveTo(top + const Offset(200, 16));
      await tester.pump();
      expect(find.text('03:20'), findsOneWidget);
      expect(seeks, isEmpty);
      expect(interacts, greaterThan(0));
      await g.up();
      await tester.pump();
      expect(seeks, hasLength(1));
      expect(seeks.single.inSeconds, inInclusiveRange(199, 201));
      expect(find.text('03:20'), findsNothing);
    });

    testWidgets('hour-plus bubble fits its text and stays inside the bar',
        (tester) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(host(seeks, duration: const Duration(hours: 2)));
      final rect = tester.getRect(find.byType(PlayerScrubber));
      final g = await tester.startGesture(rect.topLeft + const Offset(100, 16));
      await g.moveTo(rect.topLeft + const Offset(150, 16));
      await g.moveTo(rect.topLeft + const Offset(200, 16));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('1:00:00'), findsOneWidget);
      await g.moveTo(rect.topLeft + const Offset(399, 16));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final bubble = tester.getRect(find.ancestor(
          of: find.textContaining(RegExp(r'^1:5')),
          matching: find.byType(Container)));
      expect(bubble.left, greaterThanOrEqualTo(rect.left));
      expect(bubble.right, lessThanOrEqualTo(rect.right + 0.01));
      // One line, and the pill grew past the old fixed 60 dp to hold it.
      expect(bubble.width, greaterThan(60));
      expect(tester.getSize(find.textContaining(RegExp(r'^1:5'))).height,
          lessThan(20));
      await g.moveTo(rect.topLeft + const Offset(1, 16));
      await tester.pump();
      final left = tester.getRect(find.ancestor(
          of: find.textContaining(RegExp(r'^00:')),
          matching: find.byType(Container)));
      expect(left.left, greaterThanOrEqualTo(rect.left));
      await g.up();
      await tester.pump();
    });

    testWidgets('tap seeks', (tester) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(host(seeks));
      final top = tester.getTopLeft(find.byType(PlayerScrubber));
      await tester.tapAt(top + const Offset(300, 16));
      expect(seeks, hasLength(1));
      expect(seeks.single.inSeconds, inInclusiveRange(299, 301));
    });

    testWidgets('zero duration is an empty 32 dp box', (tester) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(host(seeks, duration: Duration.zero));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(PlayerScrubber)).height, 32);
      await tester.tapAt(tester.getTopLeft(find.byType(PlayerScrubber)) +
          const Offset(50, 16));
      expect(seeks, isEmpty);
    });
  });
}
