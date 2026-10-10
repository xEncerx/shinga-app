import 'dart:collection';

import 'package:characters/characters.dart';
import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/localization/localized_text.dart';

/// Semantic setting categories independent of persistence representations.
enum PluginSettingKind {
  /// Plain text.
  text('text'),

  /// Sensitive text with no declared default.
  secret('secret'),

  /// A boolean.
  boolean('boolean'),

  /// A finite number.
  number('num'),

  /// One declared choice.
  select('select'),

  /// An ordered set of declared choices.
  multiSelect('multiSelect');

  const PluginSettingKind(this.id);

  /// The stable manifest identifier.
  final String id;

  /// Resolves a manifest identifier without accepting Dart enum names.
  static PluginSettingKind? fromId(String id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// A semantic failure whose source location is supplied by the JSON parser.
enum PluginSettingIssueKind {
  /// A blank setting identifier.
  emptyId,

  /// A localized description exceeding its grapheme limit.
  descriptionTooLong,

  /// A selection with no options.
  emptyOptions,

  /// A blank option value.
  emptyOption,

  /// An option value repeated after its first occurrence.
  duplicateOption,

  /// A default selection not declared by the options.
  undeclaredDefault,

  /// A default selection repeated after its first occurrence.
  duplicateDefault,

  /// A non-finite numeric default.
  nonFiniteDefault,

  /// A default incompatible with the declaration's category.
  defaultType,
}

/// A semantic failure, with indexes referring to the supplied typed collections.
///
/// locale preserves the parser's source spelling, not a normalized locale ID.
typedef PluginSettingIssue = ({
  PluginSettingIssueKind kind,
  int? index,
  String? locale,
  Object? value,
});

typedef _SettingCommon = ({
  String id,
  LocalizedText label,
  bool required,
  LocalizedText? description,
});

/// A user-configurable setting declared by a plugin manifest.
@immutable
sealed class PluginSettingDefinition {
  const PluginSettingDefinition._(this._common);

  final _SettingCommon _common;

  /// The semantic category owned by this declaration variant.
  PluginSettingKind get kind;

  /// The manifest-provided default, without applying host fallback policy.
  Object? get declaredDefault;

  /// Whether [value] fits this variant, excluding host presence/default policy.
  bool acceptsValue(Object? value);

  /// The maximum grapheme clusters in one localized description value.
  static const int maxDescriptionCharacters = 4000;

  /// The identifier exposed through the plugin settings API.
  String get id => _common.id;

  /// The user-facing setting label.
  LocalizedText get label => _common.label;

  /// Whether the user must provide a value.
  bool get required => _common.required;

  /// Optional localized Markdown explaining why this setting is needed.
  LocalizedText? get description => _common.description;
}

PluginSettingDefinition _direct(
  PluginSettingKind kind,
  String id,
  LocalizedText label,
  bool required,
  LocalizedText? description,
  Object? defaultValue, [
  List<PluginSettingOption>? options,
]) {
  final normalized =
      PluginSettingNormalizer(
          onIssue: (issue) => throw ArgumentError.value(issue.value, issue.kind.name),
        )
        ..captureId(id)
        ..captureDescription(description)
        ..captureKind(kind);
  if (options != null) normalized.captureOptions(options);
  normalized.captureDefault(defaultValue);
  return normalized.finish(label: label, required: required)!;
}

bool _validOptionValue(String value) => value.trim().isNotEmpty;

enum _SettingPhase {
  id,
  description,
  kind,
  options,
  optionValues,
  option,
  defaultValue,
  defaults,
  ready,
  finished,
}

/// The shared ordered construction path for parsed and directly built settings.
///
/// Capture the ID, description and kind once, then the options (for selections)
/// and default. Option shape issues precede option duplicates; default membership
/// issues precede default duplicates. Missing structural fields may be supplied
/// as null so the parser can continue reporting independent diagnostics.
///
/// [finish] consumes this owner even on failure. Out-of-order or repeated calls
/// throw [StateError]; successful declarations retain only immutable owned data.
final class PluginSettingNormalizer {
  /// Creates a single-use owner reporting semantics without JSON paths/messages.
  PluginSettingNormalizer({required void Function(PluginSettingIssue) onIssue})
    : _onIssue = onIssue;

  final void Function(PluginSettingIssue) _onIssue;
  bool _valid = true;
  _SettingPhase _phase = _SettingPhase.id;
  PluginSettingKind? _kind;
  String? _id;
  LocalizedText? _description;
  List<PluginSettingOption>? _options;
  Set<String>? _optionIds;
  List<PluginSettingIssue>? _optionDuplicates;
  String? _pendingOption;
  int _pendingIndex = 0;
  Object? _default;
  late Set<String>? _defaultIds;
  List<PluginSettingIssue>? _defaultDuplicates;

  void _expect(_SettingPhase phase) {
    if (_phase != phase) {
      throw StateError('Setting normalization is not in the ${phase.name} phase.');
    }
  }

  Never _collectionChanged(String name) {
    _valid = false;
    throw ArgumentError('$name collection changed during capture.');
  }

  void _issue(PluginSettingIssueKind kind, Object? value, {int? index, String? locale}) {
    _valid = false;
    _onIssue((kind: kind, index: index, locale: locale, value: value));
  }

  /// Checks the identifier before later fields are read.
  void captureId(String? value) {
    _expect(_SettingPhase.id);
    _phase = _SettingPhase.description;
    _id = value;
    if (value != null && value.trim().isEmpty) _issue(PluginSettingIssueKind.emptyId, value);
  }

  /// Checks each description exactly once, preserving raw locale spellings.
  ///
  /// Parsers supply [texts] from the same source description to retain original
  /// locale spellings in failures, including structurally unreadable entries.
  void captureDescription(LocalizedText? value, {Iterable<(String, String)>? texts}) {
    _expect(_SettingPhase.description);
    _phase = _SettingPhase.kind;
    _description = value;
    final entries = texts ?? value?.values.entries.map((entry) => (entry.key.value, entry.value));
    if (entries == null) return;
    for (final (locale, text) in entries) {
      if (text.characters.length > PluginSettingDefinition.maxDescriptionCharacters) {
        _issue(PluginSettingIssueKind.descriptionTooLong, text, locale: locale);
      }
    }
  }

  /// Fixes the category before accepting category-specific fields.
  void captureKind(PluginSettingKind? kind) {
    _expect(_SettingPhase.kind);
    _kind = kind;
    _phase = kind == PluginSettingKind.select || kind == PluginSettingKind.multiSelect
        ? _SettingPhase.options
        : _SettingPhase.defaultValue;
  }

  /// Starts option reception; a missing/malformed array supplies a null count.
  void beginOptions(int? rawCount) {
    _expect(_SettingPhase.options);
    if (rawCount != null && rawCount < 0) {
      _valid = false;
      throw ArgumentError.value(rawCount, 'rawCount');
    }
    _phase = _SettingPhase.optionValues;
    _optionIds = <String>{};
    if (rawCount == null) return;
    _options = <PluginSettingOption>[];
    if (rawCount == 0) _issue(PluginSettingIssueKind.emptyOptions, null);
  }

  /// Checks an option's value before its label/unknown-field diagnostics.
  void beginOption(String? value, int sourceIndex) {
    _expect(_SettingPhase.optionValues);
    if (_options == null) throw StateError('An unreadable options array has no entries.');
    _phase = _SettingPhase.option;
    _pendingIndex = sourceIndex;
    _pendingOption = value;
    if (value == null) _valid = false;
    if (value != null && !_validOptionValue(value)) {
      _pendingOption = null;
      _issue(PluginSettingIssueKind.emptyOption, value, index: sourceIndex);
    }
  }

  /// Completes one structurally readable option without validating it again.
  void endOption(LocalizedText? label) {
    _expect(_SettingPhase.option);
    _phase = _SettingPhase.optionValues;
    if (label == null) _valid = false;
    final value = _pendingOption;
    if (value != null && label != null) {
      _addOption(PluginSettingOption._(value, label), _pendingIndex);
    }
    _pendingOption = null;
  }

  void _addOption(PluginSettingOption option, int index) {
    _options!.add(option);
    if (!_optionIds!.add(option.value)) {
      (_optionDuplicates ??= []).add((
        kind: PluginSettingIssueKind.duplicateOption,
        index: index,
        locale: null,
        value: option.value,
      ));
    }
  }

  /// Reports duplicates after all structural option diagnostics.
  void endOptions() {
    _expect(_SettingPhase.optionValues);
    _phase = _SettingPhase.defaultValue;
    for (final issue in _optionDuplicates ?? const <PluginSettingIssue>[]) {
      _valid = false;
      _onIssue(issue);
    }
    _optionDuplicates = null;
  }

  /// Captures immutable options once and rejects changing collection cardinality.
  void captureOptions(List<PluginSettingOption> values) {
    _expect(_SettingPhase.options);
    final length = values.length;
    beginOptions(length);
    for (var index = 0; index < length; index++) {
      if (values.length != length) _collectionChanged('Option');
      _addOption(values[index], index);
    }
    if (values.length != length) _collectionChanged('Option');
    endOptions();
  }

  /// Captures the optional default after all option diagnostics are complete.
  ///
  /// Boolean declarations require a bool; parsers supply false when omitted.
  /// A multiselect list is copied here or received through [beginDefaults].
  void captureDefault(Object? value) {
    _expect(_SettingPhase.defaultValue);
    if (_kind == PluginSettingKind.multiSelect && value is List<String>) {
      beginDefaults();
      final length = value.length;
      if (length < 0) _collectionChanged('Default');
      for (var index = 0; index < length; index++) {
        if (value.length != length) _collectionChanged('Default');
        addDefault(value[index], index);
      }
      if (value.length != length) _collectionChanged('Default');
      endDefaults();
      return;
    }
    _phase = _SettingPhase.ready;
    _default = value;
    switch (_kind) {
      case PluginSettingKind.text:
        if (value != null && value is! String) _issue(PluginSettingIssueKind.defaultType, value);
      case PluginSettingKind.secret:
        if (value != null) _issue(PluginSettingIssueKind.defaultType, value);
      case PluginSettingKind.boolean:
        if (value is! bool) _issue(PluginSettingIssueKind.defaultType, value);
      case PluginSettingKind.number:
        if (value != null) {
          if (value is! num) {
            _issue(PluginSettingIssueKind.defaultType, value);
          } else if (!value.isFinite) {
            _issue(PluginSettingIssueKind.nonFiniteDefault, value);
          }
        }
      case PluginSettingKind.select:
        if (value != null) {
          if (value is! String) {
            _issue(PluginSettingIssueKind.defaultType, value);
          } else if (!(_optionIds?.contains(value) ?? false)) {
            _issue(PluginSettingIssueKind.undeclaredDefault, value);
          }
        }
      case PluginSettingKind.multiSelect:
        if (value != null) _issue(PluginSettingIssueKind.defaultType, value);
      case null:
        break;
    }
  }

  /// Starts a supplied multiselect default, distinguishing it from omission.
  void beginDefaults() {
    _expect(_SettingPhase.defaultValue);
    if (_kind != PluginSettingKind.multiSelect) {
      throw StateError('Only multiselect declarations accept a default array.');
    }
    _phase = _SettingPhase.defaults;
    _default = <String>[];
    _defaultIds = <String>{};
  }

  /// Checks membership in source order, retaining each readable default once.
  void addDefault(String value, int sourceIndex) {
    _expect(_SettingPhase.defaults);
    if (!(_optionIds?.contains(value) ?? false)) {
      _issue(PluginSettingIssueKind.undeclaredDefault, value, index: sourceIndex);
    }
    (_default! as List<String>).add(value);
    if (!_defaultIds!.add(value)) {
      (_defaultDuplicates ??= []).add((
        kind: PluginSettingIssueKind.duplicateDefault,
        index: sourceIndex,
        locale: null,
        value: value,
      ));
    }
  }

  /// Reports default duplicates after membership/type diagnostics.
  void endDefaults() {
    _expect(_SettingPhase.defaults);
    _phase = _SettingPhase.ready;
    for (final issue in _defaultDuplicates ?? const <PluginSettingIssue>[]) {
      _valid = false;
      _onIssue(issue);
    }
    _defaultDuplicates = null;
  }

  /// Consumes this owner, returning null for invalid or structurally missing data.
  ///
  /// Call only after completing default reception, including an omitted default.
  PluginSettingDefinition? finish({
    required LocalizedText? label,
    required bool required,
  }) {
    _expect(_SettingPhase.ready);
    _phase = _SettingPhase.finished;
    final kind = _kind;
    final id = _id;
    if (!_valid ||
        kind == null ||
        id == null ||
        label == null ||
        ((kind == PluginSettingKind.select || kind == PluginSettingKind.multiSelect) &&
            (_options == null || _options!.isEmpty))) {
      return null;
    }
    final common = (id: id, label: label, required: required, description: _description);
    return switch (kind) {
      PluginSettingKind.text => TextPluginSettingDefinition._(common, _default as String?),
      PluginSettingKind.secret => SecretPluginSettingDefinition._(common),
      PluginSettingKind.boolean => BooleanPluginSettingDefinition._(common, _default! as bool),
      PluginSettingKind.number => NumberPluginSettingDefinition._(common, _default as num?),
      PluginSettingKind.select => SelectPluginSettingDefinition._(
        common,
        UnmodifiableListView(_options!),
        _default as String?,
      ),
      PluginSettingKind.multiSelect => MultiSelectPluginSettingDefinition._(
        common,
        UnmodifiableListView(_options!),
        _default == null ? null : UnmodifiableListView(_default! as List<String>),
      ),
    };
  }
}

/// A plain text setting.
final class TextPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates and captures a plain text declaration.
  factory TextPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    required String? defaultValue,
    LocalizedText? description,
  }) =>
      _direct(PluginSettingKind.text, id, label, required, description, defaultValue)
          as TextPluginSettingDefinition;

  const TextPluginSettingDefinition._(super._common, this.defaultValue) : super._();

  /// The optional initial text value.
  final String? defaultValue;

  @override
  PluginSettingKind get kind => PluginSettingKind.text;

  @override
  String? get declaredDefault => defaultValue;

  @override
  bool acceptsValue(Object? value) => value is String;
}

