import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/library_models.dart';
import 'package:shinga/features/title_detail/presentation/state/title_detail_controller.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Membership-bound personal edit retained through a failed write.
class TitleDetailEditDialog extends StatefulWidget {
  /// Edits raw Markdown, without preview.
  const TitleDetailEditDialog.note({required this.target, required String this.note, super.key})
    : baseline = null,
      reader = null;

  /// Edits all checkpoint fields, optionally proposing a link from the reader.
  const TitleDetailEditDialog.progress({
    required this.target,
    required Progress this.baseline,
    this.reader,
    super.key,
  }) : note = null;

  /// Incarnation captured at the start of the interaction.
  final EntryTarget target;

  /// Note before editing.
  final String? note;

  /// Progress displayed at dialog opening.
  final Progress? baseline;

  /// New URL and the evidence from before navigation.
  final ({String url, Progress opened})? reader;

  @override
  State<TitleDetailEditDialog> createState() => _TitleDetailEditDialogState();
}

class _TitleDetailEditDialogState extends State<TitleDetailEditDialog> {
  late final _primary = TextEditingController(text: widget.note ?? widget.baseline!.chapter);
  late final _volume = TextEditingController(text: widget.baseline?.volume);
  late final _url = TextEditingController(text: widget.reader?.url ?? widget.baseline?.url);
  final _session = Object();

  @override
  void dispose() {
    _primary.dispose();
    if (widget.baseline != null) {
      _volume.dispose();
      _url.dispose();
    }
    super.dispose();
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
    buildWhen: (previous, current) => previous.mutation != current.mutation,
    builder: (context, state) {
      final mutation = state.mutation;
      final saving = mutation is TitleMutation$Pending;
      final t = context.t;
      final dialogT = t.titleDetail.checkpointDialog;
      final commonT = t.common;
      final baseline = widget.baseline;
      final stacked =
          MediaQuery.sizeOf(context).width < MediaQuery.textScalerOf(context).scale(280);
      final delta = baseline == null
          ? null
          : ProgressDelta(baseline, chapter: _primary.text, volume: _volume.text, url: _url.text);
      final dirty = delta == null ? widget.note != _primary.text : !delta.isEmpty;
      final owner = context.read<TitleDetailCubit>();
      void save() {
        unawaited(
          delta == null
              ? owner.submitNote(_session, widget.target, _primary.text)
              : owner.submitProgress(_session, widget.target, delta, opened: widget.reader?.opened),
        );
      }

      return PopScope(
        canPop: !saving,
        child: SaAppDialog(
          title: SaText(baseline == null ? t.titleDetail.noteDialog.title : dialogT.title),
          insetPadding: const EdgeInsets.all(AppSpacing.s16),
          scrollable: true,
          content: SizedBox(
            width: 440,
            child: Column(
              spacing: AppSpacing.s16,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (baseline == null)
                  SaTextField(
                    controller: _primary,
                    enabled: !saving,
                    autofocus: true,
                    minLines: 5,
                    maxLines: 12,
                    keyboardType: TextInputType.multiline,
                    onChanged: (_) => setState(() {}),
                  )
                else ...[
                  if (widget.reader != null)
                    SaCard(
                      color: context.colors.primaryContainer,
                      child: SaText(
                        dialogT.proposed,
                        style: AppTextStyle.bodyMedium.copyWith(
                          color: context.colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  Flex(
                    direction: stacked ? Axis.vertical : Axis.horizontal,
                    mainAxisSize: MainAxisSize.min,
                    spacing: AppSpacing.s12,
                    children: [
                      for (final (controller, label) in [
                        (_primary, dialogT.chapter),
                        (_volume, dialogT.volume),
                      ])
                        Flexible(
                          flex: stacked ? 0 : 1,
                          fit: FlexFit.tight,
                          child: SaTextField(
                            controller: controller,
                            labelText: label,
                            enabled: !saving,
                            autofocus: controller == _primary && widget.reader == null,
                            minLines: 1,
                            maxLines: 3,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                    ],
                  ),
                  SaTextField(
                    controller: _url,
                    enabled: !saving,
                    labelText: dialogT.url,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    minLines: 1,
                    maxLines: 3,
                    onChanged: (_) => setState(() {}),
                    suffixIcon: _url.text.isEmpty
                        ? null
                        : SaIconButton.standard(
                            icon: AppIcons.close,
                            tooltip: commonT.clear,
                            onPressed: saving ? null : () => setState(_url.clear),
                          ),
                  ),
                ],
                if (mutation case TitleMutation$Failure(:final session, :final failure)
                    when identical(session, _session))
                  SaText(
                    failure.toMessage(t).description,
                    style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
                  ),
              ],
            ),
          ),
          actions: [
            SaButton.text(
              onPressed: saving ? null : () => Navigator.of(context).pop(),
              label: SaText(commonT.cancel),
            ),
            SaButton.filled(
              isLoading: saving,
              onPressed: saving || !dirty ? null : save,
              label: SaText(commonT.save),
            ),
          ],
        ),
      );
    },
  );
}
