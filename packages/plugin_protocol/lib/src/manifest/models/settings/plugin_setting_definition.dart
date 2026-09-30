import 'package:characters/characters.dart';
import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/localization/localized_text.dart';

/// A user-configurable setting declared by a plugin manifest.
@immutable
sealed class PluginSettingDefinition {
  /// Creates the common part of a plugin setting definition.
  PluginSettingDefinition({
    required this.id,
    required this.label,
    required this.required,
    this.description,
  }) {
    if (!hasValidId(id)) {
      throw ArgumentError.value(id, 'id', 'must not be empty');
    }
    final description = this.description;
    if (description != null && !hasValidDescription(description)) {
      throw ArgumentError.value(
        description,
        'description',
        'must not contain a value longer than 4000 grapheme clusters',
      );
    }
  }

  /// Whether [value] is accepted by this setting's declared type and options.
  ///
  /// Presence, requiredness, effective defaults and secret-write authorization
  /// remain the host's responsibility; this policy never changes [value].
  bool acceptsValue(Object? value) => switch (this) {
    TextPluginSettingDefinition() || SecretPluginSettingDefinition() => value is String,
    BooleanPluginSettingDefinition() => value is bool,
    NumberPluginSettingDefinition() => value is num && value.isFinite,
    SelectPluginSettingDefinition(:final options) =>
      value is String && hasDeclaredOptionValue(options, value),
    MultiSelectPluginSettingDefinition(:final options) =>
      value is List &&
          value.every((item) => item is String && hasDeclaredOptionValue(options, item)) &&
          value.toSet().length == value.length,
  };

  /// The maximum number of grapheme clusters in one localized description value.
  ///
  /// Makes the shared manifest policy explicit without applying it to labels.
  static const int maxDescriptionCharacters = 4000;

  /// Whether [value] can represent a setting identifier.
  ///
  /// Keeps parser diagnostics and direct construction on the same blank-ID policy.
  static bool hasValidId(String value) => value.trim().isNotEmpty;

  /// Whether every localized [description] value fits the manifest limit.
  ///
  /// Keeps parser diagnostics and direct construction on the same grapheme policy.
  static bool hasValidDescription(LocalizedText description) {
    return description.values.values.every(hasValidDescriptionValue);
  }

  /// Whether one localized description [value] fits the manifest limit.
  ///
  /// Lets parsers report the exact source locale while reusing the model policy.
  static bool hasValidDescriptionValue(String value) {
    return value.characters.length <= maxDescriptionCharacters;
  }

  /// Whether [value] can represent a numeric default.
  ///
  /// Keeps parser diagnostics and direct construction on the same finite-number policy.
  static bool hasValidNumberDefault(num value) => value.isFinite;

  /// Whether [options] can represent a non-empty selection list.
  ///
  /// Keeps parser diagnostics and direct construction on the same empty-list policy.
  static bool hasSelectionOptions(Iterable<Object?> options) => options.isNotEmpty;

  /// Whether [options] contain no duplicate option values.
  ///
  /// Keeps parser diagnostics and direct construction on the same option-uniqueness policy.
  static bool hasUniqueOptionValues(List<PluginSettingOption> options) {
    return duplicateOptionIndexes(options).isEmpty;
  }

  /// Whether [value] is declared by [options].
  ///
  /// Keeps parser diagnostics and direct construction on the same default-membership policy.
  static bool hasDeclaredOptionValue(
    List<PluginSettingOption> options,
    String value,
  ) {
    return options.any((option) => option.value == value);
  }

  /// Whether [values] contain no duplicate default selections.
  ///
  /// Keeps parser diagnostics and direct construction on the same default-uniqueness policy.
  static bool hasUniqueDefaultValues(List<String> values) {
    return duplicateDefaultIndexes(values).isEmpty;
  }

  /// Yields indexes after the first occurrence of each option value.
  ///
  /// Lets parsers retain source-specific diagnostics without maintaining a second
  /// uniqueness policy beside the public model boundary.
  static Iterable<int> duplicateOptionIndexes(
    Iterable<PluginSettingOption> options,
  ) sync* {
    final optionValues = <String>{};
    for (final (index, option) in options.indexed) {
      if (!optionValues.add(option.value)) yield index;
    }
  }

