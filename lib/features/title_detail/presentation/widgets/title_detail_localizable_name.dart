import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The same names interaction in both the compact and wide headers.
class TitleDetailLocalizableName extends StatelessWidget {
  /// Displays at most one alternative in the wide preview.
  const TitleDetailLocalizableName({
    required this.name,
    required this.altNames,
    required this.wide,
    super.key,
  });

  /// Main name in the active language.
  final String name;

  /// Complete list of alternatives.
  final List<String> altNames;

  /// Whether there is room for the preview.
  final bool wide;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    hint: context.t.titleDetail.names.title,
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.r12),
      onTap: () => showDialog<void>(context: context, builder: (_) => _NamesDialog(name, altNames)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.s4,
        children: [
          SaText.icon(
            name,
            icon: AppIcons.info,
            iconAlignment: IconAlignment.end,
            iconColor: context.colors.onSurfaceVariant,
            iconSize: 20,
            style: wide ? AppTextStyle.headlineSmall : AppTextStyle.titleLarge,
          ),
          if (wide && altNames.isNotEmpty)
            Row(
              spacing: AppSpacing.s8,
              children: [
                Flexible(
                  child: SaText(
                    altNames.first,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSurfaceVariant),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (altNames.length > 1)
                  SaText(
                    '+${altNames.length - 1}',
                    style: AppTextStyle.labelLarge.copyWith(color: context.colors.primary),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _NamesDialog extends StatelessWidget {
  const _NamesDialog(this.name, this.aliases);

  final String name;
  final List<String> aliases;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final namesT = t.titleDetail.names;
    return SaAppDialog(
      title: Row(
        children: [
          Expanded(child: SaText(namesT.title, textAlign: TextAlign.start)),
          SaIconButton.standard(
            icon: AppIcons.close,
            tooltip: t.common.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      insetPadding: const EdgeInsets.all(AppSpacing.s16),
      content: SizedBox(
        width: 440,
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: SaSection(
                title: SaText(namesT.primary),
                child: SaListGroup(children: [_NameRow(name)]),
              ),
            ),
            if (aliases.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.s20, bottom: AppSpacing.s8),
                  child: SaText(
                    t.titleDetail.altNames,
                    style: AppTextStyle.titleSmall.copyWith(color: context.colors.primary),
                  ),
                ),
              ),
              SaSliverListGroup(
                itemCount: aliases.length,
                itemBuilder: (_, index) => _NameRow(aliases[index]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NameRow extends StatelessWidget {
  const _NameRow(this.name);

  final String name;

  @override
  Widget build(BuildContext context) {
    final namesT = context.t.titleDetail.names;
    final copyLabel = namesT.copy(value: name);
    return SaListTile(
      title: SelectionArea(child: SaText(name)),
      trailing: SaCopyButton(
        getTextToCopy: () => name,
        copiedMessage: namesT.copied,
        copyFailedMessage: namesT.failed,
        padding: EdgeInsets.zero,
        child: Tooltip(
          message: copyLabel,
          excludeFromSemantics: true,
          child: Semantics(
            label: copyLabel,
            child: const SaIcon(icon: AppIcons.copy),
          ),
        ),
      ),
    );
  }
}
