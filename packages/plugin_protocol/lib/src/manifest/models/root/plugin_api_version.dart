import 'package:meta/meta.dart';

/// A validated version of the API exposed to plugins.
@immutable
final class PluginApiVersion {
  const PluginApiVersion._(this.value);

  /// The positive protocol version number.
  final int value;

  /// Creates an API version when [source] is valid.
  static PluginApiVersion? tryParse(int source) {
    return source > 0 ? PluginApiVersion._(source) : null;
  }

  @override
  bool operator ==(Object other) => other is PluginApiVersion && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value.toString();
}
