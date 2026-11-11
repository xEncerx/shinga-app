import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a plugin icon with a fallback for missing icons.
class PluginIcon extends StatelessWidget {
  /// Creates a [PluginIcon] widget.
  const new({
    required this.icon,
    required this.dimension,
    super.key,
  });

  /// The URL of the plugin icon. If null, a fallback icon will be displayed.
  final String? icon;

  /// The dimension of the icon square.
  final double dimension;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: dimension,
      child: icon != null
          ? SaImage(
              image: SaImageSource.network(Uri.parse(icon!)),
              aspectRatio: 1,
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(AppRadius.card),
              ),
              child: Center(
                child: SaIcon(
                  icon: const SaIconSource.huge(HugeIconsStrokeRounded.puzzle),
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
    );
  }
}
