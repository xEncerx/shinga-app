import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared underline-only search input with scope-specific trailing action.
class SearchAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// The owner distinguishes editing from actual submitted queries.
  const SearchAppBar({
    required this.controller,
    required this.onChanged,
    required this.onSubmit,
    required this.onBack,
    this.onFilters,
    super.key,
  });

  /// Page-owned editing controller.
  final TextEditingController controller;

  /// Editing callback; global owners do not execute from this action.
  final ValueChanged<String> onChanged;

  /// Explicit search action bypasses pending realtime debounce.
  final VoidCallback onSubmit;

  /// Captures settled history before back navigation.
  final VoidCallback onBack;

  /// Present only in source-scoped search.
  final VoidCallback? onFilters;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colorScheme = context.colors;

    return AppBar(
      automaticallyImplyLeading: false,
      automaticallyImplyActions: false,
      title: SaTextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          contentPadding: const EdgeInsets.only(top: AppSpacing.m),
          hintText: t.search.hint,
          hintStyle: AppTextStyle.titleM.copyWith(color: colorScheme.onSurfaceVariant),
          prefixIconColor: colorScheme.onSurfaceVariant,
          suffixIconColor: colorScheme.onSurfaceVariant,
          prefixIcon: SaBackButton(onPressed: onBack),
          suffixIcon: SaIconButton(
            tooltip: onFilters == null ? t.search.submit : t.search.filters.title,
            icon: SaIcon(
              icon: SaIconSource.huge(
                onFilters == null ? HugeIconsStrokeRounded.check : HugeIconsStrokeRounded.filter,
              ),
            ),
            onPressed: onFilters ?? onSubmit,
          ),
          border: const UnderlineInputBorder(),
        ),
        onChanged: onChanged,
        onSubmitted: (_) => onSubmit(),
      ),
    );
  }
}
