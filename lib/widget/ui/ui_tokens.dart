import 'package:flutter/material.dart';
import 'package:suraj_anime/app/utils/responsive.dart';
import 'package:suraj_anime/theme/app_color.dart';
import 'package:suraj_anime/theme/theme.dart';

/// Shared layout and type tokens for every restyled screen.
const double kPageGutter = 16;
const double kPageGutterTablet = 24;
const double kSectionGap = 24;
/// The redesign's bar: 8 + (4 + 22 + 4 + 14 + 4 + 2 + 4) + 8.
const double kBottomNavHeight = 70;

/// The gutter of a phone whose window is 600 dp or wider: turned sideways on
/// the watch page. What every wide window had before tablets got their own.
const double _kPageGutterWidePhone = 20;

/// Shapes: posters are tight, cards and inputs soft, sheets softer; buttons
/// and pills are stadiums.
const double kPosterRadius = 6;
const double kCardRadius = 12;
const double kSheetRadius = 16;

/// Page gutter: 24 on a tablet, 16 on a phone, and 20 on a phone whose
/// window is 600 dp or wider (sideways), as it was before the tablet layouts.
double pageGutter(BuildContext c) {
  if (c.isTabletUi) return kPageGutterTablet;
  return c.isTabletLayout ? _kPageGutterWidePhone : kPageGutter;
}

/// Space a scrolling body must leave for the opaque bottom nav (none on wide
/// devices, which use a rail).
///
/// Under the shell's `extendBody: true` the Scaffold folds the bar (64 + inset)
/// into the body's `padding.bottom` and zeroes `viewPadding`; outside a shell
/// `padding` is just the inset and `viewPadding` equals it. The max of the two
/// readings is the bar height either way, counted exactly once.
double bottomNavClearance(BuildContext c) {
  if (c.isWideDevice) return 0;
  final padding = MediaQuery.paddingOf(c).bottom;
  final bar = kBottomNavHeight + MediaQuery.viewPaddingOf(c).bottom;
  return padding > bar ? padding : bar;
}

// The type scale of docs/design/kiro-stitch/kiro_design_system.md: Poppins
// SemiBold for titles, Mulish for everything read or pressed.

/// A greeting or a billboard title (display-lg-mobile).
const TextStyle kDisplayStyle = TextStyle(
  fontFamily: kDisplayFont,
  color: AppColors.text,
  fontSize: 28,
  height: 36 / 28,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.3,
);

/// The title of a page (headline-lg).
const TextStyle kPageTitleStyle = TextStyle(
  fontFamily: kDisplayFont,
  color: AppColors.text,
  fontSize: 24,
  height: 32 / 24,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.2,
);

/// A title inside a page: an app bar, a lead story (headline-md).
const TextStyle kHeadlineStyle = TextStyle(
  fontFamily: kDisplayFont,
  color: AppColors.text,
  fontSize: 20,
  height: 28 / 20,
  fontWeight: FontWeight.w600,
  letterSpacing: -0.1,
);

/// A shelf or section header (title-md).
const TextStyle kSectionTitleStyle = TextStyle(
  fontFamily: kDisplayFont,
  color: AppColors.text,
  fontSize: 16,
  height: 22 / 16,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);

/// The title of a list row (label-lg).
const TextStyle kRowTitleStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);

const TextStyle kRowSubtitleStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.textMuted,
  fontSize: 13,
  fontWeight: FontWeight.w500,
);

/// Body copy that leads (body-lg).
const TextStyle kBodyLargeStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 16,
  height: 24 / 16,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
);

/// Body copy (body-md).
const TextStyle kBodyStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 14,
  height: 20 / 14,
  fontWeight: FontWeight.w400,
  letterSpacing: 0,
);

/// Metadata and captions (body-sm).
const TextStyle kCaptionStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.textMuted,
  fontSize: 12,
  height: 16 / 12,
  fontWeight: FontWeight.w400,
  letterSpacing: 0.1,
);

/// A button label (label-lg).
const TextStyle kLabelLargeStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);

/// A field label, a pill, a quiet link (label-md).
const TextStyle kLabelStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 13,
  height: 18 / 13,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.1,
);

/// A badge, a nav label (label-sm).
const TextStyle kLabelSmallStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 11,
  height: 14 / 11,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.2,
);

const TextStyle kGroupCaptionStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.textMuted,
  fontSize: 13,
  fontWeight: FontWeight.w700,
);

/// Running text that is read at length: a news article's body.
const TextStyle kArticleBodyStyle = TextStyle(
  fontFamily: 'Mulish',
  color: AppColors.text,
  fontSize: 16,
  fontWeight: FontWeight.w500,
  height: 1.6,
);
