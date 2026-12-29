import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Edits a replacement without retrieving or imitating a stored secret.
final class SecretSettingField extends StatelessWidget {
  /// Creates an always-visible private draft editor.
  const SecretSettingField({
    required this.controller,
    required this.label,
    required this.enabled,
    required this.present,
    required this.dirty,
    required this.removed,
    required this.canRemove,
    required this.onChanged,
    required this.onRemove,
    required this.onUndo,
    super.key,
  });

  /// Disposable plaintext draft owned by the enclosing form.
  final TextEditingController controller;

  /// Accessible setting name.
  final String label;

  /// Whether editing is allowed.
  final bool enabled;

  /// Whether the host has an existing encrypted value.
  final bool present;

  /// Whether this secret has an explicit pending change.
  final bool dirty;

  /// Whether deletion is pending.
  final bool removed;

  /// Whether this optional secret may be deleted.
  final bool canRemove;

  /// Publishes replacement text, including an explicitly entered empty string.
  final ValueChanged<String> onChanged;

  /// Stages deletion of the saved secret.
  final VoidCallback onRemove;

  /// Discards the local replacement or removal.
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final s = t.plugins.settings;
    final status = removed
        ? s.secretRemoved
        : dirty
        ? s.secretReplacement
        : present
        ? s.secretSaved
        : s.secretMissing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s8,
      children: [
        SaFormTextField(
          controller: controller,
          enabled: enabled,
          isPassword: true,
          hintText: s.secretHint,
          autocorrect: false,
          enableSuggestions: false,
          passwordToggleLabel: (visible) =>
              visible ? t.common.fields.hideLabel : t.common.fields.showLabel,
          onChanged: onChanged,
        ),
        Wrap(
          spacing: AppSpacing.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SaText(
              status,
              style: AppTextStyle.bodySmall.copyWith(color: context.colors.onSurfaceVariant),
            ),
            if (canRemove && !removed && (present || dirty))
              SaButton.text(onPressed: enabled ? onRemove : null, label: SaText(t.common.clear)),
            if (dirty) SaButton.text(onPressed: enabled ? onUndo : null, label: SaText(s.undo)),
          ],
        ),
      ],
    );
  }
}
