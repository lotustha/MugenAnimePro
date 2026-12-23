import 'package:flutter/material.dart';

/// The Kiro palette, recoloured for Mugen Pro: charcoal surfaces, off-white
/// actions, one mint accent (#3EB489).
///
/// Three stepped charcoal surfaces separated by 1px hairlines. The primary
/// action of a screen is an off-white pill with dark text ([action] /
/// [onAction]); the mint [brand] is the accent and is kept for the logo,
/// progress, the selected navigation marker, unread dots, links in running
/// text and focus. It is never a button fill. Gold is for VIP and ratings.
/// Every page reads its colours from here; the NooN-era names (`hiAnime`,
/// `darkBackground`, `greyText`) are kept as aliases.
/// Source: docs/design/kiro-stitch/kiro_design_system.md.
class AppColors {
  AppColors._();

  // --------------------------------------------------------------- brand
  /// The one accent: logo, progress, selected marker, unread dot, links,
  /// focus. Not a button fill; see [action].
  static const Color brand = Color(0xFF3EB489);

  /// Pressed / darker accent.
  static const Color brandDark = Color(0xFF2E8F6C);

  /// Tinted fill behind an accent row (12% accent).
  static const Color brandSoft = Color(0x1F3EB489);

  /// Fill of the primary action of a screen, and of a selected pill.
  static const Color action = Color(0xFFF5F5F7);

  /// Text, icon and spinner on [action].
  static const Color onAction = Color(0xFF1D1D1F);

  /// Fill of a secondary action (12% off-white).
  static const Color actionSoft = Color(0x1FF5F5F7);

  /// Gold: VIP, ratings, "best of".
  static const Color gold = Color(0xFFFFC107);

  /// Watch party and host states: the one accent.
  static const Color partyAccent = brand;

  // ------------------------------------------------------------ surfaces
  /// Page background.
  static const Color background = Color(0xFF1D1D1F);

  /// Cards, sheets, chips at rest.
  static const Color surface = Color(0xFF262629);

  /// Dialogs, bottom sheets, elevated cards.
  static const Color surfaceElevated = Color(0xFF303034);

  /// 1px separators and card outlines.
  static const Color border = Color(0xFF3A3A3E);

  // ---------------------------------------------------------------- text
  static const Color text = Color(0xFFF5F5F7);
  static const Color textMuted = Color(0xFFAAAAAA);
  static const Color textFaint = Color(0xFF8E8E93);

  // -------------------------------------------------------------- states
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFFFC107);
  static const Color danger = Color(0xFFF87171);

  // ------------------------------------------------- NooN-era aliases
  // Kept so existing widgets keep compiling and pick up the new palette.
  static const Color primaryRed = brand;
  static const Color disabledColor = textFaint;
  static const Color darkBackground = background;
  static const Color lightBackground = Color(0xFFFFFFFF);
  static const Color textDark = text;
  static const Color textLight = text;
  static const Color greyText = textMuted;
  static const Color indicatorInactive = textFaint;
  static const Color primary = brand;

  /// Was Colors.cyan across the app: the accent.
  static const Color hiAnime = brand;
  static const Color hiAnimeDarkGreen = brandDark;

  /// Was the manga mint; a soft tint of the accent.
  static const Color hiAnimeSecondary = Color(0xFF9FE3C6);
  static const Color hiAnimeTetradic = Color(0xFFCFF3E3);
  static const Color hiAnimeDark = surfaceElevated;
  static const Color secondary = textMuted;
  static const Color tertiary = partyAccent;
  static const Color surfaceLegacy = surface;
  static const Color error = danger;
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onSecondary = Color(0xFFFFFFFF);
  static const Color onTertiary = Color(0xFFFFFFFF);
  // NooN used these two as dark tints behind cards (they were #1C1B1F), not
  // as "on" colours; keep them dark or every such card turns grey.
  static const Color onBackground = surfaceElevated;
  static const Color onSurface = surfaceElevated;
  static const Color onError = Color(0xFFFFFFFF);
}
