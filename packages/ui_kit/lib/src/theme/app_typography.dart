import 'package:material_ui/material_ui.dart';

/// Fonts bundled with the toolkit.
abstract final class FontFamily {
  /// Nunito in the UI kit asset bundle.
  static const main = 'packages/ui_kit/Nunito';
}

/// Shared metrics for toolkit and Material text.
abstract final class AppTextStyle {
  /// 48/56, weight 700.
  static const displayLarge = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 48,
    height: 56 / 48,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  /// 40/48, weight 700.
  static const displayMedium = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 40,
    height: 48 / 40,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  /// 36/44, weight 700.
  static const displaySmall = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 36,
    height: 44 / 36,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  /// 32/40, weight 700.
  static const headlineLarge = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 32,
    height: 40 / 32,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  /// 28/36, weight 600.
  static const headlineMedium = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 28,
    height: 36 / 28,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 24/32, weight 600.
  static const headlineSmall = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 24,
    height: 32 / 24,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 22/28, weight 600.
  static const titleLarge = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 18/24, weight 600.
  static const titleMedium = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 16/22, weight 600.
  static const titleSmall = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 16/24, weight 500.
  static const bodyLarge = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// 14/20, weight 500.
  static const bodyMedium = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// 12/16, weight 500.
  static const bodySmall = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
  );

  /// 16/22, weight 700.
  static const labelLarge = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
  );

  /// 14/20, weight 600.
  static const labelMedium = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// 12/16, weight 600.
  static const labelSmall = TextStyle(
    fontFamily: FontFamily.main,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
  );

  /// Material slots use the same metrics as explicit text roles.
  static const theme = TextTheme(
    displayLarge: displayLarge,
    displayMedium: displayMedium,
    displaySmall: displaySmall,
    headlineLarge: headlineLarge,
    headlineMedium: headlineMedium,
    headlineSmall: headlineSmall,
    titleLarge: titleLarge,
    titleMedium: titleMedium,
    titleSmall: titleSmall,
    bodyLarge: bodyLarge,
    bodyMedium: bodyMedium,
    bodySmall: bodySmall,
    labelLarge: labelLarge,
    labelMedium: labelMedium,
    labelSmall: labelSmall,
  );
}

/// Emphasis using only bundled weights, preserving line metrics.
extension AppTextEmphasis on TextStyle {
  /// Increase the weight by one step, capped at bold.
  TextStyle get emphasized => switch (fontWeight) {
    FontWeight.w700 || FontWeight.w800 || FontWeight.w900 => this,
    FontWeight.w600 => copyWith(fontWeight: FontWeight.w700),
    _ => copyWith(fontWeight: FontWeight.w600),
  };
}
