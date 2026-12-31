import 'package:flutter/foundation.dart' show listEquals;
import 'package:shinga/features/library/domain/domain.dart';

/// Publication fields are calendar dates, never local instants. Reading and
/// writing the components directly avoids shifting a day at a timezone boundary.
final class PublicationDates {
  /// Uses the app's two supported date conventions.
  const PublicationDates(this.language);

  /// The editor's language at opening.
  final String language;

  /// Formats calendar components without a timezone conversion.
  String format(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = date.year.toString().padLeft(4, '0');
    return language == 'ru' ? '$day.$month.$year' : '$month/$day/$year';
  }

  /// Rejects overflow dates instead of accepting DateTime normalization.
  DateTime? parse(String text) {
    if (text.length != 10) return null;
    final parts = text.split(language == 'ru' ? '.' : '/');
    if (parts.length != 3) return null;
    final month = int.tryParse(parts[language == 'ru' ? 1 : 0]);
    final day = int.tryParse(parts[language == 'ru' ? 0 : 1]);
    final year = int.tryParse(parts[2]);
    if (month == null || day == null || year == null || year < 1 || year > 9999) return null;
    final date = DateTime.utc(year, month, day);
    return format(date) == text ? date : null;
  }
}

/// Undo uses the opening value. Restore uses the latest committed inheritance
/// intent, which can change independently while the user is editing.
final class MetadataDraft {
  /// Creates an untouched baseline using the same display format as editing.
  factory MetadataDraft.start(
    MetadataField<Object> field,
    Object? value, {
    required bool inherited,
    required PublicationDates dates,
  }) {
    final initial = _display(field, value, dates);
    return MetadataDraft._(field, dates, initial, inherited, initial);
  }

  const MetadataDraft._(
    this.field,
    this.dates,
    this._baseline,
    this._inherited,
    this.value, {
    this.edit,
    this.invalid = false,
  });

  /// Metadata authority for this input.
  final MetadataField<Object> field;

  /// Calendar codec shared by manual input and the picker.
  final PublicationDates dates;
  final Object? _baseline;
  final bool _inherited;

  /// Input text, ordered chip values, or the effective artwork.
  final Object? value;

  /// Valid change ready to persist, including explicit inheritance and clear.
  final MetadataEdit<Object>? edit;

  /// Whether this change failed local validation.
  final bool invalid;

  /// Only new local artwork is sent to the asset publisher.
  PreparedCover? get prepared => switch (value) {
    final PreparedCover file when file != _baseline => file,
    _ => null,
  };

  /// Whether a local change can be undone.
  bool get dirty => invalid || edit != null || prepared != null;

  /// Whether restoring the source would change the current intent.
  bool get canRestore => dirty ? edit?.isInherited != true : !_inherited;

  static Object? _display(MetadataField<Object> field, Object? value, PublicationDates dates) =>
      switch (field) {
        MetadataField<List<String>>() => value ?? const <String>[],
        MetadataField<LibraryCover>() => value,
        MetadataField<DateTime>() => value == null ? '' : dates.format(value as DateTime),
        _ => value?.toString() ?? '',
      };

  /// Synchronizes the restore action without overwriting local input or undo.
  MetadataDraft observe({required bool inherited}) {
    if (inherited == _inherited) return this;
    return MetadataDraft._(
      field,
      dates,
      _baseline,
      inherited,
      value,
      edit: inherited && edit?.isInherited == true ? null : edit,
      invalid: invalid,
    );
  }

  /// Returns to the original override, clear or inherited value.
  MetadataDraft undo() => MetadataDraft._(field, dates, _baseline, _inherited, _baseline);

  /// Stages an inheritance intent, not a copy of the current provider value.
  MetadataDraft restore(Object? source) {
    final value = _display(field, source, dates);
    return _inherited
        ? MetadataDraft._(field, dates, _baseline, true, value)
        : MetadataDraft._(field, dates, _baseline, false, value, edit: field.inherit());
  }

  /// Advances the baseline after publication, including committed failures.
  MetadataDraft committed() =>
      !dirty ? this : MetadataDraft._(field, dates, value, edit?.isInherited == true, value);

  /// Retains incomplete input for correction. The field validates replacements
  /// here, not during submission, so failures stay with their own input.
  MetadataDraft change(Object? input) {
    final next = input is List<String> ? List<String>.unmodifiable(input) : input;
    if (_same(next, value)) return this;
    if (_same(next, _baseline)) return undo();
    if (next is PreparedCover) return MetadataDraft._(field, dates, _baseline, _inherited, next);
    try {
      final update = next == null || (next == '' && field.canClear)
          ? field.clear()
          : _replace(next);
      return MetadataDraft._(field, dates, _baseline, _inherited, next, edit: update);
    } on FormatException {
      return MetadataDraft._(field, dates, _baseline, _inherited, next, invalid: true);
    }
  }

  static bool _same(Object? a, Object? b) => switch ((a, b)) {
    (List<String> a, List<String> b) => listEquals(a, b),
    (CustomCover$Url a, CustomCover$Url b) => a.url == b.url,
    _ => a == b,
  };

  MetadataEdit<Object> _replace(Object input) => switch (field) {
    MetadataField<int> count => count.replace(int.parse(input as String, radix: 10)),
    MetadataField<DateTime> date => date.replace(
      dates.parse(input as String) ?? (throw const FormatException('Invalid date')),
    ),
    _ => field.replace(input),
  };
}
