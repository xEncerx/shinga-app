import 'package:plugin_protocol/src/common/common.dart';
import 'package:plugin_protocol/src/localization/localization.dart';
import 'package:plugin_protocol/src/manifest/models/models.dart';

typedef _CommonSettingFields = ({
  LocalizedText? description,
  String? id,
  LocalizedText? label,
  bool required,
});
typedef _DecodedOptions = ({bool isValid, List<PluginSettingOption> options});

const Set<String> _commonFields = {'description', 'id', 'label', 'required', 'type'};
const Set<String> _defaultFields = {..._commonFields, 'defaultValue'};
const Set<String> _selectionFields = {..._defaultFields, 'options'};
const Set<String> _knownSettingFields = {..._selectionFields};
const Set<String> _optionFields = {'label', 'value'};

const DiagnosticCode _emptyIdCode = 'manifest.setting.id.empty';
const DiagnosticCode _unknownTypeCode = 'manifest.setting.type.unknown';
const DiagnosticCode _forbiddenSecretDefaultCode = 'manifest.setting.secret.default_forbidden';
const DiagnosticCode _nonFiniteNumberCode = 'manifest.setting.number.non_finite';
const DiagnosticCode _emptyOptionsCode = 'manifest.setting.options.empty';
const DiagnosticCode _emptyOptionValueCode = 'manifest.setting.option.value.empty';
const DiagnosticCode _duplicateOptionValueCode = 'manifest.setting.option.value.duplicate';
const DiagnosticCode _defaultNotInOptionsCode = 'manifest.setting.default.not_in_options';
const DiagnosticCode _duplicateDefaultValueCode = 'manifest.setting.default.duplicate';
const DiagnosticCode _descriptionTooLongCode = 'manifest.setting.description.too_long';

/// Decodes one plugin setting definition and reports all malformed fields.
PluginSettingDefinition? decodePluginSettingDefinition(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final initialDiagnosticCount = diagnostics.diagnostics.length;
  final id = reader.requiredString('id');
  if (id != null && !PluginSettingDefinition.hasValidId(id)) {
    diagnostics.error(
      code: _emptyIdCode,
      path: reader.path.field('id'),
      message: 'Setting id must not be empty.',
    );
  }

  final labelReader = reader.requiredObject('label');
  final label = labelReader == null ? null : decodeLocalizedText(labelReader, diagnostics);
  final description = _decodeDescription(reader, diagnostics);
  final required = reader.optionalBool('required') ?? false;
  final common = (
    id: id,
    label: label,
    required: required,
    description: description,
  );

  final type = reader.requiredString('type');
  final setting = switch (type) {
    'text' => _decodeText(reader, common),
    'secret' => _decodeSecret(reader, common, diagnostics),
    'boolean' => _decodeBoolean(reader, common),
    'num' => _decodeNumber(reader, common, diagnostics),
    'select' => _decodeSelect(reader, common, diagnostics),
    'multiSelect' => _decodeMultiSelect(reader, common, diagnostics),
    null => _reportUnknownFields(reader),
    _ => _reportUnknownType(reader, diagnostics, type),
  };

  if (diagnostics.hasErrorsSince(initialDiagnosticCount)) {
    return null;
  }
  return setting;
}

TextPluginSettingDefinition? _decodeText(
  JsonObjectReader reader,
  _CommonSettingFields common,
) {
  final defaultValue = reader.optionalString('defaultValue');
  reader.reportUnknownFields(_defaultFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null) {
    return null;
  }
  return TextPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    defaultValue: defaultValue,
    description: common.description,
  );
}

SecretPluginSettingDefinition? _decodeSecret(
  JsonObjectReader reader,
  _CommonSettingFields common,
  DiagnosticCollector diagnostics,
) {
  if (reader.value.containsKey('defaultValue')) {
    diagnostics.error(
      code: _forbiddenSecretDefaultCode,
      path: reader.path.field('defaultValue'),
      message: 'Secret settings must not declare a default value.',
    );
  }
  reader.reportUnknownFields(_defaultFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null) {
    return null;
  }
  return SecretPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    description: common.description,
  );
}

BooleanPluginSettingDefinition? _decodeBoolean(
  JsonObjectReader reader,
  _CommonSettingFields common,
) {
  final defaultValue = reader.optionalBool('defaultValue') ?? false;
  reader.reportUnknownFields(_defaultFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null) {
    return null;
  }
  return BooleanPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    defaultValue: defaultValue,
    description: common.description,
  );
}

