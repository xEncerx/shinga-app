import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget to display alternative names of a title.
class TitleDetailAltNames extends StatelessWidget {
  /// Creates a [TitleDetailAltNames] widget.
  const TitleDetailAltNames({required this.names, super.key});

  /// Alternative names supplied by the parent.
  final List<String> names;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaSection(
      title: SaText(t.titleDetail.altNames),
      icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.translate)),
      child: SelectionArea(
        child: SaExpandableText(
          names.isEmpty ? t.titleDetail.noAltNames : names.join('\n'),
          style: AppTextStyle.bodyMedium,
          expandLabel: t.titleDetail.common.readMoreText,
          collapseLabel: t.titleDetail.common.hideText,
        ),
      ),
    );
  }
}
