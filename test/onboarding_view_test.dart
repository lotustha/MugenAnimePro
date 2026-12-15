import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:suraj_anime/app/utils/adult_mode.dart';
import 'package:suraj_anime/app/views/views/adult_mode_widgets.dart';
import 'package:suraj_anime/app/modules/onboarding/bindings/onboarding_binding.dart';
import 'package:suraj_anime/app/modules/onboarding/controllers/onboarding_controller.dart';
import 'package:suraj_anime/app/modules/onboarding/views/onboarding_art.dart';
import 'package:suraj_anime/app/modules/onboarding/views/onboarding_view.dart';
import 'package:suraj_anime/widget/ui/kiro_mark.dart';

import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/kiro/kiro_page_parts.dart';

/// The real controller with its one side effect (the storage flag and the
/// move to sign-in) counted instead of run.
class _SpyController extends OnboardingController {
  int finished = 0;

  @override
  void completeOnboarding() => finished++;
}

const List<List<String>> _copy = [
  [
    'Anime in Sub, Dub & Hindi',
    'Stream top series and films in the language you love.',
  ],
  [
    'Manga, news and wallpapers',
    'Everything around your favourite shows, in one place.',
  ],
  [
    'Watch together',
    'Start a watch party and react with friends in real time.',
  ],
];

