import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

/// The design tokens of the Kiro redesign (the Stitch mocks, e.g.
/// "Kiro — Home (Resume-First)"): colours, radii, spacing and motion.
///
/// One place for every redesigned page. The values are the mock's Tailwind
/// config, verbatim; the names are its names in lowerCamelCase. Text styles
/// are in [KiroText].
abstract final class KiroTokens {
  // ── Colours ──────────────────────────────────────────────────────────────
  // Mugen Pro: Kiro's navy surfaces, with the blue accent family replaced by
  // mint around #3EB489. Fills of the accent ([primaryContainer]) carry DARK
  // text ([onPrimaryContainer], 6.1:1); the light [primary] reads on the
  // page (11.1:1 on [background]). Contrast table in CLAUDE.md.
  static const Color primary = Color(0xFF6FDDB0);
  static const Color onPrimary = Color(0xFF003826);
  static const Color primaryContainer = Color(0xFF3EB489);
  static const Color onPrimaryContainer = Color(0xFF00281A);
  static const Color secondary = Color(0xFF6FDDB0);
  static const Color onSecondary = Color(0xFF003826);
  static const Color secondaryContainer = Color(0xFF1E4D3B);
  static const Color onSecondaryContainer = Color(0xFFA6E3C8);
  static const Color tertiary = Color(0xFF8BE3C0);
  static const Color onTertiary = Color(0xFF003826);
  static const Color tertiaryContainer = Color(0xFF1A7A5A);
  static const Color onTertiaryContainer = Color(0xFFE0FFF1);
  static const Color error = Color(0xFFFFB4AB);
  static const Color onError = Color(0xFF690005);
  static const Color errorContainer = Color(0xFF93000A);
  static const Color onErrorContainer = Color(0xFFFFDAD6);
  static const Color background = Color(0xFF10141A);
  static const Color onBackground = Color(0xFFDFE2EB);
  static const Color surface = Color(0xFF10141A);
  static const Color surfaceDim = Color(0xFF10141A);
  static const Color surfaceBright = Color(0xFF353940);
  static const Color surfaceContainerLowest = Color(0xFF0A0E14);
  static const Color surfaceContainerLow = Color(0xFF181C22);
  static const Color surfaceContainer = Color(0xFF1C2026);
  static const Color surfaceContainerHigh = Color(0xFF262A31);
  static const Color surfaceContainerHighest = Color(0xFF31353C);
  static const Color onSurface = Color(0xFFDFE2EB);
  static const Color surfaceVariant = Color(0xFF434655);
  static const Color onSurfaceVariant = Color(0xFFC3C6D7);
  static const Color outline = Color(0xFF8D90A0);
  static const Color outlineVariant = Color(0xFF434655);
  static const Color inverseSurface = Color(0xFFDFE2EB);
  static const Color inverseOnSurface = Color(0xFF2D3137);
  static const Color inversePrimary = Color(0xFF006C4C);
  static const Color shadow = Color(0xFF000000);
  static const Color scrim = Color(0xFF000000);

  /// `surface-container-lowest/90` and `/95`: the badge and header fills.
  static const Color surfaceContainerLowest90 = Color(0xE60A0E14);
  static const Color surfaceContainerLowest95 = Color(0xF20A0E14);

  // ── Radii ────────────────────────────────────────────────────────────────
  static const double radiusXs = 4;
  static const double radiusSm = 6;
  static const double radiusDefault = 6;
  static const double radiusMd = 8;
  static const double radiusLg = 12;
  static const double radiusFull = 9999;

  static const BorderRadius borderXs = BorderRadius.all(Radius.circular(4));
  static const BorderRadius borderSm = BorderRadius.all(Radius.circular(6));
  static const BorderRadius borderMd = BorderRadius.all(Radius.circular(8));
  static const BorderRadius borderLg = BorderRadius.all(Radius.circular(12));

  // ── Spacing ──────────────────────────────────────────────────────────────
  static const double gutterXs = 4;
  static const double gutterSm = 8;
  static const double gutterMd = 12;
  static const double gutterLg = 16;
  static const double gutterXl = 24;
  static const double section = 28;
  static const double pageMargin = 16;

  // ── Motion ───────────────────────────────────────────────────────────────
  static const Duration stateChange = Duration(milliseconds: 120);
  static const Duration surfaceEnter = Duration(milliseconds: 220);
  static const Duration surfaceExit = Duration(milliseconds: 150);
  static const Curve stateChangeCurve = Curves.easeOut;
  static const Curve surfaceEnterCurve = Cubic(0.2, 0, 0, 1);
  static const Curve surfaceExitCurve = Cubic(0.3, 0, 1, 1);

