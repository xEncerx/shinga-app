import 'package:plugin_protocol/src/common/common.dart';
import 'package:plugin_protocol/src/localization/localization.dart';
import 'package:plugin_protocol/src/manifest/models/models.dart';

const Set<String> _commonFields = {'description', 'id', 'label', 'required', 'type'};
const Set<String> _defaultFields = {..._commonFields, 'defaultValue'};
const Set<String> _selectionFields = {..._defaultFields, 'options'};
const Set<String> _optionFields = {'label', 'value'};

/// Decodes shape in diagnostic order and completes the model-owned normalizer.
PluginSettingDefinition? decodePluginSettingDefinition(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
) {
  final initial = diagnostics.count;
  PluginSettingKind? kind;
  final normalized = PluginSettingNormalizer(
    onIssue: (issue) {
      switch (issue.kind) {
        case PluginSettingIssueKind.emptyId:
          diagnostics.error(
            code: 'manifest.setting.id.empty',
            path: reader.path.field('id'),
            message: 'Setting id must not be empty.',
          );
        case PluginSettingIssueKind.descriptionTooLong:
          diagnostics.error(
            code: 'manifest.setting.description.too_long',
            path: reader.path.field('description').field(issue.locale!),
            message: 'Setting description must not exceed 4000 characters.',
          );
        case PluginSettingIssueKind.emptyOptions:
          diagnostics.error(
            code: 'manifest.setting.options.empty',
            path: reader.path.field('options'),
            message: 'Selection settings must declare at least one option.',
          );
        case PluginSettingIssueKind.emptyOption:
          diagnostics.error(
            code: 'manifest.setting.option.value.empty',
            path: reader.path.field('options').index(issue.index!).field('value'),
            message: 'Option value must not be empty.',
          );
        case PluginSettingIssueKind.duplicateOption:
          diagnostics.error(
            code: 'manifest.setting.option.value.duplicate',
            path: reader.path.field('options').index(issue.index!).field('value'),
            message: 'Option value "${issue.value}" is duplicated.',
          );
        case PluginSettingIssueKind.undeclaredDefault:
          diagnostics.error(
            code: 'manifest.setting.default.not_in_options',
            path: issue.index == null
                ? reader.path.field('defaultValue')
                : reader.path.field('defaultValue').index(issue.index!),
            message: 'Default value "${issue.value}" is not declared in options.',
          );
        case PluginSettingIssueKind.duplicateDefault:
          diagnostics.error(
            code: 'manifest.setting.default.duplicate',
            path: reader.path.field('defaultValue').index(issue.index!),
            message: 'Default value "${issue.value}" is duplicated.',
          );
        case PluginSettingIssueKind.nonFiniteDefault:
          diagnostics.error(
            code: 'manifest.setting.number.non_finite',
            path: reader.path.field('defaultValue'),
            message: 'Expected a finite number.',
          );
        case PluginSettingIssueKind.defaultType:
          diagnostics.reportTypeMismatch(
            path: reader.path.field('defaultValue'),
            expected: kind!.id,
            actual: issue.value,
          );
      }
    },
  )..captureId(reader.requiredString('id'));
  final labelReader = reader.requiredObject('label');
  final label = labelReader == null ? null : decodeLocalizedText(labelReader, diagnostics);
  final descriptionReader = reader.optionalObject('description');
  final description = descriptionReader == null
      ? null
      : decodeLocalizedText(descriptionReader, diagnostics);
  normalized.captureDescription(
    description,
    texts: descriptionReader == null ? null : _descriptionTexts(descriptionReader.value),
  );
  final required = reader.optionalBool('required') ?? false;
  final type = reader.requiredString('type');
  kind = type == null ? null : PluginSettingKind.fromId(type);
  if (type != null && kind == null) {
    diagnostics.error(
      code: 'manifest.setting.type.unknown',
      path: reader.path.field('type'),
      message: 'Unknown setting type "$type".',
    );
  }
  normalized.captureKind(kind);
  switch (kind) {
    case PluginSettingKind.text:
      normalized.captureDefault(reader.optionalString('defaultValue'));
    case PluginSettingKind.secret:
      if (reader.value.containsKey('defaultValue')) {
        diagnostics.error(
          code: 'manifest.setting.secret.default_forbidden',
          path: reader.path.field('defaultValue'),
          message: 'Secret settings must not declare a default value.',
        );
      }
      normalized.captureDefault(null);
    case PluginSettingKind.boolean:
      normalized.captureDefault(reader.optionalBool('defaultValue') ?? false);
    case PluginSettingKind.number:
      normalized.captureDefault(_number(reader, diagnostics));
    case PluginSettingKind.select:
      _options(reader, diagnostics, normalized);
      normalized.captureDefault(reader.optionalString('defaultValue'));
    case PluginSettingKind.multiSelect:
      _options(reader, diagnostics, normalized);
      _defaults(reader, diagnostics, normalized);
    case null:
      normalized.captureDefault(null);
  }
  reader.reportUnknownFields(switch (kind) {
    PluginSettingKind.select || PluginSettingKind.multiSelect || null => _selectionFields,
    _ => _defaultFields,
  });
  final setting = normalized.finish(label: label, required: required);
  return diagnostics.hasErrorsSince(initial) ? null : setting;
}

