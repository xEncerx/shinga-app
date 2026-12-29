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
          borderRadius: BorderRadius.circular(AppRadius.r16),
          child: LibraryCoverImage(
            cover: cover,
            entryId: entryId,
            prepared: prepared,
            decodeWidth: 180,
            useCache: false,
          ),
        ),
        Positioned(
          top: AppSpacing.s4,
          right: AppSpacing.s4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: AppSpacing.s4,
            children: [
              SaButton.tonal(
                size: SaButtonSize.xSmall,
                onPressed: onEdit,
                label: SaText(editLabel),
              ),
              SaButton.filled(
                tone: SaButtonTone.destructive,
                size: SaButtonSize.xSmall,
                onPressed: onDelete,
                label: SaText(deleteLabel),
              ),
              SaIconButton.tonal(
                tooltip: resetLabel,
                onPressed: onReset,
                icon: const SaIconSource.huge(HugeIconsStrokeRounded.undo03),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
