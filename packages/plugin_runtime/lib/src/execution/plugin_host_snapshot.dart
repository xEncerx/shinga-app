import 'dart:collection';
import 'package:plugin_protocol/plugin_protocol.dart';

/// Value categories exposed by generic interpreted settings reads.
///
/// Manifest text, secret and select declarations share the string category.
enum PluginSettingValueKind {
  /// A text, secret or single-choice value.
  string('String'),

  /// A boolean value.
  boolean('bool'),

  /// A finite numeric value.
  number('num'),

  /// An ordered selection of strings.
  strings('List<String>');

  const PluginSettingValueKind(this.requestedType);

  /// The existing interpreted generic type identifier.
  final String requestedType;
}

/// One declared setting and its owned invocation-time value.
final class PluginSettingSnapshot {
  /// Captures a validated setting, including a declared but unset value.
  factory PluginSettingSnapshot(PluginSettingDefinition definition, Object? value) {
    final captured = _capture(definition, value);
    if (value != null && captured == null) {
      throw ArgumentError.value(value, definition.id, 'Invalid declared setting value');
    }
    return PluginSettingSnapshot._(definition, captured);
  }
  PluginSettingSnapshot._(PluginSettingDefinition definition, this.value)
    : valueKind = switch (definition.kind) {
        PluginSettingKind.text ||
        PluginSettingKind.secret ||
        PluginSettingKind.select => PluginSettingValueKind.string,
        PluginSettingKind.boolean => PluginSettingValueKind.boolean,
        PluginSettingKind.number => PluginSettingValueKind.number,
        PluginSettingKind.multiSelect => PluginSettingValueKind.strings,
      };

  /// Captures a present candidate once, returning null when it violates the declaration.
  ///
  /// Persistence fallback and patch planning use this admission path rather than
  /// validating twice or catching programmer errors from the strict constructor.
  static PluginSettingSnapshot? tryCreate(PluginSettingDefinition definition, Object value) {
    final captured = _capture(definition, value);
    return captured == null ? null : PluginSettingSnapshot._(definition, captured);
  }

  /// The normalized value category, independent of manifest or database spelling.
  final PluginSettingValueKind valueKind;

  /// The immutable value, or null for a declared unset setting.
  final Object? value;

  static Object? _capture(PluginSettingDefinition definition, Object? value) {
    if (value == null) return null;
    final Object captured;
    if (value is List) {
      final length = value.length;
      if (definition is! MultiSelectPluginSettingDefinition ||
          length < 0 ||
          length > definition.options.length) {
        return null;
      }
      final items = <String>[];
      for (final item in value) {
        if (item is! String || items.length >= length || value.length != length) {
          return null;
        }
        items.add(item);
      }
      if (items.length != length || value.length != length) {
        return null;
      }
      captured = UnmodifiableListView<String>(items);
    } else {
      captured = value;
    }
    return definition.acceptsValue(captured) ? captured : null;
  }
}

/// Host-owned coherent configuration captured once after invocation admission.
final class PluginHostSnapshot {
  /// Captures the settings index and the effective host environment.
  PluginHostSnapshot({
    required Map<String, PluginSettingSnapshot> settings,
    required this.platform,
    required this.locale,
    this.settingsRevision = 0,
  }) : settings = _captureSettings(settings);

  /// Known declarations, each owning its category and optional value together.
  final Map<String, PluginSettingSnapshot> settings;

  /// The host-selected platform.
  final String platform;

  /// The effective application locale at admission.
  final LocaleTag locale;

  /// Durable settings revision captured with the actual post-admission values.
  final int settingsRevision;

  static Map<String, PluginSettingSnapshot> _captureSettings(
    Map<String, PluginSettingSnapshot> source,
  ) {
    final length = source.length;
    if (length < 0) throw ArgumentError('Invalid settings index cardinality');
    final owned = <String, PluginSettingSnapshot>{};
    for (final id in source.keys) {
      if (owned.length >= length || owned.containsKey(id) || source.length != length) {
        throw ArgumentError('Settings index changed during capture');
      }
      final setting = source[id];
      if (setting == null) throw ArgumentError('Missing setting during capture');
      owned[id] = setting;
    }
    if (owned.length != length || source.length != length) {
      throw ArgumentError('Settings index changed during capture');
    }
    return UnmodifiableMapView(owned);
  }
}

/// Sendable profile environment paired with a coherent host snapshot.
final class PluginWorkerEnvironment {
  /// Captures the selected profile's capability set without modifying settings.
  PluginWorkerEnvironment(this.host, Set<String> capabilities)
    : capabilities = _captureCapabilities(capabilities);

  /// The owned host configuration.
  final PluginHostSnapshot host;

  /// Capabilities authorized by the resolved profile.
  final Set<String> capabilities;

  static Set<String> _captureCapabilities(Set<String> source) {
    final length = source.length;
    if (length < 0) throw ArgumentError('Invalid capability cardinality');
    final owned = <String>{};
    for (final capability in source) {
      if (owned.length >= length || source.length != length || !owned.add(capability)) {
        throw ArgumentError('Capabilities changed during capture');
      }
    }
    if (owned.length != length || source.length != length) {
      throw ArgumentError('Capabilities changed during capture');
    }
    return UnmodifiableSetView(owned);
  }
}
