import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Keeps a small editor mounted while revealing only its own field.
class OptionalFilterField extends StatelessWidget {
  /// Creates an independently controlled, animated filter editor.
  const OptionalFilterField({
    required this.label,
    required this.enabled,
    required this.onChanged,
    required this.child,
    super.key,
  });

  /// Source-owned field label.
  final String label;

  /// Whether the editor contributes an active value.
  final bool enabled;

  /// Toggles this field without rebuilding the surrounding form.
  final ValueChanged<bool> onChanged;

  /// The stateful editor retained across enablement changes.
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SaSwitchListTile(
        title: SaText(label, style: AppTextStyle.bodyBold),
        value: enabled,
        onChanged: onChanged,
      ),
      SaAnimatedClipRect(
        open: enabled,
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.s),
          child: child,
        ),
      ),
    ],
  );
}
