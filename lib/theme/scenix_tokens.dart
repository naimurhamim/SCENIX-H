import 'package:flutter/material.dart';

/// Consistent spacing scale (4/8dp rhythm).
abstract final class ScenixSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Consistent corner radii matching frosted cinema glass containers.
abstract final class ScenixRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
  static const double pill = 999;
}

/// Layout breakpoints for desktop Chrome vs mobile Android views.
abstract final class ScenixLayout {
  static const double wideBreakpoint = 840;
  static const double maxShellWidth = 1440;
  static const double mobileNavClearance = 106;
}

/// Semantic Black+Crimson (Dark) & White+Crimson (Light) Glassmorphism tokens for SCENIX-H.
@immutable
class ScenixColors extends ThemeExtension<ScenixColors> {
  const ScenixColors({
    required this.bg,
    required this.bgTop,
    required this.bgBottom,
    required this.orbCrimson,
    required this.orbCyan,
    required this.orbIndigo,
    required this.glassFill,
    required this.glassFillElevated,
    required this.glassBorder,
    required this.glassHighlight,
    required this.glassShadow,
    required this.surface,
    required this.surfaceSubtle,
    required this.primary,
    required this.primaryGradientEnd,
    required this.onPrimary,
    required this.primarySoft,
    required this.accentCyan,
    required this.accentCyanSoft,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color bg;
  final Color bgTop;
  final Color bgBottom;
  final Color orbCrimson;
  final Color orbCyan;
  final Color orbIndigo;
  final Color glassFill;
  final Color glassFillElevated;
  final Color glassBorder;
  final Color glassHighlight;
  final Color glassShadow;
  final Color surface;
  final Color surfaceSubtle;
  final Color primary;
  final Color primaryGradientEnd;
  final Color onPrimary;
  final Color primarySoft;
  final Color accentCyan;
  final Color accentCyanSoft;
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final Color success;
  final Color warning;
  final Color danger;

  bool get isDark => bg.computeLuminance() < 0.2;

  static const ScenixColors dark = ScenixColors(
    bg: Color(0xFF0A0A0D),
    bgTop: Color(0xFF1A0B10),
    bgBottom: Color(0xFF120C10),
    orbCrimson: Color(0xFFE50914),
    orbCyan: Color(0xFFF43F5E),
    orbIndigo: Color(0xFF7A0D1C),
    glassFill: Color(0xA6151318),
    glassFillElevated: Color(0xCF1F1B22),
    glassBorder: Color(0x28FFFFFF),
    glassHighlight: Color(0x24FFFFFF),
    glassShadow: Color(0x78000000),
    surface: Color(0xFF141217),
    surfaceSubtle: Color(0xB31F1B23),
    primary: Color(0xFFE50914),
    primaryGradientEnd: Color(0xFFB5061B),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0x2EE50914),
    accentCyan: Color(0xFFFF4D6D),
    accentCyanSoft: Color(0x26FF4D6D),
    textPrimary: Color(0xFFFAFAFC),
    textSecondary: Color(0xFFA8A3B2),
    border: Color(0x22FFFFFF),
    success: Color(0xFF22C55E),
    warning: Color(0xFFF59E0B),
    danger: Color(0xFFEF4444),
  );

  static const ScenixColors light = ScenixColors(
    bg: Color(0xFFF7F5F7),
    bgTop: Color(0xFFFFFFFF),
    bgBottom: Color(0xFFFBECEF),
    orbCrimson: Color(0xFFE50914),
    orbCyan: Color(0xFFE5E1EA),
    orbIndigo: Color(0xFFFDA4AF),
    glassFill: Color(0xCCFFFFFF),
    glassFillElevated: Color(0xF0FFFFFF),
    glassBorder: Color(0x1F141118),
    glassHighlight: Color(0xCCFFFFFF),
    glassShadow: Color(0x181B070C),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xCCF3EFF2),
    primary: Color(0xFFD90416),
    primaryGradientEnd: Color(0xFF9F0A1B),
    onPrimary: Color(0xFFFFFFFF),
    primarySoft: Color(0x1AD90416),
    accentCyan: Color(0xFFBE123C),
    accentCyanSoft: Color(0x18BE123C),
    textPrimary: Color(0xFF141117),
    textSecondary: Color(0xFF5D5766),
    border: Color(0x1C141117),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
  );

  @override
  ScenixColors copyWith({
    Color? bg,
    Color? bgTop,
    Color? bgBottom,
    Color? orbCrimson,
    Color? orbCyan,
    Color? orbIndigo,
    Color? glassFill,
    Color? glassFillElevated,
    Color? glassBorder,
    Color? glassHighlight,
    Color? glassShadow,
    Color? surface,
    Color? surfaceSubtle,
    Color? primary,
    Color? primaryGradientEnd,
    Color? onPrimary,
    Color? primarySoft,
    Color? accentCyan,
    Color? accentCyanSoft,
    Color? textPrimary,
    Color? textSecondary,
    Color? border,
    Color? success,
    Color? warning,
    Color? danger,
  }) {
    return ScenixColors(
      bg: bg ?? this.bg,
      bgTop: bgTop ?? this.bgTop,
      bgBottom: bgBottom ?? this.bgBottom,
      orbCrimson: orbCrimson ?? this.orbCrimson,
      orbCyan: orbCyan ?? this.orbCyan,
      orbIndigo: orbIndigo ?? this.orbIndigo,
      glassFill: glassFill ?? this.glassFill,
      glassFillElevated: glassFillElevated ?? this.glassFillElevated,
      glassBorder: glassBorder ?? this.glassBorder,
      glassHighlight: glassHighlight ?? this.glassHighlight,
      glassShadow: glassShadow ?? this.glassShadow,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      primary: primary ?? this.primary,
      primaryGradientEnd: primaryGradientEnd ?? this.primaryGradientEnd,
      onPrimary: onPrimary ?? this.onPrimary,
      primarySoft: primarySoft ?? this.primarySoft,
      accentCyan: accentCyan ?? this.accentCyan,
      accentCyanSoft: accentCyanSoft ?? this.accentCyanSoft,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      border: border ?? this.border,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
    );
  }

  @override
  ScenixColors lerp(ThemeExtension<ScenixColors>? other, double t) {
    if (other is! ScenixColors) return this;
    return ScenixColors(
      bg: Color.lerp(bg, other.bg, t)!,
      bgTop: Color.lerp(bgTop, other.bgTop, t)!,
      bgBottom: Color.lerp(bgBottom, other.bgBottom, t)!,
      orbCrimson: Color.lerp(orbCrimson, other.orbCrimson, t)!,
      orbCyan: Color.lerp(orbCyan, other.orbCyan, t)!,
      orbIndigo: Color.lerp(orbIndigo, other.orbIndigo, t)!,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassFillElevated:
          Color.lerp(glassFillElevated, other.glassFillElevated, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      glassHighlight: Color.lerp(glassHighlight, other.glassHighlight, t)!,
      glassShadow: Color.lerp(glassShadow, other.glassShadow, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryGradientEnd:
          Color.lerp(primaryGradientEnd, other.primaryGradientEnd, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      primarySoft: Color.lerp(primarySoft, other.primarySoft, t)!,
      accentCyan: Color.lerp(accentCyan, other.accentCyan, t)!,
      accentCyanSoft: Color.lerp(accentCyanSoft, other.accentCyanSoft, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
    );
  }
}

extension ScenixColorsContext on BuildContext {
  ScenixColors get scenix =>
      Theme.of(this).extension<ScenixColors>() ?? ScenixColors.dark;
}
