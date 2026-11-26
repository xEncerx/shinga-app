/// A native model validation failure distinguishable from bridge failures.
///
/// This remains an [ArgumentError] to compiled callers.
final class NativeModelValidationError extends ArgumentError {
  /// Creates a model validation failure.
  NativeModelValidationError([super.message]);

  /// Creates a model validation failure identifying its invalid value.
  NativeModelValidationError.value(super.value, super.name, String super.message) : super.value();
}
