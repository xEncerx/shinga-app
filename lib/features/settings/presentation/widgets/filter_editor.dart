import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/core/failures/app_failure.dart';
import 'package:shinga/features/settings/domain/models/filter_edit.dart';
import 'package:shinga/features/settings/presentation/state/state.dart';
import 'package:shinga/features/settings/presentation/widgets/settings_entry_dialog.dart';
import 'package:shinga/i18n/i18n.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Focused editor for one remote filter list.
class FilterEditor extends StatefulWidget {
  /// Edits an ordered snapshot, keeping rejected input available for retry.
  const FilterEditor({required this.edit, required this.owner, super.key});

  /// Source and optional replacement position.
  final FilterEdit edit;

  /// Shared preference writer.
  final AppSettingsCubit owner;

  @override
  State<FilterEditor> createState() => _FilterEditorState();
}

class _FilterEditorState extends State<FilterEditor> {
  late final TextEditingController _url = TextEditingController(text: widget.edit.original);
  FilterProblem? _problem;
  AppFailure? _failure;
  bool _pasteFailed = false;

  void _edit(String text) => setState(() {
    _pasteFailed = false;
    _failure = null;
    _problem = text.isEmpty ? null : widget.edit.validate(text);
  });

  Future<void> _paste() async {
    final previous = _url.value;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      text = null;
    } on MissingPluginException {
      text = null;
    }
    if (!mounted || previous != _url.value || ModalRoute.isCurrentOf(context) != true) return;
    if (text == null || text.isEmpty) {
      setState(() => _pasteFailed = true);
      return;
    }
    _url.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _edit(text);
  }

  Future<bool> _write(String? text) async {
    final owner = widget.owner;
    if (owner.isClosed || owner.state.filtersWrite is AdBlockerWrite$Pending) return false;
    await owner.changeAdBlockerFilterSubscriptions(widget.edit.apply(text));
    if (!mounted || owner.isClosed) return false;
    final result = owner.state.filtersWrite;
    if (result case AdBlockerWrite$Failure(:final failure)) {
      setState(() => _failure = failure);
    }
    return result is AdBlockerWrite$Idle;
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.t;
    final blockerT = t.settings.reader.adBlocker;
    final original = widget.edit.original;
    return SettingsEntryDialog(
      title: original == null ? blockerT.add : blockerT.edit,
      failure: _failure?.toMessage(t).description,
      delete: original == null ? null : () => _write(null),
      save: _problem != null || _url.text.trim().isEmpty || _url.text.trim() == original
          ? null
          : () => _write(_url.text),
      fields: SaTextField(
        controller: _url,
        autofocus: true,
        labelText: blockerT.url,
        hintText: 'https://example.com/filter.txt',
        keyboardType: TextInputType.url,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: _edit,
        errorMaxLines: 4,
        errorText: _pasteFailed
            ? blockerT.pasteFailed
            : switch (_problem) {
                FilterProblem.invalid => blockerT.invalid,
                FilterProblem.duplicate => blockerT.duplicate,
                null => null,
              },
        suffixIcon: SaIconButton.standard(
          icon: const SaIconSource.huge(HugeIconsStrokeRounded.clipboard),
          tooltip: blockerT.paste,
          onPressed: _paste,
        ),
      ),
    );
  }
}
