import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/utils/responsive.dart';

void main() {
  group('canLayoutCarousel', () {
    test('a real width lays out', () {
      expect(canLayoutCarousel(const BoxConstraints.tightFor(width: 360)),
          isTrue);
      expect(canLayoutCarousel(const BoxConstraints(maxWidth: 1200)), isTrue);
    });

    test('zero width does not: itemExtent would be 0 and x ~/ 0 throws', () {
      expect(canLayoutCarousel(const BoxConstraints.tightFor(width: 0)),
          isFalse);
      expect(canLayoutCarousel(BoxConstraints.tight(Size.zero)), isFalse);
    });

    test('an unbounded width does not either', () {
      expect(canLayoutCarousel(const BoxConstraints()), isFalse);
    });
  });

  group('canLayoutViewport', () {
    // The general form. A viewport handed a zero or unbounded extent along its
    // own scroll axis computes a non-finite scroll offset, and the offset does
    // not recover: applyContentDimensions clamps pixels against NaN and keeps
    // it there, so performLayout throws again every frame. Debug builds never
    // show it -- RenderFlex's unbounded-constraints assertion fires first and
    // is compiled out of release.

    test('a real extent along the scroll axis lays out', () {
      expect(
          canLayoutViewport(
              const BoxConstraints(maxWidth: 360, maxHeight: 640),
              Axis.vertical),
          isTrue);
      expect(
          canLayoutViewport(
              const BoxConstraints(maxWidth: 360, maxHeight: 640),
              Axis.horizontal),
          isTrue);
    });

    test('only the scroll axis matters', () {
      // A vertical list inside an unbounded-width parent is fine; the same
      // list inside an unbounded-height parent is the crash.
      const tallButUnboundedWidth = BoxConstraints(maxHeight: 640);
      expect(canLayoutViewport(tallButUnboundedWidth, Axis.vertical), isTrue);
      expect(
          canLayoutViewport(tallButUnboundedWidth, Axis.horizontal), isFalse);
    });

    test('an unbounded scroll axis does not', () {
      expect(canLayoutViewport(const BoxConstraints(), Axis.vertical), isFalse);
      expect(
          canLayoutViewport(const BoxConstraints(), Axis.horizontal), isFalse);
    });

    test('a zero scroll axis does not either', () {
      expect(canLayoutViewport(BoxConstraints.tight(Size.zero), Axis.vertical),
          isFalse);
      expect(
          canLayoutViewport(
              const BoxConstraints.tightFor(width: 360, height: 0),
              Axis.vertical),
          isFalse);
    });
  });

  group('heroCarouselHeight', () {
    testWidgets('never collapses to zero on a zero-height window',
        (tester) async {
      late double height;
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size.zero),
        child: Builder(builder: (context) {
          height = context.heroCarouselHeight;
          return const SizedBox();
        }),
      ));
      expect(height, greaterThan(0));
    });
  });
}
