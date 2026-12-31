import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/features/library/domain/domain.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/metadata_editor/metadata_draft.dart';
import 'package:shinga/features/library/presentation/metadata_editor/state/state.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// One labeled editor with a stable action slot and field-local feedback.
class MetadataEditorField extends StatelessWidget {
  /// Reads only this field and its enabled state.
  const MetadataEditorField(this.field, this.label, {super.key});

  /// Edited metadata register.
  final MetadataField<Object> field;

  /// Localized field name.
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final editorT = t.library.metadataEditor;
    final commonT = t.common;
    final draft = context.select<MetadataEditorCubit, MetadataDraft>(
      (owner) => owner.state.fields[field]!,
    );
    final saving = context.select<MetadataEditorCubit, bool>((owner) => owner.state.saving);
    final owner = context.read<MetadataEditorCubit>();
    final error = !draft.invalid
        ? null
        : switch (field) {
            MetadataField<int>() => editorT.invalidCount,
            MetadataField<DateTime>() => editorT.invalidDate,
            _ when field == MetadataField.title && (draft.value! as String).trim().isEmpty =>
              editorT.required,
            _ => editorT.invalid,
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.s4,
      children: [
        Row(
          children: [
            Expanded(child: SaText(label, style: AppTextStyle.labelLarge)),
            MetadataFieldMenu(draft: draft, enabled: !saving),
          ],
        ),
        Semantics(
          label: label,
          child: switch (draft.value) {
            final List<String> values => SaChipInput(
              values: values,
              enabled: !saving,
              addLabel: commonT.add,
              editLabel: commonT.edit,
              submitLabel: commonT.done,
              removeLabel: (value) => editorT.removeItem(value: value),
              onChanged: (items) => owner.change(field, items),
              errorText: error,
            ),
            final String text => _TextInput(
              draft: draft,
              text: text,
              enabled: !saving,
              error: error,
              onChanged: (value) => owner.change(field, value),
            ),
            _ => throw StateError('Artwork has a dedicated editor'),
          },
        ),
      ],
    );
  }
}

class _TextInput extends StatefulWidget {
  const _TextInput({
    required this.draft,
    required this.text,
    required this.enabled,
    required this.error,
    required this.onChanged,
  });

  final MetadataDraft draft;
  final String text;
  final bool enabled;
  final String? error;
  final ValueChanged<String> onChanged;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void didUpdateWidget(_TextInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.text != widget.text) _controller.text = widget.text;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final dates = widget.draft.dates;
    final selected = await showDatePicker(
      context: context,
      initialDate: dates.parse(widget.text) ?? DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && widget.enabled && selected != null) widget.onChanged(dates.format(selected));
  }

  @override
  Widget build(BuildContext context) {
    final editorT = context.t.library.metadataEditor;
    final field = widget.draft.field;
    final description = field == MetadataField.description;
    final date = field is MetadataField<DateTime>;
    return SaTextField(
      controller: _controller,
      enabled: widget.enabled,
      onChanged: widget.onChanged,
      errorText: widget.error,
      errorMaxLines: 5,
      keyboardType: field is MetadataField<int>
          ? TextInputType.number
          : date
          ? TextInputType.datetime
          : null,
      hintText: date ? editorT.dateHint : null,
      minLines: description ? 4 : 1,
      maxLines: description ? 10 : 1,
      suffixIcon: date
          ? SaIconButton.standard(
              tooltip: editorT.calendar,
              icon: const SaIconSource.huge(HugeIconsStrokeRounded.calendar03),
              onPressed: widget.enabled ? _pickDate : null,
            )
          : null,
    );
  }
}

/// Shared field actions, also used alongside the cover editor.
class MetadataFieldMenu extends StatelessWidget {
  /// Reserves the control's bounds when no action applies.
  const MetadataFieldMenu({required this.draft, required this.enabled, super.key});

  /// Current field and available actions.
  final MetadataDraft draft;

  /// Block edits during publication.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final editorT = context.t.library.metadataEditor;
    final owner = context.read<MetadataEditorCubit>();
    final cover = draft.field == MetadataField.cover;
    final remove = cover && draft.value != null;
    return Visibility(
      visible: draft.dirty || draft.canRestore || remove,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: MenuAnchor(
        builder: (_, controller, _) => SaIconButton.standard(
          icon: AppIcons.more,
          tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
          onPressed: !enabled
              ? null
              : () => controller.isOpen ? controller.close() : controller.open(),
        ),
        menuChildren: [
          if (draft.dirty)
            MenuItemButton(
              onPressed: () => owner.undo(draft.field),
              leadingIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.undo03)),
              child: SaText(editorT.undo),
            ),
          if (draft.canRestore)
            MenuItemButton(
              onPressed: () => owner.restore(draft.field),
              leadingIcon: const SaIcon(icon: SaIconSource.huge(HugeIconsStrokeRounded.refresh04)),
              child: SaText(editorT.reset),
            ),
          if (remove)
            MenuItemButton(
              onPressed: () => owner.change(MetadataField.cover, null),
              leadingIcon: SaIcon(icon: AppIcons.delete, color: context.colors.error),
              child: SaText(editorT.deleteCover),
            ),
        ],
      ),
    );
  }
}
