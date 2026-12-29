import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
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
    required this.target,
    this.openedProgress,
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

  /// Membership captured when this editing session opened.
  final EntryTarget target;

  /// Reader evidence captured before navigation.
  final Progress? openedProgress;

  @override
  State<TitleDetailEditDialog> createState() => _TitleDetailEditDialogState();
}

class _TitleDetailEditDialogState extends State<TitleDetailEditDialog> {
  late final _value = TextEditingController(text: widget.value);
  late final _volume = TextEditingController(text: widget.volume);
  final _session = Object();

  @override
  void dispose() {
    _value.dispose();
    _volume.dispose();
    super.dispose();
  }

  void _cancel() => Navigator.of(context).pop();

  void _save() {
    final owner = context.read<TitleDetailCubit>();
    final id = widget.target;
    switch (widget.kind) {
      case TitleDetailEditKind.note:
        unawaited(owner.submitNote(_session, id, _value.text));
      case TitleDetailEditKind.checkpoint:
        unawaited(
          owner.submitCheckpoint(
            _session,
            id,
            _value.text == widget.value ? null : _value.text,
            _volume.text == widget.volume ? null : _volume.text,
          ),
        );
      case TitleDetailEditKind.url:
        unawaited(owner.submitReadUrl(_session, id, _value.text.isEmpty ? null : _value.text));
      case TitleDetailEditKind.returnedUrl:
        unawaited(owner.submitReturnedUrl(_session, id, widget.openedProgress!, _value.text));
    }
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<TitleDetailCubit, TitleDetailState>(
    listenWhen: (previous, current) => previous.mutation != current.mutation,
    listener: (context, state) {
      if (state.mutation case TitleMutation$Success(:final session)
          when identical(session, _session)) {
        final route = ModalRoute.of(context);
        if (route != null && route.isActive) Navigator.of(context).removeRoute(route);
      }
    },
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is TitleMutation$Pending && identical(mutation.session, _session);
      final failed = mutation is TitleMutation$Failure && identical(mutation.session, _session);
      final t = Translations.of(context);
      final note = widget.kind == TitleDetailEditKind.note;
      final checkpoint = widget.kind == TitleDetailEditKind.checkpoint;
      final returned = widget.kind == TitleDetailEditKind.returnedUrl;
      return PopScope(
        canPop: !saving,
        child: SaAppDialog(
          title: SaText(widget.kind.i18n),
          constraints: const BoxConstraints(maxWidth: 600),
          scrollable: true,
          content: SizedBox(
            width: 480,
            child: Column(
              spacing: AppSpacing.s12,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (returned) SaText(t.titleDetail.saveProgressDialog.description),
                SaTextField(
                  controller: _value,
                  autofocus: true,
                  enabled: !saving,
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
                    enabled: !saving,
                    labelText: t.titleDetail.checkpointDialog.volume,
                  ),
                if (failed)
                  SaText(
                    mutation.failure.toMessage(t).description,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  ),
              ],
            ),
          ),
          actions: [
            SaButton.text(onPressed: saving ? null : _cancel, label: SaText(t.common.cancel)),
            SaButton.text(onPressed: saving ? null : _save, label: SaText(t.common.save)),
          ],
        ),
      );
    },
  );
}
