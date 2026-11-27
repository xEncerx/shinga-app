import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays a plugin icon with a fallback for missing or failed images.
class PluginIcon extends StatelessWidget {
  /// Creates a [PluginIcon] widget.
  const new({
    required this.icon,
    required this.dimension,
    super.key,
  });

  /// The remote image URL; absent, unavailable, or unsupported images use a fallback.
  final String? icon;

  /// The dimension of the icon square.
  final double dimension;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: SizedBox.square(
        dimension: dimension,
        child: icon == null
            ? _buildFallbackIcon(context)
            : SaImage(
                image: SaImageSource.network(Uri.parse(icon!)),
                cacheWidth: (dimension * MediaQuery.devicePixelRatioOf(context)).ceil(),
                aspectRatio: 1,
                errorWidget: (_, _, _) => _buildFallbackIcon(context),
              ),
      ),
    );
  }

  Widget _buildFallbackIcon(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHigh,
    ),
    child: Center(
      child: SaIcon(
        icon: const SaIconSource.huge(HugeIconsStrokeRounded.puzzle),
        color: context.colors.onSurfaceVariant,
      ),
    ),
  );
}
