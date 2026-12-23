import 'package:flutter/material.dart';
import 'package:suraj_anime/theme/app_color.dart';

class KineticColors {
  KineticColors._();

  static const Color primary = AppColors.hiAnime;
  static const Color background = Color(0xFF0A0A0F);
  static const Color surface = Color(0xFF13131A);
  static const Color surfaceContainer = Color(0xFF1A1A25);
  static const Color surfaceContainerHigh = Color(0xFF22222E);
  static const Color onSurface = Color(0xFFE8E8F0);
  static const Color onSurfaceVariant = Color(0xFF9090A0);
  static const Color outline = Color(0xFF606070);
  static const Color outlineVariant = Color(0xFF3A3A4A);
  static const Color error = Color(0xFFCF6679);
}

class KineticTypography {
  KineticTypography._();

  static const TextStyle headlineLg = TextStyle(
    color: KineticColors.onSurface,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.5,
  );

  static const TextStyle headlineMd = TextStyle(
    color: KineticColors.onSurface,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
  );

  static const TextStyle headlineSm = TextStyle(
    color: KineticColors.onSurface,
    fontSize: 18,
    fontWeight: FontWeight.w700,
  );

  static const TextStyle sectionLabel = TextStyle(
    color: KineticColors.onSurface,
    fontSize: 12,
    fontWeight: FontWeight.w800,
    letterSpacing: 1.5,
  );

  static const TextStyle labelLg = TextStyle(
    color: KineticColors.onSurface,
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );

  static const TextStyle labelSm = TextStyle(
    color: KineticColors.onSurfaceVariant,
    fontSize: 12,
    fontWeight: FontWeight.w400,
  );

  static const TextStyle bodySm = TextStyle(
    color: KineticColors.onSurfaceVariant,
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.5,
  );
}

class KineticGradients {
  KineticGradients._();

  static const LinearGradient primaryCta = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.hiAnime, Color(0xFFFF5E8A)],
  );
}

class KineticComponents {
  KineticComponents._();

  static Widget neonChip(String label, {Color? bgColor, Color? textColor}) {
    final fg = textColor ?? KineticColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor ?? KineticColors.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  static BoxDecoration primaryCtaDecoration() => BoxDecoration(
        gradient: KineticGradients.primaryCta,
        borderRadius: BorderRadius.circular(14),
      );
}