NumberPluginSettingDefinition? _decodeNumber(
  JsonObjectReader reader,
  _CommonSettingFields common,
  DiagnosticCollector diagnostics,
) {
  final defaultValue = _optionalFiniteNumber(reader, diagnostics, 'defaultValue');
  reader.reportUnknownFields(_defaultFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null) {
    return null;
  }
  return NumberPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    defaultValue: defaultValue,
    description: common.description,
  );
}

SelectPluginSettingDefinition? _decodeSelect(
  JsonObjectReader reader,
  _CommonSettingFields common,
  DiagnosticCollector diagnostics,
) {
  final decodedOptions = _decodeOptions(reader, diagnostics);
  final defaultValue = reader.optionalString('defaultValue');
  if (defaultValue != null &&
      !PluginSettingDefinition.hasDeclaredOptionValue(
        decodedOptions.options,
        defaultValue,
      )) {
    _reportDefaultNotInOptions(
      diagnostics,
      path: reader.path.field('defaultValue'),
      value: defaultValue,
    );
  }
  reader.reportUnknownFields(_selectionFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null ||
      !decodedOptions.isValid ||
      decodedOptions.options.isEmpty ||
      (defaultValue != null &&
          !PluginSettingDefinition.hasDeclaredOptionValue(
            decodedOptions.options,
            defaultValue,
          ))) {
    return null;
  }
  return SelectPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    options: decodedOptions.options,
    defaultValue: defaultValue,
    description: common.description,
  );
}

MultiSelectPluginSettingDefinition? _decodeMultiSelect(
  JsonObjectReader reader,
  _CommonSettingFields common,
  DiagnosticCollector diagnostics,
) {
  final decodedOptions = _decodeOptions(reader, diagnostics);
  final defaultValue = _decodeMultiSelectDefault(
    reader,
    diagnostics,
    decodedOptions.options,
  );
  reader.reportUnknownFields(_selectionFields);

  final validatedCommon = _validatedCommon(common);
  if (validatedCommon == null ||
      !decodedOptions.isValid ||
      decodedOptions.options.isEmpty ||
      (defaultValue != null &&
          (!PluginSettingDefinition.hasUniqueDefaultValues(defaultValue) ||
              defaultValue.any(
                (value) => !PluginSettingDefinition.hasDeclaredOptionValue(
                  decodedOptions.options,
                  value,
                ),
              )))) {
    return null;
  }
  return MultiSelectPluginSettingDefinition(
    id: validatedCommon.id,
    label: validatedCommon.label,
    required: common.required,
    options: decodedOptions.options,
    defaultValue: defaultValue,
    description: common.description,
  );
}

LocalizedText? _decodeDescription(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final descriptionReader = reader.optionalObject('description');
  if (descriptionReader == null) {
    return null;
  }

  final description = decodeLocalizedText(descriptionReader, diagnostics);
  for (final entry in descriptionReader.value.entries) {
    final text = entry.value;
    if (text is String && !PluginSettingDefinition.hasValidDescriptionValue(text)) {
      diagnostics.error(
        code: _descriptionTooLongCode,
        path: descriptionReader.path.field(entry.key),
        message: 'Setting description must not exceed 4000 characters.',
      );
    }
  }
  return description;
}

({String id, LocalizedText label})? _validatedCommon(_CommonSettingFields common) {
  final id = common.id;
  final description = common.description;
  final label = common.label;
  if (id == null ||
      !PluginSettingDefinition.hasValidId(id) ||
      label == null ||
      (description != null && !PluginSettingDefinition.hasValidDescription(description))) {
    return null;
  }
  return (id: id, label: label);
}

