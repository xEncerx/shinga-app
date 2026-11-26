import 'package:meta/meta.dart';
import 'package:plugin_protocol/src/manifest/models/models.dart';

/// A normalized plugin manifest independent of its source format version.
@immutable
final class PluginManifest {
  /// Creates a normalized plugin manifest from already validated values.
  PluginManifest({
    required this.manifestVersion,
    required this.id,
    required this.name,
    required this.version,
    required this.pluginApiVersion,
    required this.entry,
    required this.permissions,
    required List<PluginSettingDefinition> settings,
    this.icon,
  }) : settings = List.unmodifiable(_validateSettings(settings)) {
    if (!hasNonBlankName(name)) {
      throw ArgumentError.value(name, 'name', 'must not be empty');
    }
    if (icon != null && !hasValidIcon(icon!)) {
      throw ArgumentError.value(icon, 'icon', 'must be a supported HTTP image URL');
    }
  }

  /// Whether [value] can represent a manifest name.
  ///
  /// Keeps parser diagnostics and direct construction on the same blank-name policy.
  static bool hasNonBlankName(String value) => value.trim().isNotEmpty;

  /// Whether [value] can represent an optional manifest icon.
  ///
  /// Keeps parser diagnostics and direct construction on the frozen V1 URL policy.
  static bool hasValidIcon(String value) {
    final uri = Uri.tryParse(value);
    final scheme = uri?.scheme.toLowerCase();
    return uri != null &&
        (scheme == 'http' || scheme == 'https') &&
        uri.host.isNotEmpty &&
        _supportedIconExtensions.any(uri.path.toLowerCase().endsWith);
  }

  /// Yields indexes after the first occurrence of each setting identifier.
  ///
  /// Lets parsers retain source-specific diagnostics without maintaining a second
  /// uniqueness policy beside the public model boundary.
  static Iterable<int> duplicateSettingIndexes(
    List<PluginSettingDefinition> settings,
  ) sync* {
    final settingIds = <String>{};
    for (final (index, setting) in settings.indexed) {
      if (!settingIds.add(setting.id)) yield index;
    }
  }

  /// The source manifest schema version.
  final ManifestFormatVersion manifestVersion;

  /// The globally unique plugin identifier.
  final PluginId id;

  /// The user-facing plugin name.
  final String name;

  /// The plugin package version.
  final PluginVersion version;

  /// The signed SemVer requirement for the public plugin environment.
  final PluginApiVersion pluginApiVersion;

  /// The package-relative plugin entry point.
  final PluginEntryPath entry;

  /// The image URL shown for the plugin when one is declared.
  final String? icon;

  /// The capabilities requested by the plugin.
  final PluginPermissions permissions;

  /// The user-configurable settings in declaration order.
  final List<PluginSettingDefinition> settings;
}

List<PluginSettingDefinition> _validateSettings(
  List<PluginSettingDefinition> settings,
) {
  if (PluginManifest.duplicateSettingIndexes(settings).isNotEmpty) {
    throw ArgumentError.value(
      settings,
      'settings',
      'must not contain duplicate setting identifiers',
    );
  }
  return settings;
}

const Set<String> _supportedIconExtensions = {
  '.apng',
  '.avif',
  '.bmp',
  '.gif',
  '.ico',
  '.jpeg',
  '.jpg',
  '.png',
  '.svg',
  '.svgz',
  '.tif',
  '.tiff',
  '.webp',
};
