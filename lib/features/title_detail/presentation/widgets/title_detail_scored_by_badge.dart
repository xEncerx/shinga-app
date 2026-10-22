import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// A badge widget that displays the number of users who scored the title.
class TitleDetailScoredByBadge extends StatelessWidget {
  /// Creates a [TitleDetailScoredByBadge] widget.
  const TitleDetailScoredByBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return SaChip(
      label: numberFormatter.format(1000000),
      leadingIcon: const SaIconSource.material(Icons.people),
      color: context.appColors.grey,
      textStyle: AppTextStyle.bodyBold.copyWith(
        color: context.appColors.grey.foreground(context),
      ),
    );
  }
}
