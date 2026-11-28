import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// An editable metadata value and its source reset action.
class MetadataEditorField extends StatelessWidget {
  /// Creates a field using a page-owned editing controller.
  const MetadataEditorField({
    required this.label,
    required this.resetTooltip,
    required this.controller,
    required this.onChanged,
    required this.onReset,
    required this.enabled,
    this.hint,
    this.multiline = false,
    this.list = false,
    this.clearWhenEmpty = false,
    super.key,
  });

  /// Visible field label.
  final String label;

  /// Localized source reset description.
  final String resetTooltip;

  /// Page-owned editing controller.
  final TextEditingController controller;

  /// Called when the input changes.
  final ValueChanged<String?> onChanged;

  /// Stages inheritance from the source.
  final VoidCallback onReset;

  /// Whether editing is allowed.
  final bool enabled;

  /// Optional input hint.
  final String? hint;

  /// Whether this is a long text field.
  final bool multiline;

  /// Whether this is a newline-separated list.
  final bool list;

  /// Whether deleting all text stages an explicit clear.
  final bool clearWhenEmpty;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: SaText(label, style: AppTextStyle.titleS)),
          SaIconButton(
            tooltip: resetTooltip,
            onPressed: enabled ? onReset : null,
            icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.undo03)),
          ),
        ],
      ),
      SaTextField(
        controller: controller,
        enabled: enabled,
        hintText: hint,
        minLines: multiline || list ? 3 : 1,
        maxLines: multiline
            ? 8
            : list
            ? 5
            : 1,
        onChanged: (value) => onChanged(clearWhenEmpty && value.isEmpty ? null : value),
      ),
    ],
  );
}
