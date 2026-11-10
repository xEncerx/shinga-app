import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/fields/fields.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_setting_header.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects a typed editor without owning another copy of the form draft.
final class PluginSettingField extends StatelessWidget {
  /// Creates one field bound to its enclosing form's draft.
  const PluginSettingField({
    required this.definition,
    required this.value,
    required this.controller,
    required this.enabled,
    required this.secretPresent,
    required this.dirty,
    required this.removed,
    required this.missingRequired,
    required this.hasDefault,
    required this.onChanged,
    required this.onNumberChanged,
    required this.onReset,
    required this.onUndo,
    super.key,
  });

  /// Manifest declaration selecting the editor.
  final PluginSettingDefinition definition;

  /// Current effective ordinary value.
  final Object? value;

  /// Private text draft, present only for text, number and secret fields.
  final TextEditingController? controller;

  /// Whether editing is allowed.
  final bool enabled;

  /// Whether an encrypted value exists on the host.
  final bool secretPresent;

  /// Whether a change is pending.
  final bool dirty;

  /// Whether removal of an override is pending.
  final bool removed;

  /// Whether the current draft lacks a required effective value.
  final bool missingRequired;

  /// Whether resetting restores an effective default.
  final bool hasDefault;

  /// Publishes a typed ordinary value or replacement secret text.
  final ValueChanged<Object> onChanged;

  /// Preserves incomplete numeric drafts for validation.
  final ValueChanged<SaNumericDraft> onNumberChanged;

  /// Removes the override or stages secret deletion.
  final VoidCallback onReset;

  /// Restores the original masked view.
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final label = definition.label.resolveLocale(t);
    final editor = switch (definition) {
      TextPluginSettingDefinition() => TextSettingField(
        controller: controller!,
        label: label,
        enabled: enabled,
        onChanged: onChanged,
      ),
      SecretPluginSettingDefinition() => SecretSettingField(
        controller: controller!,
        label: label,
        enabled: enabled,
        present: secretPresent,
        dirty: dirty,
        removed: removed,
        canRemove: !definition.required,
        onChanged: onChanged,
        onRemove: onReset,
        onUndo: onUndo,
      ),
      BooleanPluginSettingDefinition() => BooleanSettingField(
        value: value == true,
        label: label,
        enabled: enabled,
        onChanged: onChanged,
      ),
      NumberPluginSettingDefinition() => NumberSettingField(
        controller: controller!,
        label: label,
        enabled: enabled,
        onChanged: onNumberChanged,
      ),
      SelectPluginSettingDefinition(:final options) => SelectSettingField(
        options: options,
        value: value as String?,
        label: label,
        enabled: enabled,
        onChanged: onChanged,
      ),
      MultiSelectPluginSettingDefinition(:final options) => MultiSelectSettingField(
        options: options,
        value: (value as List<String>?) ?? const [],
        label: label,
        enabled: enabled,
        onChanged: onChanged,
      ),
    };
    return FormField<void>(
      validator: (_) => missingRequired ? s.requiredValue : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s,
        children: [
          PluginSettingHeader(definition: definition),
          Semantics(label: label, child: editor),
          if (field.errorText case final error?)
            SaText(error, style: AppTextStyle.body.copyWith(color: context.colors.error)),
          if (definition.kind != PluginSettingKind.secret && (hasDefault || !definition.required))
            Align(
              alignment: Alignment.centerLeft,
              child: SaTextButton(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
                onPressed: enabled ? onReset : null,
                child: SaText(hasDefault ? s.reset : t.common.clear),
              ),
            ),
        ],
      ),
    );
  }
}
