import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// The personal value edited by the detail draft dialog.
enum TitleDetailEditKind {
  /// Raw Markdown note.
  note,

  /// Two optional manual checkpoint strings.
  checkpoint,

  /// Optional saved reading URL.
  url,

  /// Reading URL returned by the reader.
  returnedUrl,
}

/// Retains a personal draft until its asynchronous save succeeds.
class TitleDetailEditDialog extends StatefulWidget {
  /// Creates an editor with a single logical save operation.
  const TitleDetailEditDialog({
    required this.kind,
    required this.onSave,
    this.value = '',
    this.volume = '',
    super.key,
  });

  /// Semantic editor configuration.
  final TitleDetailEditKind kind;

  /// Initial note, chapter, or URL, preserved verbatim.
  final String value;

  /// Initial manual volume.
  final String volume;

  /// Publishes the complete draft; failure leaves it editable.
  final Future<void> Function(String value, String volume) onSave;

  @override
  State<TitleDetailEditDialog> createState() => _TitleDetailEditDialogState();
}

class _TitleDetailEditDialogState extends State<TitleDetailEditDialog> {
  late final _value = TextEditingController(text: widget.value);
  late final _volume = TextEditingController(text: widget.volume);
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _value.dispose();
    _volume.dispose();
    super.dispose();
  }

  void _cancel() => Navigator.of(context).pop();

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.onSave(_value.text, _volume.text);
      if (mounted && route != null && route.isActive) navigator.removeRoute(route);
    } on Object catch (error, stackTrace) {
      if (error is! AppFailure) {
        FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stackTrace));
      }
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Translations.of(context);
    final note = widget.kind == TitleDetailEditKind.note;
    final checkpoint = widget.kind == TitleDetailEditKind.checkpoint;
    final returned = widget.kind == TitleDetailEditKind.returnedUrl;
    return PopScope(
      canPop: !_saving,
      child: SaAppDialog(
        title: SaText(widget.kind.i18n),
        constraints: const BoxConstraints(maxWidth: 600),
        scrollable: true,
        content: SizedBox(
          width: 480,
          child: Column(
            spacing: AppSpacing.m,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (returned) SaText(t.titleDetail.saveProgressDialog.description),
              SaTextField(
                controller: _value,
                autofocus: true,
                enabled: !_saving,
                labelText: note
                    ? null
                    : checkpoint
                    ? t.titleDetail.checkpointDialog.chapter
                    : t.titleDetail.editUrlDialog.hint,
                minLines: note ? 8 : 1,
                maxLines: note ? 14 : 3,
                keyboardType: TextInputType.multiline,
              ),
              if (checkpoint)
                SaTextField(
                  controller: _volume,
                  enabled: !_saving,
                  labelText: t.titleDetail.checkpointDialog.volume,
                ),
              if (_failed)
                SaText(
                  t.titleDetail.editError,
                  style: AppTextStyle.body.copyWith(color: context.colors.error),
                ),
            ],
          ),
        ),
        actions: [
          SaTextButton(onPressed: _saving ? null : _cancel, child: SaText(t.common.cancel)),
          SaTextButton(onPressed: _saving ? null : _save, child: SaText(t.common.save)),
        ],
      ),
    );
  }
}
