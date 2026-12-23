import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_color.dart';

/// Display face for titles and section headers; Mulish stays for body copy.
const String kDisplayFont = 'Poppins';

TextTheme _textTheme(Color body, Color muted) => TextTheme(
      displayLarge: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          color: body,
          height: 1.15),
      headlineLarge: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          color: body,
          height: 1.2),
      headlineMedium: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: body,
          height: 1.25),
      headlineSmall: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: body),
      titleLarge: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: body),
      titleMedium: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: body),
      titleSmall:
          TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: body),
      bodyLarge: TextStyle(fontSize: 15, color: body, height: 1.5),
      bodyMedium: TextStyle(fontSize: 13, color: muted, height: 1.5),
      bodySmall: TextStyle(fontSize: 11, color: muted),
      labelLarge:
          TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: body),
      labelMedium:
          TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
      labelSmall: TextStyle(fontSize: 11, color: muted),
    );

const StadiumBorder _pill = StadiumBorder();
final RoundedRectangleBorder _card =
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
final RoundedRectangleBorder _dialog =
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

/// Status and navigation bars over an ordinary page: charcoal, light icons.
const SystemUiOverlayStyle kSystemBars = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  statusBarBrightness: Brightness.dark,
  systemNavigationBarColor: AppColors.background,
  systemNavigationBarIconBrightness: Brightness.light,
);

/// Kiro dark. The app ships dark-only; this is the theme in use. Material's
/// `primary` is the off-white action colour, so a stock button is an
/// off-white pill; the blue accent is `secondary`.
final darkTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.dark,
  fontFamily: 'Mulish',
  primaryColor: AppColors.action,
  scaffoldBackgroundColor: AppColors.background,
  canvasColor: AppColors.background,
  cardColor: AppColors.surface,
  dividerColor: AppColors.border,
  splashColor: AppColors.text.withValues(alpha: 0.08),
  highlightColor: Colors.white.withValues(alpha: 0.04),
  colorScheme: const ColorScheme.dark(
    primary: AppColors.action,
    onPrimary: AppColors.onAction,
    secondary: AppColors.brand,
    // Dark on the mint accent: white on #3EB489 is only 2.6:1.
    onSecondary: Color(0xFF00281A),
    tertiary: AppColors.gold,
    onTertiary: Colors.black,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    surfaceContainerHighest: AppColors.surfaceElevated,
    outline: AppColors.border,
    error: AppColors.danger,
    onError: Colors.black,
  ),
  textTheme: _textTheme(AppColors.text, AppColors.textMuted),
  appBarTheme: const AppBarTheme(
    backgroundColor: AppColors.background,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: false,
    systemOverlayStyle: kSystemBars,
    iconTheme: IconThemeData(color: AppColors.text),
    titleTextStyle: TextStyle(
      fontFamily: kDisplayFont,
      fontSize: 20,
      height: 28 / 20,
      fontWeight: FontWeight.w600,
      color: AppColors.text,
    ),
  ),
  bottomNavigationBarTheme: const BottomNavigationBarThemeData(
    type: BottomNavigationBarType.fixed,
    backgroundColor: AppColors.background,
    selectedItemColor: AppColors.brand,
    unselectedItemColor: AppColors.textFaint,
    selectedLabelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
    unselectedLabelStyle: TextStyle(fontSize: 11),
    elevation: 0,
  ),
  navigationRailTheme: const NavigationRailThemeData(
    backgroundColor: AppColors.background,
    selectedIconTheme: IconThemeData(color: AppColors.brand),
    unselectedIconTheme: IconThemeData(color: AppColors.textFaint),
    indicatorColor: AppColors.brandSoft,
  ),
  cardTheme: CardThemeData(
    color: AppColors.surface,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: _card,
    margin: EdgeInsets.zero,
  ),
  dialogTheme: DialogThemeData(
    backgroundColor: AppColors.surfaceElevated,
    surfaceTintColor: Colors.transparent,
    shape: _dialog,
    titleTextStyle: const TextStyle(
      fontFamily: kDisplayFont,
      fontSize: 18,
      fontWeight: FontWeight.w600,
      color: AppColors.text,
    ),
    contentTextStyle:
        const TextStyle(fontSize: 14, color: AppColors.textMuted, height: 1.5),
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: AppColors.surfaceElevated,
    surfaceTintColor: Colors.transparent,
    modalBackgroundColor: AppColors.surfaceElevated,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    showDragHandle: true,
    dragHandleColor: AppColors.border,
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: AppColors.action,
      foregroundColor: AppColors.onAction,
      disabledBackgroundColor: AppColors.surfaceElevated,
      disabledForegroundColor: AppColors.textFaint,
      elevation: 0,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      shape: _pill,
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.action,
      foregroundColor: AppColors.onAction,
      minimumSize: const Size(44, 44),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      shape: _pill,
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.text,
      side: const BorderSide(color: AppColors.border),
      minimumSize: const Size(44, 44),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
      shape: _pill,
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: AppColors.text,
      minimumSize: const Size(44, 44),
      textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
    ),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      foregroundColor: AppColors.text,
      minimumSize: const Size(44, 44),
    ),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: AppColors.surface,
    selectedColor: AppColors.action,
    disabledColor: AppColors.surface,
    side: const BorderSide(color: AppColors.border),
    labelStyle: const TextStyle(
        fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text),
    secondaryLabelStyle: const TextStyle(
        fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.onAction),
    shape: _pill,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: AppColors.surface,
    hintStyle: const TextStyle(color: AppColors.textFaint),
    labelStyle: const TextStyle(color: AppColors.textMuted),
    prefixIconColor: AppColors.textMuted,
    suffixIconColor: AppColors.textMuted,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.text, width: 1.5),
    ),
    errorBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: AppColors.danger),
    ),
  ),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: AppColors.brand,
    selectionColor: AppColors.brandSoft,
    selectionHandleColor: AppColors.brand,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: AppColors.brand,
    linearTrackColor: AppColors.border,
    circularTrackColor: AppColors.border,
  ),
  sliderTheme: const SliderThemeData(
    activeTrackColor: AppColors.brand,
    inactiveTrackColor: AppColors.border,
    thumbColor: AppColors.brand,
    overlayColor: AppColors.brandSoft,
  ),
  switchTheme: SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected) ? Colors.white : AppColors.textMuted),
    trackColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected) ? AppColors.brand : AppColors.border),
    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
  ),
  checkboxTheme: CheckboxThemeData(
    fillColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.selected)
            ? AppColors.brand
            : Colors.transparent),
    side: const BorderSide(color: AppColors.textMuted, width: 1.5),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
  ),
  tabBarTheme: const TabBarThemeData(
    labelColor: AppColors.text,
    unselectedLabelColor: AppColors.textMuted,
    indicatorColor: AppColors.brand,
    dividerColor: AppColors.border,
    labelStyle: TextStyle(fontWeight: FontWeight.w700),
  ),
  listTileTheme: const ListTileThemeData(
    iconColor: AppColors.textMuted,
    textColor: AppColors.text,
    tileColor: Colors.transparent,
  ),
  snackBarTheme: SnackBarThemeData(
    backgroundColor: AppColors.surfaceElevated,
    contentTextStyle: const TextStyle(color: AppColors.text),
    actionTextColor: AppColors.brand,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  ),
  dividerTheme:
      const DividerThemeData(color: AppColors.border, thickness: 1, space: 1),
  indicatorColor: AppColors.brand,
);

/// The app does not ship a light mode; this keeps [ThemeMode.light] usable
/// without a second design.
final lightTheme = darkTheme;
