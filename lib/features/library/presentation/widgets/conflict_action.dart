import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/router/app_router.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Adds a separate review target without intercepting normal title navigation.
class ConflictAction extends StatelessWidget {
  /// Opens the published collision at [source].
  const ConflictAction({required this.source, required this.child, super.key});

  /// Shared catalog identity, not a preferred candidate.
  final SourceKey source;

  /// Original tile or card.
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      PositionedDirectional(
        top: AppSpacing.xs,
        end: AppSpacing.xs,
        child: Material(
          color: context.colors.surface,
          shape: const CircleBorder(),
          child: SaIconButton(
            tooltip: Translations.of(context).titleDetail.ambiguous,
            icon: const SaIcon(icon: SaIconSource.material(Icons.warning_rounded)),
            onPressed: () => context.router.root.push(ConflictReviewRoute(source: source)),
          ),
        ),
      ),
    ],
  );
}
