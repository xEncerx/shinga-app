import 'package:meta/meta.dart';
import 'package:pub_semver/pub_semver.dart';

/// A plugin's validated SemVer requirement for the public environment.
@immutable
final class PluginApiVersion {
  const PluginApiVersion._(this.value, this._constraint);

  /// The exact requirement declared in the signed manifest.
  final String value;
  final VersionConstraint _constraint;

  /// The single public environment provided by this application.
  static final Version environment = Version(1, 0, 0);

  /// Creates a requirement when [source] is a valid SemVer constraint.
  static PluginApiVersion? tryParse(String source) {
    if (source.trim().isEmpty) return null;
    try {
      return PluginApiVersion._(source, VersionConstraint.parse(source));
    } on FormatException {
      return null;
    }
  }

  /// Whether this requirement accepts [version], or the current environment.
  bool accepts([Version? version]) => _constraint.allows(version ?? environment);

  @override
  bool operator ==(Object other) => other is PluginApiVersion && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
