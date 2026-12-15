import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/modules/splash/views/splash_view.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';

/// The splash: the Kiro mark stands where the native splash left it, the name
/// comes in under it, and a blue run on the line at the bottom shows the app
/// is still starting.
void main() {
  Future<void> pumpSplash(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    double textScale = 1.0,
    bool reduceMotion = false,
    EdgeInsets padding = EdgeInsets.zero,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
          padding: padding,
          viewPadding: padding,
        ),
        child: const Scaffold(
          backgroundColor: KiroTokens.background,
          body: SplashStage(),
        ),
      ),
    ));
  }

  /// Takes the stage down so its repeating sweep does not outlive the test.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  final mark = find.byKey(SplashStage.logoKey);
  final line = find.byKey(SplashStage.horizonKey);
  final run = find.byKey(SplashStage.sweepKey);
  final name = find.text('Mugen Pro');

  /// The middle of what the mark draws, which is where the native splash puts
  /// the middle of the screen: the ink runs from 16 to 46.5 of the 54-unit box.
  Offset inkCentre(WidgetTester tester) {
    final box = tester.getRect(mark);
    return Offset(box.center.dx, box.top + box.height * 31.25 / 54);
  }

  /// The opacity [child] is drawn at: every fade between it and the root.
  double opacityOf(WidgetTester tester, Finder child) {
    var opacity = 1.0;
    for (final fade in tester.widgetList<FadeTransition>(
        find.ancestor(of: child, matching: find.byType(FadeTransition)))) {
      opacity *= fade.opacity.value;
    }
    for (final fade in tester.widgetList<Opacity>(
        find.ancestor(of: child, matching: find.byType(Opacity)))) {
      opacity *= fade.opacity;
    }
    return opacity;
  }

  testWidgets('opens as the native splash left it: the mark alone, centred',
      (tester) async {
    await pumpSplash(tester);

    expect(find.byType(KiroMark), findsOneWidget);
    expect(tester.widget<KiroMark>(find.byType(KiroMark)).width, 88);
    expect(tester.getSize(mark), const Size(88, 54));
    expect(inkCentre(tester), const Offset(180, 400));
    expect(opacityOf(tester, mark), 1);

    expect(find.byType(Image), findsNothing,
        reason: 'the old logo.png is gone');
    expect(opacityOf(tester, name), 0);
    expect(opacityOf(tester, line), 0);
    await close(tester);
  });

  testWidgets('the name comes in under the mark and the mark does not move',
      (tester) async {
    await pumpSplash(tester);
    final before = tester.getRect(mark);

    // Part of the way in, the mark is where it was.
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getRect(mark), before);
    expect(opacityOf(tester, mark), 1);

    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.getRect(mark), before);
    expect(opacityOf(tester, mark), 1);
    expect(opacityOf(tester, name), 1);
    expect(opacityOf(tester, line), 1);

    expect(tester.widget<Text>(name).style, KiroText.headlineMd);
    final nameBox = tester.getRect(name);
    expect(nameBox.top, before.bottom + 16);
    expect(nameBox.center.dx, 180);

    expect(find.textContaining('Suraj'), findsNothing);
    expect(find.text('Sub, Dub and Hindi'), findsNothing);
    await close(tester);
  });

  testWidgets('the loading line is 4 px, on the border colour, at the bottom',
      (tester) async {
    await pumpSplash(tester);
    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(milliseconds: 50));

    final track = tester.getRect(line);
    expect(track.height, 4);
    expect(track.left, 16);
    expect(track.right, 360 - 16);
    expect(track.bottom, 800 - 32);

    final trackFill = tester.widget<ColoredBox>(
        find.descendant(of: line, matching: find.byType(ColoredBox)));
    expect(trackFill.color, KiroTokens.outlineVariant);

    final runFill = tester.widget<DecoratedBox>(
        find.descendant(of: run, matching: find.byType(DecoratedBox)));
    expect((runFill.decoration as BoxDecoration).color, KiroTokens.primary);
    expect(tester.getSize(run), Size(track.width * 0.4, 4));
    await close(tester);
  });

  testWidgets('the loading line sits 32 above the system bar', (tester) async {
    await pumpSplash(tester,
        padding: const EdgeInsets.only(top: 24, bottom: 24));
    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.getRect(line).bottom, 800 - 24 - 32);
    // The mark is centred on the screen, not on what the bars leave.
    expect(inkCentre(tester), const Offset(180, 400));
    await close(tester);
  });

  testWidgets('the loading run starts after the entry and travels',
      (tester) async {
    await pumpSplash(tester);
    final track = tester.getRect(line);
    expect(tester.getRect(run).right, lessThanOrEqualTo(track.left),
        reason: 'the run waits off the line until the entry is over');

    await tester.pump(kSplashEntry);
    // One frame for the run's own clock to start, then it moves.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    final first = tester.getTopLeft(run).dx;
    await tester.pump(const Duration(milliseconds: 400));
    final later = tester.getTopLeft(run).dx;

    expect(later, greaterThan(first));
    expect(tester.getRect(run).right, greaterThan(track.left));
    await close(tester);
  });

  testWidgets('reduced motion: everything is there at once and nothing ticks',
      (tester) async {
    await pumpSplash(tester, reduceMotion: true);

    expect(inkCentre(tester), const Offset(180, 400));
    expect(opacityOf(tester, mark), 1);
    expect(opacityOf(tester, name), 1);
    expect(opacityOf(tester, line), 1);
    expect(tester.getRect(name).top, tester.getRect(mark).bottom + 16);

    // The run rests at the start of the line, as the design draws it.
    final track = tester.getRect(line);
    expect(tester.getRect(run).left, track.left);

    expect(tester.binding.transientCallbackCount, 0,
        reason: 'no animation is running');
    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
    expect(tester.getRect(run).left, track.left);
    // Would time out if anything were still animating.
    await tester.pumpAndSettle();
    await close(tester);
  });

  testWidgets('fits a 320 dp phone at 1.3x text and a phone on its side',
      (tester) async {
    for (final size in const [Size(320, 480), Size(800, 360), Size(280, 240)]) {
      await pumpSplash(tester, size: size, textScale: 1.3);
      await tester.pump(kSplashEntry);
      await tester.pump(const Duration(milliseconds: 50));

      expect(tester.takeException(), isNull, reason: '$size');
      final nameBox = tester.getRect(name);
      final track = tester.getRect(line);
      expect(nameBox.left, greaterThanOrEqualTo(0), reason: '$size');
      expect(nameBox.right, lessThanOrEqualTo(size.width), reason: '$size');
      expect(nameBox.top, greaterThanOrEqualTo(tester.getRect(mark).bottom),
          reason: '$size');
      expect(nameBox.bottom, lessThanOrEqualTo(track.top),
          reason: 'the name stays clear of the loading line at $size');
      expect(track.bottom, lessThanOrEqualTo(size.height), reason: '$size');
      await close(tester);
    }
  });

  testWidgets('a window too short for the name still draws', (tester) async {
    await pumpSplash(tester, size: const Size(280, 120), textScale: 1.3);
    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('a tablet keeps the mark the native splash showed',
      (tester) async {
    await pumpSplash(tester, size: const Size(800, 1280));
    await tester.pump(kSplashEntry);
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.getSize(mark), const Size(88, 54));
    expect(inkCentre(tester), const Offset(400, 640));
    // The line keeps the width it has in the design's 390 dp frame.
    final track = tester.getRect(line);
    expect(track.width, 358);
    expect(track.center.dx, 400);
    await close(tester);
  });

  testWidgets('is read as one loading announcement', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpSplash(tester);
    await tester.pump(kSplashEntry);

    expect(find.bySemanticsLabel('Mugen Pro is loading'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Suraj')), findsNothing);
    // The mark and the name are not read a second time.
    expect(find.bySemanticsLabel('Mugen Pro'), findsNothing);
    await close(tester);
    handle.dispose();
  });
}
