import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';
import 'package:suraj_anime/widget/ui/app_buttons.dart';
import 'package:suraj_anime/widget/ui/page_app_bar.dart';
import 'package:suraj_anime/widget/ui/ui_tokens.dart';

Widget _host(Widget child) => MaterialApp(
      theme: darkTheme,
      home: Scaffold(body: Center(child: child)),
    );

// What the button actually paints: the Material under it.
Material _material(WidgetTester t, Finder f) => t.widget<Material>(
    find.descendant(of: f, matching: find.byType(Material)).first);

Color? _bg(WidgetTester t, Finder f) => _material(t, f).color;
Color? _fg(WidgetTester t, Finder f) => _material(t, f).textStyle?.color;
ShapeBorder? _shape(WidgetTester t, Finder f) => _material(t, f).shape;

void main() {
  group('the Mugen Pro palette', () {
    test('surfaces step from charcoal, text from off-white', () {
      expect(AppColors.background, const Color(0xFF1D1D1F));
      expect(AppColors.surface, const Color(0xFF262629));
      expect(AppColors.surfaceElevated, const Color(0xFF303034));
      expect(AppColors.border, const Color(0xFF3A3A3E));
      expect(AppColors.text, const Color(0xFFF5F5F7));
      expect(AppColors.textMuted, const Color(0xFFAAAAAA));
      expect(AppColors.textFaint, const Color(0xFF8E8E93));
    });

    test('one blue accent, with its pressed and soft forms', () {
      expect(AppColors.brand, const Color(0xFF3EB489));
      expect(AppColors.brandDark, const Color(0xFF2E8F6C));
      expect(AppColors.brandSoft, const Color(0x1F3EB489));
      expect(AppColors.partyAccent, AppColors.brand);
      expect(AppColors.gold, const Color(0xFFFFC107));
    });

    test('the legacy accent names all follow the accent', () {
      expect(AppColors.primaryRed, const Color(0xFF3EB489));
      expect(AppColors.primary, const Color(0xFF3EB489));
      expect(AppColors.hiAnime, const Color(0xFF3EB489));
    });
  });

  group('actions', () {
    testWidgets('the primary button is an off-white pill with dark text',
        (t) async {
      await t.pumpWidget(_host(PrimaryButton(label: 'Play', onPressed: () {})));
      final f = find.byType(FilledButton);
      expect(_bg(t, f), const Color(0xFFF5F5F7));
      expect(_fg(t, f), const Color(0xFF1D1D1F));
      expect(_shape(t, f), isA<StadiumBorder>());
      expect(t.getSize(f).height, 48);
    });

    testWidgets('its spinner is dark, so it shows on the light fill',
        (t) async {
      await t.pumpWidget(_host(
          PrimaryButton(label: 'Play', onPressed: () {}, loading: true)));
      final spinner = t.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator));
      expect(spinner.color, const Color(0xFF1D1D1F));
    });

    testWidgets('the secondary button is a faint off-white pill', (t) async {
      await t.pumpWidget(
          _host(SecondaryButton(label: 'My List', onPressed: () {})));
      final f = find.byType(FilledButton);
      expect(_bg(t, f), const Color(0x1FF5F5F7));
      expect(_fg(t, f), const Color(0xFFF5F5F7));
      expect(_shape(t, f), isA<StadiumBorder>());
    });

    testWidgets('a plain FilledButton is off-white too, never accent-filled',
        (t) async {
      await t.pumpWidget(
          _host(FilledButton(onPressed: () {}, child: const Text('Go'))));
      final f = find.byType(FilledButton);
      expect(_bg(t, f), const Color(0xFFF5F5F7));
      expect(_fg(t, f), const Color(0xFF1D1D1F));
    });
  });

  group('the theme', () {
    test('primary is the action colour and what sits on it is dark', () {
      expect(darkTheme.colorScheme.primary, const Color(0xFFF5F5F7));
      expect(darkTheme.colorScheme.onPrimary, const Color(0xFF1D1D1F));
      expect(darkTheme.colorScheme.secondary, const Color(0xFF3EB489));
      expect(darkTheme.colorScheme.surface, const Color(0xFF262629));
      expect(darkTheme.scaffoldBackgroundColor, const Color(0xFF1D1D1F));
    });

    test('progress is the accent', () {
      expect(darkTheme.progressIndicatorTheme.color, const Color(0xFF3EB489));
    });

    testWidgets('a text field is a filled, outlined box of radius 12',
        (t) async {
      await t.pumpWidget(_host(const SizedBox(width: 300, child: TextField())));
      final d = t
          .widget<InputDecorator>(find.byType(InputDecorator))
          .decoration
          .applyDefaults(darkTheme.inputDecorationTheme);
      expect(d.filled, isTrue);
      expect(d.fillColor, const Color(0xFF262629));
      final enabled = d.enabledBorder! as OutlineInputBorder;
      expect(enabled.borderRadius, BorderRadius.circular(12));
      expect(enabled.borderSide.color, const Color(0xFF3A3A3E));
      final focused = d.focusedBorder! as OutlineInputBorder;
      expect(focused.borderSide.color, const Color(0xFFF5F5F7));
    });

    testWidgets('a page asks for charcoal system bars with light icons',
        (t) async {
      for (final transparent in [false, true]) {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await t.pumpWidget(MaterialApp(
          theme: darkTheme,
          home: Scaffold(
            appBar: PageAppBar(
                title: 'Settings',
                transparentUntilScroll: transparent ? scroll : null),
            body: ListView(controller: scroll),
          ),
        ));
        final regions = t.widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(
            find.byWidgetPredicate(
                (w) => w is AnnotatedRegion<SystemUiOverlayStyle>));
        expect(regions, isNotEmpty);
        for (final r in regions) {
          expect(r.value.systemNavigationBarColor, const Color(0xFF1D1D1F));
          expect(r.value.statusBarIconBrightness, Brightness.light);
          expect(r.value.statusBarColor, Colors.transparent);
        }
      }
    });

    test('sheets are the elevated surface with a 16 px top radius', () {
      final sheet = darkTheme.bottomSheetTheme;
      expect(sheet.backgroundColor, const Color(0xFF303034));
      expect(
          sheet.shape,
          const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(16))));
    });
  });

  group('type', () {
    void expectStyle(TextStyle s, String family, double size, double line,
        FontWeight weight) {
      expect(s.fontFamily, family);
      expect(s.fontSize, size);
      expect(s.fontSize! * s.height!, closeTo(line, 0.01));
      expect(s.fontWeight, weight);
    }

    test('titles are Poppins SemiBold on the export scale', () {
      expectStyle(kDisplayStyle, kDisplayFont, 28, 36, FontWeight.w600);
      expectStyle(kPageTitleStyle, kDisplayFont, 24, 32, FontWeight.w600);
      expectStyle(kHeadlineStyle, kDisplayFont, 20, 28, FontWeight.w600);
      expectStyle(kSectionTitleStyle, kDisplayFont, 16, 22, FontWeight.w600);
    });

    test('body and labels are Mulish on the export scale', () {
      expectStyle(kBodyLargeStyle, 'Mulish', 16, 24, FontWeight.w400);
      expectStyle(kBodyStyle, 'Mulish', 14, 20, FontWeight.w400);
      expectStyle(kCaptionStyle, 'Mulish', 12, 16, FontWeight.w400);
      expectStyle(kLabelLargeStyle, 'Mulish', 15, 20, FontWeight.w600);
      expectStyle(kRowTitleStyle, 'Mulish', 15, 20, FontWeight.w600);
      expectStyle(kLabelStyle, 'Mulish', 13, 18, FontWeight.w600);
      expectStyle(kLabelSmallStyle, 'Mulish', 11, 14, FontWeight.w600);
    });

    test('no token leaves letter spacing to Material, which would add it',
        () {
      // The design's spacing per style; a null here inherits Material 3's
      // 0.25 to 0.5 from the ambient text style.
      expect(kDisplayStyle.letterSpacing, -0.3);
      expect(kPageTitleStyle.letterSpacing, -0.2);
      expect(kHeadlineStyle.letterSpacing, -0.1);
      for (final s in [
        kSectionTitleStyle,
        kRowTitleStyle,
        kBodyLargeStyle,
        kBodyStyle,
        kLabelLargeStyle,
      ]) {
        expect(s.letterSpacing, 0);
      }
      expect(kCaptionStyle.letterSpacing, 0.1);
      expect(kLabelStyle.letterSpacing, 0.1);
      expect(kLabelSmallStyle.letterSpacing, 0.2);
    });

    test('shapes', () {
      expect(kCardRadius, 12);
      expect(kPosterRadius, 6);
      expect(kSheetRadius, 16);
    });
  });
}
