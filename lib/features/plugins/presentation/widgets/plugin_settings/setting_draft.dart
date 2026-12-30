import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:ui_kit/ui_kit.dart';

/// One editor bound to a single immutable host revision. Text, including new
/// secret plaintext, stays in the editor controller until batch submission.
final class SettingDraft extends ChangeNotifier {
  /// Captures the baseline, including the distinction between absent and empty.
  SettingDraft(this.definition, PluginSettingsView view)
    : _initial = view.values[definition.id],
      _stored =
          view.overrideIds.contains(definition.id) || view.secretsPresent.contains(definition.id),
      _fallback = PluginSettingsView.resetValue(definition) {
    _value = _initial;
    if (definition.kind == PluginSettingKind.text ||
        definition.kind == PluginSettingKind.number ||
        _secret) {
      controller = TextEditingController(text: _initial?.toString() ?? '');
      if (definition.kind == PluginSettingKind.number && _fallback != null) {
        focus.addListener(_restoreNumericFallback);
      }
    } else {
      controller = null;
    }
  }

  /// Manifest declaration.
  final PluginSettingDefinition definition;
  final Object? _initial;
  final bool _stored;
  final Object? _fallback;
  Object? _value;
  bool _edited = false;
  bool _reset = false;
  bool _replacing = false;
  bool _revealed = false;
  bool _invalidNumber = false;
  bool _validate = false;
  bool get _secret => definition.kind == PluginSettingKind.secret;

  /// Text resource, absent for discrete editors.
  late final TextEditingController? controller;

  /// Validation target for text input or a discrete control.
  final focus = FocusNode();

  /// Current effective ordinary value.
  Object? get value => _value;

  /// A saved secret is represented only by its status until Change is chosen.
  bool get masked => _secret && _stored && !_replacing;

  /// A removal will be submitted instead of a replacement.
  bool get removed => _reset;

  /// Whether reset restores a default rather than an absent setting.
  bool get hasDefault => _fallback != null;

  /// True for invalid input, explicit overrides (including equal defaults), or deletions.
  bool get dirty => _edited || _reset;

  /// The editor can return to its original state, including closing Change.
  bool get canUndo => dirty || _replacing;

  /// Unsetting a required value without a fallback is never valid.
  bool get canReset =>
      !_reset && (_stored || _edited && !_secret) && (hasDefault || !definition.required);

  /// True once validation is requested and the value is absent.
  bool get missing =>
      _validate &&
      definition.required &&
      !_invalidNumber &&
      (_secret ? !_stored && !_edited : _value == null);

  /// Incomplete numeric input is retained until corrected.
  bool get invalidNumber => _validate && _invalidNumber;

  /// Visibility applies only to the current, unsaved secret input.
  bool get revealed => _revealed;

  /// Changes the preview without modifying the patch.
  void reveal(bool visible) {
    _revealed = visible;
    notifyListeners();
  }

  /// Reveals an empty replacement editor, never the existing secret.
  void replace() {
    _replacing = true;
    notifyListeners();
  }

  /// Applies an explicit ordinary value or records a secret edit.
  void change(Object next) {
    _invalidNumber = false;
    _reset = false;
    if (!_secret) _value = next;
    _edited =
        _secret ||
        !_stored ||
        !(next is List<String> && _initial is List<String>
            ? listEquals(next, _initial)
            : next == _initial);
    notifyListeners();
  }

  void _restoreNumericFallback() {
    final input = controller!;
    if (!focus.hasFocus && input.text.trim().isEmpty) input.text = _fallback.toString();
  }

  /// Empty numeric text requests a reset, never a zero.
  void number(SaNumericDraft draft) {
    if (draft.value case final value?) {
      change(value);
      return;
    }
    _invalidNumber = draft.status != SaNumericStatus.unset;
    _value = _invalidNumber ? null : _fallback;
    _edited = _invalidNumber;
    _reset = !_edited && _stored;
    notifyListeners();
  }

  void _restore(Object? value, {required bool remove}) {
    _value = value;
    _edited = false;
    _reset = remove;
    _replacing = false;
    _revealed = false;
    _invalidNumber = false;
    _validate = false;
    controller?.text = value?.toString() ?? '';
    notifyListeners();
  }

  /// Drops the override instead of writing its current fallback.
  void reset() => _restore(_fallback, remove: _stored);

  /// Restores the full original presence and value.
  void undo() => _restore(_initial, remove: false);

  /// Reveals errors and reports whether the current draft can be submitted.
  bool validate() {
    _validate = true;
    final valid = !missing && !invalidNumber;
    if (!valid) notifyListeners();
    return valid;
  }

  /// Captures a validated dirty change only at the save boundary.
  PluginSettingChange capture() {
    assert(dirty && !missing && !_invalidNumber, 'Only validated changes may be captured.');
    final id = definition.id;
    if (_reset) return RemovePluginSetting(id);
    if (_secret) return ReplacePluginSecret(id, controller!.text);
    return SetPluginSetting(id, _value!);
  }

  @override
  void dispose() {
    focus.dispose();
    controller?.dispose();
    super.dispose();
  }
}