/// A sensitive text setting without a manifest-provided default.
final class SecretPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates and captures a sensitive text declaration.
  factory SecretPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    LocalizedText? description,
  }) =>
      _direct(PluginSettingKind.secret, id, label, required, description, null)
          as SecretPluginSettingDefinition;

  const SecretPluginSettingDefinition._(super._common) : super._();

  @override
  PluginSettingKind get kind => PluginSettingKind.secret;

  @override
  Null get declaredDefault => null;

  @override
  bool acceptsValue(Object? value) => value is String;
}

/// A boolean setting.
final class BooleanPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates and captures a boolean declaration.
  factory BooleanPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    required bool defaultValue,
    LocalizedText? description,
  }) =>
      _direct(PluginSettingKind.boolean, id, label, required, description, defaultValue)
          as BooleanPluginSettingDefinition;

  const BooleanPluginSettingDefinition._(super._common, this.defaultValue) : super._();

  /// The initial boolean value.
  final bool defaultValue;

  @override
  PluginSettingKind get kind => PluginSettingKind.boolean;

  @override
  bool get declaredDefault => defaultValue;

  @override
  bool acceptsValue(Object? value) => value is bool;
}

/// A numeric setting.
final class NumberPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates and captures a finite numeric declaration.
  factory NumberPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    required num? defaultValue,
    LocalizedText? description,
  }) =>
      _direct(PluginSettingKind.number, id, label, required, description, defaultValue)
          as NumberPluginSettingDefinition;

  const NumberPluginSettingDefinition._(super._common, this.defaultValue) : super._();

  /// The optional finite initial number.
  final num? defaultValue;

  @override
  PluginSettingKind get kind => PluginSettingKind.number;

  @override
  num? get declaredDefault => defaultValue;

  @override
  bool acceptsValue(Object? value) => value is num && value.isFinite;
}

