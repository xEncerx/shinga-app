import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared search input with an explicit submit or scoped filter action.
class SearchAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// The owner distinguishes editing from actual submitted queries.
  const SearchAppBar({
    required this.controller,
    required this.onChanged,
    required this.onSubmit,
    required this.onBack,
    required this.activeCount,
    required this.height,
    this.onFilters,
    super.key,
  });

  /// Page-owned editing controller.
  final TextEditingController controller;

  /// Editing callback; global owners do not execute from this action.
  final ValueChanged<String> onChanged;

  /// Explicit search bypasses realtime debounce.
  final VoidCallback onSubmit;

  /// Captures settled history before leaving.
  final VoidCallback onBack;

  /// Present only in source-scoped search.
  final VoidCallback? onFilters;

  /// Active fields, not individual options.
  final int activeCount;

  /// Scaled toolbar extent including outer spacing.
  final double height;

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final filters = onFilters;
    final populated = activeCount > 0;
    const icon = SaIconSource.huge(HugeIconsStrokeRounded.filter);
    final action = populated ? SaIconButton.tonal : SaIconButton.standard;
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s8,
            ),
            child: Material(
              color: context.colors.surfaceContainerHigh,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s8),
                child: Row(
                  children: [
                    SaBackButton(onPressed: onBack),
                    Expanded(
                      child: SaTextField(
                        controller: controller,
                        autofocus: true,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.s8,
                            vertical: AppSpacing.s12,
                          ),
                          hintText: t.search.hint,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                        onChanged: onChanged,
                        onSubmitted: (_) => onSubmit(),
                      ),
                    ),
                    ValueListenableBuilder(
                      valueListenable: controller,
                      builder: (_, value, _) => value.text.isEmpty
                          ? const SizedBox.shrink()
                          : SaIconButton.standard(
                              icon: AppIcons.close,
                              tooltip: t.common.clear,
                              onPressed: () {
                                controller.clear();
                                onChanged('');
                              },
                            ),
                    ),
                    if (filters == null)
                      SaIconButton.standard(
                        icon: AppIcons.search,
                        tooltip: t.search.submit,
                        onPressed: onSubmit,
                      )
                    else
                      Badge(
                        isLabelVisible: populated,
                        label: SaText('$activeCount'),
                        backgroundColor: context.colors.primary,
                        textColor: context.colors.onPrimary,
                        child: action(
                          tooltip: populated
                              ? '${t.search.filters.title}. ${t.search.filters.active(count: activeCount)}'
                              : t.search.filters.title,
                          icon: icon,
                          onPressed: filters,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