Iterable<(String, String)> _descriptionTexts(JsonObject value) sync* {
  for (final entry in value.entries) {
    if (entry.value case final String text) yield (entry.key, text);
  }
}

void _options(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
  PluginSettingNormalizer normalized,
) {
  final path = reader.path.field('options');
  if (!reader.value.containsKey('options')) {
    diagnostics.reportMissingField(path);
    normalized
      ..beginOptions(null)
      ..endOptions();
    return;
  }
  final raw = reader.value['options'];
  if (raw is! JsonArray) {
    diagnostics.reportTypeMismatch(path: path, expected: 'array', actual: raw);
    normalized
      ..beginOptions(null)
      ..endOptions();
    return;
  }
  normalized.beginOptions(raw.length);
  for (final (index, item) in raw.indexed) {
    final itemPath = path.index(index);
    if (item is! JsonObject) {
      diagnostics.reportTypeMismatch(path: itemPath, expected: 'object', actual: item);
      continue;
    }
    final source = JsonObjectReader(value: item, path: itemPath, diagnostics: diagnostics);
    normalized.beginOption(source.requiredString('value'), index);
    final labelSource = source.requiredObject('label');
    final label = labelSource == null ? null : decodeLocalizedText(labelSource, diagnostics);
    source.reportUnknownFields(_optionFields);
    normalized.endOption(label);
  }
  normalized.endOptions();
}

void _defaults(
  JsonObjectReader reader,
  DiagnosticCollector diagnostics,
  PluginSettingNormalizer normalized,
) {
  if (!reader.value.containsKey('defaultValue')) {
    normalized.captureDefault(null);
    return;
  }
  final path = reader.path.field('defaultValue');
  final raw = reader.value['defaultValue'];
  if (raw is! JsonArray) {
    diagnostics.reportTypeMismatch(path: path, expected: 'array', actual: raw);
    normalized.captureDefault(null);
    return;
  }
  normalized.beginDefaults();
  for (final (index, item) in raw.indexed) {
    if (item is! String) {
      diagnostics.reportTypeMismatch(path: path.index(index), expected: 'string', actual: item);
    } else {
      normalized.addDefault(item, index);
    }
  }
  normalized.endDefaults();
}

num? _number(JsonObjectReader reader, DiagnosticCollector diagnostics) {
  if (!reader.value.containsKey('defaultValue')) return null;
  final raw = reader.value['defaultValue'];
  if (raw is num) return raw;
  diagnostics.reportTypeMismatch(
    path: reader.path.field('defaultValue'),
    expected: 'number',
    actual: raw,
  );
  return null;
}
