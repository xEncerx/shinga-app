import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Exposes ANY/ALL as an explicit loose-match checkbox with anchored help.
class SearchMatchModeField extends StatelessWidget {
  /// Creates a mode editor for fields supporting both matching modes.
  const SearchMatchModeField({required this.value, required this.onChanged, super.key});

  /// Applied only to positive choices, never exclusion semantics.
  final CatalogPositiveMode value;

  /// Updates the selection dialog's private draft.
  final ValueChanged<CatalogPositiveMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context).search.filters;
    return SaCheckboxListTile(
      value: value == CatalogPositiveMode.any,
      checkedColor: Colors.transparent,
      uncheckedColor: Colors.transparent,
      contentPadding: EdgeInsets.zero,
      title: SaText(t.looseSearch),
      onChanged: (loose) => onChanged(
        loose == true ? CatalogPositiveMode.any : CatalogPositiveMode.all,
      ),
      trailing: MenuAnchor(
        semanticLabel: t.matchModes.title,
        style: const MenuStyle(alignment: Alignment.bottomRight),
        builder: (context, controller, _) => SaIconButton.standard(
          tooltip: t.matchModes.title,
          icon: AppIcons.info,
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        ),
        menuChildren: [
          SizedBox(
            width: 288,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpacing.s8,
                children: [
                  SaText(t.matchModes.title, style: AppTextStyle.bodyMedium.emphasized),
                  SaText(t.matchModes.loose, style: AppTextStyle.bodyMedium),
                  SaText(t.matchModes.strict, style: AppTextStyle.bodyMedium),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
