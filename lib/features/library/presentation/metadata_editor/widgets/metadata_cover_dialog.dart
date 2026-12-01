import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';
import 'package:shinga/features/library/presentation/widgets/library_cover_image.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The accepted dialog result transfers a prepared cover to the editor.
final class MetadataCoverChoice {
  /// Holds either an owned preparation or an absolute image URL.
  const MetadataCoverChoice({this.prepared, this.url});

  /// Owned local preparation, when a file was selected.
  final PreparedCover? prepared;

  /// Validated remote URL, when a link was selected.
  final Uri? url;
}

/// Edits a cover locally and transfers an accepted preparation to its caller.
class MetadataCoverDialog extends StatefulWidget {
  /// Receives the application-owned image service.
  const MetadataCoverDialog({required this.assets, super.key});

  /// Service used to prepare and release local images.
  final LibraryAssets assets;

  @override
  State<MetadataCoverDialog> createState() => _MetadataCoverDialogState();
}

class _MetadataCoverDialogState extends State<MetadataCoverDialog> {
  final _url = TextEditingController();
  late final _owner = MetadataCoverCubit(widget.assets);
  bool _picking = false;
  bool _invalid = false;

  void _report(Object error, StackTrace stack) =>
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));

  @override
  void dispose() {
    unawaited(_owner.close());
    _url.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_picking || _owner.state is MetadataCover$Pending) return;
    setState(() {
      _picking = true;
      _invalid = false;
    });
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Images',
            extensions: ['png', 'jpg', 'jpeg', 'webp'],
            mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      await _owner.prepare(file.path);
      if (mounted && _owner.state is MetadataCover$Ready) _url.clear();
    } on Object catch (error, stack) {
      _report(error, stack);
      if (mounted) setState(() => _invalid = true);
    } finally {
      if (mounted && _picking) setState(() => _picking = false);
    }
  }

  void _apply() {
    final prepared = _owner.state.prepared;
    final url = Uri.tryParse(_url.text.trim());
    if (prepared == null &&
        (url == null || !url.hasAuthority || !const ['http', 'https'].contains(url.scheme))) {
      setState(() => _invalid = true);
      return;
    }
    _owner.take();
    Navigator.of(context)
        .pop(MetadataCoverChoice(prepared: prepared, url: prepared == null ? url : null));
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<MetadataCoverCubit, MetadataCoverState>(
    bloc: _owner,
    builder: (context, state) {
      final busy = _picking || state is MetadataCover$Pending;
      final t = Translations.of(context);
      final url = Uri.tryParse(_url.text.trim());
      final validUrl =
          url != null && url.hasAuthority && const ['http', 'https'].contains(url.scheme);

      return PopScope(
        canPop: !busy,
        child: SaAppDialog(
          title: SaText(t.library.metadataEditor.coverDialog.title),
          scrollable: true,
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.m,
              children: [
                SizedBox(
                  width: 146,
                  height: 219,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: LibraryCoverImage(
                      cover: validUrl ? UrlLibraryCover(url) : null,
                      prepared: state.prepared,
                      decodeWidth: 146,
                    ),
                  ),
                ),
                SaTextField(
                  controller: _url,
                  enabled: !busy,
                  labelText: t.library.metadataEditor.coverDialog.url,
                  onChanged: (_) {
                    unawaited(_owner.clear());
                    setState(() => _invalid = false);
                  },
                ),
                SaTextButton(
                  onPressed: busy ? null : _pick,
                  child: SaText(t.library.metadataEditor.coverDialog.chooseFile),
                ),
                if (_invalid || state is MetadataCover$Failure)
                  SaText(t.library.metadataEditor.coverDialog.invalid),
              ],
            ),
          ),
          actions: [
            SaTextButton(
              onPressed: busy ? null : () => Navigator.of(context).pop(),
              child: SaText(t.common.cancel),
            ),
            SaTextButton(
              onPressed: busy ? null : _apply,
              child: SaText(t.library.metadataEditor.coverDialog.apply),
            ),
          ],
        ),
      );
    },
  );
}
