import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/browser/state/library_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Selects a sort field and direction within a single popup.
final class LibrarySortMenu extends StatefulWidget {
  /// Keeps sorting unchanged until a direction is selected.
  const LibrarySortMenu({super.key});

  @override
  State<LibrarySortMenu> createState() => _LibrarySortMenuState();
}

final class _LibrarySortMenuState extends State<LibrarySortMenu> {
  static const _menuWidth = 240.0;
  static const ValueKey<String> _fieldsKey = ValueKey('fields');
  static const ValueKey<String> _directionsKey = ValueKey('directions');

  LibrarySort? _field;

  @override
  Widget build(BuildContext context) => BlocSelector<LibraryBloc, LibraryState, LibrarySort>(
    selector: (state) => state.sort,
    builder: (context, sort) {
      final t = Translations.of(context);
      final field = _field;
      final mutedColor = context.colors.outline;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300);

      return MenuAnchor(
        style: MenuStyle(
          minimumSize: const WidgetStatePropertyAll(Size(_menuWidth, 0)),
          maximumSize: const WidgetStatePropertyAll(Size(_menuWidth, double.infinity)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
          ),
        ),
        onOpen: () => setState(() => _field = null),
        builder: (_, controller, _) => SaIconButton(
          tooltip: t.library.sort.title,
          icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.listFilter)),
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        ),
        menuChildren: [
          SizedBox(
            width: _menuWidth,
            child: ClipRect(
              child: AnimatedSize(
                duration: duration,
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: duration,
                  switchInCurve: Curves.easeInOutCubic,
                  switchOutCurve: Curves.easeInOutCubic,
                  transitionBuilder: _slideTransition,
                  layoutBuilder: _transitionLayout,
                  child: Column(
                    key: field == null ? _fieldsKey : _directionsKey,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (field == null)
                        for (final choice in const <LibrarySort>[
                          LibraryUpdatedSort(),
                          LibraryYearSort(),
                          LibraryTitleSort(),
                          LibraryRatingSort(),
                        ])
                          MenuItemButton(
                            closeOnActivate: false,
                            onPressed: () => setState(() => _field = choice),
                            leadingIcon: sort.runtimeType == choice.runtimeType
                                ? const SaIcon(icon: SaIconSource.material(Icons.check))
                                : null,
                            trailingIcon: SaIcon(
                              icon: const SaIconSource.material(Icons.arrow_right_rounded),
                              color: mutedColor,
                            ),
                            child: SaText(
                              choice.i18n(t),
                              style: AppTextStyle.body,
                            ),
                          )
                      else ...[
                        MenuItemButton(
                          closeOnActivate: false,
                          onPressed: () => setState(() => _field = null),
                          style: MenuItemButton.styleFrom(foregroundColor: mutedColor),
                          leadingIcon: SaIcon(
                            icon: const SaIconSource.material(Icons.arrow_left_rounded),
                            color: mutedColor,
                          ),
                          child: SaText(
                            field.i18n(t),
                            style: AppTextStyle.body.copyWith(color: mutedColor),
                          ),
                        ),
                        if (field is LibraryTitleSort) ...[
                          directionItem(
                            sort,
                            field.withDirection(LibrarySortDirection.ascending),
                            t.library.sort.titleAscending,
                          ),
                          directionItem(
                            sort,
                            field.withDirection(LibrarySortDirection.descending),
                            t.library.sort.titleDescending,
                          ),
                        ] else ...[
                          directionItem(
                            sort,
                            field.withDirection(LibrarySortDirection.descending),
                            t.library.sort.descending,
                          ),
                          directionItem(
                            sort,
                            field.withDirection(LibrarySortDirection.ascending),
                            t.library.sort.ascending,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget directionItem(LibrarySort currentSort, LibrarySort selection, String text) {
    final selected = currentSort == selection;
    return MenuItemButton(
      onPressed: () {
        if (!selected) {
          context.read<LibraryBloc>().add(LibrarySortChanged(selection));
        }
      },
      leadingIcon: SaIcon(
        icon: SaIconSource.material(
          selection.direction == LibrarySortDirection.ascending
              ? Icons.north_rounded
              : Icons.south_rounded,
        ),
      ),
      trailingIcon: selected ? const SaIcon(icon: SaIconSource.material(Icons.check)) : null,
      child: SaText(text, style: AppTextStyle.body),
    );
  }

  static Widget _slideTransition(Widget child, Animation<double> animation) => SlideTransition(
    position: Tween<Offset>(
      begin: child.key == _fieldsKey ? const Offset(-1, 0) : const Offset(1, 0),
      end: Offset.zero,
    ).animate(animation),
    child: child,
  );

  static Widget _transitionLayout(Widget? currentChild, List<Widget> previousChildren) => Stack(
    alignment: Alignment.topLeft,
    children: [
      // Only the incoming level determines the target height and accepts input.
      for (final child in previousChildren)
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: child,
        ),
      ?currentChild,
    ],
  );
}
