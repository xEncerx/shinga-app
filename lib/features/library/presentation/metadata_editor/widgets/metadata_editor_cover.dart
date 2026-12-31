import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/initialization/model/inherited_dependencies.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/metadata_editor/metadata_draft.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_cover_dialog.dart';
import 'package:shinga/features/library/presentation/metadata_editor/widgets/metadata_editor_field.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The independently observed editor artwork and its local actions.
class MetadataEditorCover extends StatelessWidget {
  /// Uses a smaller side-by-side presentation below the desktop breakpoint.
  const MetadataEditorCover({required this.wide, super.key});

  /// Whether this group occupies the separate poster column.
  final bool wide;

  Future<void> _edit(BuildContext context, MetadataDraft draft, String id) async {
    final owner = context.read<MetadataEditorCubit>();
    final assets = context.deps.library.assets;
    final result = await showDialog<MetadataCoverChoice>(
      context: context,
      builder: (_) => MetadataCoverDialog(assets: assets, entryId: id, current: draft.value),
    );
    if (!context.mounted || result == null) return;
    owner.change(MetadataField.cover, result.prepared ?? result.url);
  }

  @override
  Widget build(BuildContext context) {
    final editorT = context.t.library.metadataEditor;
    final (draft, saving, id) = context.select<MetadataEditorCubit, (MetadataDraft, bool, String)>(
      (owner) => (owner.state.fields[MetadataField.cover]!, owner.state.saving, owner.id),
    );
    final preview = MetadataCoverPreview(value: draft.value, entryId: id, width: wide ? 216 : 96);
    final actions = SaButtonGroup.connected(
      children: [
        SaButton.tonal(
          onPressed: saving ? null : () => _edit(context, draft, id),
          label: SaText(editorT.editCover),
        ),
        MetadataFieldMenu(draft: draft, enabled: !saving),
      ],
    );
    final title = SaText(editorT.cover);
    return wide
        ? SaSection(
            title: title,
            child: Column(
              spacing: AppSpacing.s12,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                preview,
                Center(child: actions),
              ],
            ),
          )
        : SaCard(
            child: Row(
              spacing: AppSpacing.s16,
              children: [
                preview,
                Expanded(
                  child: SaSection(title: title, child: actions),
                ),
              ],
            ),
          );
  }
}