/// A labeled value available to selection settings.
@immutable
final class PluginSettingOption {
  /// Validates an option value without normalizing its spelling.
  factory PluginSettingOption({required String value, required LocalizedText label}) {
    if (!_validOptionValue(value)) {
      throw ArgumentError.value(value, 'value', 'must not be empty');
    }
    return PluginSettingOption._(value, label);
  }

  const PluginSettingOption._(this.value, this.label);

  /// The value exposed through the plugin settings API.
  final String value;

  /// The user-facing option label.
  final LocalizedText label;
}

/// A setting accepting one declared option.
final class SelectPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates defaults and captures the available options.
  factory SelectPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    required List<PluginSettingOption> options,
    required String? defaultValue,
    LocalizedText? description,
  }) =>
      _direct(PluginSettingKind.select, id, label, required, description, defaultValue, options)
          as SelectPluginSettingDefinition;

  const SelectPluginSettingDefinition._(super._common, this.options, this.defaultValue) : super._();

  /// Available options in declaration order.
  final List<PluginSettingOption> options;

  /// The optional initial option value.
  final String? defaultValue;

  @override
  PluginSettingKind get kind => PluginSettingKind.select;

  @override
  String? get declaredDefault => defaultValue;

  @override
  bool acceptsValue(Object? value) =>
      value is String && options.any((option) => option.value == value);
}

/// A setting accepting an ordered set of declared options.
final class MultiSelectPluginSettingDefinition extends PluginSettingDefinition {
  /// Validates defaults and captures both option and default lists.
  factory MultiSelectPluginSettingDefinition({
    required String id,
    required LocalizedText label,
    required bool required,
    required List<PluginSettingOption> options,
    required List<String>? defaultValue,
    LocalizedText? description,
  }) =>
      _direct(
            PluginSettingKind.multiSelect,
            id,
            label,
            required,
            description,
            defaultValue,
            options,
          )
          as MultiSelectPluginSettingDefinition;

  const MultiSelectPluginSettingDefinition._(super._common, this.options, this.defaultValue)
    : super._();

  /// Available options in declaration order.
  final List<PluginSettingOption> options;

  /// Optional initial option values in selection order.
  final List<String>? defaultValue;

  @override
  PluginSettingKind get kind => PluginSettingKind.multiSelect;

  @override
  List<String>? get declaredDefault => defaultValue;

  @override
  bool acceptsValue(Object? value) {
    if (value is! List) return false;
    final seen = <String>{};
    for (final item in value) {
      if (item is! String || !seen.add(item) || !options.any((option) => option.value == item)) {
        return false;
      }
    }
    return true;
  }
}
