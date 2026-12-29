import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/src/theme/theme.dart';

/// Application theme built from a user-selected palette.
abstract final class AppTheme {
  /// Previews the exact accent without constructing a new widget theme.
  static Color primaryFor(FlexScheme scheme, Brightness brightness) =>
      _palette(scheme, brightness).toScheme.primary;

  /// Light surfaces.
  static ThemeData lightTheme({FlexScheme scheme = FlexScheme.shadBlue}) =>
      _build(scheme, Brightness.light);

  /// Dark surfaces.
  static ThemeData darkTheme({FlexScheme scheme = FlexScheme.shadBlue}) =>
      _build(scheme, Brightness.dark);

  static FlexColorScheme _palette(FlexScheme scheme, Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final create = dark ? FlexColorScheme.dark : FlexColorScheme.light;
    return create(
      scheme: scheme,
      appBarStyle: FlexAppBarStyle.scaffoldBackground,
      tabBarStyle: FlexTabBarStyle.forAppBar,
      useMaterial3ErrorColors: true,
      variant: FlexSchemeVariant.tonalSpot,
      keyColors: const FlexKeyColors(),
      subThemesData: const FlexSubThemesData(
        bottomSheetModalBackgroundColor: SchemeColor.surfaceContainerLow,
        dialogBackgroundSchemeColor: SchemeColor.surfaceContainerHigh,
        defaultRadius: AppRadius.r16,
        cardRadius: AppRadius.r20,
        filledButtonRadius: AppRadius.full,
        elevatedButtonRadius: AppRadius.full,
        outlinedButtonRadius: AppRadius.full,
        appBarCenterTitle: true,
        appBarScrolledUnderElevation: 0,
        chipRadius: AppRadius.r12,
        inputDecoratorRadius: AppRadius.r16,
        inputDecoratorIsFilled: false,
        inputDecoratorBorderType: FlexInputBorderType.outline,
        useInputDecoratorThemeInDialogs: true,
        tabBarDividerColor: Colors.transparent,
        tabBarItemSchemeColor: SchemeColor.primary,
        tabBarTabAlignment: TabAlignment.center,
        tabBarIndicatorSchemeColor: SchemeColor.primary,
        tabBarIndicatorSize: TabBarIndicatorSize.tab,
        tabBarIndicatorWeight: 3,
        bottomNavigationBarShowUnselectedLabels: false,
        bottomNavigationBarBackgroundSchemeColor: SchemeColor.surface,
        alignedDropdown: true,
        navigationRailUseIndicator: true,
      ),
      visualDensity: FlexColorScheme.comfortablePlatformDensity,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: ZoomPageTransitionsBuilder(),
          TargetPlatform.linux: ZoomPageTransitionsBuilder(),
          TargetPlatform.fuchsia: ZoomPageTransitionsBuilder(),
        },
      ),
      extensions: [
        if (dark) AppColors.dark else AppColors.light,
        if (dark) LoggerColors.dark else LoggerColors.light,
      ],
      fontFamily: FontFamily.main,
    );
  }

  static ThemeData _build(FlexScheme scheme, Brightness brightness) {
    final theme = _palette(scheme, brightness).toTheme;
    final colors = theme.colorScheme;
    return theme.copyWith(
      typography: Typography.material2025(),
      filledButtonTheme: const FilledButtonThemeData(variant: StyleVariant.material3Expressive),
      outlinedButtonTheme: const OutlinedButtonThemeData(variant: StyleVariant.material3Expressive),
      textButtonTheme: const TextButtonThemeData(variant: StyleVariant.material3Expressive),
      iconButtonTheme: const IconButtonThemeData(variant: StyleVariant.material3Expressive),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        variant: StyleVariant.material3Expressive,
      ),
      textTheme: theme.textTheme.merge(AppTextStyle.theme),
      primaryTextTheme: theme.primaryTextTheme.merge(AppTextStyle.theme),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        hintStyle: AppTextStyle.bodyMedium.copyWith(color: colors.onSurfaceVariant),
      ),
      dialogTheme: theme.dialogTheme.copyWith(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.r28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.inverseSurface,
        contentTextStyle: AppTextStyle.bodyMedium.copyWith(color: colors.onInverseSurface),
        actionTextColor: colors.inversePrimary,
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.r16)),
        ),
        dismissDirection: DismissDirection.horizontal,
      ),
    );
  }
}
