import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_setting_field.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Owns one manifest-only draft while keeping secret plaintext out of BLoC state.
final class PluginSettingsForm extends StatefulWidget {
  /// Publishes a partial patch only after explicit, valid submission.
  const PluginSettingsForm({
    required this.view,
    required this.isLoading,
    required this.onSave,
    this.saved = false,
    super.key,
  });

  /// Masked host view and revision baseline.
  final PluginSettingsView view;

  /// Blocks editing while an operation is pending.
  final bool isLoading;

  /// Receives changed values and explicit secret operations.
  final ValueChanged<List<PluginSettingChange>> onSave;

  /// Announces the successful save without opening a modal dialog.
  final bool saved;

  @override
  State<PluginSettingsForm> createState() => _PluginSettingsFormState();
}

final class _PluginSettingsFormState extends State<PluginSettingsForm> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  final _values = <String, Object?>{};
  final _dirty = <String>{};
  final _removed = <String>{};

  @override
  void initState() {
    super.initState();
    _values.addAll(widget.view.values);
    for (final definition in widget.view.definitions) {
      if (definition.kind == PluginSettingKind.text ||
          definition.kind == PluginSettingKind.number ||
          definition.kind == PluginSettingKind.secret) {
        _controllers[definition.id] = TextEditingController(
          text: definition.kind == PluginSettingKind.secret
              ? ''
              : _values[definition.id]?.toString() ?? '',
        );
      }
    }
  }

  // Mirrors the host's effective reset policy; no setting values are persisted here.
  Object? _defaultValue(PluginSettingDefinition definition) =>
      definition.declaredDefault ??
      switch (definition) {
        SelectPluginSettingDefinition(:final options) => options.first.value,
        MultiSelectPluginSettingDefinition() => const <String>[],
        _ => null,
      };

  void _change(PluginSettingDefinition definition, Object value) => setState(() {
    final id = definition.id;
    if (definition.kind != PluginSettingKind.secret) _values[id] = value;
    _removed.remove(id);
    final original = widget.view.values[id];
    final same = value is List<String> && original is List<String>
        ? listEquals(value, original)
        : value == original;
    if (definition.kind != PluginSettingKind.secret && same) {
      _dirty.remove(id);
    } else {
      _dirty.add(id);
    }
  });

  void _numberChanged(PluginSettingDefinition definition, SaNumericDraft draft) {
    if (draft.status == SaNumericStatus.valid) {
      _change(definition, draft.value!);
    } else {
      setState(() {
        _dirty.add(definition.id);
        if (draft.status == SaNumericStatus.unset) {
          _removed.add(definition.id);
          final fallback = _defaultValue(definition);
          if (fallback == null) {
            _values.remove(definition.id);
          } else {
            _values[definition.id] = fallback;
          }
        } else {
          _removed.remove(definition.id);
        }
      });
    }
  }

  void _reset(PluginSettingDefinition definition) => setState(() {
    final id = definition.id;
    _dirty.add(id);
    _removed.add(id);
    final fallback = _defaultValue(definition);
    if (fallback == null) {
      _values.remove(id);
    } else {
      _values[id] = fallback;
    }
    _controllers[id]?.text = fallback?.toString() ?? '';
  });

  void _undo(PluginSettingDefinition definition) => setState(() {
    final id = definition.id;
    _dirty.remove(id);
    _removed.remove(id);
    if (widget.view.values.containsKey(id)) {
      _values[id] = widget.view.values[id];
    } else {
      _values.remove(id);
    }
    _controllers[id]?.text = definition.kind == PluginSettingKind.secret
        ? ''
        : _values[id]?.toString() ?? '';
  });

  bool _missingRequired(PluginSettingDefinition definition) {
    if (!definition.required) return false;
    if (definition.kind == PluginSettingKind.secret) {
      return _removed.contains(definition.id) ||
          (!_dirty.contains(definition.id) && !widget.view.secretsPresent.contains(definition.id));
    }
    return !_values.containsKey(definition.id);
  }

  void _save() {
    if (widget.isLoading || _dirty.isEmpty || !(_form.currentState?.validate() ?? false)) return;
    final changes = <PluginSettingChange>[];
    for (final definition in widget.view.definitions) {
      final id = definition.id;
      if (!_dirty.contains(id)) continue;
      if (_removed.contains(id)) {
        changes.add(RemovePluginSetting(id));
      } else if (definition.kind == PluginSettingKind.secret) {
        changes.add(ReplacePluginSecret(id, _controllers[id]!.text));
      } else {
        changes.add(SetPluginSetting(id, _values[id]!));
      }
    }
    widget.onSave(changes);
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller
        ..clear()
        ..dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.l,
        children: [
          if (widget.view.definitions.isEmpty)
            SaText(t.plugins.settings.noSettings, style: AppTextStyle.bodyL),
          for (final definition in widget.view.definitions)
            PluginSettingField(
              key: ValueKey(definition.id),
              definition: definition,
              value: _values[definition.id],
              controller: _controllers[definition.id],
              enabled: !widget.isLoading,
              secretPresent: widget.view.secretsPresent.contains(definition.id),
              dirty: _dirty.contains(definition.id),
              removed: _removed.contains(definition.id),
              missingRequired: _missingRequired(definition),
              hasDefault: _defaultValue(definition) != null,
              onChanged: (value) => _change(definition, value),
              onNumberChanged: (draft) => _numberChanged(definition, draft),
              onReset: () => _reset(definition),
              onUndo: () => _undo(definition),
            ),
          if (widget.view.definitions.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.m,
              runSpacing: AppSpacing.s,
              children: [
                if (widget.saved && _dirty.isEmpty)
                  SaText.icon(
                    t.plugins.settings.saved,
                    icon: const SaIconSource.material(Icons.check_circle_outline),
                    style: AppTextStyle.body.copyWith(color: context.colors.onSurfaceVariant),
                  ),
                SaPrimaryButton(
                  isLoading: widget.isLoading,
                  onPressed: widget.isLoading || _dirty.isEmpty ? null : _save,
                  child: SaText(t.common.save),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
