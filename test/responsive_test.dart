import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

/// Grid columns used to be decided per-screen with ad-hoc rules
/// (`width > 600 ? 4 : 2`, hardcoded 2/3, `width > height ? 4 : 2`), so tablets
/// were inconsistent screen to screen. These pin the shared behaviour: phone
/// layouts must not change, and wider windows must gain columns.
void main() {
  group('gridColumnsForWidth', () {
    test('keeps the existing 2-up poster layout on a phone', () {
      expect(gridColumnsForWidth(411, targetTileWidth: 200), 2);
      expect(gridColumnsForWidth(360, targetTileWidth: 200), 2);
    });

    test('keeps the existing 3-up layout for narrow tiles on a phone', () {
      expect(gridColumnsForWidth(411, targetTileWidth: 135, minColumns: 3), 3);
    });

    test('adds columns as the window grows', () {
      expect(gridColumnsForWidth(600, targetTileWidth: 200), 3);
      expect(gridColumnsForWidth(840, targetTileWidth: 200), 4);
      expect(gridColumnsForWidth(1200, targetTileWidth: 200), 6);
    });

    test('never drops below minColumns on very narrow or split windows', () {
      expect(gridColumnsForWidth(300, targetTileWidth: 200), 2);
      expect(gridColumnsForWidth(100, targetTileWidth: 135, minColumns: 3), 3);
    });

    test('grows monotonically with width', () {
      var previous = 0;
      for (var w = 320.0; w <= 1600; w += 40) {
        final columns = gridColumnsForWidth(w, targetTileWidth: 200);
        expect(columns, greaterThanOrEqualTo(previous));
        previous = columns;
      }
    });
  });

  group('Responsive extension', () {
    Future<T> readFromContext<T>(
      WidgetTester tester,
      Size size,
      T Function(BuildContext) read,
    ) async {
      late T value;
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: size),
          child: Builder(
            builder: (context) {
              value = read(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      return value;
    }

    testWidgets('classifies window sizes', (tester) async {
      expect(
        await readFromContext(tester, const Size(411, 900), (c) => c.windowSize),
        WindowSize.compact,
      );
      expect(
        await readFromContext(tester, const Size(700, 900), (c) => c.windowSize),
        WindowSize.medium,
      );
      expect(
        await readFromContext(
            tester, const Size(1280, 800), (c) => c.windowSize),
        WindowSize.expanded,
      );
    });

    testWidgets('caps content width on tablets but not phones', (tester) async {
      expect(
        await readFromContext(
            tester, const Size(411, 900), (c) => c.contentWidth),
        411,
      );
      expect(
        await readFromContext(
            tester, const Size(2000, 1200), (c) => c.contentWidth),
        1200,
      );
    });

    testWidgets('scales image decode width by device pixel ratio',
        (tester) async {
      late int cacheWidth;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(411, 900),
            devicePixelRatio: 3,
          ),
          child: Builder(
            builder: (context) {
              cacheWidth = context.cacheWidthFor(180);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(cacheWidth, 540);
    });

    // The tablet layouts are gated on the device as well as the window. A
    // phone turned sideways on the watch page is 832 dp wide, a medium
    // window, and must stay a phone; a tablet is a tablet either way up.
    group('tablet-only size class', () {
      const phone = Size(390, 844);
      const phoneSideways = Size(832, 384);
      const bigPhoneSideways = Size(915, 412);
      const splitScreen = Size(700, 420);
      const tabletUpright = Size(776, 1242);
      const tabletSideways = Size(1164, 776);

      testWidgets('layoutSize is compact on a phone however it is held',
          (tester) async {
        for (final size in [
          phone,
          phoneSideways,
          bigPhoneSideways,
          splitScreen,
        ]) {
          expect(
            await readFromContext(tester, size, (c) => c.layoutSize),
            WindowSize.compact,
            reason: '$size',
          );
          expect(
            await readFromContext(tester, size, (c) => c.isTabletUi),
            isFalse,
            reason: '$size',
          );
        }
      });

      testWidgets('layoutSize is the window size on a tablet', (tester) async {
        expect(
          await readFromContext(tester, tabletUpright, (c) => c.layoutSize),
          WindowSize.medium,
        );
        expect(
          await readFromContext(tester, tabletSideways, (c) => c.layoutSize),
          WindowSize.expanded,
        );
        for (final size in [tabletUpright, tabletSideways]) {
          expect(
            await readFromContext(tester, size, (c) => c.isTabletUi),
            isTrue,
            reason: '$size',
          );
        }
        // The smallest tablet there is: 600 on its short side.
        expect(
          await readFromContext(
              tester, const Size(600, 960), (c) => c.layoutSize),
          WindowSize.medium,
        );
        expect(
          await readFromContext(
              tester, const Size(840, 600), (c) => c.layoutSize),
          WindowSize.expanded,
        );
      });

      testWidgets('the window classes themselves did not move',
          (tester) async {
        // A sideways phone is still a medium window to the code that asks
        // about the window (the watch page's own landscape rules).
        expect(
          await readFromContext(tester, phoneSideways, (c) => c.windowSize),
          WindowSize.medium,
        );
        expect(
          await readFromContext(
              tester, phoneSideways, (c) => c.isTabletLayout),
          isTrue,
        );
        expect(
          await readFromContext(tester, phoneSideways, (c) => c.isWideDevice),
          isFalse,
        );
      });

      testWidgets('page gutter: 16 on a phone, 20 on a phone sideways, '
          '24 on a tablet', (tester) async {
        expect(kPageGutterTablet, 24);
        expect(await readFromContext(tester, phone, pageGutter), 16);
        // As before this work: a phone whose window is 600 or wider.
        expect(await readFromContext(tester, phoneSideways, pageGutter), 20);
        expect(await readFromContext(tester, bigPhoneSideways, pageGutter), 20);
        expect(await readFromContext(tester, splitScreen, pageGutter), 20);
        expect(await readFromContext(tester, tabletUpright, pageGutter), 24);
        expect(await readFromContext(tester, tabletSideways, pageGutter), 24);
      });
    });
  });
}
