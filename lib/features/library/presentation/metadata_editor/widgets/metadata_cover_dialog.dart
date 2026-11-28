import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/application/library_assets.dart';
import 'package:shinga/features/library/domain/library_models.dart';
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
  PreparedCover? _prepared;
  bool _busy = false;
  bool _invalid = false;

  void _report(Object error, StackTrace stack) =>
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));

  void _release(PreparedCover preparation) {
    unawaited(
      widget.assets.discardCover(preparation).catchError(_report),
    );
  }

  @override
  void dispose() {
    final prepared = _prepared;
    if (prepared != null) _release(prepared);
    _url.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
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
      if (file == null) return;
      final prepared = await widget.assets.prepareCover(file.path);
      if (!mounted) {
        await widget.assets.discardCover(prepared);
        return;
      }
      final previous = _prepared;
      setState(() {
        _prepared = prepared;
        _url.clear();
      });
      if (previous != null) await widget.assets.discardCover(previous);
    } on Object catch (error, stack) {
      _report(error, stack);
      if (mounted) setState(() => _invalid = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _apply() {
    final prepared = _prepared;
    final url = Uri.tryParse(_url.text.trim());
    if (prepared == null &&
        (url == null || !url.hasAuthority || !const ['http', 'https'].contains(url.scheme))) {
      setState(() => _invalid = true);
      return;
    }
    _prepared = null;
    Navigator.of(context)
        .pop(MetadataCoverChoice(prepared: prepared, url: prepared == null ? url : null));
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final url = Uri.tryParse(_url.text.trim());
    final validUrl =
        url != null && url.hasAuthority && const ['http', 'https'].contains(url.scheme);

    return PopScope(
      canPop: !_busy,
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
                    prepared: _prepared,
                    decodeWidth: 146,
                  ),
                ),
              ),
              SaTextField(
                controller: _url,
                enabled: !_busy,
                labelText: t.library.metadataEditor.coverDialog.url,
                onChanged: (_) {
                  final previous = _prepared;
                  setState(() {
                    _prepared = null;
                    _invalid = false;
                  });
                  if (previous != null) _release(previous);
                },
              ),
              SaTextButton(
                onPressed: _busy ? null : _pick,
                child: SaText(t.library.metadataEditor.coverDialog.chooseFile),
              ),
              if (_invalid) SaText(t.library.metadataEditor.coverDialog.invalid),
            ],
          ),
        ),
        actions: [
          SaTextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: SaText(t.common.cancel),
          ),
          SaTextButton(
            onPressed: _busy ? null : _apply,
            child: SaText(t.library.metadataEditor.coverDialog.apply),
          ),
        ],
      ),
    );
  }
}
