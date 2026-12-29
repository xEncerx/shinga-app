import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Indeterminate activity, centered within its own bounds.
class SaLoadingIndicator extends StatelessWidget {
  /// The parent controls placement and available space.
  const SaLoadingIndicator({this.size = 40, this.color, super.key});

  /// Preferred square extent.
  final double size;

  /// Override on colored surfaces.
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: MediaQuery.disableAnimationsOf(context)
        ? IconTheme.merge(
            data: IconThemeData(size: size, color: color ?? context.colors.primary),
            child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.clock01)),
          )
        : LoadingIndicator(color: color),
  );
}
