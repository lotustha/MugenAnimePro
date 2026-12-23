import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/app/data/sources/catalogue_source.dart';
import 'package:suraj_anime/app/modules/wallpapers/views/wallpaper_tile.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/kiro_tokens.dart';
import 'package:suraj_anime/widget/language_badge.dart';
import 'package:suraj_anime/widget/ui/poster_badge.dart';

/// The page colour at 90%: the badge's fill over a poster.
const _neutral = Color(0xE61D1D1F);

Future<void> _pump(WidgetTester tester, Widget badge) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Align(alignment: Alignment.topLeft, child: badge)),
    ));

Finder _in(Type host, Finder what) =>
    find.descendant(of: find.byType(host), matching: what);

BoxDecoration _fill(WidgetTester tester, Type host) =>
    tester.widget<DecoratedBox>(_in(host, find.byType(DecoratedBox))).decoration
        as BoxDecoration;

void _expectBadgeText(WidgetTester tester, String label,
    {Color color = AppColors.text}) {
  final text = tester.widget<Text>(find.text(label));
  final style = text.style!;
  expect(style.fontFamily, 'Mulish');
  expect(style.fontSize, 10.5);
  expect(style.fontWeight, FontWeight.w700);
  expect(style.height, 1.25);
  expect(style.letterSpacing, 0.2);
  expect(style.color, color);
  expect(text.maxLines, 1);
}

void main() {
  testWidgets('with an icon: Mulish 10.5/700, a 12 px icon, the dark fill',
      (tester) async {
    await _pump(tester,
        const PosterBadge(label: 'Live', icon: Icons.play_arrow_rounded));

    _expectBadgeText(tester, 'Live');
    final icon = tester.widget<Icon>(find.byIcon(Icons.play_arrow_rounded));
    expect(icon.size, 12);
    expect(icon.color, AppColors.text);
    // The icon comes before the label.
    expect(tester.getRect(find.byType(Icon)).right,
        lessThanOrEqualTo(tester.getRect(find.text('Live')).left));

    final fill = _fill(tester, PosterBadge);
    expect(fill.color, _neutral);
    expect(fill.borderRadius, BorderRadius.circular(4));
    final padding =
        tester.widget<Padding>(_in(PosterBadge, find.byType(Padding)).first);
    expect(padding.padding,
        const EdgeInsets.symmetric(horizontal: 6, vertical: 2));
  });

  testWidgets('without an icon there is only the label', (tester) async {
    await _pump(tester, const PosterBadge(label: 'Ended'));
    _expectBadgeText(tester, 'Ended');
    expect(find.byType(Icon), findsNothing);
    expect(_fill(tester, PosterBadge).color, _neutral);
  });

  testWidgets('the icon does not make the badge taller', (tester) async {
    await _pump(
        tester,
        const Row(mainAxisSize: MainAxisSize.min, children: [
          PosterBadge(key: ValueKey('plain'), label: 'Live'),
          PosterBadge(
              key: ValueKey('icon'),
              label: 'Live',
              icon: Icons.play_arrow_rounded),
        ]));
    final plain = tester.getSize(find.byKey(const ValueKey('plain')));
    final withIcon = tester.getSize(find.byKey(const ValueKey('icon')));
    expect(withIcon.height, plain.height);
    expect(withIcon.width, greaterThan(plain.width));
  });

  testWidgets('a colour of its own', (tester) async {
    await _pump(
        tester, const PosterBadge(label: 'Ended', color: AppColors.danger));
    expect(_fill(tester, PosterBadge).color, AppColors.danger);
  });

  testWidgets('LiveBadge is the poster badge: Live with a play arrow',
      (tester) async {
    await _pump(tester, const LiveBadge());
    final badge = tester.widget<PosterBadge>(find.byType(PosterBadge));
    expect(badge.label, 'Live');
    expect(badge.icon, Icons.play_arrow_rounded);
    expect(badge.color, _neutral);
    expect(find.text('Live'), findsOneWidget);
  });

  group('LanguageBadge: each catalogue in its own colours', () {
    testWidgets('Sub/Dub: blue on a dark blue fill', (tester) async {
      await _pump(tester, const LanguageBadge(CatalogueId.anikoto));
      final badge = tester.widget<PosterBadge>(find.byType(PosterBadge));
      expect(badge.label, 'Sub/Dub');
      expect(badge.icon, isNull);
      expect(_fill(tester, LanguageBadge).color, CatalogueTagColors.subDub.fill);
      expect(
          _fill(tester, LanguageBadge).borderRadius, BorderRadius.circular(4));
      _expectBadgeText(tester, 'Sub/Dub', color: CatalogueTagColors.subDub.text);
      expect(find.byType(Icon), findsNothing);
    });

    testWidgets('Hindi: saffron on a dark saffron fill, unlike Sub/Dub',
        (tester) async {
      await _pump(tester, const LanguageBadge(CatalogueId.hindi));
      expect(find.byType(PosterBadge), findsOneWidget);
      expect(_fill(tester, LanguageBadge).color, CatalogueTagColors.hindi.fill);
      _expectBadgeText(tester, 'Hindi', color: CatalogueTagColors.hindi.text);
      expect(CatalogueTagColors.hindi.fill,
          isNot(CatalogueTagColors.subDub.fill));
      expect(CatalogueTagColors.hindi.text,
          isNot(CatalogueTagColors.subDub.text));
    });

    test('SUB and DUB are Sub/Dub; other labels keep their own look', () {
      expect(CatalogueTagColors.of('SUB'), CatalogueTagColors.subDub);
      expect(CatalogueTagColors.of('DUB'), CatalogueTagColors.subDub);
      expect(CatalogueTagColors.of('HINDI'), CatalogueTagColors.hindi);
      expect(CatalogueTagColors.of('EP 03'), isNull);
      expect(CatalogueTagColors.of('Live'), isNull);
    });

    testWidgets('its size is the size it had before', (tester) async {
      // The old widget, as it was: a DecoratedBox, 6×2 padding, one line.
      const before = DecoratedBox(
        key: ValueKey('before'),
        decoration: BoxDecoration(
          color: _neutral,
          borderRadius: BorderRadius.all(Radius.circular(4)),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(
            'Sub/Dub',
            maxLines: 1,
            style: TextStyle(
              fontFamily: 'Mulish',
              color: AppColors.text,
              fontSize: 10.5,
              height: 1.25,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
      );
      await _pump(
          tester,
          const Row(mainAxisSize: MainAxisSize.min, children: [
            before,
            LanguageBadge(CatalogueId.anikoto, key: ValueKey('after')),
          ]));
      expect(tester.getSize(find.byKey(const ValueKey('after'))),
          tester.getSize(find.byKey(const ValueKey('before'))));
    });
  });
}
