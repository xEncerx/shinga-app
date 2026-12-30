import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// Picks one stable identity. Closing without selecting returns null.
class SaRadioDialog<T extends Object> extends StatelessWidget {
  /// Presents options in caller order, committing immediately on activation.
  const SaRadioDialog({
    required this.title,
    required this.items,
    required this.label,
    required this.value,
    required this.cancelLabel,
    super.key,
  });

  /// Dialog heading.
  final String title;

  /// Distinct identities.
  final List<T> items;

  /// Localized option name.
  final String Function(T) label;

  /// Selected identity.
  final T? value;

  /// Cancel caption.
  final String cancelLabel;

  @override
  Widget build(BuildContext context) => SaAppDialog(
    insetPadding: const EdgeInsets.all(AppSpacing.s16),
    contentPadding: const EdgeInsetsDirectional.fromSTEB(
      AppSpacing.s24,
      AppSpacing.s16,
      AppSpacing.s24,
      AppSpacing.s12,
    ),
    content: SizedBox(
      width: 480,
      child: RadioGroup<T>(
        groupValue: value,
        onChanged: (id) => Navigator.of(context).pop(id),
        child: CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.s12),
                child: SaText(
                  title,
                  style: AppTextStyle.titleLarge.copyWith(color: context.colors.onSurface),
                ),
              ),
            ),
            SliverList.builder(
              itemCount: items.length,
              itemBuilder: (_, index) {
                final item = items[index];
                return SaListTile(
                  key: ValueKey(item),
                  contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
                  leading: Radio<T>(value: item),
                  title: SaText(label(item)),
                  onTap: () => Navigator.of(context).pop(item),
                );
              },
            ),
          ],
        ),
      ),
    ),
    actions: [
      SaButton.text(onPressed: () => Navigator.of(context).pop(), label: SaText(cancelLabel)),
    ],
  );
}
