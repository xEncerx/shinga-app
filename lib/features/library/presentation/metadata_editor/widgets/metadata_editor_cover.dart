import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/widgets/library_cover_image.dart';
import 'package:ui_kit/ui_kit.dart';

/// Cover preview and draft cover actions.
class MetadataEditorCover extends StatelessWidget {
  /// Creates the cover and its draft actions.
  const MetadataEditorCover({
    required this.cover,
    required this.prepared,
    required this.entryId,
    required this.editLabel,
    required this.deleteLabel,
    required this.onEdit,
    required this.onDelete,
    required this.resetLabel,
    required this.onReset,
    super.key,
  });

  /// Effective saved or inherited cover.
  final LibraryCover? cover;

  /// Owner of saved artwork.
  final String entryId;

  /// Prepared cover, if any.
  final PreparedCover? prepared;

  /// Localized edit action.
  final String editLabel;

  /// Localized delete action.
  final String deleteLabel;

  /// Opens cover editing.
  final VoidCallback? onEdit;

  /// Suppresses all artwork including the provider's.
  final VoidCallback? onDelete;

  /// Localized source restoration action.
  final String resetLabel;

  /// Restores the latest source cover.
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 180,
    height: 270,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.card),
          child: LibraryCoverImage(
            cover: cover,
            entryId: entryId,
            prepared: prepared,
            decodeWidth: 180,
            useCache: false,
          ),
        ),
        Positioned(
          top: AppSpacing.xs,
          right: AppSpacing.xs,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: AppSpacing.xs,
            children: [
              SaPrimaryButton(
                height: 28,
                elevation: 0,
                backgroundColor: context.colors.surface,
                foregroundColor: context.colors.onSurface,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
                borderRadius: BorderRadius.circular(AppRadius.full),
                onPressed: onEdit,
                child: SaText(editLabel),
              ),
              SaPrimaryButton(
                height: 28,
                elevation: 0,
                backgroundColor: context.colors.error,
                foregroundColor: context.colors.onError,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
                borderRadius: BorderRadius.circular(AppRadius.full),
                onPressed: onDelete,
                child: SaText(deleteLabel),
              ),
              SaIconButton(
                tooltip: resetLabel,
                onPressed: onReset,
                icon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.undo03)),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
