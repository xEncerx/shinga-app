import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Shared commit and dismissal behavior for a single list entry.
class SettingsEntryDialog extends StatefulWidget {
  /// A null save action indicates an incomplete draft.
  const SettingsEntryDialog({
    required this.title,
    required this.fields,
    required this.save,
    this.delete,
    this.failure,
    super.key,
  });

  /// Localized task heading.
  final String title;

  /// Editor fields, disabled during commit.
  final Widget fields;

  /// True closes the editor. On rejection the fields and focus are retained.
  final Future<bool> Function()? save;

  /// Only existing entries may be deleted.
  final Future<bool> Function()? delete;

  /// Persistence error for the current attempt, cleared on edit or retry.
  final String? failure;

  @override
  State<SettingsEntryDialog> createState() => _SettingsEntryDialogState();
}

class _SettingsEntryDialogState extends State<SettingsEntryDialog> {
  bool? _deleting;

  Future<void> _commit(bool delete) async {
    if (_deleting != null) return;
    final operation = delete ? widget.delete : widget.save;
    if (operation == null) return;
    setState(() => _deleting = delete);
    final success = await operation();
    if (!mounted) return;
    if (success && ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _deleting = null);
  }

  @override
  Widget build(BuildContext context) {
    final commonT = context.t.common;
    final busy = _deleting != null;
    return PopScope(
      canPop: !busy,
      child: SaAppDialog(
        title: SaText(widget.title),
        constraints: const BoxConstraints(maxWidth: 460),
        insetPadding: const EdgeInsets.all(AppSpacing.s16),
        scrollable: true,
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpacing.s24,
            children: [
              AbsorbPointer(
                absorbing: busy,
                child: ExcludeFocus(excluding: busy, child: widget.fields),
              ),
              if (widget.failure case final String message when !busy) _CommitFailure(message),
              OverflowBar(
                spacing: AppSpacing.s4,
                overflowSpacing: AppSpacing.s4,
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  if (widget.delete != null)
                    SaButton.text(
                      tone: SaButtonTone.destructive,
                      isLoading: _deleting == true,
                      onPressed: busy ? null : () => _commit(true),
                      label: SaText(commonT.delete),
                    ),
                  SaButton.text(
                    onPressed: busy ? null : () => Navigator.of(context).pop(),
                    label: SaText(commonT.cancel),
                  ),
                  SaButton.filled(
                    isLoading: _deleting == false,
                    onPressed: busy || widget.save == null ? null : () => _commit(false),
                    label: SaText(widget.delete == null ? commonT.add : commonT.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CommitFailure extends StatefulWidget {
  const _CommitFailure(this.message);

  final String message;

  @override
  State<_CommitFailure> createState() => _CommitFailureState();
}

class _CommitFailureState extends State<_CommitFailure> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await Scrollable.ensureVisible(context, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: SaText(
      widget.message,
      style: AppTextStyle.bodyMedium.copyWith(color: context.colors.error),
    ),
  );
}
