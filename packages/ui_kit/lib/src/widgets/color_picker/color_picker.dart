import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

part 'color_picker_layout.dart';
part 'color_picker_paint.dart';

/// Opens a color draft in a dialog; dismissal returns null.
///
/// HEX accepts `RRGGBB` (preserving alpha) or `AARRGGBB`. Labels belong to
/// the caller so the toolkit does not depend on application localization.
Future<Color?> showSaColorPickerDialog({
  required BuildContext context,
  required Color initialColor,
  required String title,
  required String cancelLabel,
  required String confirmLabel,
  bool enableAlpha = true,
}) => showDialog<Color>(
  context: context,
  builder: (_) => _ColorPickerDialog(
    initialColor: initialColor,
    title: title,
    cancelLabel: cancelLabel,
    confirmLabel: confirmLabel,
    enableAlpha: enableAlpha,
  ),
);

/// A compact HSV picker with synchronized underline HEX and ARGB editors.
///
/// Retains hue at black and gray and coalesces pointer changes to one per frame.
/// A null [onChanged] disables editing. External [value] changes replace the
/// draft; echoing the last published color does not discard its HSV coordinates.
///
/// Reserves space for the text editors before sizing the SV field, whose height
/// is capped at 220 logical pixels. On severely constrained surfaces only the
/// lower controls scroll. The SV background uses a cached fragment program.
class SaColorPicker extends StatefulWidget {
  /// Creates a picker without a surrounding surface or dialog actions.
  const SaColorPicker({
    required this.value,
    required this.onChanged,
    this.enableAlpha = true,
    this.onValidityChanged,
    super.key,
  });

  /// Initial or externally replaced color.
  final Color value;

  /// Receives edited colors, never incomplete or invalid text.
  final ValueChanged<Color>? onChanged;

  /// Shows alpha editing; when false, all edits preserve the supplied alpha.
  final bool enableAlpha;

  /// Reports whether the visible text editors contain a complete valid color.
  final ValueChanged<bool>? onValidityChanged;

  @override
  State<SaColorPicker> createState() => _SaColorPickerState();
}

class _SaColorPickerState extends State<SaColorPicker> {
  late final _model = _PickerModel(widget.value);
  final _hex = TextEditingController();
  final List<TextEditingController> _channels = List.generate(4, (_) => TextEditingController());
  final _hexError = ValueNotifier<String?>(null);
  final List<ValueNotifier<String?>> _channelErrors = List.generate(
    4,
    (_) => ValueNotifier<String?>(null),
  );
  final _hexFormatter = _HexFormatter();
  late final List<_ChannelFormatter> _channelFormatters = List.generate(
    4,
    (index) => _ChannelFormatter(index, (color) => _acceptColor(color, except: index)),
  );
  bool _argb = false;
  bool _valid = true;
  int? _editingField;
  late Color _published;

  bool get _enabled => widget.onChanged != null;

  @override
  void initState() {
    super.initState();
    _published = widget.value;
    _syncFields();
    _model.addListener(_modelChanged);
  }

