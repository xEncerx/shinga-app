import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// An ordered list editor. [onChanged] includes the unfinished item so an
/// enclosing form can save immediately, without moving focus or pressing Enter.
class SaChipInput extends StatefulWidget {
  /// Supply the latest emitted [values] on rebuild; replacing the list with
  /// different contents discards the active edit.
  const SaChipInput({
    required this.values,
    required this.onChanged,
    required this.addLabel,
    required this.editLabel,
    required this.removeLabel,
    required this.submitLabel,
    this.enabled = true,
    this.errorText,
    super.key,
  });

  /// Current ordered values, including any nonblank pending input.
  final List<String> values;

  /// Receives a new immutable list for every change.
  final ValueChanged<List<String>> onChanged;

  /// Placeholder when adding a value.
  final String addLabel;

  /// Accessible label while replacing a chip.
  final String editLabel;

  /// Accessible deletion action for a specific value.
  final String Function(String value) removeLabel;

  /// Tooltip for accepting the current item.
  final String submitLabel;

  /// Whether changes are allowed.
  final bool enabled;

  /// Localized validation feedback.
  final String? errorText;

  @override
  State<SaChipInput> createState() => _SaChipInputState();
}

class _SaChipInputState extends State<SaChipInput> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  // The slot stays put even while an edited item is temporarily blank.
  int? _slot;
  bool _occupied = false;
  bool _editing = false;
  List<String>? _published;

  @override
  void didUpdateWidget(SaChipInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.values, _published ?? oldWidget.values)) _finish();
    _published = null;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _finish() {
    _slot = null;
    _editing = false;
    _occupied = false;
    _text.clear();
  }

  void _edit(int index) {
    final value = widget.values[index];
    setState(() {
      _slot = index;
      _editing = true;
      _occupied = true;
      _text.value = TextEditingValue(
        text: value,
        selection: TextSelection(baseOffset: 0, extentOffset: value.length),
      );
    });
    _focus.requestFocus();
  }

  void _publish(List<String> values) {
    final next = List<String>.unmodifiable(values);
    _published = next;
    widget.onChanged(next);
  }

  void _remove(int index) {
    final values = widget.values.toList()..removeAt(index);
    setState(() {
      if (_slot case final slot? when index < slot) _slot = slot - 1;
    });
    _publish(values);
  }

  void _change(String text) {
    final values = (_published ?? widget.values).toList();
    final slot = _slot ?? values.length;
    if (_occupied) values.removeAt(slot);
    if (text.contains('\n') || text.contains('\r')) {
      final lines = const LineSplitter()
          .convert(text)
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty);
      values.insertAll(slot, lines);
      setState(_finish);
    } else {
      final value = text.trim();
      setState(() {
        _slot = slot;
        _occupied = value.isNotEmpty;
      });
      if (_occupied) values.insert(slot, value);
    }
    _publish(values);
  }

  void _submit() {
    setState(_finish);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.s8,
    runSpacing: AppSpacing.s8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (var i = 0; i <= widget.values.length; i++) ...[
        if (i == (_slot ?? widget.values.length))
          SizedBox(
            key: const ValueKey('input'),
            width: 220,
            child: SaTextField(
              controller: _text,
              focusNode: _focus,
              enabled: widget.enabled,
              minLines: 1,
              maxLines: 3,
              textInputAction: TextInputAction.done,
              onEditingComplete: _submit,
              onChanged: _change,
              hintText: widget.addLabel,
              labelText: _editing ? widget.editLabel : null,
              errorText: widget.errorText,
              errorMaxLines: 4,
              suffixIcon: SaIconButton.standard(
                icon: _occupied ? AppIcons.check : AppIcons.add,
                tooltip: widget.submitLabel,
                onPressed: widget.enabled ? _submit : null,
              ),
            ),
          ),
        if (i < widget.values.length && (!_occupied || _slot != i))
          SaChip(
            label: widget.values[i],
            enabled: widget.enabled,
            tonal: true,
            onTap: () => _edit(i),
            onRemove: () => _remove(i),
            removeLabel: widget.removeLabel(widget.values[i]),
          ),
      ],
    ],
  );
}
