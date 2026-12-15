import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/main.dart';
import 'package:suraj_anime/theme/app_color.dart';

void main() {
  group('hasUsableWindow', () {
    test('a real window is usable', () {
      expect(hasUsableWindow(const Size(360, 800)), isTrue);
    });

    test('the 0x0 window of a cold start is not', () {
      expect(hasUsableWindow(Size.zero), isFalse);
      expect(hasUsableWindow(const Size(360, 0)), isFalse);
      expect(hasUsableWindow(const Size(0, 800)), isFalse);
    });

    test('nor is an infinite one', () {
      expect(hasUsableWindow(const Size(double.infinity, 800)), isFalse);
    });
  });

  group('guardZeroWindow', () {
    testWidgets('renders the page once the window has a size', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(360, 800)),
        child: Builder(
          builder: (context) => guardZeroWindow(
              context, const Text('page', textDirection: TextDirection.ltr)),
        ),
      ));
      expect(find.text('page'), findsOneWidget);
    });

    testWidgets('holds the page back against a 0x0 window', (tester) async {
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size.zero),
        child: Builder(
          builder: (context) => guardZeroWindow(
              context, const Text('page', textDirection: TextDirection.ltr)),
        ),
      ));
      expect(find.text('page'), findsNothing);
      // The held frame is the page colour, not a different black.
      expect(tester.widget<ColoredBox>(find.byType(ColoredBox)).color,
          AppColors.background);
    });
  });
}