/// Onboarding: three quiet slides whose art is drawn in the app, a Skip, page
/// dots and one primary button that ends on "Get started".
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('gs_onboarding').path;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir,
    );
    await GetStorage.init();
  });

  setUp(Get.reset);
  tearDown(Get.reset);

  Widget frame(
    Widget home, {
    double textScale = 1.0,
    bool reduceMotion = false,
  }) {
    return MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: home,
    );
  }

  Future<_SpyController> pumpOnboarding(
    WidgetTester tester, {
    Size size = const Size(360, 800),
    double textScale = 1.0,
    bool reduceMotion = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final spy = Get.put<OnboardingController>(_SpyController());
    await tester.pumpWidget(frame(
      const OnboardingView(),
      textScale: textScale,
      reduceMotion: reduceMotion,
    ));
    return spy as _SpyController;
  }

  Future<void> pumpArt(
    WidgetTester tester,
    int slide, {
    Size size = const Size(360, 420),
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = const Size(800, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(
      Scaffold(
        backgroundColor: KiroTokens.background,
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: OnboardingArt(slide: slide),
          ),
        ),
      ),
      textScale: textScale,
    ));
  }

  Finder inArt(Finder matching) =>
      find.descendant(of: find.byType(OnboardingArt), matching: matching);

  /// Every solid fill a slide's art is built from. The mark paints itself, so
  /// its blue is not among them.
  List<Color> artFills(WidgetTester tester) {
    final fills = <Color>[
      for (final box
          in tester.widgetList<ColoredBox>(inArt(find.byType(ColoredBox))))
        box.color,
    ];
    for (final box
        in tester.widgetList<DecoratedBox>(inArt(find.byType(DecoratedBox)))) {
      final decoration = box.decoration;
      final Color? color = switch (decoration) {
        BoxDecoration d => d.color,
        ShapeDecoration d => d.color,
        _ => null,
      };
      if (color != null) fills.add(color);
    }
    return fills;
  }

  Color dotColor(WidgetTester tester, int index) {
    final dot = tester.widget<AnimatedContainer>(find.descendant(
      of: find.byKey(OnboardingView.dotKey(index)),
      matching: find.byType(AnimatedContainer),
    ));
    return (dot.decoration! as BoxDecoration).color!;
  }

  double artOpacity(WidgetTester tester, int index) => tester
      .widget<FadeTransition>(find.byKey(OnboardingView.artKey(index)))
      .opacity
      .value;

  group('the slides', () {
    test('the controller carries the copy of the three slides', () {
      final pages = _SpyController().onboardingPages;

      expect(pages.map((p) => p['title']), _copy.map((c) => c[0]));
      expect(pages.map((p) => p['description']), _copy.map((c) => c[1]));
      expect(pages.any((p) => p.containsKey('image')), isFalse,
          reason: 'the art is drawn in the app; there are no image files');
    });

    testWidgets('slide 1 shows its headline, its body and Next',
        (tester) async {
      await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      final headline = tester.widget<Text>(find.text(_copy[0][0]));
      expect(headline.style, KiroText.displayLgMobile);
      final body = tester.widget<Text>(find.text(_copy[0][1]));
      expect(body.style,
          KiroText.bodyMd.copyWith(color: KiroTokens.onSurfaceVariant));

      expect(find.widgetWithText(KiroPrimaryButton, 'Next'), findsOneWidget);
      expect(find.text('Get started'), findsNothing);
      expect(
          tester.getSize(find.byType(KiroPrimaryButton)).width, 360 - 2 * 16);

      final skip = tester.widget<Text>(find.text('Skip'));
      expect(skip.style,
          KiroText.labelMd.copyWith(color: KiroTokens.onSurfaceVariant));
      expect(tester.getRect(find.byKey(OnboardingView.skipKey)).right,
          greaterThan(360 - 60),
          reason: 'Skip sits top right');
      expect(
          tester.getRect(find.byKey(OnboardingView.skipKey)).top, lessThan(40));
    });

    testWidgets('Next twice reaches slide 3, whose button finishes once',
        (tester) async {
      final spy = await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[1][0]), findsOneWidget);
      expect(find.text(_copy[1][1]), findsOneWidget);
      expect(find.widgetWithText(KiroPrimaryButton, 'Next'), findsOneWidget);

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[2][0]), findsOneWidget);
      expect(find.text(_copy[2][1]), findsOneWidget);
      expect(find.widgetWithText(KiroPrimaryButton, 'Get started'),
          findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(spy.finished, 0);

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(spy.finished, 1);
    });

    testWidgets('a double tap on Next moves one slide, not two',
        (tester) async {
      final spy = await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byType(KiroPrimaryButton));
      // Past half-way, so the next slide is already the current one, but
      // the move is still on its way.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[1][0]), findsOneWidget);
      expect(find.widgetWithText(KiroPrimaryButton, 'Next'), findsOneWidget);

      // And on slide 2 it does not leave before slide 3 has been shown.
      await tester.tap(find.byType(KiroPrimaryButton));
      // Past half-way, so the next slide is already the current one, but
      // the move is still on its way.
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[2][0]), findsOneWidget);
      expect(spy.finished, 0);
    });

    testWidgets('Skip on slide 1 finishes once', (tester) async {
      final spy = await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(OnboardingView.skipKey));
      await tester.pumpAndSettle();

      expect(spy.finished, 1);
    });

    testWidgets('Skip still works on the last slide', (tester) async {
      final spy = await pumpOnboarding(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[2][0]), findsOneWidget);

      await tester.tap(find.byKey(OnboardingView.skipKey));
      await tester.pumpAndSettle();

      expect(spy.finished, 1);
    });

    testWidgets('on a tablet Skip stays top right and the copy stays narrow',
        (tester) async {
      await pumpOnboarding(tester, size: const Size(800, 1280));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.byKey(OnboardingView.skipKey)).right,
          greaterThan(800 - 60));
      final button = tester.getRect(find.byType(KiroPrimaryButton));
      // The column less the tablet gutter, 24 a side.
      expect(button.width, 560 - 2 * 24);
      expect(button.center.dx, 400);
      expect(tester.getRect(find.text(_copy[0][0])).left, button.left);
    });

    // An upright tablet: the same stack as the phone, but held together in
    // the middle of the page instead of the art taking all the height.
    group('on an upright tablet', () {
      const size = Size(776, 1242);

      testWidgets('art, copy, dots and button are one centred stack',
          (tester) async {
        await pumpOnboarding(tester, size: size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final art = tester.getRect(find.byKey(OnboardingView.artKey(0)));
        final headline = tester.getRect(find.text(_copy[0][0]));
        final body = tester.getRect(find.text(_copy[0][1]));
        final dot = tester.getRect(find.byKey(OnboardingView.dotKey(0)));
        final button = tester.getRect(find.byType(KiroPrimaryButton));

        // About 320 of art, not whatever the page has left.
        expect(art.height, inInclusiveRange(300, 380));
        // Top to bottom.
        expect(headline.top, greaterThanOrEqualTo(art.bottom));
        expect(body.top, greaterThanOrEqualTo(headline.bottom));
        expect(dot.top, greaterThanOrEqualTo(body.bottom));
        expect(button.top, greaterThanOrEqualTo(dot.bottom));
        // Close together: the copy is right under the art, not at the foot.
        expect(headline.top - art.bottom, lessThanOrEqualTo(16));
        expect(dot.top - body.bottom, lessThanOrEqualTo(32));
        // In the 560 column, centred.
        const left = (776 - 560) / 2;
        for (final box in [art, headline, body, dot, button]) {
          expect(box.left, greaterThanOrEqualTo(left));
          expect(box.right, lessThanOrEqualTo(left + 560));
        }
        expect(art.center.dx, 388);
        expect(button.width, 560 - 2 * 24);
        expect(button.center.dx, 388);
        expect(headline.left, button.left);
        expect(dot.left, button.left);
        // And the stack as a whole is in the middle of the page.
        final middle = (art.top + button.bottom) / 2;
        expect((middle - size.height / 2).abs(), lessThanOrEqualTo(60));

        expect(tester.getRect(find.byKey(OnboardingView.skipKey)).right,
            greaterThan(size.width - 60));
        expect(tester.getRect(find.byKey(OnboardingView.skipKey)).top,
            lessThan(40));
      });

      testWidgets('the button and the dots stay put from slide to slide',
          (tester) async {
        await pumpOnboarding(tester, size: size);
        await tester.pumpAndSettle();
        final button = tester.getRect(find.byType(KiroPrimaryButton));
        final dot = tester.getRect(find.byKey(OnboardingView.dotKey(0)));

        for (var i = 1; i < 3; i++) {
          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(find.text(_copy[i][0]), findsOneWidget);
          expect(tester.getRect(find.byType(KiroPrimaryButton)), button);
          expect(tester.getRect(find.byKey(OnboardingView.dotKey(0))).top,
              dot.top);
          // The copy of every slide ends at the same place, above the dots.
          expect(tester.getRect(find.text(_copy[i][1])).bottom,
              lessThanOrEqualTo(dot.top));
        }
      });
    });

    // A tablet held sideways: the art in the left half, the copy, the dots
    // and the button in the right half.
    group('on a tablet held sideways', () {
      const size = Size(1164, 776);

      testWidgets('art on the left, copy and button on the right',
          (tester) async {
        await pumpOnboarding(tester, size: size);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final art = tester.getRect(find.byKey(OnboardingView.artKey(0)));
        final headline = tester.getRect(find.text(_copy[0][0]));
        final body = tester.getRect(find.text(_copy[0][1]));
        final dot = tester.getRect(find.byKey(OnboardingView.dotKey(0)));
        final button = tester.getRect(find.byType(KiroPrimaryButton));

        const half = 1164 / 2;
        expect(art.left, greaterThanOrEqualTo(0));
        expect(art.right, lessThanOrEqualTo(half));
        expect(art.width, greaterThanOrEqualTo(400));
        for (final box in [headline, body, dot, button]) {
          expect(box.left, greaterThanOrEqualTo(half));
          expect(box.right, lessThanOrEqualTo(1164));
        }
        // The copy is a column no wider than on a phone-sized form.
        expect(button.width, lessThanOrEqualTo(560 - 2 * 24));
        expect(headline.left, button.left);
        expect(dot.left, button.left);
        // Top to bottom on the right.
        expect(body.top, greaterThanOrEqualTo(headline.bottom));
        expect(dot.top, greaterThanOrEqualTo(body.bottom));
        expect(button.top, greaterThanOrEqualTo(dot.bottom));
        // Both halves are centred on the same line.
        final right = (headline.top + button.bottom) / 2;
        expect((art.center.dy - right).abs(), lessThanOrEqualTo(40));
        expect((art.center.dy - size.height / 2).abs(), lessThanOrEqualTo(60));

        // The pages hold the art alone: the copy does not slide with it.
        expect(
            find.descendant(
                of: find.byType(PageView), matching: find.text(_copy[0][0])),
            findsNothing);
        expect(tester.getRect(find.byKey(OnboardingView.skipKey)).right,
            greaterThan(size.width - 60));
        expect(tester.getRect(find.byKey(OnboardingView.skipKey)).top,
            lessThan(40));
      });

      testWidgets('the copy follows the slide, the button stays put',
          (tester) async {
        final handle = tester.ensureSemantics();
        await pumpOnboarding(tester, size: size);
        await tester.pumpAndSettle();
        final button = tester.getRect(find.byType(KiroPrimaryButton));
        final headline = tester.getRect(find.text(_copy[0][0]));
        expect(tester.getSemantics(find.text(_copy[0][0])),
            isSemantics(isHeader: true, label: _copy[0][0]));

        for (var i = 1; i < 3; i++) {
          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(find.text(_copy[i][0]), findsOneWidget);
          expect(find.text(_copy[i][1]), findsOneWidget);
          expect(find.text(_copy[i - 1][0]), findsNothing);
          expect(tester.getRect(find.byType(KiroPrimaryButton)), button);
          expect(
              tester.getRect(find.text(_copy[i][0])).topLeft, headline.topLeft);
          final art = tester.widget<OnboardingArt>(find.descendant(
            of: find.byKey(OnboardingView.artKey(i)),
            matching: find.byType(OnboardingArt),
          ));
          expect(art.slide, i);
        }
        handle.dispose();
      });

      testWidgets('reduced motion: the copy changes at once, nothing ticks',
          (tester) async {
        await pumpOnboarding(tester, size: size, reduceMotion: true);
        expect(artOpacity(tester, 0), 1);
        expect(tester.binding.transientCallbackCount, 0);

        await tester.tap(find.byType(KiroPrimaryButton));
        await tester.pump();

        expect(find.text(_copy[1][0]), findsOneWidget);
        expect(find.text(_copy[0][0]), findsNothing);
        expect(artOpacity(tester, 1), 1);
      });
    });

    // What the phone tests pin, at the two tablet sizes.
    for (final size in const [Size(776, 1242), Size(1164, 776)]) {
      group('at $size', () {
        testWidgets('Next twice reaches slide 3, whose button finishes once',
            (tester) async {
          final spy = await pumpOnboarding(tester, size: size);
          await tester.pumpAndSettle();
          expect(find.text(_copy[0][0]), findsOneWidget);
          expect(
              find.widgetWithText(KiroPrimaryButton, 'Next'), findsOneWidget);

          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(find.text(_copy[1][0]), findsOneWidget);
          expect(find.text(_copy[1][1]), findsOneWidget);
          expect(
              find.widgetWithText(KiroPrimaryButton, 'Next'), findsOneWidget);

          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(find.text(_copy[2][0]), findsOneWidget);
          expect(find.text(_copy[2][1]), findsOneWidget);
          expect(find.widgetWithText(KiroPrimaryButton, 'Get started'),
              findsOneWidget);
          expect(find.text('Next'), findsNothing);
          expect(spy.finished, 0);

          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(spy.finished, 1);
        });

        testWidgets('a double tap on Next moves one slide, not two',
            (tester) async {
          final spy = await pumpOnboarding(tester, size: size);
          await tester.pumpAndSettle();

          for (var i = 1; i < 3; i++) {
            await tester.tap(find.byType(KiroPrimaryButton));
            // Past half-way, so the next slide is already the current one,
            // but the move is still on its way.
            await tester.pump(const Duration(milliseconds: 16));
            await tester.pump(const Duration(milliseconds: 120));
            await tester.tap(find.byType(KiroPrimaryButton));
            await tester.pumpAndSettle();
            expect(find.text(_copy[i][0]), findsOneWidget);
            expect(spy.currentPage.value, i);
          }
          expect(spy.finished, 0);
        });

        testWidgets('Skip finishes once, on the first slide and the last',
            (tester) async {
          final spy = await pumpOnboarding(tester, size: size);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(OnboardingView.skipKey));
          await tester.pumpAndSettle();
          expect(spy.finished, 1);

          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
          expect(find.text(_copy[2][0]), findsOneWidget);
          await tester.tap(find.byKey(OnboardingView.skipKey));
          await tester.pumpAndSettle();
          expect(spy.finished, 2);
        });

        testWidgets('a swipe moves between slides, and the dots follow',
            (tester) async {
          final spy = await pumpOnboarding(tester, size: size);
          await tester.pumpAndSettle();

          await tester.fling(
              find.byType(PageView), const Offset(-300, 0), 1200);
          await tester.pumpAndSettle();
          expect(spy.currentPage.value, 1);
          expect(find.text(_copy[1][0]), findsOneWidget);
          expect(dotColor(tester, 1), KiroTokens.onSurface);
          expect(tester.getSize(find.byKey(OnboardingView.dotKey(1))),
              const Size(24, 6));

          await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
          await tester.pumpAndSettle();
          expect(spy.currentPage.value, 0);
          expect(find.text(_copy[0][0]), findsOneWidget);
          expect(dotColor(tester, 0), KiroTokens.onSurface);
          expect(spy.finished, 0);
        });

        testWidgets('large text: nothing overflows and the button is reachable',
            (tester) async {
          for (final scale in const [1.3, 2.0]) {
            await pumpOnboarding(tester, size: size, textScale: scale);
            await tester.pumpAndSettle();
            for (var i = 0; i < 3; i++) {
              expect(tester.takeException(), isNull,
                  reason: 'x$scale slide $i');
              final headline = tester.getRect(find.text(_copy[i][0]));
              expect(headline.left, greaterThanOrEqualTo(0));
              expect(headline.right, lessThanOrEqualTo(size.width));
              await tester.ensureVisible(find.byType(KiroPrimaryButton));
              await tester.pumpAndSettle();
              final button = tester.getRect(find.byType(KiroPrimaryButton));
              expect(button.bottom, lessThanOrEqualTo(size.height),
                  reason: 'x$scale slide $i');
              expect(button.height, greaterThanOrEqualTo(44));
              if (i < 2) {
                await tester.tap(find.byType(KiroPrimaryButton));
                await tester.pumpAndSettle();
              }
            }
            await tester.pumpWidget(const SizedBox());
            Get.reset();
          }
        });
      });
    }

    testWidgets('a short tablet window: nothing overflows at either size',
        (tester) async {
      // The shortest a tablet's window gets while it is still a tablet's.
      for (final size in const [Size(1000, 600), Size(700, 600)]) {
        for (final scale in const [1.0, 1.3, 2.0]) {
          await pumpOnboarding(tester, size: size, textScale: scale);
          await tester.pumpAndSettle();
          for (var i = 0; i < 3; i++) {
            expect(tester.takeException(), isNull,
                reason: '$size x$scale slide $i');
            await tester.ensureVisible(find.byType(KiroPrimaryButton));
            await tester.pumpAndSettle();
            expect(tester.getRect(find.byType(KiroPrimaryButton)).bottom,
                lessThanOrEqualTo(size.height),
                reason: '$size x$scale slide $i');
            if (i < 2) {
              await tester.tap(find.byType(KiroPrimaryButton));
              await tester.pumpAndSettle();
            }
          }
          await tester.pumpWidget(const SizedBox());
          Get.reset();
        }
      }
    });

    testWidgets('turning the tablet keeps the slide it was on', (tester) async {
      final spy = await pumpOnboarding(tester, size: const Size(776, 1242));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[1][0]), findsOneWidget);
      final pages = tester.state(find.byType(PageView));

      // Sideways, upright again, and into a split-screen window as narrow
      // as a phone.
      for (final size in const [
        Size(1164, 776),
        Size(776, 1242),
        Size(500, 1242),
        Size(1164, 776),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull, reason: '$size');
        expect(identical(tester.state(find.byType(PageView)), pages), isTrue,
            reason: 'the same pages at $size');
        expect(spy.currentPage.value, 1, reason: '$size');
        expect(spy.pageController.page, 1, reason: '$size');
        expect(find.text(_copy[1][0]), findsOneWidget, reason: '$size');
        expect(find.text(_copy[0][0]), findsNothing, reason: '$size');
        expect(dotColor(tester, 1), KiroTokens.onSurface, reason: '$size');
        final art = tester.widget<OnboardingArt>(find.descendant(
          of: find.byKey(OnboardingView.artKey(1)),
          matching: find.byType(OnboardingArt),
        ));
        expect(art.slide, 1);
      }

      // And Next goes on from there.
      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text(_copy[2][0]), findsOneWidget);
      expect(spy.finished, 0);
    });

    testWidgets('a phone on its side keeps the phone layout', (tester) async {
      await pumpOnboarding(tester, size: const Size(832, 384));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // One column: the copy slides with the art, and the button spans the
      // 560 column under it.
      expect(
          find.descendant(
              of: find.byType(PageView), matching: find.text(_copy[0][0])),
          findsOneWidget);
      final button = tester.getRect(find.byType(KiroPrimaryButton));
      expect(button.width, 560 - 2 * 20);
      expect(button.center.dx, 416);
      expect(button.bottom, 384 - 32);
    });

    testWidgets('a swipe moves between slides, both ways', (tester) async {
      final spy = await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1200);
      await tester.pumpAndSettle();
      expect(spy.currentPage.value, 1);
      expect(find.text(_copy[1][0]), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(300, 0), 1200);
      await tester.pumpAndSettle();
      expect(spy.currentPage.value, 0);
      expect(find.text(_copy[0][0]), findsOneWidget);
      expect(spy.finished, 0);
    });

    testWidgets('three dots, the current one off-white, and they follow',
        (tester) async {
      await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      expect(dotColor(tester, 0), KiroTokens.onSurface);
      expect(dotColor(tester, 1), KiroTokens.outlineVariant);
      expect(dotColor(tester, 2), KiroTokens.outlineVariant);
      expect(find.byKey(OnboardingView.dotKey(3)), findsNothing);
      expect(tester.getSize(find.byKey(OnboardingView.dotKey(0))),
          const Size(24, 6));
      expect(tester.getSize(find.byKey(OnboardingView.dotKey(1))),
          const Size(6, 6));

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();

      expect(dotColor(tester, 0), KiroTokens.outlineVariant);
      expect(dotColor(tester, 1), KiroTokens.onSurface);
      expect(tester.getSize(find.byKey(OnboardingView.dotKey(1))),
          const Size(24, 6));
    });

    testWidgets('each slide draws its own art and loads no image',
        (tester) async {
      await pumpOnboarding(tester);
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        final art = tester.widget<OnboardingArt>(find.descendant(
          of: find.byKey(OnboardingView.artKey(i)),
          matching: find.byType(OnboardingArt),
        ));
        expect(art.slide, i);
        expect(find.byType(Image), findsNothing);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(tester.takeException(), isNull);
        if (i < 2) {
          await tester.tap(find.byType(KiroPrimaryButton));
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('fits 360 x 640 at 1.3x text, the art giving way first',
        (tester) async {
      for (final size in const [Size(360, 640), Size(320, 480)]) {
        await pumpOnboarding(tester, size: size, textScale: 1.3);
        await tester.pumpAndSettle();

        for (var i = 0; i < 3; i++) {
          expect(tester.takeException(), isNull, reason: '$size slide $i');
          final headline = tester.getRect(find.text(_copy[i][0]));
          expect(headline.left, greaterThanOrEqualTo(0));
          expect(headline.right, lessThanOrEqualTo(size.width));
          final button = tester.getRect(find.byType(KiroPrimaryButton));
          expect(button.bottom, lessThanOrEqualTo(size.height),
              reason: '$size slide $i');
          expect(button.height, greaterThanOrEqualTo(44));
          if (size.height >= 640) {
            // The test font is far wider than Mulish, so this is harsher than
            // the phone: the copy still fits whole, and the art has room left.
            final body = tester.getRect(find.text(_copy[i][1]));
            expect(body.bottom, lessThanOrEqualTo(button.top),
                reason: 'the body stays above the button, $size slide $i');
            expect(
              tester.getSize(find.byKey(OnboardingView.artKey(i))).height,
              greaterThan(72),
              reason: 'the art shrinks but is still drawn, $size slide $i',
            );
          }
          if (i < 2) {
            await tester.tap(find.byType(KiroPrimaryButton));
            await tester.pumpAndSettle();
          }
        }

        await tester.pumpWidget(const SizedBox());
        Get.reset();
      }
    });

    testWidgets('the art of a slide eases in when it becomes current',
        (tester) async {
      await pumpOnboarding(tester);

      expect(artOpacity(tester, 0), 0);
      await tester.pump(kOnboardingArtEnter ~/ 2);
      expect(artOpacity(tester, 0), inExclusiveRange(0, 1));
      await tester.pump(kOnboardingArtEnter);
      expect(artOpacity(tester, 0), 1);

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pumpAndSettle();
      expect(artOpacity(tester, 1), 1);
    });

    testWidgets('reduced motion: the art is simply shown and nothing ticks',
        (tester) async {
      await pumpOnboarding(tester, reduceMotion: true);

      expect(artOpacity(tester, 0), 1);
      expect(tester.binding.transientCallbackCount, 0,
          reason: 'no animation is running');
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(artOpacity(tester, 0), 1);

      await tester.tap(find.byType(KiroPrimaryButton));
      await tester.pump();

      expect(find.text(_copy[1][0]), findsOneWidget);
      expect(find.text(_copy[0][0]), findsNothing,
          reason: 'the page changes at once instead of sliding');
      expect(artOpacity(tester, 1), 1);
      // Only the button's own ink is still moving.
      await tester.pumpAndSettle();
      expect(artOpacity(tester, 1), 1);
    });

    testWidgets('finishing still sets the flag and opens sign-in',
        (tester) async {
      // Not awaited: the box answers from memory, and its write to disk does
      // not finish on the test's fake clock.
      unawaited(GetStorage().remove('onboardingCompleted'));
      unawaited(GetStorage().remove(kAdultModeAskedKey));
      unawaited(GetStorage().remove(kAdultModeKey));
      expect(GetStorage().read('onboardingCompleted'), isNull);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(GetMaterialApp(
        initialRoute: '/onboarding',
        getPages: [
          GetPage(
            name: '/onboarding',
            page: () => const OnboardingView(),
            binding: OnboardingBinding(),
          ),
          GetPage(
            name: '/login',
            page: () => const Scaffold(body: Text('sign-in page')),
          ),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(OnboardingView.skipKey));
      await tester.pumpAndSettle();

      // On the way out: the 18+ question, No preselected.
      expect(find.text(kAdultModeQuestion), findsOneWidget);
      expect(find.text('sign-in page'), findsNothing);
      await tester.tap(find.text(kAdultModeContinueLabel));
      await tester.pumpAndSettle();
      expect(GetStorage().read(kAdultModeAskedKey), true);
      expect(GetStorage().read(kAdultModeKey), false);

      expect(GetStorage().read('onboardingCompleted'), true);
      expect(find.text('sign-in page'), findsOneWidget);
      expect(find.byType(OnboardingView), findsNothing);
    });
  });

  group('the art', () {
    testWidgets('slide 1: a fan of three posters, the mark, and three pills',
        (tester) async {
      await pumpArt(tester, 0);

      expect(inArt(find.byType(KiroMark)), findsOneWidget);
      expect(inArt(find.byType(Text)), findsNWidgets(3));
      for (final label in const ['Sub', 'Dub', 'Hindi']) {
        expect(inArt(find.text(label)), findsOneWidget);
      }
      final sub = tester.widget<Text>(find.text('Sub'));
      expect(sub.style,
          KiroText.labelSm.copyWith(color: KiroTokens.onPrimaryContainer));
      final hindi = tester.widget<Text>(find.text('Hindi'));
      expect(
          hindi.style, KiroText.labelSm.copyWith(color: KiroTokens.onSurface));

      final fills = artFills(tester);
      expect(fills.where((c) => c == KiroTokens.primaryContainer), hasLength(1),
          reason: 'one pill is selected');
      // Two unselected pills and the centre poster share the raised step.
      expect(fills.where((c) => c == KiroTokens.surfaceContainerHigh),
          hasLength(3));
      expect(fills.where((c) => c == KiroTokens.surfaceContainer), hasLength(2),
          reason: 'the two side posters');
      expect(fills, isNot(contains(KiroTokens.primary)));

      // The side posters lean away from the centre one.
      final turns = tester
          .widgetList<Transform>(inArt(find.byType(Transform)))
          .map((t) => t.transform.storage[1])
          .where((sine) => sine.abs() > 0.01)
          .toList();
      expect(turns, hasLength(2));
      expect(turns.first, closeTo(-0.139, 0.002)); // sin(-8 degrees)
      expect(turns.last, closeTo(0.139, 0.002));
    });

    testWidgets('slide 2: three tiles on one baseline, no accent',
        (tester) async {
      await pumpArt(tester, 1);

      final tiles = [
        for (final key in OnboardingArt.tileKeys)
          tester.getRect(find.byKey(key))
      ];
      expect(tiles, hasLength(3));
      expect(tiles[1].bottom, moreOrLessEquals(tiles[0].bottom));
      expect(tiles[2].bottom, moreOrLessEquals(tiles[0].bottom));
      expect(tiles[0].width / tiles[0].height, moreOrLessEquals(2 / 3));
      expect(tiles[2].width / tiles[2].height, moreOrLessEquals(9 / 16));
      expect(tiles[2].height, greaterThan(tiles[0].height));
      expect(tiles[0].right, lessThan(tiles[1].left));
      expect(tiles[1].right, lessThan(tiles[2].left));

      expect(inArt(find.byType(Text)), findsNothing);
      expect(inArt(find.byType(KiroMark)), findsNothing);
      expect(artFills(tester), isNot(contains(KiroTokens.primary)));
    });

    testWidgets('slide 3: a video with a progress line, viewers and chat',
        (tester) async {
      await pumpArt(tester, 2);

      final video = tester.getRect(find.byKey(OnboardingArt.videoKey));
      expect(video.width / video.height, moreOrLessEquals(16 / 9));
      final play = tester.widget<Icon>(inArt(find.byType(Icon)));
      expect(play.color, KiroTokens.onSurface);
      expect(tester.getCenter(inArt(find.byType(Icon))).dx,
          moreOrLessEquals(video.center.dx));

      final track = tester.getRect(find.byKey(OnboardingArt.progressTrackKey));
      final fill = tester.getRect(find.byKey(OnboardingArt.progressFillKey));
      expect(track.bottom, moreOrLessEquals(video.bottom - 1),
          reason: 'on the bottom edge, inside the 1 px border');
      expect(fill.left, track.left);
      expect(fill.height, track.height);
      expect(fill.width / track.width, moreOrLessEquals(0.4));
      expect(track.height, lessThanOrEqualTo(4));

      final fills = artFills(tester);
      expect(fills.where((c) => c == KiroTokens.primary), hasLength(1),
          reason: 'the accent is the progress line and nothing else');
      // The chat bubble, the viewer chips and the other raised pieces
      // share one step.
      expect(
          fills.where((c) => c == KiroTokens.surfaceContainerHigh), isNotEmpty);

      expect(inArt(find.byType(Text)), findsNothing);
      expect(inArt(find.byType(KiroMark)), findsNothing);
    });

    testWidgets('fades to the page colour along its bottom edge',
        (tester) async {
      for (var slide = 0; slide < 3; slide++) {
        await pumpArt(tester, slide);

        final fade =
            tester.widget<DecoratedBox>(find.byKey(OnboardingArt.fadeKey));
        final gradient =
            (fade.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(gradient.begin, Alignment.topCenter);
        expect(gradient.end, Alignment.bottomCenter);
        expect(gradient.colors.last, KiroTokens.background);
        expect(
            gradient.colors.first, KiroTokens.background.withValues(alpha: 0));
        expect(tester.getRect(find.byKey(OnboardingArt.fadeKey)).bottom,
            tester.getRect(find.byType(OnboardingArt)).bottom);
      }
    });

    testWidgets('the pills stay clear of the fade, however short the art',
        (tester) async {
      for (final size in const [
        Size(360, 420),
        Size(360, 292),
        Size(328, 120)
      ]) {
        await pumpArt(tester, 0, size: size, textScale: 1.3);

        final fade = tester.getRect(find.byKey(OnboardingArt.fadeKey));
        for (final label in const ['Sub', 'Dub', 'Hindi']) {
          expect(tester.getRect(find.text(label)).bottom,
              lessThanOrEqualTo(fade.top + 0.01),
              reason: '$label at $size');
        }
        expect(tester.getRect(find.byKey(OnboardingArt.compositionKey)).bottom,
            lessThanOrEqualTo(fade.top + 0.01),
            reason: '$size');
      }
    });

    testWidgets('is one image to a screen reader, with nothing inside it',
        (tester) async {
      final handle = tester.ensureSemantics();
      for (var slide = 0; slide < 3; slide++) {
        await pumpArt(tester, slide);

        expect(
          tester.getSemantics(find.byType(OnboardingArt)),
          matchesSemantics(label: kOnboardingArtLabels[slide], isImage: true),
        );
        expect(
            find.bySemanticsLabel(kOnboardingArtLabels[slide]), findsOneWidget);
        expect(find.bySemanticsLabel('Sub'), findsNothing);
        expect(find.bySemanticsLabel('Mugen Pro'), findsNothing);
      }
      expect(kOnboardingArtLabels.toSet(), hasLength(3));
      handle.dispose();
    });

    testWidgets('scales with the width it is given', (tester) async {
      for (var slide = 0; slide < 3; slide++) {
        final key = switch (slide) {
          0 => OnboardingArt.compositionKey,
          1 => OnboardingArt.compositionKey,
          _ => OnboardingArt.videoKey,
        };
        await pumpArt(tester, slide, size: const Size(360, 600));
        final wide = tester.getRect(find.byKey(key));
        await pumpArt(tester, slide, size: const Size(240, 600));
        final narrow = tester.getRect(find.byKey(key));

        expect(narrow.width, lessThan(wide.width), reason: 'slide $slide');
        expect(wide.center.dx, moreOrLessEquals(180), reason: 'centred');
        expect(narrow.center.dx, moreOrLessEquals(120), reason: 'centred');
        expect(wide.right, lessThanOrEqualTo(360));
        expect(narrow.right, lessThanOrEqualTo(240));
      }
    });

    testWidgets('never overflows, down to no room at all', (tester) async {
      const sizes = [
        Size(360, 420),
        Size(360, 147),
        Size(328, 90),
        Size(200, 64),
        Size(120, 40),
        Size(40, 300),
        Size(600, 700),
        Size.zero,
      ];
      for (var slide = 0; slide < 3; slide++) {
        for (final size in sizes) {
          for (final scale in const [1.0, 1.3]) {
            await pumpArt(tester, slide, size: size, textScale: scale);
            expect(tester.takeException(), isNull,
                reason: 'slide $slide at $size, text x$scale');
          }
        }
      }
    });
  });
}
