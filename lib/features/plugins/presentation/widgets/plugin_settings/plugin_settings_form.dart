import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:plugin_host_persistence/plugin_host_persistence.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_setting_field.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/plugin_settings_layout.dart';
import 'package:shinga/features/plugins/presentation/widgets/plugin_settings/setting_draft.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// One revision-bound draft. Accepted reads and saves replace the workspace;
/// lifecycle updates, failed operations and resize keep the same editors.
final class PluginSettingsForm extends StatefulWidget {
  /// Publishes an ordered partial patch after explicit valid submission.
  const PluginSettingsForm({
    required this.view,
    required this.information,
    required this.isLoading,
    required this.onSave,
    this.saving = false,
    this.saved = false,
    this.failure,
    this.onReload,
    super.key,
  });

  /// Masked host baseline.
  final PluginSettingsView view;

  /// Independent installation controls.
  final Widget Function(bool wide) information;

  /// Blocks conflicting actions.
  final bool isLoading;

  /// Batch submission.
  final ValueChanged<List<PluginSettingChange>>? onSave;

  /// Most recent submission succeeded.
  final bool saved;

  /// True only when the current batch is being submitted.
  final bool saving;

  /// Persistent read or save problem.
  final String? failure;

  /// Explicitly obtain another baseline.
  final VoidCallback? onReload;

  @override
  State<PluginSettingsForm> createState() => _PluginSettingsFormState();
}

final class _PluginSettingsFormState extends State<PluginSettingsForm> {
  final _fields = <SettingDraft>[];
  final _groups = <List<SettingDraft>>[];
  final _dirty = <SettingDraft>{};
  bool _confirming = false;

  @override
  void initState() {
    super.initState();
    for (final definition in widget.view.definitions) {
      final field = SettingDraft(definition, widget.view);
      if (_fields.isEmpty || _group(_fields.last.definition.kind) != _group(definition.kind)) {
        _groups.add([]);
      }
      _groups.last.add(field);
      _fields.add(field);
      field.addListener(() {
        final wasEmpty = _dirty.isEmpty;
        if (field.dirty) {
          _dirty.add(field);
        } else {
          _dirty.remove(field);
        }
        if (wasEmpty != _dirty.isEmpty) setState(() {});
      });
    }
  }

  PluginSettingKind _group(PluginSettingKind kind) => switch (kind) {
    PluginSettingKind.number => PluginSettingKind.text,
    PluginSettingKind.multiSelect => PluginSettingKind.select,
    _ => kind,
  };

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  void _cancel() {
    for (final field in _fields) {
      field.undo();
    }
  }

  void _save() {
    if (widget.isLoading || _dirty.isEmpty) return;
    SettingDraft? first;
    for (final field in _fields) {
      if (!field.validate()) first ??= field;
    }
    if (first case final invalid?) {
      invalid.focus.requestFocus();
      unawaited(_reveal(invalid));
      return;
    }
    widget.onSave?.call([
      for (final field in _fields)
        if (field.dirty) field.capture(),
    ]);
  }

  Future<void> _reveal(SettingDraft invalid) async {
    // Let EditableText finish its caret reveal before centering the field error.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || !invalid.focus.hasFocus) return;
    final target = invalid.focus.context;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(
      target,
      alignment: .35,
      duration: AppMotion.feedback(context),
      curve: AppMotion.curve,
    );
  }

  Future<void> _discard({required bool exit}) async {
    if (widget.isLoading || _confirming) return;
    final t = Translations.of(context);
    _confirming = true;
    try {
      if (_dirty.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialog) => SaAppDialog(
            title: SaText(t.plugins.settings.discardTitle),
            actions: [
              SaButton.text(
                onPressed: () => Navigator.of(dialog).pop(false),
                label: SaText(t.common.cancel),
              ),
              SaButton.filled(
                tone: SaButtonTone.destructive,
                onPressed: () => Navigator.of(dialog).pop(true),
                label: SaText(t.plugins.settings.discard),
              ),
            ],
          ),
        );
        if (!mounted ||
            confirmed != true ||
            widget.isLoading ||
            ModalRoute.isCurrentOf(context) != true) {
          return;
        }
      }
      if (exit) {
        _cancel();
        await WidgetsBinding.instance.endOfFrame;
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          await Navigator.of(context).maybePop();
        }
      } else {
        widget.onReload?.call();
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final dirty = _dirty.isNotEmpty;
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && dirty) unawaited(_discard(exit: true));
      },
      child: PluginSettingsLayout(
        information: widget.information,
        settings: _fields.isEmpty && widget.failure == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: AppSpacing.s12,
                children: [
                  if (_fields.isNotEmpty)
                    SaText(
                      s.parameters,
                      style: AppTextStyle.titleMedium.copyWith(color: context.colors.primary),
                    ),
                  if (widget.saved && !dirty)
                    Semantics(
                      liveRegion: true,
                      child: SaText.icon(s.saved, icon: AppIcons.success),
                    ),
                  if (!dirty && widget.failure != null)
                    _Recovery(
                      message: widget.failure!,
                      onReload: widget.isLoading ? null : () => unawaited(_discard(exit: false)),
                    ),
                  for (final group in _groups)
                    SaListGroup(
                      key: ValueKey(group.first.definition.id),
                      children: [
                        for (final field in group)
                          PluginSettingField(
                            key: ValueKey(field.definition.id),
                            draft: field,
                            enabled: !widget.isLoading,
                          ),
                      ],
                    ),
                ],
              ),
        actions: dirty
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
                child: SaCard(
                  color: context.colors.surfaceContainerHigh,
                  padding: const EdgeInsets.all(AppSpacing.s12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final compact = constraints.maxWidth < AppBreakpoints.tablet;
                          Widget action(SaButton button) =>
                              compact ? SizedBox(width: double.infinity, child: button) : button;
                          final pair = SaButtonGroup.connected(
                            children: [
                              action(
                                SaButton.tonal(
                                  onPressed: widget.isLoading ? null : _cancel,
                                  label: SaText(t.common.cancel),
                                ),
                              ),
                              action(
                                SaButton.filled(
                                  isLoading: widget.saving,
                                  onPressed: widget.isLoading || widget.onSave == null
                                      ? null
                                      : _save,
                                  label: SaText(t.common.save),
                                ),
                              ),
                            ],
                          );
                          if (compact) return pair;
                          return OverflowBar(
                            alignment: MainAxisAlignment.spaceBetween,
                            overflowAlignment: OverflowBarAlignment.center,
                            spacing: AppSpacing.s8,
                            children: [
                              SaText.icon(s.changes, icon: AppIcons.edit),
                              pair,
                            ],
                          );
                        },
                      ),
                      if (widget.failure case final problem?)
                        _Recovery(
                          message: problem,
                          onReload: widget.isLoading
                              ? null
                              : () => unawaited(_discard(exit: false)),
                        ),
                    ],
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

class _Recovery extends StatelessWidget {
  const _Recovery({required this.message, required this.onReload});

  final String message;
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Semantics(
        liveRegion: true,
        child: SaText(
          message,
          style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
        ),
      ),
      SaButton.text(onPressed: onReload, label: SaText(Translations.of(context).common.reload)),
    ],
  );
}
