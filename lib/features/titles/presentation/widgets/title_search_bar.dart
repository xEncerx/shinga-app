import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A search bar widget.
class TitleSearchBar extends StatelessWidget implements PreferredSizeWidget {
  /// Creates a [TitleSearchBar] widget.
  const TitleSearchBar({super.key, this.actions, this.onTap});

  /// The actions for the app bar.
  final List<Widget>? actions;

  /// The callback when the search bar is tapped.
  final VoidCallback? onTap;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final colorScheme = context.colors;

    return AppBar(
      automaticallyImplyLeading: false,
      title: SaTextField(
        readOnly: true,
        mouseCursor: SystemMouseCursors.click,
        decoration: InputDecoration(
          hintText: t.search.hint,
          filled: true,
          fillColor: colorScheme.surface,
          hintStyle: AppTextStyle.titleM.copyWith(color: colorScheme.onSurfaceVariant),
          prefixIcon: SaIcon(
            icon: const SaIconSource.huge(HugeIconsStrokeRounded.search01),
            color: colorScheme.onSurfaceVariant,
          ),
          border: const OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(AppRadius.full)),
            borderSide: BorderSide.none,
          ),
        ),
        onTap: onTap,
      ),
      actions: actions,
      actionsPadding: const EdgeInsets.only(right: AppSpacing.m),
    );
  }
}