_DecodedOptions _decodeOptions(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final optionsPath = reader.path.field('options');
  final initialDiagnosticCount = diagnostics.diagnostics.length;
  if (!reader.value.containsKey('options')) {
    diagnostics.reportMissingField(optionsPath);
    return (isValid: false, options: const []);
  }

  final rawOptions = reader.value['options'];
  if (rawOptions is! JsonArray) {
    diagnostics.reportTypeMismatch(
      path: optionsPath,
      expected: 'array',
      actual: rawOptions,
    );
    return (isValid: false, options: const []);
  }

  if (!PluginSettingDefinition.hasSelectionOptions(rawOptions)) {
    diagnostics.error(
      code: _emptyOptionsCode,
      path: optionsPath,
      message: 'Selection settings must declare at least one option.',
    );
  }

  final options = <PluginSettingOption>[];
  final optionValuePaths = <JsonPath>[];
  for (final (index, rawOption) in rawOptions.indexed) {
    final optionPath = optionsPath.index(index);
    if (rawOption is! JsonObject) {
      diagnostics.reportTypeMismatch(
        path: optionPath,
        expected: 'object',
        actual: rawOption,
      );
      continue;
    }

    final optionReader = JsonObjectReader(
      value: rawOption,
      path: optionPath,
      diagnostics: diagnostics,
    );
    final option = _decodeOption(optionReader, diagnostics);
    if (option == null) {
      continue;
    }
    options.add(option);
    optionValuePaths.add(optionPath.field('value'));
  }
  for (final index in PluginSettingDefinition.duplicateOptionIndexes(options)) {
    diagnostics.error(
      code: _duplicateOptionValueCode,
      path: optionValuePaths[index],
      message: 'Option value "${options[index].value}" is duplicated.',
    );
  }
  return (
    isValid: !diagnostics.hasErrorsSince(initialDiagnosticCount),
    options: options,
  );
}

PluginSettingOption? _decodeOption(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final value = reader.requiredString('value');
  if (value != null && !PluginSettingOption.hasValidValue(value)) {
    diagnostics.error(
      code: _emptyOptionValueCode,
      path: reader.path.field('value'),
      message: 'Option value must not be empty.',
    );
  }

  final labelReader = reader.requiredObject('label');
  final label = labelReader == null ? null : decodeLocalizedText(labelReader, diagnostics);
  reader.reportUnknownFields(_optionFields);

  if (value == null || !PluginSettingOption.hasValidValue(value) || label == null) {
    return null;
  }
  return PluginSettingOption(value: value, label: label);
}

List<String>? _decodeMultiSelectDefault(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
  List<PluginSettingOption> options,
) {
  if (!reader.value.containsKey('defaultValue')) {
    return null;
  }

  final defaultPath = reader.path.field('defaultValue');
  final rawDefault = reader.value['defaultValue'];
  if (rawDefault is! JsonArray) {
    diagnostics.reportTypeMismatch(
      path: defaultPath,
      expected: 'array',
      actual: rawDefault,
    );
    return const [];
  }

  final values = <String>[];
  final valuePaths = <JsonPath>[];
  for (final (index, rawValue) in rawDefault.indexed) {
    final valuePath = defaultPath.index(index);
    if (rawValue is! String) {
      diagnostics.reportTypeMismatch(
        path: valuePath,
        expected: 'string',
        actual: rawValue,
      );
      continue;
    }

    if (!PluginSettingDefinition.hasDeclaredOptionValue(options, rawValue)) {
      _reportDefaultNotInOptions(diagnostics, path: valuePath, value: rawValue);
    }
    values.add(rawValue);
    valuePaths.add(valuePath);
  }
  for (final index in PluginSettingDefinition.duplicateDefaultIndexes(values)) {
    diagnostics.error(
      code: _duplicateDefaultValueCode,
      path: valuePaths[index],
      message: 'Default value "${values[index]}" is duplicated.',
    );
  }
  return values;
}

num? _optionalFiniteNumber(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
  String key,
) {
  if (!reader.value.containsKey(key)) {
    return null;
  }

  final fieldPath = reader.path.field(key);
  final rawValue = reader.value[key];
  if (rawValue is! num) {
    diagnostics.reportTypeMismatch(
      path: fieldPath,
      expected: 'number',
      actual: rawValue,
    );
    return null;
  }

  if (!PluginSettingDefinition.hasValidNumberDefault(rawValue)) {
    diagnostics.error(
      code: _nonFiniteNumberCode,
      path: fieldPath,
      message: 'Expected a finite number.',
    );
    return null;
  }
  return rawValue;
}

PluginSettingDefinition? _reportUnknownType(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
  String type,
) {
  diagnostics.error(
    code: _unknownTypeCode,
    path: reader.path.field('type'),
    message: 'Unknown setting type "$type".',
  );
  reader.reportUnknownFields(_knownSettingFields);
  return null;
}

PluginSettingDefinition? _reportUnknownFields(JsonObjectReader reader) {
  reader.reportUnknownFields(_knownSettingFields);
  return null;
}

void _reportDefaultNotInOptions(
  DiagnosticCollector diagnostics, {
  required JsonPath path,
  required String value,
}) {
  diagnostics.error(
    code: _defaultNotInOptionsCode,
    path: path,
    message: 'Default value "$value" is not declared in options.',
  );
}
