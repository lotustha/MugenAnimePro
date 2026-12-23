import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/overlay_icon_button.dart';

final _button = find.byType(OverlayIconButton);

/// The dark circle the icon sits on.
final _circle = find.descendant(
  of: _button,
  matching: find.byWidgetPredicate((w) =>
      w is DecoratedBox &&
      w.decoration is BoxDecoration &&
      (w.decoration as BoxDecoration).shape == BoxShape.circle),
);

Future<void> _pump(WidgetTester tester, Widget child, {ThemeData? theme}) =>
    tester.pumpWidget(MaterialApp(
      theme: theme ?? darkTheme,
      home: Scaffold(body: Center(child: child)),
    ));

void main() {
  testWidgets('a 48×48 target around a 40×40 black-45% circle', (tester) async {
    await _pump(
        tester,
        OverlayIconButton(
            icon: Icons.arrow_back_rounded, tooltip: 'Back', onPressed: () {}));

    expect(tester.getSize(_button), const Size(48, 48));
    final inner =
        find.descendant(of: _button, matching: find.byType(IconButton));
    expect(inner, findsOneWidget);
    expect(tester.getSize(inner), const Size(48, 48));

    expect(_circle, findsOneWidget);
    expect(tester.getSize(_circle), const Size(40, 40));
    final decoration =
        tester.widget<DecoratedBox>(_circle).decoration as BoxDecoration;
    expect(decoration.color, Colors.black.withValues(alpha: 0.45));
    // Centred in its target.
    expect(tester.getCenter(_circle), tester.getCenter(_button));

    final icon = tester.widget<Icon>(
        find.descendant(of: _circle, matching: find.byType(Icon)));
    expect(icon.icon, Icons.arrow_back_rounded);
    expect(icon.size, 22);
    expect(icon.color, Colors.white);
  });

  testWidgets('the tooltip is set', (tester) async {
    await _pump(
        tester,
        OverlayIconButton(
            icon: Icons.more_vert_rounded, tooltip: 'More', onPressed: () {}));
    expect(find.byTooltip('More'), findsOneWidget);
    expect(
        tester
            .widget<IconButton>(
                find.descendant(of: _button, matching: find.byType(IconButton)))
            .tooltip,
        'More');
  });

  testWidgets('a tap at its corner, outside the circle, still counts',
      (tester) async {
    var taps = 0;
    await _pump(
        tester,
        OverlayIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: 'Back',
            onPressed: () => taps++));

    final rect = tester.getRect(_button);
    // 2 dp in from each corner: inside the 48 target, outside the circle.
    await tester.tapAt(rect.topLeft + const Offset(2, 2));
    await tester.tapAt(rect.bottomRight - const Offset(2, 2));
    expect(taps, 2);

    await tester.tapAt(rect.center);
    expect(taps, 3);
  });

  testWidgets('it is 48×48 in a theme that asks for smaller or denser buttons',
      (tester) async {
    await _pump(
      tester,
      OverlayIconButton(
          icon: Icons.volume_off_rounded, tooltip: 'Unmute', onPressed: () {}),
      theme: ThemeData(
        useMaterial3: true,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(
                minimumSize: const Size(24, 24),
                padding: const EdgeInsets.all(12))),
      ),
    );
    expect(tester.getSize(_button), const Size(48, 48));
    expect(tester.getSize(_circle), const Size(40, 40));
  });

  testWidgets('with no onPressed it is disabled and still drawn',
      (tester) async {
    await _pump(
        tester,
        const OverlayIconButton(
            icon: Icons.more_vert_rounded, tooltip: 'More', onPressed: null));
    expect(
        tester
            .widget<IconButton>(
                find.descendant(of: _button, matching: find.byType(IconButton)))
            .onPressed,
        isNull);
    expect(tester.getSize(_button), const Size(48, 48));
    expect(_circle, findsOneWidget);
    final icon = tester.widget<Icon>(
        find.descendant(of: _circle, matching: find.byType(Icon)));
    expect(icon.color, Colors.white);
  });
}