  // ── Fonts ────────────────────────────────────────────────────────────────
  /// Display and headline styles. Bundled: assets/fonts/SpaceGrotesk.
  static const String displayFont = 'Space Grotesk';

  /// Title, body and label styles. Bundled: assets/fonts/InstrumentSans.
  static const String bodyFont = 'Instrument Sans';
}

/// The mock's type scale. Height is line height / font size, as Flutter
/// takes it; every style is coloured `on-surface` and callers `copyWith` the
/// colour they need. `tabular` is the mock's `tabular-nums`.
abstract final class KiroText {
  static const TextStyle displayLg = TextStyle(
    fontFamily: KiroTokens.displayFont,
    fontSize: 36,
    height: 40 / 36,
    letterSpacing: -0.75,
    fontWeight: FontWeight.w700,
    color: KiroTokens.onSurface,
  );
  static const TextStyle displayLgMobile = TextStyle(
    fontFamily: KiroTokens.displayFont,
    fontSize: 28,
    height: 32 / 28,
    letterSpacing: -0.5,
    fontWeight: FontWeight.w700,
    color: KiroTokens.onSurface,
  );
  static const TextStyle headlineLg = TextStyle(
    fontFamily: KiroTokens.displayFont,
    fontSize: 24,
    height: 28 / 24,
    letterSpacing: -0.4,
    fontWeight: FontWeight.w700,
    color: KiroTokens.onSurface,
  );
  static const TextStyle headlineMd = TextStyle(
    fontFamily: KiroTokens.displayFont,
    fontSize: 20,
    height: 24 / 20,
    letterSpacing: -0.25,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );

  /// `title-lg`. The mock sets section headings in it with the headline
  /// face; [sectionTitle] is that pairing.
  static const TextStyle titleLg = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 18,
    height: 22 / 18,
    letterSpacing: -0.15,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );
  static const TextStyle titleMd = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 15,
    height: 20 / 15,
    letterSpacing: 0,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );
  static const TextStyle bodyMd = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 14,
    height: 20 / 14,
    letterSpacing: 0,
    fontWeight: FontWeight.w400,
    color: KiroTokens.onSurface,
  );
  static const TextStyle bodySm = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 12,
    height: 16 / 12,
    letterSpacing: 0.1,
    fontWeight: FontWeight.w400,
    color: KiroTokens.onSurface,
  );
  static const TextStyle labelLg = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 14,
    height: 18 / 14,
    letterSpacing: 0.1,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );
  static const TextStyle labelMd = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 12,
    height: 16 / 12,
    letterSpacing: 0.2,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );
  static const TextStyle labelSm = TextStyle(
    fontFamily: KiroTokens.bodyFont,
    fontSize: 11,
    height: 14 / 11,
    letterSpacing: 0.3,
    fontWeight: FontWeight.w400,
    color: KiroTokens.onSurface,
  );

  /// `font-headline text-title-lg`: the section headings of the mock.
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: KiroTokens.displayFont,
    fontSize: 18,
    height: 22 / 18,
    letterSpacing: -0.15,
    fontWeight: FontWeight.w600,
    color: KiroTokens.onSurface,
  );

  /// `tabular-nums`, for counts, episode numbers and times.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];
}

/// The colours of a catalogue tag -- text, fill and hairline -- so Hindi and
/// Sub/Dub read apart at a glance: Hindi in saffron, Sub/Dub (and its SUB /
/// DUB variants) in Kiro's sky blue, each on a dark tint of its own hue. The
/// blue is a catalogue colour, not the accent, so it stayed when the accent
/// went mint.
/// Text on fill is well over 4.5:1 for both.
class CatalogueTagColors {
  const CatalogueTagColors(this.text, this.fill, this.border);
  final Color text;
  final Color fill;
  final Color border;

  static const hindi = CatalogueTagColors(
      Color(0xFFFFB86B), Color(0xE63A2208), Color(0x80FFB86B));
  static const subDub = CatalogueTagColors(
      Color(0xFF7BD0FF), Color(0xE60B2A40), Color(0x807BD0FF));

  /// The colours for a tag reading [label], or null when it names no
  /// catalogue (EP 03, Live, ...), which keeps its own look.
  static CatalogueTagColors? of(String label) {
    final l = label.trim().toUpperCase();
    if (l == 'HINDI') return hindi;
    if (l == 'SUB/DUB' || l == 'SUB' || l == 'DUB') return subDub;
    return null;
  }
}
