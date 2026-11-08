import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A [SaListTile] with an embedded [Checkbox].
///
/// The [Checkbox] is placed at the [leading] position when
/// [checkboxAlignment] is [IconAlignment.start] (default), or at the
/// [trailing] position when [IconAlignment.end].
class SaCheckboxListTile extends StatelessWidget {
  /// Creates a [SaCheckboxListTile].
  const SaCheckboxListTile({
    required this.value,
    required this.onChanged,
    this.tristate = false,
    this.leading,
    this.title,
    this.subtitle,
    this.trailing,
    this.contentPadding,
    this.checkboxAlignment = IconAlignment.start,
    this.borderRadius,
    this.enabled = true,
    this.constraints,
    this.checkedColor,
    this.uncheckedColor,
    this.onLongPress,
    super.key,
  }) : assert(tristate || value != null, 'A null value requires tristate to be enabled.');

  /// Current checked state; null is allowed only when [tristate] is true.
  final bool? value;

  /// Enables the native false → true → null → false checkbox cycle.
  ///
  /// Otherwise the checkbox alternates between false and true.
  final bool tristate;

  /// Called when the tile is activated with its next checkbox state.
  final ValueChanged<bool?>? onChanged;

  /// Widget placed at the start of the tile when [checkboxAlignment] is
  /// [IconAlignment.end], otherwise ignored (the checkbox occupies that slot).
  final Widget? leading;

  /// Primary content of the tile.
  final Widget? title;

  /// Additional content displayed below [title].
  final Widget? subtitle;

  /// Widget placed at the end of the tile when [checkboxAlignment] is
  /// [IconAlignment.start], otherwise ignored (the checkbox occupies that slot).
  final Widget? trailing;

  /// Padding around the tile content.
  ///
  /// Defaults to horizontal [AppSpacing.m].
  final EdgeInsetsGeometry? contentPadding;

  /// Determines whether the [Checkbox] appears at the start or end of the tile.
  ///
  /// Defaults to [IconAlignment.start].
  final IconAlignment checkboxAlignment;

  /// Corner radius of the tile.
  ///
  /// Defaults to [AppRadius.card].
  final double? borderRadius;

  /// Whether the tile is interactive.
  final bool enabled;

  /// Constraints applied to the tile.
  final BoxConstraints? constraints;

  /// Background color when [value] is `true`.
  ///
  /// Defaults to primary theme color at 20 % opacity.
  final Color? checkedColor;

  /// Background color when [value] is `false` or null.
  ///
  /// Defaults to secondary theme color at 10 % opacity.
  final Color? uncheckedColor;

  /// Called when the tile is long-pressed.
  final VoidCallback? onLongPress;

  Color _resolveColor(BuildContext context) {
    if (value == true) {
      return checkedColor ?? context.colors.primary.withValues(alpha: 0.2);
    }
    return uncheckedColor ?? context.colors.secondary.withValues(alpha: 0.1);
  }

  void _handleTap() => onChanged!(switch (value) {
    false => true,
    true => tristate ? null : false,
    null => false,
  });

  @override
  Widget build(BuildContext context) {
    final interactive = enabled && onChanged != null;
    final checkboxWidget = ExcludeFocus(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: Checkbox(
            value: value,
            tristate: tristate,
            onChanged: interactive ? onChanged : null,
          ),
        ),
      ),
    );

    return MergeSemantics(
      child: Semantics(
        checked: value == true,
        mixed: tristate && value == null,
        enabled: interactive,
        child: SaListTile(
          leading: checkboxAlignment == IconAlignment.start ? checkboxWidget : leading,
          title: title,
          subtitle: subtitle,
          trailing: checkboxAlignment == IconAlignment.end ? checkboxWidget : trailing,
          contentPadding: contentPadding,
          constraints: constraints,
          borderRadius: borderRadius,
          enabled: interactive,
          tileColor: _resolveColor(context),
          onTap: interactive ? _handleTap : null,
          onLongPress: interactive ? onLongPress : null,
        ),
      ),
    );
  }
}
