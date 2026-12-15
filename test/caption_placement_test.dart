import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/watch-anime/playback/player_caption.dart';

/// Captions sit as streaming services put them: just inside the bottom of
/// the picture, above the control bar only while it shows.
void main() {
  const phone = Size(915, 412); // an S25 Ultra on its side, in dp
  const hd = Size(1920, 1080);

  group('captionInsets', () {
    test('16:9 on a wider screen: inside the picture, near its bottom', () {
      final i = captionInsets(
          screen: phone, video: hd, fit: BoxFit.contain, controlsVisible: false);
      // The picture is 412 tall and 16:9 wide, centred between two bars.
      const picW = 412 * 1920 / 1080;
      const bar = (915 - picW) / 2;
      expect(i.bottom, closeTo(412 * 0.05 + kCaptionRaise, 0.01));
      expect(i.left, closeTo(bar + picW * 0.08, 0.01));
      expect(i.right, closeTo(i.left, 0.01));
    });

    test('controls showing: lifted clear of the bar, never lower', () {
      final i = captionInsets(
          screen: phone, video: hd, fit: BoxFit.contain, controlsVisible: true);
      expect(i.bottom, kCaptionControlsClearance);
    });

    test('a letterboxed picture: measured from the picture, not the screen',
        () {
      // A 21:9 film on a 16:9 screen: black bars top and bottom.
      final i = captionInsets(
          screen: const Size(800, 450),
          video: const Size(2520, 1080),
          fit: BoxFit.contain,
          controlsVisible: false);
      final picHeight = 800 * 1080 / 2520;
      final bar = (450 - picHeight) / 2;
      expect(i.bottom, closeTo(bar + picHeight * 0.05 + kCaptionRaise, 0.01));
    });

    test('cover crops past the screen: kept on screen', () {
      final i = captionInsets(
          screen: phone, video: hd, fit: BoxFit.cover, controlsVisible: false);
      expect(i.bottom, closeTo(412 * 0.05 + kCaptionRaise, 0.01));
      expect(i.left, closeTo(915 * 0.08, 0.01));
    });

    test('a small picture still keeps 12 dp off the edge', () {
      final i = captionInsets(
          screen: const Size(300, 160),
          video: hd,
          fit: BoxFit.contain,
          controlsVisible: false);
      expect(i.bottom, greaterThanOrEqualTo(12));
      expect(i.left, greaterThanOrEqualTo(16));
    });

    test('size not known yet: the picture is taken to fill the screen', () {
      final i = captionInsets(
          screen: phone,
          video: Size.zero,
          fit: BoxFit.contain,
          controlsVisible: false);
      expect(i.bottom, closeTo(412 * 0.05 + kCaptionRaise, 0.01));
    });
  });

  testWidgets('moves smoothly when the controls come and go', (tester) async {
    await tester.binding.setSurfaceSize(phone);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Widget page(bool controls) => MaterialApp(
          home: Stack(fit: StackFit.expand, children: [
            PlacedCaption(
              video: hd,
              fit: BoxFit.contain,
              controlsVisible: controls,
              child: const Text('Hello'),
            ),
          ]),
        );
    await tester.pumpWidget(page(false));
    final low = tester.getRect(find.text('Hello')).bottom;
    expect(low, closeTo(412 - 412 * 0.05 - kCaptionRaise, 0.5));

    await tester.pumpWidget(page(true));
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.getRect(find.text('Hello')).bottom;
    expect(mid, lessThan(low));
    expect(mid, greaterThan(412 - kCaptionControlsClearance));

    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Hello')).bottom,
        412 - kCaptionControlsClearance);
    expect(tester.getRect(find.text('Hello')).center.dx, 915 / 2);
  });
}
