import 'package:equatable/equatable.dart';
import 'package:shinga/features/plugins/domain/source_models.dart';

/// The address used to open a title's details.
sealed class TitleDetailTarget extends Equatable {
  /// Creates a title address.
  const TitleDetailTarget();

  /// Addresses a title from a plugin preview.
  const factory TitleDetailTarget.source(SourceTitleReference reference) = SourceTitleDetailTarget;

  /// Addresses a saved title by its library UUID.
  const factory TitleDetailTarget.saved(String id) = SavedTitleDetailTarget;
}

/// A title address within one plugin installation.
final class SourceTitleDetailTarget extends TitleDetailTarget {
  /// Creates a source title address.
  const SourceTitleDetailTarget(this.reference);

  /// The source installation and its title ID.
  final SourceTitleReference reference;

  @override
  List<Object?> get props => [reference];
}

/// A saved title address independent of plugin availability.
final class SavedTitleDetailTarget extends TitleDetailTarget {
  /// Creates a saved title address.
  const SavedTitleDetailTarget(this.id);

  /// The library membership UUID.
  final String id;

  @override
  List<Object?> get props => [id];
}
