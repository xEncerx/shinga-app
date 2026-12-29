import 'package:material_ui/material_ui.dart';

/// Semantic colors outside Material's scheme and library metadata.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  /// Creates a complete palette.
  const AppColors({
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.bookmarkDropped,
    required this.bookmarkReading,
    required this.bookmarkCompleted,
    required this.bookmarkPlanning,
    required this.ratingColor,
  });

  /// warning role.
  final Color warning;

  /// on warning role.
  final Color onWarning;

  /// warning container role.
  final Color warningContainer;

  /// on warning container role.
  final Color onWarningContainer;

  /// success role.
  final Color success;

  /// on success role.
  final Color onSuccess;

  /// success container role.
  final Color successContainer;

  /// on success container role.
  final Color onSuccessContainer;

  /// bookmark dropped role.
  final Color bookmarkDropped;

  /// bookmark reading role.
  final Color bookmarkReading;

  /// bookmark completed role.
  final Color bookmarkCompleted;

  /// bookmark planning role.
  final Color bookmarkPlanning;

  /// rating color role.
  final Color ratingColor;

  /// light palette.
  static const light = AppColors(
    warning: Color(0xFF8C4D00),
    onWarning: Color(0xFFFFFFFF),
    warningContainer: Color(0xFFFFDCBA),
    onWarningContainer: Color(0xFF502900),
    success: Color(0xFF226B37),
    onSuccess: Color(0xFFFFFFFF),
    successContainer: Color(0xFFAFF4B5),
    onSuccessContainer: Color(0xFF003915),
    bookmarkDropped: Color(0xFF990100),
    bookmarkReading: Color(0xFF1D74FF),
    bookmarkCompleted: Color(0xFFFFA800),
    bookmarkPlanning: Color(0xFF9933FF),
    ratingColor: Color(0xFFE65000),
  );

  /// dark palette.
  static const dark = AppColors(
    warning: Color(0xFFFFB86A),
    onWarning: Color(0xFF492500),
    warningContainer: Color(0xFF673A00),
    onWarningContainer: Color(0xFFFFDCBA),
    success: Color(0xFF8DDA99),
    onSuccess: Color(0xFF003915),
    successContainer: Color(0xFF005322),
    onSuccessContainer: Color(0xFFAFF4B5),
    bookmarkDropped: Color(0xFFE53935),
    bookmarkReading: Color(0xFF1E88E5),
    bookmarkCompleted: Color(0xFFFFB300),
    bookmarkPlanning: Color(0xFF8E24AA),
    ratingColor: Color(0xFFE59000),
  );

  @override
  AppColors copyWith({
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? bookmarkDropped,
    Color? bookmarkReading,
    Color? bookmarkCompleted,
    Color? bookmarkPlanning,
    Color? ratingColor,
  }) => AppColors(
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    bookmarkDropped: bookmarkDropped ?? this.bookmarkDropped,
    bookmarkReading: bookmarkReading ?? this.bookmarkReading,
    bookmarkCompleted: bookmarkCompleted ?? this.bookmarkCompleted,
    bookmarkPlanning: bookmarkPlanning ?? this.bookmarkPlanning,
    ratingColor: ratingColor ?? this.ratingColor,
  );

  @override
  AppColors lerp(covariant AppColors? other, double t) {
    if (other == null) return this;
    return AppColors(
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer: Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer: Color.lerp(onSuccessContainer, other.onSuccessContainer, t)!,
      bookmarkDropped: Color.lerp(bookmarkDropped, other.bookmarkDropped, t)!,
      bookmarkReading: Color.lerp(bookmarkReading, other.bookmarkReading, t)!,
      bookmarkCompleted: Color.lerp(bookmarkCompleted, other.bookmarkCompleted, t)!,
      bookmarkPlanning: Color.lerp(bookmarkPlanning, other.bookmarkPlanning, t)!,
      ratingColor: Color.lerp(ratingColor, other.ratingColor, t)!,
    );
  }
}
