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
  /// Holds an owned preparation.
  const MetadataCoverChoice.file(PreparedCover this.prepared) : url = null;

  /// Holds an absolute image URL.
  const MetadataCoverChoice.remote(CustomCover$Url this.url) : prepared = null;

  /// Owned local preparation, when a file was selected.
  final PreparedCover? prepared;

  /// Validated remote URL, when a link was selected.
  final CustomCover$Url? url;
}

/// Edits a cover locally and transfers an accepted preparation to its caller.
class MetadataCoverDialog extends StatefulWidget {
  /// Receives the application-owned image service.
  const MetadataCoverDialog({
    required this.assets,
    required this.entryId,
    required this.current,
    super.key,
  });

  /// Membership that owns any saved file.
  final String entryId;

  /// Current saved or draft artwork, if present.
  final Object? current;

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
  Timer? _debounce;
  CustomCover$Url? _preview;

  void _report(Object error, StackTrace stack) =>
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack));

  @override
  void dispose() {
    _debounce?.cancel();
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
      if (mounted && _owner.state is MetadataCover$Ready) {
        _debounce?.cancel();
        _url.clear();
        _preview = null;
      }
    } on Object catch (error, stack) {
      _report(error, stack);
      if (mounted) setState(() => _invalid = true);
    } finally {
      if (mounted && _picking) setState(() => _picking = false);
    }
  }

  CustomCover$Url? get _remote {
    final input = _url.text.trim();
    if (input.isEmpty) return null;
    try {
      final uri = Uri.parse(input);
      if (uri.userInfo.isNotEmpty || uri.host.isEmpty) return null;
      return CustomCover$Url(input);
    } on FormatException {
      return null;
    }
  }

  void _changeUrl(String _) {
    unawaited(_owner.clear());
    _debounce?.cancel();
    setState(() {
      _invalid = false;
      _preview = null;
    });
    if (_url.text.trim().isEmpty) return;
    _debounce = Timer(const Duration(milliseconds: 450), () {
      setState(() {
        _preview = _remote;
        _invalid = _preview == null;
      });
    });
  }

  void _apply() {
    final prepared = _owner.state.prepared;
    final url = _remote;
    if (prepared == null && url == null) {
      setState(() => _invalid = true);
      return;
    }
    _debounce?.cancel();
    Navigator.of(context).pop(
      prepared != null
          ? MetadataCoverChoice.file(_owner.take()!)
          : MetadataCoverChoice.remote(url!),
    );
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<MetadataCoverCubit, MetadataCoverState>(
    bloc: _owner,
    builder: (context, state) {
      final busy = _picking || state is MetadataCover$Pending;
      final t = Translations.of(context);
      final dialogT = t.library.metadataEditor.coverDialog;

      return PopScope(
        canPop: !busy,
        child: SaAppDialog(
          title: SaText(dialogT.title),
          insetPadding: const EdgeInsets.all(AppSpacing.s16),
          scrollable: true,
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpacing.s12,
              children: [
                MetadataCoverPreview(
                  value: state.prepared ?? _preview ?? widget.current,
                  entryId: widget.entryId,
                  width: 144,
                ),
                SaButton.tonal(
                  isLoading: busy,
                  onPressed: busy ? null : _pick,
                  label: SaText(dialogT.chooseFile),
                ),
                if (state is MetadataCover$Failure)
                  SaText(
                    dialogT.invalid,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  ),
                Row(
                  spacing: AppSpacing.s12,
                  children: [
                    const Expanded(child: SaDivider()),
                    SaText(dialogT.or),
                    const Expanded(child: SaDivider()),
                  ],
                ),
                SaTextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enabled: !busy,
                  labelText: dialogT.url,
                  errorText: _invalid ? dialogT.invalid : null,
                  errorMaxLines: 5,
                  onChanged: _changeUrl,
                ),
              ],
            ),
          ),
          actions: [
            SaButton.text(
              onPressed: busy ? null : () => Navigator.of(context).pop(),
              label: SaText(t.common.cancel),
            ),
            SaButton.filled(
              onPressed: busy || state.prepared == null && _url.text.trim().isEmpty ? null : _apply,
              label: SaText(dialogT.apply),
            ),
          ],
        ),
      );
    },
  );
}

/// Artwork frame shared by the draft and picker. An empty field is not an
/// image load failure, and a typed URL never enters the saved-image cache.
class MetadataCoverPreview extends StatelessWidget {
  /// Presents source, saved or prepared artwork.
  const MetadataCoverPreview({
    required this.value,
    required this.entryId,
    required this.width,
    super.key,
  });

  /// Currently effective cover or preparation.
  final Object? value;

  /// Saved file owner.
  final String entryId;

  /// Logical frame width.
  final int width;

  @override
  Widget build(BuildContext context) {
    final url = switch (value) {
      CustomCover$Url(:final url) => url,
      SourceCover(:final original, :final thumbnail) => original ?? thumbnail,
      _ => null,
    };
    return SizedBox(
      width: width.toDouble(),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.r16),
          child: ColoredBox(
            color: context.colors.surfaceContainerHighest,
            child: switch (value) {
              _ when url != null => SaImage(
                image: SaImageSource.network(Uri.parse(url), useCache: false),
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).ceil(),
                placeholder: (_) => const SaShimmer(),
                errorWidget: (context, _, _) => Center(
                  child: SingleChildScrollView(
                    child: SaText(
                      context.t.library.metadataEditor.coverDialog.loadFailed,
                      textAlign: TextAlign.center,
                      style: AppTextStyle.bodySmall,
                    ),
                  ),
                ),
              ),
              final PreparedCover prepared => LibraryCoverImage(
                cover: null,
                prepared: prepared,
                decodeWidth: width,
              ),
              final CustomCover$File file => LibraryCoverImage(
                cover: file,
                entryId: entryId,
                decodeWidth: width,
              ),
              _ => const Center(child: SaIcon(icon: AppIcons.book)),
            },
          ),
        ),
      ),
    );
  }
}
