import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Displays the title and opens its Russian, English, and alternative names.
class TitleDetailLocalizableName extends StatelessWidget {
  /// Creates a [TitleDetailLocalizableName] widget.
  const TitleDetailLocalizableName({
    required this.name,
    required this.altNames,
    this.russianName,
    this.englishName,
    super.key,
  });

  /// Localized title names supplied by the parent.
  final String name;

  /// The Russian name, if available.
  final String? russianName;

  /// The English name, if available.
  final String? englishName;

  /// Alternative names; the sheet displays the first fifteen.
  final List<String> altNames;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => showModalBottomSheet<void>(
          context: context,
          builder: _buildNamesDialog,
          constraints: BoxConstraints(minWidth: context.isPhone ? double.infinity : 20),
        ),
        child: SaText.icon(
          name,
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.informationCircle),
          textAlign: TextAlign.right,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.titleL,
        ),
      ),
    );
  }

  Widget _buildNamesDialog(BuildContext context) {
    final t = Translations.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: SingleChildScrollView(
          child: Column(
            spacing: AppSpacing.xs,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (russianName != null) ...[
                SaText('${t.titleDetail.nameRu}:', style: AppTextStyle.title),
                SelectionArea(child: SaText(russianName!, style: AppTextStyle.bodyL)),
              ],
              if (englishName != null) ...[
                if (russianName != null) const SaDivider(),
                SaText('${t.titleDetail.nameEn}:', style: AppTextStyle.title),
                SelectionArea(child: SaText(englishName!, style: AppTextStyle.bodyL)),
              ],
              if (altNames.isNotEmpty) ...[
                if (russianName != null || englishName != null) const SaDivider(),
                SaText('${t.titleDetail.altNames}:', style: AppTextStyle.title),
                SelectionArea(
                  child: SaText(altNames.take(15).join('\n'), style: AppTextStyle.bodyL),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
