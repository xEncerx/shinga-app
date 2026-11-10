import 'package:freezed_annotation/freezed_annotation.dart';

part 'workspace_draft.freezed.dart';
part 'workspace_draft.g.dart';

/// Persisted editor draft; required fields retain the existing JSON contract.
@freezed
abstract class WorkspaceDraft with _$WorkspaceDraft {
  /// Captures one atomic project draft revision.
  const factory WorkspaceDraft({
    required String manifest,
    required String source,
    @JsonKey(fromJson: _decodeRevision) required int revision,
  }) = _WorkspaceDraft;

  /// Decodes a persisted project draft.
  factory WorkspaceDraft.fromJson(Map<String, dynamic> json) => _$WorkspaceDraftFromJson(json);
}

int _decodeRevision(Object? value) => value! as int;
