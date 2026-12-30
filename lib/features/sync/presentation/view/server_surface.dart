import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/sync/application/server_enrollment.dart';
import 'package:shinga/features/sync/application/sync_outcome.dart';
import 'package:shinga/features/sync/presentation/widgets/sync_controls.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// A focused dialog for one enrollment, including its durable retry.
class ServerSurface extends StatefulWidget {
  /// Borrows an enrollment until the dialog is dismissed.
  ServerSurface(this.enrollment) : super(key: ObjectKey(enrollment));

  /// Action scope for the selected group.
  final ServerEnrollment enrollment;

  @override
  State<ServerSurface> createState() => _ServerSurfaceState();
}

enum _Action { restore, connect, paste, retry, edit, forget }

class _ServerSurfaceState extends State<ServerSurface> {
  final _draft = TextEditingController();
  final _field = FocusNode();
  _Action? _busy;
  bool _badAddress = false;

  bool get _current => ModalRoute.isCurrentOf(context) == true;

  @override
  void initState() {
    super.initState();
    unawaited(_run(_Action.restore));
  }

  @override
  void dispose() {
    _field.dispose();
    _draft.dispose();
    super.dispose();
  }

  Future<void> _run(_Action action) async {
    if (_busy != null) return;
    final operation = widget.enrollment;
    if (action != _Action.restore) {
      if (!_current) return;
      ScaffoldMessengerHelper.hide(context);
    }
    if (action == _Action.forget) {
      final syncT = context.t.sync;
      final forget = syncT.pair.abandon;
      if (!await confirmSync(
            context,
            title: forget,
            description: syncT.server.forget,
            accept: forget,
            destructive: true,
          ) ||
          !mounted ||
          !_current) {
        return;
      }
    }
    setState(() {
      _busy = action;
      _badAddress = false;
    });
    try {
      switch (action) {
        case _Action.restore:
          await operation.restore();
        case _Action.connect:
          _field.unfocus();
          await operation.begin(_draft.text.trim());
        case _Action.paste:
        case _Action.retry:
          String? code;
          if (action == _Action.paste) {
            try {
              code = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
            } on PlatformException {
              if (mounted && _current) {
                ScaffoldMessengerHelper.showError(
                  context: context,
                  title: context.t.sync.server.pasteFailed,
                );
              }
              return;
            }
            if (!mounted || !_current) return;
          }
          await operation.submit(code);
          if (mounted && _current) Navigator.pop(context);
        case _Action.edit:
        case _Action.forget:
          await operation.edit();
      }
      if (mounted &&
          _current &&
          operation.request == null &&
          action != _Action.paste &&
          action != _Action.retry) {
        _field.requestFocus();
      }
    } on Exception catch (error) {
      if (!mounted || !_current) return;
      final failure = SyncProblem.from(error);
      if (action == _Action.connect && error is FormatException) {
        _badAddress = true;
        _field.requestFocus();
      } else if (!(action == _Action.paste &&
          operation.recovering &&
          (failure == SyncProblem.uncertain || failure == SyncProblem.offline))) {
        ScaffoldMessengerHelper.showError(
          context: context,
          title: failure.serverMessage(
            context.t,
            recovering: operation.recovering,
            pasting: action == _Action.paste,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final commonT = t.common;
    final syncT = t.sync;
    final serverT = syncT.server;
    final operation = widget.enrollment;
    final request = operation.request;
    final recovering = operation.recovering;
    final editing = request == null;
    final idle = _busy == null;
    final primary = !operation.ready
        ? _Action.restore
        : editing
        ? _Action.connect
        : recovering
        ? _Action.retry
        : _Action.paste;
    final secondary = recovering ? _Action.forget : _Action.edit;
    final title = editing
        ? serverT.add
        : recovering
        ? serverT.interrupted
        : serverT.confirm;
    return SaAppDialog(
      constraints: const BoxConstraints.tightFor(width: 396),
      insetPadding: const EdgeInsets.all(AppSpacing.s16),
      contentPadding: const EdgeInsets.all(AppSpacing.s24),
      scrollable: true,
      content: AnimatedSize(
        alignment: AlignmentDirectional.topStart,
        duration: AppMotion.feedback(context),
        curve: AppMotion.curve,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: SaText(
                title,
                style: AppTextStyle.titleLarge.copyWith(color: context.colors.onSurface),
              ),
            ),
            if (request == null) ...[
              const SizedBox(height: AppSpacing.s16),
              SaTextField(
                controller: _draft,
                focusNode: _field,
                labelText: serverT.address,
                hintText: serverT.hint,
                errorText: _badAddress ? serverT.badAddress : null,
                errorMaxLines: 4,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                readOnly: !idle || !operation.ready,
                onChanged: (_) => setState(() => _badAddress = false),
                onSubmitted: (_) {
                  if (operation.ready && _draft.text.trim().isNotEmpty) {
                    unawaited(_run(_Action.connect));
                  }
                },
              ),
            ] else ...[
              const SizedBox(height: AppSpacing.s4),
              SaText(
                operation.savedAddress ?? _draft.text.trim(),
                textDirection: TextDirection.ltr,
              ),
              const SizedBox(height: AppSpacing.s20),
              SaText(recovering ? serverT.saved : serverT.request),
              if (!recovering) ...[
                const SizedBox(height: AppSpacing.s8),
                _RequestId(request),
              ],
            ],
            const SizedBox(height: AppSpacing.s24),
            OverflowBar(
              alignment: editing ? MainAxisAlignment.end : MainAxisAlignment.spaceBetween,
              spacing: AppSpacing.s8,
              overflowAlignment: OverflowBarAlignment.end,
              overflowSpacing: AppSpacing.s8,
              children: [
                if (editing && idle)
                  SaButton.text(
                    onPressed: () => Navigator.maybePop(context),
                    label: SaText(commonT.cancel),
                  ),
                if (!editing)
                  SaButton.text(
                    tone: recovering ? SaButtonTone.destructive : SaButtonTone.normal,
                    isLoading: _busy == secondary,
                    onPressed: idle ? () => _run(secondary) : null,
                    label: SaText(recovering ? syncT.pair.abandon : serverT.edit),
                  ),
                SaButton.filled(
                  size: SaButtonSize.medium,
                  autofocus: !editing,
                  isLoading: _busy == primary,
                  onPressed: !idle || primary == _Action.connect && _draft.text.trim().isEmpty
                      ? null
                      : () => _run(primary),
                  label: SaText(
                    primary == _Action.connect
                        ? serverT.connect
                        : primary == _Action.paste
                        ? serverT.paste
                        : commonT.retry,
                    semanticsLabel: _busy == _Action.connect ? serverT.checking : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RequestId extends StatelessWidget {
  const _RequestId(this.value);
  final String value;

  @override
  Widget build(BuildContext context) {
    final serverT = context.t.sync.server;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.secondaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.r16),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.s16,
          AppSpacing.s12,
          AppSpacing.s8,
          AppSpacing.s12,
        ),
        child: Row(
          spacing: AppSpacing.s8,
          children: [
            Expanded(
              child: SaText(
                value,
                textDirection: TextDirection.ltr,
                style: AppTextStyle.bodyMedium.copyWith(color: context.colors.onSecondaryContainer),
              ),
            ),
            Tooltip(
              message: serverT.copy,
              excludeFromSemantics: true,
              child: SaCopyButton(
                key: ValueKey(value),
                getTextToCopy: () => value,
                copiedMessage: serverT.copied,
                copyFailedMessage: serverT.copyFailed,
                padding: const EdgeInsets.all(AppSpacing.s12),
                child: Semantics(
                  label: serverT.copy,
                  child: const SaIcon(icon: AppIcons.copy),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
