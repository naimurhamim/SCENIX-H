import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'scenix_tokens.dart';

/// Builds SCENIX-H's Cinema Studio Modern typography (Outfit + Plus Jakarta Sans +
/// Hind Siliguri) and Black+Crimson / White+Crimson Glassmorphism themes.
abstract final class ScenixTheme {
  static List<String> _resolveFontFallback() {
    final resolved = <String>{};
    for (final style in [
      GoogleFonts.hindSiliguri(),
      GoogleFonts.hindSiliguri(fontWeight: FontWeight.w600),
      GoogleFonts.hindSiliguri(fontWeight: FontWeight.w700),
    ]) {
      final fam = style.fontFamily;
      if (fam != null && fam.isNotEmpty) resolved.add(fam);
    }
    return [
      ...resolved,
      'Hind Siliguri',
      'Noto Sans Bengali',
      'Segoe UI',
      'sans-serif',
    ];
  }

  /// Outfit display style with Bengali Hind Siliguri fallback for hero titles,
  /// brand wordmarks, and Top-10 rank numerals.
  static TextStyle displayStyle({
    double? fontSize,
    FontWeight fontWeight = FontWeight.w800,
    double? letterSpacing,
    double? height,
    Color? color,
    List<Shadow>? shadows,
  }) {
    return GoogleFonts.outfit(
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
      shadows: shadows,
    ).copyWith(fontFamilyFallback: _resolveFontFallback());
  }

  /// Applies tabular numerals so live timers, pings, ratings & speeds don't jitter.
  static TextStyle tabular(TextStyle? base) => (base ?? const TextStyle())
      .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  static ThemeData dark() => _buildTheme(Brightness.dark, ScenixColors.dark);

  static ThemeData light() => _buildTheme(Brightness.light, ScenixColors.light);

  static ThemeData _buildTheme(Brightness brightness, ScenixColors colors) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.primary,
        onPrimary: colors.onPrimary,
        primaryContainer: colors.primarySoft,
        onPrimaryContainer: colors.textPrimary,
        secondary: colors.accentCyan,
        onSecondary: Colors.white,
        secondaryContainer: colors.accentCyanSoft,
        onSecondaryContainer: colors.textPrimary,
        error: colors.danger,
        onError: Colors.white,
        surface: colors.surface,
        onSurface: colors.textPrimary,
        onSurfaceVariant: colors.textSecondary,
        outline: colors.border,
        outlineVariant: colors.border,
      ),
    );

    final fallback = _resolveFontFallback();
    final body = GoogleFonts.plusJakartaSansTextTheme(base.textTheme);
    final display = GoogleFonts.outfitTextTheme(base.textTheme);
    final textTheme = _applyTextStyle(body, display, colors, fallback);

    return base.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      textTheme: textTheme,
      extensions: [colors],
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: colors.glassFill,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.lg),
          side: BorderSide(color: colors.glassBorder),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.glassFillElevated,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: ScenixSpacing.lg,
          vertical: ScenixSpacing.md,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        labelStyle: textTheme.bodyMedium?.copyWith(color: colors.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.md),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.md),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.md),
          borderSide: BorderSide(color: colors.primary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          shadowColor: colors.primary.withValues(alpha: 0.4),
          minimumSize: const Size(44, 44),
          elevation: 4,
          splashFactory: NoSplash.splashFactory,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ScenixRadius.pill),
          ),
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return Colors.white.withValues(alpha: 0.16);
            }
            if (states.contains(WidgetState.hovered)) {
              return Colors.white.withValues(alpha: 0.08);
            }
            return null;
          }),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.glassFillElevated,
          foregroundColor: colors.textPrimary,
          minimumSize: const Size(44, 44),
          splashFactory: NoSplash.splashFactory,
          side: BorderSide(color: colors.glassBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ScenixRadius.pill),
          ),
          textStyle: textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.pressed)) {
              return colors.primary.withValues(alpha: 0.14);
            }
            if (states.contains(WidgetState.hovered)) {
              return Colors.white.withValues(alpha: 0.08);
            }
            return null;
          }),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.lg),
          side: BorderSide(color: colors.glassBorder),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.glassFillElevated,
        contentTextStyle:
            textTheme.bodyMedium?.copyWith(color: colors.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ScenixRadius.md),
          side: BorderSide(color: colors.glassBorder),
        ),
      ),
    );
  }

  static TextTheme _applyTextStyle(
    TextTheme body,
    TextTheme display,
    ScenixColors colors,
    List<String> fallback,
  ) {
    TextStyle? style(
      TextStyle? base, {
      bool secondary = false,
      FontWeight? weight,
      double? letterSpacing,
      double? height,
    }) {
      if (base == null) return null;
      return base.copyWith(
        color: secondary ? colors.textSecondary : colors.textPrimary,
        fontWeight: weight ?? base.fontWeight,
        letterSpacing: letterSpacing ?? base.letterSpacing,
        height: height ?? base.height,
        fontFamilyFallback: fallback,
      );
    }

    return body.copyWith(
      displaySmall: style(
        display.displaySmall,
        weight: FontWeight.w800,
        letterSpacing: -0.9,
        height: 1.08,
      ),
      headlineMedium: style(
        display.headlineMedium,
        weight: FontWeight.w800,
        letterSpacing: -0.75,
        height: 1.12,
      ),
      headlineSmall: style(
        display.headlineSmall,
        weight: FontWeight.w800,
        letterSpacing: -0.5,
        height: 1.16,
      ),
      titleLarge: style(
        display.titleLarge,
        weight: FontWeight.w700,
        letterSpacing: -0.35,
        height: 1.2,
      ),
      titleMedium: style(
        display.titleMedium,
        weight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleSmall: style(
        body.titleSmall,
        weight: FontWeight.w700,
        letterSpacing: -0.1,
      ),
      bodyLarge: style(body.bodyLarge, height: 1.45),
      bodyMedium: style(body.bodyMedium, height: 1.45),
      bodySmall: style(body.bodySmall, secondary: true, height: 1.4),
      labelLarge: style(
        body.labelLarge,
        weight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      labelMedium: style(
        body.labelMedium,
        secondary: true,
        weight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
      labelSmall: style(
        body.labelSmall,
        secondary: true,
        weight: FontWeight.w600,
        letterSpacing: 0.35,
      ),
    );
  }
}
