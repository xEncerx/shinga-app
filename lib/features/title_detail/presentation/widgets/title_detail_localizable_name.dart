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
          icon: AppIcons.info,
          textAlign: TextAlign.right,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.titleLarge,
        ),
      ),
    );
  }

  Widget _buildNamesDialog(BuildContext context) {
    final t = Translations.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.s16),
        child: SingleChildScrollView(
          child: Column(
            spacing: AppSpacing.s4,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (russianName != null) ...[
                SaText('${t.titleDetail.nameRu}:', style: AppTextStyle.titleMedium),
                SelectionArea(child: SaText(russianName!, style: AppTextStyle.bodyMedium)),
              ],
              if (englishName != null) ...[
                if (russianName != null) const SaDivider(),
                SaText('${t.titleDetail.nameEn}:', style: AppTextStyle.titleMedium),
                SelectionArea(child: SaText(englishName!, style: AppTextStyle.bodyMedium)),
              ],
              if (altNames.isNotEmpty) ...[
                if (russianName != null || englishName != null) const SaDivider(),
                SaText('${t.titleDetail.altNames}:', style: AppTextStyle.titleMedium),
                SelectionArea(
                  child: SaText(altNames.take(15).join('\n'), style: AppTextStyle.bodyMedium),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
