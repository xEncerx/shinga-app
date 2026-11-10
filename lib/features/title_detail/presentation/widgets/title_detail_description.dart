import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_values.dart' show LocalizedText;
import 'package:shinga/i18n/extensions/locale_extensions.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Widget for displaying the description of a title in the title detail view.
class TitleDetailDescription extends StatelessWidget {
  /// Creates a [TitleDetailDescription] widget.
  const TitleDetailDescription({required this.description, super.key});

  /// Localized description supplied by the parent.
  final LocalizedText description;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);

    return SaSectionCard.transparent(
      headerLabel: SaText(t.titleDetail.description.title),
      headerIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.note)),
      child: SaReadMoreText(
        description.resolveLocale(t),
        trimLines: 5,
        trimMode: TrimMode.line,
        style: AppTextStyle.bodyL,
        expandButtonLabel: t.titleDetail.common.readMoreText,
        collapseButtonLabel: t.titleDetail.common.hideText,
      ),
    );
  }
}