  /// Yields indexes after the first occurrence of each default value.
  ///
  /// Lets parsers retain source-specific diagnostics without maintaining a second
  /// uniqueness policy beside the public model boundary.
  static Iterable<int> duplicateDefaultIndexes(Iterable<String> values) sync* {
    final seenValues = <String>{};
    for (final (index, value) in values.indexed) {
      if (!seenValues.add(value)) yield index;
    }
  }

  /// The identifier exposed through the plugin settings API.
  final String id;

  /// The user-facing setting label.
  final LocalizedText label;

  /// Whether the user must provide a value.
  final bool required;

  /// The optional localized Markdown explaining why this setting is needed.
  final LocalizedText? description;
}

/// A plain text setting.
final class TextPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a plain text setting definition.
  TextPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    required this.defaultValue,
    super.description,
  });

  /// The optional initial text value.
  final String? defaultValue;
}

/// A sensitive text setting without a manifest-provided default.
final class SecretPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a secret setting definition.
  SecretPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    super.description,
  });
}

/// A boolean setting.
final class BooleanPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a boolean setting definition.
  BooleanPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    required this.defaultValue,
    super.description,
  });

  /// The initial boolean value.
  final bool defaultValue;
}

/// A numeric setting.
final class NumberPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a numeric setting definition.
  NumberPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    required this.defaultValue,
    super.description,
  }) {
    if (defaultValue != null && !PluginSettingDefinition.hasValidNumberDefault(defaultValue!)) {
      throw ArgumentError.value(defaultValue, 'defaultValue', 'must be finite');
    }
  }

  /// The optional finite initial number.
  final num? defaultValue;
}

/// A labeled value available to selection settings.
@immutable
final class PluginSettingOption {
  /// Creates a setting option.
  PluginSettingOption({required this.value, required this.label}) {
    if (!hasValidValue(value)) {
      throw ArgumentError.value(value, 'value', 'must not be empty');
    }
  }

  /// Whether [value] can represent an option value.
  ///
  /// Keeps parser diagnostics and direct construction on the same blank-value policy.
  static bool hasValidValue(String value) => value.trim().isNotEmpty;

  /// The value exposed through the plugin settings API.
  final String value;

  /// The user-facing option label.
  final LocalizedText label;
}

/// A setting that accepts one value from a fixed option list.
final class SelectPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a single-select setting definition.
  SelectPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    required List<PluginSettingOption> options,
    required this.defaultValue,
    super.description,
  }) : options = List.unmodifiable(
         _validateSelectionOptions(
           options: options,
           defaultValues: <String>[?defaultValue],
         ),
       );

  /// The available options in declaration order.
  final List<PluginSettingOption> options;

  /// The optional initial option value.
  final String? defaultValue;
}

/// A setting that accepts multiple values from a fixed option list.
final class MultiSelectPluginSettingDefinition extends PluginSettingDefinition {
  /// Creates a multi-select setting definition.
  MultiSelectPluginSettingDefinition({
    required super.id,
    required super.label,
    required super.required,
    required List<PluginSettingOption> options,
    required List<String>? defaultValue,
    super.description,
  }) : options = List.unmodifiable(
         _validateSelectionOptions(
           options: options,
           defaultValues: defaultValue ?? const [],
         ),
       ),
       defaultValue = defaultValue == null ? null : List.unmodifiable(defaultValue);

  /// The available options in declaration order.
  final List<PluginSettingOption> options;

  /// The optional initial option values.
  final List<String>? defaultValue;
}

List<PluginSettingOption> _validateSelectionOptions({
  required List<PluginSettingOption> options,
  required List<String> defaultValues,
}) {
  if (!PluginSettingDefinition.hasSelectionOptions(options)) {
    throw ArgumentError.value(options, 'options', 'must not be empty');
  }
  if (!PluginSettingDefinition.hasUniqueOptionValues(options)) {
    throw ArgumentError.value(options, 'options', 'must not contain duplicate values');
  }
  for (final value in defaultValues) {
    if (!PluginSettingDefinition.hasDeclaredOptionValue(options, value)) {
      throw ArgumentError.value(
        defaultValues,
        'defaultValue',
        'must contain only declared option values',
      );
    }
  }
  if (!PluginSettingDefinition.hasUniqueDefaultValues(defaultValues)) {
    throw ArgumentError.value(
      defaultValues,
      'defaultValue',
      'must not contain duplicates',
    );
  }
  return options;
}
