import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget for displaying the description of a title in the title detail view.
class TitleDetailDescription extends StatelessWidget {
  /// Creates a [TitleDetailDescription] widget.
  const TitleDetailDescription({required this.description, super.key});

  /// Localized description supplied by the parent.
  final String description;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaSection(
      title: SaText(t.titleDetail.description.title),
      icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.note)),
      child: SaExpandableText(
        description,
        collapsedLines: 5,
        fade: true,
        style: AppTextStyle.bodyMedium,
        expandLabel: t.titleDetail.common.readMoreText,
        collapseLabel: t.titleDetail.common.hideText,
      ),
    );
  }
}
