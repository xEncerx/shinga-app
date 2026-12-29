import 'package:material_ui/material_ui.dart';
import 'package:ui_kit/ui_kit.dart';

/// The parsing state of numeric editing text, independent of additional validation.
enum SaNumericStatus {
  /// No numeric text has been supplied.
  unset,

  /// A prefix such as a sign, decimal point, or unfinished exponent.
  incomplete,

  /// A complete finite number, including zero.
  valid,

  /// Text that cannot complete to a finite number without correction.
  invalid,
}

/// Unformatted numeric editing text and its finite numeric interpretation.
///
/// Uses Dart decimal/exponent notation with a dot decimal separator. Whitespace
/// surrounding the text is ignored for parsing but retained in [text]. Additional
/// constraints and relationships between values are left to additional validators.
@immutable
class SaNumericDraft {
  /// Parses without normalizing or discarding the user's text.
  factory SaNumericDraft.parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return SaNumericDraft._(text, SaNumericStatus.unset, null);
    if (_incomplete.hasMatch(trimmed)) {
      return SaNumericDraft._(text, SaNumericStatus.incomplete, null);
    }
    final value = _complete.hasMatch(trimmed) ? double.tryParse(trimmed) : null;
    return value != null && value.isFinite
        ? SaNumericDraft._(text, SaNumericStatus.valid, value)
        : SaNumericDraft._(text, SaNumericStatus.invalid, null);
  }

  const SaNumericDraft._(this.text, this.status, this.value);
  static final _complete = RegExp(r'^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$');
  static final _incomplete = RegExp(r'^(?:[+-]|[+-]?\.|[+-]?(?:\d+(?:\.\d*)?|\.\d+)[eE][+-]?)$');

  /// Original editing text, including incomplete input.
  final String text;

  /// Parsing state; unset is never represented as zero.
  final SaNumericStatus status;

  /// Finite value only when [status] is [SaNumericStatus.valid].
  final double? value;
}

/// A form-integrated numeric text editor.
class SaNumericField extends StatelessWidget {
  /// Creates a [SaNumericField] widget.
  const SaNumericField({
    required this.label,
    required this.invalidText,
    super.key,
    this.initialText,
    this.controller,
    this.focusNode,
    this.enabled = true,
    this.onChanged,
    this.onSaved,
    this.validator,
  });

  /// Field label.
  final String label;

  /// Error for invalid or incomplete text on validation.
  final String invalidText;

  /// Initial/reset text; does not replace edits on rebuild.
  final String? initialText;

  /// Optional caller-owned text controller, including programmatic edits.
  final TextEditingController? controller;

  /// Optional caller-owned focus node.
  final FocusNode? focusNode;

  /// Whether editing is allowed.
  final bool enabled;

  /// User-edit callback; programmatic edits remain available through [controller].
  final ValueChanged<SaNumericDraft>? onChanged;

  /// Receives the current parsed draft when the enclosing form saves.
  final ValueChanged<SaNumericDraft>? onSaved;

  /// Optional additional validation after valid or unset syntax.
  final String? Function(SaNumericDraft)? validator;

  @override
  Widget build(BuildContext context) => SaFormTextField(
    controller: controller,
    focusNode: focusNode,
    initialValue: initialText,
    labelText: label,
    enabled: enabled,
    keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
    onChanged: (text) => onChanged?.call(SaNumericDraft.parse(text)),
    onSaved: (text) => onSaved?.call(SaNumericDraft.parse(text ?? '')),
    validator: (text) {
      final draft = SaNumericDraft.parse(text ?? '');
      if (draft.status == SaNumericStatus.invalid || draft.status == SaNumericStatus.incomplete) {
        return invalidText;
      }
      return validator?.call(draft);
    },
  );
}

/// Two independently optional numeric endpoints without domain ordering rules.
///
/// Both empty endpoints, either endpoint alone, and reversed ranges are valid
/// presentation states. The enclosing feature decides which ranges it accepts.
class SaNumericRange extends StatelessWidget {
  /// Creates a [SaNumericRange] widget.
  const SaNumericRange({required this.lower, required this.upper, super.key});

  /// Lower endpoint, with its own draft/controller and label.
  final SaNumericField lower;

  /// Upper endpoint, with its own draft/controller and label.
  final SaNumericField upper;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final endpointWidth = constraints.maxWidth < AppBreakpoints.tablet
          ? constraints.maxWidth
          : (constraints.maxWidth - AppSpacing.s8) / 2;
      return Wrap(
        spacing: AppSpacing.s8,
        runSpacing: AppSpacing.s8,
        children: [
          SizedBox(width: endpointWidth, child: lower),
          SizedBox(width: endpointWidth, child: upper),
        ],
      );
    },
  );
}