  @override
  void didUpdateWidget(SaColorPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != _published) {
      _published = widget.value;
      _model.setColor(widget.value);
      _syncFields();
    }
    if (widget.enableAlpha != oldWidget.enableAlpha) _syncFields();
  }

  @override
  void dispose() {
    _model.removeListener(_modelChanged);
    _model.dispose();
    _hex.dispose();
    _hexError.dispose();
    for (final controller in _channels) {
      controller.dispose();
    }
    for (final error in _channelErrors) {
      error.dispose();
    }
    super.dispose();
  }

  void _modelChanged() {
    if (_model.color == _published && _valid) return;
    _syncFields(except: _editingField);
    if (_model.color != _published) {
      _published = _model.color;
      widget.onChanged?.call(_published);
    }
  }

  void _setValid(bool value) {
    if (_valid == value) return;
    _valid = value;
    widget.onValidityChanged?.call(value);
  }

  void _syncFields({int? except}) {
    final argb = _model.color.toARGB32();
    if (!_argb && except != 4) {
      final text = argb.toRadixString(16).padLeft(8, '0').toUpperCase();
      _replaceText(_hex, widget.enableAlpha ? text : text.substring(2));
      _hexError.value = null;
    }
    if (_argb) {
      for (var i = 0; i < 4; i++) {
        if (except == i) continue;
        _replaceText(_channels[i], ((argb >> (24 - i * 8)) & 255).toString());
        _channelErrors[i].value = null;
      }
    }
    _updateValidity();
  }

  void _updateValidity() => _setValid(
    _argb ? _channelErrors.every((error) => error.value == null) : _hexError.value == null,
  );

  void _acceptColor(Color color, {int? except}) {
    final next = widget.enableAlpha ? color : color.withValues(alpha: _model.color.a);
    _editingField = except;
    if (_model.color == next) {
      _syncFields(except: except);
    } else {
      _model.setColor(next);
    }
    _editingField = null;
  }

  void _hexChanged(String text) {
    final rgb = int.tryParse(text, radix: 16);
    final valid = rgb != null && (text.length == 6 || (widget.enableAlpha && text.length == 8));
    _hexError.value = valid ? null : (widget.enableAlpha ? 'RRGGBB / AARRGGBB' : 'RRGGBB');
    if (valid) {
      final alpha = _model.color.toARGB32() & 0xFF000000;
      _acceptColor(Color(text.length == 6 ? alpha | rgb : rgb), except: 4);
    }
    _updateValidity();
  }

  void _channelChanged(int index, String text) {
    final value = int.tryParse(text);
    _channelErrors[index].value = value != null && value >= 0 && value <= 255 ? null : '0–255';
    _updateValidity();
    if (!_valid) return;
    var argb = 0;
    for (final controller in _channels) {
      argb = (argb << 8) | int.parse(controller.text);
    }
    _acceptColor(Color(argb), except: index);
  }

  InputDecoration _decoration(BuildContext context, String label, String? error) {
    final colors = context.colors;
    return InputDecoration(
      labelText: label,
      errorText: error,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.s8),
      border: UnderlineInputBorder(borderSide: BorderSide(color: colors.outline)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: colors.outline)),
      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: colors.primary, width: 2)),
      errorBorder: UnderlineInputBorder(borderSide: BorderSide(color: colors.error)),
      focusedErrorBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: colors.error, width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _PickerLayout(
    field: _PaintedColorControl(model: _model, kind: _ControlKind.sv, enabled: _enabled),
    controls: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s12,
        children: [
          _PaintedColorControl(model: _model, kind: _ControlKind.hue, enabled: _enabled),
          if (widget.enableAlpha)
            _PaintedColorControl(model: _model, kind: _ControlKind.alpha, enabled: _enabled),
          Row(
            spacing: AppSpacing.s12,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _ColorPreviewPainter(
                    _model,
                    context.colors.outlineVariant,
                    context.colors.surfaceContainerHighest,
                    context.colors.surface,
                  ),
                  size: const Size.square(40),
                ),
              ),
              Expanded(
                child: SaDropdown<bool>(
                  value: _argb,
                  enabled: _enabled,
                  decoration: _decoration(context, '', null),
                  items: const [
                    SaDropdownItem(value: false, label: SaText('HEX')),
                    SaDropdownItem(value: true, label: SaText('ARGB')),
                  ],
                  onChanged: (value) {
                    if (value == null || value == _argb) return;
                    FocusManager.instance.primaryFocus?.unfocus();
                    setState(() => _argb = value);
                    _syncFields();
                  },
                ),
              ),
            ],
          ),
          if (!_argb)
            ValueListenableBuilder<String?>(
              valueListenable: _hexError,
              builder: (context, error, _) => SaTextField(
                controller: _hex,
                enabled: _enabled,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [_hexFormatter],
                style: AppTextStyle.bodyMedium,
                decoration: _decoration(context, widget.enableAlpha ? 'AARRGGBB' : 'RRGGBB', error),
                onChanged: _hexChanged,
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.s12,
              children: [
                for (var i = 0; i < 4; i++)
                  Expanded(
                    child: ValueListenableBuilder<String?>(
                      valueListenable: _channelErrors[i],
                      builder: (context, error, _) => SaTextField(
                        controller: _channels[i],
                        enabled: _enabled && (i != 0 || widget.enableAlpha),
                        keyboardType: TextInputType.number,
                        autocorrect: false,
                        enableSuggestions: false,
                        inputFormatters: [_channelFormatters[i]],
                        style: AppTextStyle.bodyMedium,
                        decoration: _decoration(context, const ['A', 'R', 'G', 'B'][i], error),
                        onChanged: (text) => _channelChanged(i, text),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initialColor,
    required this.title,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.enableAlpha,
  });

  final Color initialColor;
  final String title;
  final String cancelLabel;
  final String confirmLabel;
  final bool enableAlpha;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late Color _draft = widget.initialColor;
  final ValueNotifier<bool> _valid = ValueNotifier(true);

  @override
  void dispose() {
    _valid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SaAppDialog(
    title: SaText(widget.title),
    constraints: const BoxConstraints(maxWidth: 400),
    content: SizedBox(
      width: _pickerWidth,
      child: SaColorPicker(
        value: widget.initialColor,
        enableAlpha: widget.enableAlpha,
        onChanged: (color) => _draft = color,
        onValidityChanged: (valid) => _valid.value = valid,
      ),
    ),
    actions: [
      SaButton.text(
        onPressed: () => Navigator.of(context).pop(),
        label: SaText(widget.cancelLabel),
      ),
      ValueListenableBuilder<bool>(
        valueListenable: _valid,
        builder: (context, valid, child) => SaButton.text(
          onPressed: valid ? () => Navigator.of(context).pop(_draft) : null,
          label: child!,
        ),
        child: SaText(widget.confirmLabel),
      ),
    ],
  );
}

class _PickerModel extends ChangeNotifier {
  _PickerModel(Color color) : hsv = HSVColor.fromColor(color), color = color {
    hue.value = hsv.hue;
    opaque.value = color.withValues(alpha: 1);
  }

  HSVColor hsv;
  Color color;
  final ValueNotifier<double> hue = ValueNotifier(0);
  final ValueNotifier<Color> opaque = ValueNotifier(const Color(0xFFFFFFFF));

  void setColor(Color color) {
    final next = HSVColor.fromColor(color);
    // RGB cannot encode the hue of gray or the saturation of black.
    setHsv(
      next
          .withHue(next.saturation == 0 || next.value == 0 ? hsv.hue : next.hue)
          .withSaturation(next.value == 0 ? hsv.saturation : next.saturation),
      exactColor: color,
    );
  }

  void setHsv(HSVColor next, {Color? exactColor}) {
    final nextColor = exactColor ?? next.toColor();
    if (hsv == next && color == nextColor) return;
    hsv = next;
    color = nextColor;
    hue.value = next.hue;
    opaque.value = nextColor.withValues(alpha: 1);
    notifyListeners();
  }

  @override
  void dispose() {
    hue.dispose();
    opaque.dispose();
    super.dispose();
  }
}

void _replaceText(TextEditingController controller, String text) {
  if (controller.text == text) return;
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

class _HexFormatter extends TextInputFormatter {
  static final _characters = RegExp(r'^[0-9a-fA-F]{0,8}$');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (!newValue.composing.isCollapsed) return newValue;
    final trimmed = newValue.text.trim();
    final text = trimmed.startsWith('#') ? trimmed.substring(1) : trimmed;
    if (!_characters.hasMatch(text)) return oldValue;
    final removed = newValue.text.indexOf(text);
    return TextEditingValue(
      text: text.toUpperCase(),
      selection: TextSelection.collapsed(
        offset: (newValue.selection.extentOffset - removed).clamp(0, text.length),
      ),
    );
  }
}

class _ChannelFormatter extends TextInputFormatter {
  _ChannelFormatter(this.index, this.accept);

  final int index;
  final ValueChanged<Color> accept;
  static final _channel = RegExp(r'^\d{0,3}$');
  static final _hex = RegExp(r'^#?([0-9a-fA-F]{8})$');
  static final _tuple = RegExp(
    r'^\s*(\d{1,3})[\s,;]+(\d{1,3})[\s,;]+(\d{1,3})[\s,;]+(\d{1,3})\s*$',
  );

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (!newValue.composing.isCollapsed) return newValue;
    final selection = oldValue.selection;
    var inserted = newValue.text;
    if (selection.isValid) {
      final prefix = oldValue.text.substring(0, selection.start);
      final suffix = oldValue.text.substring(selection.end);
      if (newValue.text.startsWith(prefix) &&
          newValue.text.endsWith(suffix) &&
          newValue.text.length >= prefix.length + suffix.length) {
        inserted = newValue.text.substring(prefix.length, newValue.text.length - suffix.length);
      }
    }
    final text = inserted.trim();
    final hex = _hex.firstMatch(text);
    final tuple = _tuple.firstMatch(text);
    int? argb;
    if (hex != null) {
      argb = int.parse(hex[1]!, radix: 16);
    } else if (tuple != null) {
      final channels = List.generate(4, (i) => int.parse(tuple[i + 1]!));
      if (channels.every((value) => value <= 255)) {
        argb = channels.fold<int>(0, (result, value) => (result << 8) | value);
      }
    }
    if (argb != null) {
      accept(Color(argb));
      final channel = ((argb >> (24 - index * 8)) & 255).toString();
      return TextEditingValue(
        text: channel,
        selection: TextSelection.collapsed(offset: channel.length),
      );
    }
    return _channel.hasMatch(newValue.text) ? newValue : oldValue;
  }
}
