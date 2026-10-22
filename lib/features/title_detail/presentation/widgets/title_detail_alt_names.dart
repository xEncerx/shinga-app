import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/strings.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display alternative names of a title.
class TitleDetailAltNames extends StatelessWidget {
  /// Creates a [TitleDetailAltNames] widget.
  const TitleDetailAltNames({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.altNames),
      headerIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.translate)),
      child: SelectionArea(
        child: SaReadMoreText(
          'Alt Names',
          trimLines: 3,
          trimMode: TrimMode.line,
          style: AppTextStyle.bodyL,
          expandButtonLabel: t.titleDetail.common.readMoreText,
          collapseButtonLabel: t.titleDetail.common.hideText,
          showExpandableGradient: false,
        ),
      ),
    );
  }
}
