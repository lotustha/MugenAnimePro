import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/widget/filter_pill.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/app_list_row.dart';
import 'package:suraj_anime/widget/ui/app_search_field.dart';
import 'package:suraj_anime/widget/ui/empty_state.dart';
import 'package:suraj_anime/widget/ui/meta_line.dart';
import 'package:suraj_anime/widget/ui/section_header.dart';
import 'package:suraj_anime/widget/ui/surface_card.dart';

Widget host(Widget child, {double? width, double scale = 1}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width ?? 400, child: child),
          ),
        ),
      ),
    );

Color? bg(WidgetTester t, Finder f) => t
    .widget<ButtonStyleButton>(f)
    .style!
    .backgroundColor!
    .resolve(<WidgetState>{});
Color? fgOf(WidgetTester t, Finder f) => t
    .widget<ButtonStyleButton>(f)
    .style!
    .foregroundColor!
    .resolve(<WidgetState>{});
Color? bgDisabled(WidgetTester t, Finder f) => t
    .widget<ButtonStyleButton>(f)
    .style!
    .backgroundColor!
    .resolve(<WidgetState>{WidgetState.disabled});

void main() {
  group('SectionHeader', () {
    testWidgets('title style, no See all', (t) async {
      await t.pumpWidget(host(const SectionHeader(title: 'Synopsis')));
      final style = t.widget<Text>(find.text('Synopsis')).style!;
      expect(style.fontFamily, 'Poppins');
      expect(style.fontSize, 16);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.color, AppColors.text);
      expect(find.text('See all'), findsNothing);
    });

    testWidgets('See all fires, trailing renders after', (t) async {
      var n = 0;
      await t.pumpWidget(host(SectionHeader(
        title: 'Synopsis',
        onSeeAll: () => n++,
        trailing: const Text('9'),
      )));
      await t.tap(find.text('See all'));
      expect(n, 1);
      expect(t.getTopLeft(find.text('9')).dx,
          greaterThan(t.getTopLeft(find.text('See all')).dx));
    });
  });

  group('buttons', () {
    testWidgets('primary colours and height', (t) async {
      await t.pumpWidget(host(PrimaryButton(label: 'Play', onPressed: () {})));
      final f = find.byType(FilledButton);
      expect(bg(t, f), AppColors.action);
      expect(fgOf(t, f), AppColors.onAction);
      expect(t.getSize(f).height, 48);
    });

    testWidgets('compact is 36', (t) async {
      await t.pumpWidget(
          host(PrimaryButton(label: 'Play', onPressed: () {}, compact: true)));
      expect(t.getSize(find.byType(FilledButton)).height, 36);
    });

    testWidgets('disabled', (t) async {
      await t.pumpWidget(
          host(const PrimaryButton(label: 'Play', onPressed: null)));
      expect(bgDisabled(t, find.byType(FilledButton)),
          AppColors.action.withValues(alpha: 0.38));
    });

    testWidgets('loading shows a spinner and ignores taps', (t) async {
      var n = 0;
      await t.pumpWidget(host(
          PrimaryButton(label: 'Play', onPressed: () => n++, loading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.byType(FilledButton), warnIfMissed: false);
      expect(n, 0);
    });

    testWidgets('the loading spinner draws no track ring', (t) async {
      // The theme's track is a dark ring; the arc here is dark too, so with
      // the ring the spinner reads as a still circle.
      await t.pumpWidget(
          host(PrimaryButton(label: 'Sign in', onPressed: () {}, loading: true)));
      final spinner = t.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator));
      expect(spinner.color, AppColors.onAction);
      expect(spinner.backgroundColor, Colors.transparent);
    });

    testWidgets('secondary colours', (t) async {
      await t.pumpWidget(
          host(SecondaryButton(label: 'My List', onPressed: () {})));
      final f = find.byType(FilledButton);
      expect(bg(t, f), AppColors.actionSoft);
      expect(fgOf(t, f), AppColors.text);
    });

    testWidgets('secondary loading shows a light spinner and ignores taps',
        (t) async {
      var n = 0;
      await t.pumpWidget(host(SecondaryButton(
          label: 'Share',
          icon: Icons.share_rounded,
          onPressed: () => n++,
          loading: true)));
      final spinner = find.byType(CircularProgressIndicator);
      expect(spinner, findsOneWidget);
      final indicator = t.widget<CircularProgressIndicator>(spinner);
      expect(indicator.color, AppColors.text);
      expect(indicator.strokeWidth, 2);
      expect(t.getSize(spinner), const Size(20, 20));
      // The spinner takes the icon's place; the label stays.
      expect(find.byIcon(Icons.share_rounded), findsNothing);
      expect(find.text('Share'), findsOneWidget);
      final f = find.bySubtype<FilledButton>();
      expect(t.widget<FilledButton>(f).onPressed, isNull);
      await t.tap(f, warnIfMissed: false);
      expect(n, 0);
    });

    testWidgets('secondary loading with no icon still shows the spinner',
        (t) async {
      await t.pumpWidget(host(
          SecondaryButton(label: 'Share', onPressed: () {}, loading: true)));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    });

    testWidgets('secondary without loading has its icon and no spinner',
        (t) async {
      var n = 0;
      await t.pumpWidget(host(SecondaryButton(
          label: 'Share', icon: Icons.share_rounded, onPressed: () => n++)));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(Icons.share_rounded), findsOneWidget);
      await t.tap(find.bySubtype<FilledButton>());
      expect(n, 1);
    });

    testWidgets('long label at 1.3x does not overflow', (t) async {
      await t.pumpWidget(host(
        PrimaryButton(
            label: 'Continue · Chapter 1234 · p 37',
            icon: Icons.play_arrow_rounded,
            onPressed: () {}),
        width: 160,
        scale: 1.3,
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('SurfaceCard', () {
    testWidgets('surface colour, radius 12, tap', (t) async {
      var n = 0;
      await t.pumpWidget(host(SurfaceCard(
        onTap: () => n++,
        child: const Text('hi'),
      )));
      final m = t.widget<Material>(find.descendant(
          of: find.byType(SurfaceCard), matching: find.byType(Material)));
      expect(m.color, AppColors.surface);
      expect(m.borderRadius, BorderRadius.circular(12));
      await t.tap(find.text('hi'));
      expect(n, 1);
    });
  });

  group('AppListRow', () {
    testWidgets('heights', (t) async {
      await t.pumpWidget(host(const AppListRow(title: 'Downloads')));
      expect(t.getSize(find.byType(AppListRow)).height, 56);
      await t.pumpWidget(
          host(const AppListRow(title: 'Downloads', subtitle: 'sub')));
      expect(t.getSize(find.byType(AppListRow)).height, 64);
    });

    testWidgets('icon, chevron, tap', (t) async {
      var n = 0;
      await t.pumpWidget(host(AppListRow(
        title: 'Downloads',
        icon: Icons.download,
        chevron: true,
        onTap: () => n++,
      )));
      final icon = t.widget<Icon>(find.byIcon(Icons.download));
      expect(icon.size, 22);
      expect(icon.color, AppColors.textMuted);
      expect(find.byIcon(Icons.chevron_right_rounded), findsOneWidget);
      await t.tap(find.text('Downloads'));
      expect(n, 1);
    });

    testWidgets('group dividers', (t) async {
      await t.pumpWidget(host(const AppListGroup(children: [
        AppListRow(title: 'a'),
        AppListRow(title: 'b'),
        AppListRow(title: 'c'),
      ])));
      final ds = t.widgetList<Divider>(find.byType(Divider)).toList();
      expect(ds.length, 2);
      for (final d in ds) {
        expect(d.indent, 52);
        expect(d.color, AppColors.border);
      }
    });

    testWidgets('AppSwitch colours', (t) async {
      await t.pumpWidget(host(AppSwitch(value: true, onChanged: (_) {})));
      final s = t.widget<Switch>(find.byType(Switch));
      final on = <WidgetState>{WidgetState.selected};
      expect(s.trackColor!.resolve(on), AppColors.action);
      expect(s.thumbColor!.resolve(on), AppColors.onAction);
    });
  });

  group('EmptyState', () {
    testWidgets('full', (t) async {
      var n = 0;
      await t.pumpWidget(host(EmptyState(
        icon: Icons.bookmark_border,
        title: 'Nothing saved yet',
        body: 'Tap My List on any title to keep it here.',
        actionLabel: 'Browse Home',
        onAction: () => n++,
      )));
      final icon = t.widget<Icon>(find.byIcon(Icons.bookmark_border));
      expect(icon.size, 48);
      expect(icon.color, AppColors.textFaint);
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(find.text('Tap My List on any title to keep it here.'),
          findsOneWidget);
      await t.tap(find.text('Browse Home'));
      expect(n, 1);
    });

    testWidgets('no action', (t) async {
      await t.pumpWidget(host(const EmptyState(
          icon: Icons.bookmark_border, title: 'Nothing saved yet')));
      expect(find.byType(SecondaryButton), findsNothing);
    });
  });

  group('meta', () {
    test('capitaliseType', () {
      expect(capitaliseType('series'), 'Series');
      expect(capitaliseType('tv'), 'TV');
      expect(capitaliseType('ONA'), 'ONA');
      expect(capitaliseType('Movie'), 'Movie');
      expect(capitaliseType(''), '');
    });

    testWidgets('MetaLine joins non-empty parts', (t) async {
      await t.pumpWidget(host(const MetaLine(['2024', null, '', 'Series'])));
      expect(find.text('2024  ·  Series'), findsOneWidget);
    });

    testWidgets('MetaLine all empty', (t) async {
      await t.pumpWidget(host(const MetaLine([null, ''])));
      expect(find.byType(Text), findsNothing);
    });
  });

  group('FilterPill', () {
    BoxDecoration deco(WidgetTester t) => t
        .widget<AnimatedContainer>(find.byType(AnimatedContainer))
        .decoration as BoxDecoration;

    testWidgets('filled rest', (t) async {
      await t.pumpWidget(
          host(FilterPill(label: 'Dub 1', onTap: () {}, filled: true)));
      expect(deco(t).color, AppColors.surface);
      expect((deco(t).border as Border).top.color, Colors.transparent);
    });

    testWidgets('filled selected', (t) async {
      await t.pumpWidget(host(FilterPill(
          label: 'Dub 1', onTap: () {}, filled: true, selected: true)));
      expect(deco(t).color, AppColors.action);
      expect((deco(t).border as Border).top.color, AppColors.action);
      expect(
          t.widget<Text>(find.text('Dub 1')).style!.color, AppColors.onAction);
    });

    testWidgets('outlined rest: a hairline, off-white label, no fill',
        (t) async {
      await t.pumpWidget(host(FilterPill(label: 'Dub 1', onTap: () {})));
      expect(deco(t).color, Colors.transparent);
      expect((deco(t).border as Border).top.color, AppColors.border);
      expect(t.widget<Text>(find.text('Dub 1')).style!.color, AppColors.text);
    });

    testWidgets('leading icon before label', (t) async {
      await t.pumpWidget(host(
          FilterPill(label: 'Dub 1', onTap: () {}, leading: Icons.check)));
      expect(t.getTopLeft(find.byIcon(Icons.check)).dx,
          lessThan(t.getTopLeft(find.text('Dub 1')).dx));
    });

    testWidgets('null onTap is display-only', (t) async {
      await t.pumpWidget(host(const FilterPill(label: 'Dub 1', onTap: null)));
      expect(
          find.ancestor(
              of: find.byType(AnimatedContainer),
              matching: find.byType(GestureDetector)),
          findsNothing);
    });
  });

  group('AppSearchField', () {
    testWidgets('off-white text, an off-white focus border, the accent cursor',
        (t) async {
      final c = TextEditingController();
      addTearDown(c.dispose);
      await t.pumpWidget(host(AppSearchField(controller: c)));
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.style!.color, AppColors.text);
      expect(field.cursorColor, AppColors.brand);
      final focused = field.decoration!.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, AppColors.text);
    });
  });
}
