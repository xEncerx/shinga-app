import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Returns a library or search results list to its first title.
class TitleListScrollButton extends StatelessWidget {
  /// The list owns the scroll position and decides when this action is available.
  const TitleListScrollButton({required this.controller, required this.visible, super.key});

  /// Scroll position of the active title list.
  final ScrollController controller;

  /// Whether the list has scrolled far enough to offer the action.
  final ValueListenable<bool> visible;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: visible,
    builder: (context, show, child) => ExcludeFocus(
      excluding: !show,
      child: ExcludeSemantics(
        excluding: !show,
        child: IgnorePointer(
          ignoring: !show,
          child: AnimatedScale(
            scale: show ? 1 : 0,
            duration: AppMotion.feedback(context),
            curve: AppMotion.curve,
            child: child,
          ),
        ),
      ),
    ),
    child: SaFloatingActionButton(
      tooltip: Translations.of(context).common.scrollUp,
      onPressed: () {
        if (MediaQuery.disableAnimationsOf(context)) {
          controller.jumpTo(0);
        } else {
          controller.animateTo(
            0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      },
      child: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.arrowUp02)),
    ),
  );
}
